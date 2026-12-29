const express = require("express");
const mongoose = require("mongoose");
const os = require("node:os");
const path = require("node:path");

const { RETENTION_DAYS, RETENTION_MS, deleteGridFsSafely } = require("../services/deletedItems");
const { needsVerification } = require("../services/emailVerification");
const { readFlights } = require("../services/flightTrack");
const { createReport } = require("../services/reports");

const OBJECT_ID_PATTERN = /^[a-f\d]{24}$/i;
const ROLES = new Set(["admin", "user"]);
const STATUSES = new Set(["active", "suspended"]);
const LOG_TYPES = new Set(["telemetry", "autopilot"]);
const LOG_FORMATS = new Set([".tlog", ".ulg", ".bin", ".csv"]);
const LIFECYCLE_STATUSES = new Set(["saved", "downloaded", "archived"]);
const ALLOWED_LOG_PAGE_SIZES = new Set([10, 25, 50, 100]);
const DRONE_STATUSES = new Set(["online", "flying", "offline", "maintenance"]);
const DRONE_FIRMWARES = new Set(["PX4", "ArduPilot", "Other"]);
const ALERT_SEVERITIES = new Set(["critical", "warning", "info"]);
const ALERT_STATUSES = new Set(["open", "acknowledged", "resolved"]);
const DELETED_KINDS = new Set(["log", "mission"]);
const SPLASH_SIZES = new Set(["small", "medium", "large"]);

function safeUser(user, logStats = undefined) {
    const rpcNumbers = Array.isArray(user.rpcNumbers) && user.rpcNumbers.length > 0
        ? user.rpcNumbers
        : (user.rpcNumber ? [user.rpcNumber] : []);
    const result = {
        id: user._id.toString(),
        username: user.username,
        email: user.email,
        emailVerified: !needsVerification(user),
        role: user.role || "user",
        status: user.status || "active",
        rpcNumber: rpcNumbers[0] || "",
        rpcNumbers,
        uinNumber: user.uinNumber || "",
        certificationStatus: user.certificationStatus || "unverified",
        certificationVerifiedAt: user.certificationVerifiedAt instanceof Date
            ? user.certificationVerifiedAt.toISOString()
            : null,
        editRequestStatus: user.editRequestStatus || "none",
        editRequestedAt: user.editRequestedAt instanceof Date ? user.editRequestedAt.toISOString() : null,
        createdAt: user.createdAt instanceof Date ? user.createdAt.toISOString() : null,
    };
    if (typeof logStats === "number") {
        result.flightLogCount = logStats;
    } else if (logStats && typeof logStats === "object") {
        result.flightLogCount = logStats.count || 0;
        const secs = Math.max(0, Number(logStats.totalDurationSeconds || 0));
        result.totalFlightSeconds = secs;
        result.totalFlightHours = Number((secs / 3600).toFixed(2));
    }
    return result;
}

function inferLogFormat(log) {
    if (log.fileFormat && LOG_FORMATS.has(log.fileFormat)) {
        return log.fileFormat;
    }
    const ext = path.extname(log.originalName || "").toLowerCase();
    return LOG_FORMATS.has(ext) ? ext : "";
}

function inferLogType(log) {
    if (log.logType && LOG_TYPES.has(log.logType)) {
        return log.logType;
    }
    return [".tlog", ".csv"].includes(inferLogFormat(log)) ? "telemetry" : "autopilot";
}

function safeFlightLog(log, ownerUser = null) {
    const format = inferLogFormat(log);
    const recorded = log.recordedAt || log.uploadedAt;
    const item = {
        id: log._id.toString(),
        userId: log.owner?.toString ? log.owner.toString() : String(log.owner || ""),
        originalName: log.originalName,
        contentType: log.contentType || "application/octet-stream",
        size: Number(log.size || 0),
        logType: inferLogType(log),
        fileFormat: format || "Unavailable",
        recordedAt: recorded instanceof Date ? recorded.toISOString() : null,
        durationSeconds: typeof log.durationSeconds === "number" && Number.isFinite(log.durationSeconds)
            ? log.durationSeconds
            : null,
        storagePath: log.storagePath || (log.gridFsId ? `gridfs://flightLogs/${log.gridFsId.toString()}` : ""),
        lifecycleStatus: LIFECYCLE_STATUSES.has(log.lifecycleStatus) ? log.lifecycleStatus : "saved",
        uploadedAt: log.uploadedAt instanceof Date ? log.uploadedAt.toISOString() : null,
    };
    if (ownerUser) {
        item.username = ownerUser.username;
        item.email = ownerUser.email;
    }
    return item;
}

function parseLogQuery(query) {
    const page = Number(query.page ?? 1);
    const pageSize = Number(query.pageSize ?? 25);
    const search = typeof query.search === "string" ? query.search.trim() : "";
    const logType = typeof query.logType === "string" ? query.logType : "all";
    const fileFormat = typeof query.fileFormat === "string" ? query.fileFormat : "all";
    const lifecycleStatus = typeof query.lifecycleStatus === "string" ? query.lifecycleStatus : "all";
    const dateFrom = typeof query.dateFrom === "string" ? query.dateFrom.trim() : "";
    const dateTo = typeof query.dateTo === "string" ? query.dateTo.trim() : "";

    if (!Number.isSafeInteger(page) || page < 1 || page > 100000) {
        return { error: "Page must be a positive integer." };
    }
    if (!ALLOWED_LOG_PAGE_SIZES.has(pageSize)) {
        return { error: "Page size must be 10, 25, 50, or 100." };
    }
    if (search.length > 100) {
        return { error: "Search text must be 100 characters or fewer." };
    }
    if (logType !== "all" && !LOG_TYPES.has(logType)) {
        return { error: "Choose a valid log type filter." };
    }
    if (fileFormat !== "all" && !LOG_FORMATS.has(fileFormat)) {
        return { error: "Choose a valid file format filter." };
    }
    if (lifecycleStatus !== "all" && !LIFECYCLE_STATUSES.has(lifecycleStatus)) {
        return { error: "Choose a valid lifecycle status filter." };
    }

    let fromDate = null;
    if (dateFrom) {
        fromDate = new Date(dateFrom);
        if (Number.isNaN(fromDate.getTime())) {
            return { error: "Choose a valid start date." };
        }
    }
    let toDate = null;
    if (dateTo) {
        toDate = new Date(dateTo.length === 10 ? `${dateTo}T23:59:59.999Z` : dateTo);
        if (Number.isNaN(toDate.getTime())) {
            return { error: "Choose a valid end date." };
        }
    }

    return {
        page,
        pageSize,
        search,
        logType,
        fileFormat,
        lifecycleStatus,
        fromDate,
        toDate,
    };
}

function buildLogFilter(parsed, { ownerId = null, matchedUserIds = [] } = {}) {
    const filter = {};
    if (ownerId) {
        filter.owner = ownerId;
    }
    if (parsed.logType !== "all") {
        filter.logType = parsed.logType;
    }
    if (parsed.fileFormat !== "all") {
        filter.fileFormat = parsed.fileFormat;
    }
    if (parsed.lifecycleStatus !== "all") {
        filter.lifecycleStatus = parsed.lifecycleStatus;
    }
    if (parsed.fromDate || parsed.toDate) {
        filter.recordedAt = {};
        if (parsed.fromDate) {
            filter.recordedAt.$gte = parsed.fromDate;
        }
        if (parsed.toDate) {
            filter.recordedAt.$lte = parsed.toDate;
        }
    }
    if (parsed.search) {
        const escaped = parsed.search.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        const pattern = new RegExp(escaped, "i");
        const orConditions = [{ originalName: pattern }];
        if (OBJECT_ID_PATTERN.test(parsed.search)) {
            orConditions.push({ _id: parsed.search });
        }
        if (matchedUserIds.length > 0) {
            orConditions.push({ owner: { $in: matchedUserIds } });
        }
        filter.$or = orConditions;
    }
    return filter;
}

async function getUserLogCounts(FlightLog, users) {
    const stats = new Map();
    if (users.length === 0) {
        return stats;
    }
    const userIds = users.map((u) => u._id);
    if (typeof FlightLog.aggregate === "function") {
        const rows = await FlightLog.aggregate([
            { $match: { owner: { $in: userIds } } },
            {
                $group: {
                    _id: "$owner",
                    count: { $sum: 1 },
                    // A .csv covers the same flight as its .tlog, so it does not add flight time
                    totalDurationSeconds: {
                        $sum: { $cond: [{ $eq: ["$fileFormat", ".csv"] }, 0, { $ifNull: ["$durationSeconds", 0] }] },
                    },
                },
            },
        ]);
        for (const row of rows) {
            stats.set(row._id.toString(), {
                count: row.count || 0,
                totalDurationSeconds: Number(row.totalDurationSeconds || 0),
            });
        }
        return stats;
    }
    for (const user of users) {
        const list = await FlightLog.find({ owner: user._id }).lean();
        const totalDurationSeconds = list
            .filter((item) => item.fileFormat !== ".csv")
            .reduce((sum, item) => sum + Number(item.durationSeconds || 0), 0);
        stats.set(user._id.toString(), { count: list.length, totalDurationSeconds });
    }
    return stats;
}

function safeMission(doc, owner = undefined) {
    const toIso = (date) => (date instanceof Date ? date.toISOString() : null);
    return {
        id: doc._id.toString(),
        userId: doc.owner?.toString() || "",
        username: owner?.username || "Unknown",
        email: owner?.email || "",
        name: doc.name || "Saved Mission Plan",
        status: doc.status || "planned",
        waypointCount: Array.isArray(doc.waypoints) ? doc.waypoints.length : 0,
        waypoints: doc.waypoints || [],
        createdAt: toIso(doc.createdAt),
        updatedAt: toIso(doc.updatedAt),
        startedAt: toIso(doc.startedAt),
        completedAt: toIso(doc.completedAt),
    };
}

// Null when the log does not say when the flight took place.
function logTimeRange(log) {
    const start = log.recordedAt?.getTime();
    const end = log.endedAt?.getTime() ?? (typeof log.durationSeconds === "number" ? start + log.durationSeconds * 1000 : NaN);
    // A .tlog is stamped by the ground station and the other formats by the drone
    return Number.isFinite(start) && Number.isFinite(end) ? { start, end, droneClock: inferLogFormat(log) !== ".tlog" } : null;
}

function missionOverlapsLog(mission, recording) {
    const offset = recording.droneClock ? mission.droneClockOffsetMs || 0 : 0;
    const start = mission.startedAt.getTime() + offset;
    const end = mission.completedAt ? mission.completedAt.getTime() + offset : start;
    return start <= recording.end && end >= recording.start;
}

async function getUserMissionCounts(FlightPlan, users) {
    if (!FlightPlan || users.length === 0) {
        return new Map();
    }
    const rows = await FlightPlan.aggregate([
        { $match: { owner: { $in: users.map((user) => user._id) } } },
        { $group: { _id: "$owner", count: { $sum: 1 } } },
    ]);
    return new Map(rows.map((row) => [row._id.toString(), row.count]));
}

async function getUserLogStats(FlightLog, ownerId) {
    if (typeof FlightLog.aggregate === "function") {
        const [summary] = await FlightLog.aggregate([
            { $match: { owner: ownerId } },
            {
                $group: {
                    _id: null,
                    totalLogs: { $sum: 1 },
                    telemetryLogs: {
                        $sum: { $cond: [{ $eq: ["$logType", "telemetry"] }, 1, 0] },
                    },
                    autopilotLogs: {
                        $sum: { $cond: [{ $eq: ["$logType", "autopilot"] }, 1, 0] },
                    },
                    totalStorageBytes: { $sum: "$size" },
                },
            },
        ]);
        return {
            totalLogs: summary?.totalLogs || 0,
            telemetryLogs: summary?.telemetryLogs || 0,
            autopilotLogs: summary?.autopilotLogs || 0,
            totalStorageBytes: summary?.totalStorageBytes || 0,
        };
    }

    const logs = await FlightLog.find({ owner: ownerId }).lean();
    let telemetryLogs = 0;
    let autopilotLogs = 0;
    let totalStorageBytes = 0;
    for (const log of logs) {
        if (inferLogType(log) === "telemetry") {
            telemetryLogs += 1;
        } else {
            autopilotLogs += 1;
        }
        totalStorageBytes += Number(log.size || 0);
    }
    return {
        totalLogs: logs.length,
        telemetryLogs,
        autopilotLogs,
        totalStorageBytes,
    };
}

function createAdminRouter({
    User,
    FlightLog,
    FlightPlan = null,
    Drone = null,
    Feedback = null,
    Alert = null,
    AuditLog = null,
    DeletedItem = null,
    SplashDetection = null,
    deletedItems,
    settings,
    emailVerification,
    gridFsBucket,
    authenticate,
    liveTelemetry,
    getSystemHealth = null,
}) {
    const router = express.Router();

    async function recordAudit({ actor, targetUserId = null, targetUsername = "", action, details = "" }) {
        if (!AuditLog) {
            return;
        }
        try {
            await AuditLog.create({
                actorId: actor?._id || null,
                actorUsername: actor?.username || "Administrator",
                targetUserId,
                targetUsername,
                action,
                details: String(details).slice(0, 500),
            });
        } catch (error) {
            console.error(`Unable to record audit log: ${error.message}`);
        }
    }

    router.use(authenticate);
    router.use((req, res, next) => {
        if (req.user.role !== "admin") {
            return res.status(403).json({ message: "Administrator access is required." });
        }
        return next();
    });

    router.get("/users", async (req, res) => {
        const page = Number(req.query.page ?? 1);
        const pageSize = Number(req.query.pageSize ?? 25);
        const search = typeof req.query.search === "string" ? req.query.search.trim() : "";
        const role = typeof req.query.role === "string" ? req.query.role : "all";
        const status = typeof req.query.status === "string" ? req.query.status : "all";

        if (!Number.isSafeInteger(page) || page < 1 || page > 100000
            || !Number.isSafeInteger(pageSize) || pageSize < 1 || pageSize > 100) {
            return res.status(400).json({ message: "Page must be positive and page size must be between 1 and 100." });
        }
        if (search.length > 100) {
            return res.status(400).json({ message: "Search text must be 100 characters or fewer." });
        }
        if (role !== "all" && !ROLES.has(role)) {
            return res.status(400).json({ message: "Choose a valid user role filter." });
        }
        if (status !== "all" && !STATUSES.has(status)) {
            return res.status(400).json({ message: "Choose a valid account status filter." });
        }

        const filter = {};
        if (search) {
            const escapedSearch = search.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
            const searchPattern = new RegExp(escapedSearch, "i");
            filter.$or = [{ username: searchPattern }, { email: searchPattern }];
        }
        if (role !== "all") {
            filter.role = role;
        }
        if (status !== "all") {
            filter.status = status;
        }

        const [users, total, totalUsers, activeUsers, suspendedUsers, adminUsers] = await Promise.all([
            User.find(filter)
                .select("username email emailVerified role status rpcNumber rpcNumbers uinNumber certificationStatus certificationVerifiedAt editRequestStatus editRequestedAt createdAt")
                .sort({ createdAt: -1 })
                .skip((page - 1) * pageSize)
                .limit(pageSize)
                .lean(),
            User.countDocuments(filter),
            User.countDocuments({}),
            User.countDocuments({ status: "active" }),
            User.countDocuments({ status: "suspended" }),
            User.countDocuments({ role: "admin" }),
        ]);

        const [logCounts, missionCounts] = await Promise.all([
            getUserLogCounts(FlightLog, users),
            getUserMissionCounts(FlightPlan, users),
        ]);

        return res.json({
            users: users.map((user) => ({
                ...safeUser(user, logCounts.get(user._id.toString()) || { count: 0, totalDurationSeconds: 0 }),
                missionCount: missionCounts.get(user._id.toString()) || 0,
            })),
            pagination: { page, pageSize, total },
            summary: { totalUsers, activeUsers, suspendedUsers, adminUsers },
            currentUserId: req.user._id.toString(),
        });
    });

    router.get("/users/:id", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "The selected user ID is invalid." });
        }
        const user = await User.findById(req.params.id);
        if (!user) {
            return res.status(404).json({ message: "User not found." });
        }
        const owner = { owner: user._id };
        const [logCounts, missionCounts, droneCount, openAlertCount, splashCount] = await Promise.all([
            getUserLogCounts(FlightLog, [user]),
            getUserMissionCounts(FlightPlan, [user]),
            Drone ? Drone.countDocuments(owner) : 0,
            Alert ? Alert.countDocuments({ ...owner, status: "open" }) : 0,
            SplashDetection ? SplashDetection.countDocuments(owner) : 0,
        ]);
        const id = user._id.toString();
        return res.json({
            user: {
                ...safeUser(user, logCounts.get(id) || { count: 0, totalDurationSeconds: 0 }),
                missionCount: missionCounts.get(id) || 0,
                droneCount,
                openAlertCount,
                splashCount,
            },
        });
    });

    router.post("/users/:id/resend-code", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "The selected user ID is invalid." });
        }
        const user = await User.findOne({ _id: req.params.id }).select("+emailVerification");
        if (!user) {
            return res.status(404).json({ message: "User not found." });
        }
        if (!needsVerification(user)) {
            return res.status(409).json({ message: "This email is already verified." });
        }
        if (!emailVerification.enabled) {
            return res.status(503).json({ message: "Verification email is not set up on the server." });
        }
        const waitSeconds = emailVerification.retryAfterSeconds(user);
        if (waitSeconds > 0) {
            return res.status(429).json({ message: `A code was sent recently. Try again in ${waitSeconds} seconds.` });
        }
        if (!(await emailVerification.sendCode(user))) {
            return res.status(502).json({ message: `The verification email to ${user.email} could not be sent.` });
        }
        await recordAudit({
            actor: req.user,
            targetUserId: user._id,
            targetUsername: user.username,
            action: "user.verification_resent",
            details: "Sent a new email verification code",
        });
        return res.json({ sent: true });
    });

    router.patch("/users/:id/role", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "The selected user ID is invalid." });
        }
        if (!ROLES.has(req.body?.role)) {
            return res.status(400).json({ message: "Choose a valid user role." });
        }

        const user = await User.findById(req.params.id);
        if (!user) {
            return res.status(404).json({ message: "User not found." });
        }
        if (user._id.toString() === req.user._id.toString()) {
            return res.status(409).json({ message: "You cannot change your own administrator role." });
        }
        if (user.role === "admin" && user.status === "active" && req.body.role !== "admin"
            && await User.countDocuments({ role: "admin", status: "active" }) <= 1) {
            return res.status(409).json({ message: "At least one active administrator must remain." });
        }

        user.role = req.body.role;
        await user.save();
        await recordAudit({
            actor: req.user,
            targetUserId: user._id,
            targetUsername: user.username,
            action: "user.role.updated",
            details: `Changed role to ${user.role}`,
        });
        return res.json({ user: safeUser(user) });
    });

    router.patch("/users/:id/certification-edit", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "The selected user ID is invalid." });
        }

        const status = typeof req.body?.status === "string" ? req.body.status.trim().toLowerCase() : "";
        if (!["approved", "denied"].includes(status)) {
            return res.status(400).json({ message: "Choose a valid edit request decision." });
        }

        const user = await User.findById(req.params.id);
        if (!user) {
            return res.status(404).json({ message: "User account not found." });
        }

        user.editRequestStatus = status;
        await user.save();

        await recordAudit({
            actor: req.user,
            targetUserId: user._id,
            targetUsername: user.username,
            action: `user.certification_edit.${status}`,
            details: `Edit request ${status}`,
        });

        if (Alert) {
            await Alert.create({
                owner: user._id,
                username: user.username,
                severity: status === "approved" ? "info" : "warning",
                category: "announcement",
                title: status === "approved" ? "Profile Edit Request Approved" : "Profile Edit Request Denied",
                message: status === "approved"
                    ? "Your request to edit RPC / Drone UIN details has been approved. Update your registration in Profile and submit for re-verification."
                    : "Your request to edit verified RPC / Drone UIN details was denied by the administrator.",
                status: "open",
            });
        }

        return res.json({ user: safeUser(user) });
    });

    router.patch("/users/:id/status", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "The selected user ID is invalid." });
        }
        if (!STATUSES.has(req.body?.status)) {
            return res.status(400).json({ message: "Choose a valid account status." });
        }

        const user = await User.findById(req.params.id);
        if (!user) {
            return res.status(404).json({ message: "User not found." });
        }
        if (user._id.toString() === req.user._id.toString()) {
            return res.status(409).json({ message: "You cannot change your own account status." });
        }
        if (user.role === "admin" && user.status === "active" && req.body.status === "suspended"
            && await User.countDocuments({ role: "admin", status: "active" }) <= 1) {
            return res.status(409).json({ message: "At least one active administrator must remain." });
        }

        user.status = req.body.status;
        await user.save();
        if (user.status === "suspended") {
            liveTelemetry?.removeUser(user._id.toString());
        }
        await recordAudit({
            actor: req.user,
            targetUserId: user._id,
            targetUsername: user.username,
            action: "user.status.updated",
            details: `Changed status to ${user.status}`,
        });
        return res.json({ user: safeUser(user) });
    });

    router.patch("/users/:id/certification-edit", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "The selected user ID is invalid." });
        }

        const status = typeof req.body?.status === "string" ? req.body.status.trim().toLowerCase() : "";
        if (!["approved", "denied"].includes(status)) {
            return res.status(400).json({ message: "Choose a valid edit request decision." });
        }

        const user = await User.findById(req.params.id);
        if (!user) {
            return res.status(404).json({ message: "User account not found." });
        }

        user.editRequestStatus = status;
        await user.save();

        await recordAudit({
            actor: req.user,
            targetUserId: user._id,
            targetUsername: user.username,
            action: `user.certification_edit.${status}`,
            details: `Edit request ${status}`,
        });

        if (Alert) {
            await Alert.create({
                owner: user._id,
                username: user.username,
                severity: status === "approved" ? "info" : "warning",
                category: "announcement",
                title: status === "approved" ? "Profile Edit Request Approved" : "Profile Edit Request Denied",
                message: status === "approved"
                    ? "Your request to edit RPC / Drone UIN details has been approved. Update your registration in Profile and submit for re-verification."
                    : "Your request to edit verified RPC / Drone UIN details was denied by the administrator.",
                status: "open",
            });
        }

        return res.json({ user: safeUser(user) });
    });

    router.patch("/users/:id/certification", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "The selected user ID is invalid." });
        }

        const status = typeof req.body?.status === "string" ? req.body.status.trim().toLowerCase() : "";
        if (!["verified", "rejected", "unverified", "pending"].includes(status)) {
            return res.status(400).json({ message: "Choose a valid certification status." });
        }

        const user = await User.findById(req.params.id);
        if (!user) {
            return res.status(404).json({ message: "User account not found." });
        }

        user.certificationStatus = status;
        user.certificationVerifiedAt = status === "verified" ? new Date() : null;
        if (status === "verified") {
            user.editRequestStatus = "none";
            user.editRequestedAt = null;
        }
        await user.save();

        const rpcDisplay = (Array.isArray(user.rpcNumbers) && user.rpcNumbers.length > 0)
            ? user.rpcNumbers.join(", ")
            : (user.rpcNumber || "--");

        await recordAudit({
            actor: req.user,
            targetUserId: user._id,
            targetUsername: user.username,
            action: `user.certification.${status}`,
            details: `RPC: ${rpcDisplay}, UIN: ${user.uinNumber || "--"}`,
        });

        if (Alert && (status === "verified" || status === "rejected")) {
            await Alert.create({
                owner: user._id,
                username: user.username,
                severity: status === "verified" ? "info" : "warning",
                category: "announcement",
                title: status === "verified" ? "Certified Pilot Status Approved" : "Pilot Certification Rejected",
                message: status === "verified"
                    ? `Your RPC (${rpcDisplay})${user.uinNumber ? ` and Drone UIN (${user.uinNumber})` : ""} have been verified. You are now a Certified Pilot.`
                    : "Your submitted RPC / Drone UIN numbers could not be verified. Please check and re-submit in your profile.",
                status: "open",
            });
        }

        return res.json({ user: safeUser(user) });
    });

    router.patch("/users/:id/certification-edit", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "The selected user ID is invalid." });
        }

        const status = typeof req.body?.status === "string" ? req.body.status.trim().toLowerCase() : "";
        if (!["approved", "denied"].includes(status)) {
            return res.status(400).json({ message: "Choose a valid edit request decision." });
        }

        const user = await User.findById(req.params.id);
        if (!user) {
            return res.status(404).json({ message: "User account not found." });
        }

        user.editRequestStatus = status;
        await user.save();

        await recordAudit({
            actor: req.user,
            targetUserId: user._id,
            targetUsername: user.username,
            action: `user.certification_edit.${status}`,
            details: `Edit request ${status}`,
        });

        if (Alert) {
            await Alert.create({
                owner: user._id,
                username: user.username,
                severity: status === "approved" ? "info" : "warning",
                category: "announcement",
                title: status === "approved" ? "Profile Edit Request Approved" : "Profile Edit Request Denied",
                message: status === "approved"
                    ? "Your request to edit RPC / Drone UIN details has been approved. Update your registration in Profile and submit for re-verification."
                    : "Your request to edit verified RPC / Drone UIN details was denied by the administrator.",
                status: "open",
            });
        }

        return res.json({ user: safeUser(user) });
    });

    router.delete("/users/:id", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "The selected user ID is invalid." });
        }

        const user = await User.findById(req.params.id);
        if (!user) {
            return res.status(404).json({ message: "User not found." });
        }
        if (user._id.toString() === req.user._id.toString()) {
            return res.status(409).json({ message: "You cannot delete your own account." });
        }
        if (user.role === "admin" && user.status === "active"
            && await User.countDocuments({ role: "admin", status: "active" }) <= 1) {
            return res.status(409).json({ message: "At least one active administrator must remain." });
        }

        const logs = await FlightLog.find({ owner: user._id }).select("gridFsId").lean();
        if (logs.length > 0 && !gridFsBucket) {
            return res.status(503).json({ message: "Flight-log storage is unavailable; the account was not deleted." });
        }
        for (const log of logs) {
            await deleteGridFsSafely(gridFsBucket, log.gridFsId);
        }

        await FlightLog.deleteMany({ owner: user._id });
        await deletedItems.purgeOwner(user._id);
        if (SplashDetection) {
            const splashes = await SplashDetection.find({ owner: user._id }).select("photoGridFsId").lean();
            for (const splash of splashes) {
                await deleteGridFsSafely(gridFsBucket, splash.photoGridFsId);
            }
            await SplashDetection.deleteMany({ owner: user._id });
        }
        if (Drone) await Drone.deleteMany({ owner: user._id });
        if (FlightPlan) await FlightPlan.deleteMany({ owner: user._id });
        if (Alert) await Alert.deleteMany({ owner: user._id });
        await user.deleteOne();
        liveTelemetry?.removeUser(user._id.toString());
        await recordAudit({
            actor: req.user,
            targetUserId: user._id,
            targetUsername: user.username,
            action: "user.deleted",
            details: `Deleted account and ${logs.length} flight log(s)`,
        });
        return res.json({ deleted: true, deletedLogs: logs.length });
    });

    router.get("/users/:id/logs", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "The selected user ID is invalid." });
        }
        const parsed = parseLogQuery(req.query);
        if (parsed.error) {
            return res.status(400).json({ message: parsed.error });
        }

        const user = await User.findById(req.params.id);
        if (!user) {
            return res.status(404).json({ message: "User not found." });
        }

        const filter = buildLogFilter(parsed, { ownerId: user._id });
        const [logs, total, stats] = await Promise.all([
            FlightLog.find(filter)
                .sort({ recordedAt: -1, uploadedAt: -1 })
                .skip((parsed.page - 1) * parsed.pageSize)
                .limit(parsed.pageSize)
                .lean(),
            FlightLog.countDocuments(filter),
            getUserLogStats(FlightLog, user._id),
        ]);

        return res.json({
            user: safeUser(user, stats.totalLogs),
            stats,
            pagination: { page: parsed.page, pageSize: parsed.pageSize, total },
            logs: logs.map((log) => safeFlightLog(log, user)),
        });
    });

    // The missions flown while the log was recording, oldest first
    router.get("/users/:id/logs/:logId/missions", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id) || !OBJECT_ID_PATTERN.test(req.params.logId)) {
            return res.status(400).json({ message: "The selected user or flight log ID is invalid." });
        }
        const log = await FlightLog.findOne({ _id: req.params.logId, owner: req.params.id });
        if (!log) {
            return res.status(404).json({ message: "Flight log not found." });
        }
        const recording = logTimeRange(log);
        if (!FlightPlan || !recording) {
            return res.json({ missions: [], timeKnown: false });
        }
        const flown = await FlightPlan.find({ owner: log.owner, startedAt: { $ne: null } }).sort({ startedAt: 1 }).lean();
        return res.json({
            missions: flown.filter((mission) => missionOverlapsLog(mission, recording)).map((doc) => safeMission(doc)),
            timeKnown: true,
        });
    });

    // The path, height, speed and battery of every flight in the log
    router.get("/users/:id/logs/:logId/flights", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id) || !OBJECT_ID_PATTERN.test(req.params.logId)) {
            return res.status(400).json({ message: "The selected user or flight log ID is invalid." });
        }
        const owned = { _id: req.params.logId, owner: req.params.id };
        const log = await FlightLog.findOne(owned).select("+flights");
        if (!log) {
            return res.status(404).json({ message: "Flight log not found." });
        }
        // Mongoose reports a missing list as undefined because the field has no default
        if (log.flights) {
            return res.json({ flights: log.flights });
        }
        if (!gridFsBucket) {
            return res.status(503).json({ message: "Flight-log storage is unavailable." });
        }
        let flights;
        try {
            flights = await readFlights({
                stream: gridFsBucket.openDownloadStream(log.gridFsId),
                fileFormat: inferLogFormat(log),
                recordedAt: log.recordedAt,
                endedAt: log.endedAt,
            });
        } catch (error) {
            if (/FileNotFound/i.test(error?.message || "")) {
                return res.status(404).json({ message: "The stored flight log file is missing from storage." });
            }
            throw error;
        }
        if (!flights) {
            return res.status(422).json({ message: "This log cannot be replayed because its flight path could not be read." });
        }
        await FlightLog.updateOne(owned, { $set: { flights } });
        return res.json({ flights });
    });

    router.get("/users/:id/logs/:logId/download", async (req, res, next) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id) || !OBJECT_ID_PATTERN.test(req.params.logId)) {
            return res.status(400).json({ message: "The selected user or flight log ID is invalid." });
        }

        const log = await FlightLog.findOne({ _id: req.params.logId, owner: req.params.id });
        if (!log) {
            return res.status(404).json({ message: "Flight log not found." });
        }
        if (!gridFsBucket) {
            return res.status(503).json({ message: "Flight-log storage is unavailable." });
        }

        if (log.lifecycleStatus === "saved" || !log.lifecycleStatus) {
            log.lifecycleStatus = "downloaded";
            if (typeof log.save === "function") {
                await log.save();
            }
        }

        const encodedName = encodeURIComponent(log.originalName).replaceAll("'", "%27");
        res.setHeader("Content-Type", log.contentType || "application/octet-stream");
        res.setHeader("Content-Length", log.size);
        res.setHeader("Content-Disposition", `attachment; filename*=UTF-8''${encodedName}`);
        const downloadStream = gridFsBucket.openDownloadStream(log.gridFsId);
        downloadStream.on("error", (error) => {
            if (res.headersSent) {
                res.destroy(error);
            } else if (/FileNotFound/i.test(error?.message || "")) {
                res.status(404).json({ message: "The stored flight log file is missing from storage." });
            } else {
                next(error);
            }
        });
        return downloadStream.pipe(res);
    });

    router.delete("/users/:id/logs/:logId", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id) || !OBJECT_ID_PATTERN.test(req.params.logId)) {
            return res.status(400).json({ message: "The selected user or flight log ID is invalid." });
        }

        const [log] = await FlightLog.find({ _id: req.params.logId, owner: req.params.id }).lean();
        if (!log) {
            return res.status(404).json({ message: "Flight log not found." });
        }

        await deletedItems.moveToBin("log", [log], req.user);
        await recordAudit({
            actor: req.user,
            targetUserId: log.owner,
            action: "log.deleted",
            details: `Moved flight log ${log.originalName} to Deleted Items`,
        });
        return res.json({ deleted: true });
    });

    router.post("/users/:id/logs/bulk-delete", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "The selected user ID is invalid." });
        }
        const rawIds = Array.isArray(req.body?.logIds) ? req.body.logIds : [];
        const logIds = [...new Set(rawIds.filter((id) => OBJECT_ID_PATTERN.test(String(id))))].slice(0, 100);
        if (logIds.length === 0) {
            return res.status(400).json({ message: "Select at least one flight log to delete." });
        }

        const logs = await FlightLog.find({ _id: { $in: logIds }, owner: req.params.id }).lean();
        const deletedCount = await deletedItems.moveToBin("log", logs, req.user);
        if (deletedCount > 0) {
            await recordAudit({
                actor: req.user,
                targetUserId: req.params.id,
                action: "log.bulk_deleted",
                details: `Moved ${deletedCount} flight log(s) to Deleted Items`,
            });
        }
        return res.json({ deletedCount });
    });

    router.get("/logs", async (req, res) => {
        const parsed = parseLogQuery(req.query);
        if (parsed.error) {
            return res.status(400).json({ message: parsed.error });
        }

        let matchedUserIds = [];
        if (parsed.search) {
            const escaped = parsed.search.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
            const userPattern = new RegExp(escaped, "i");
            const matchedUsers = await User.find({
                $or: [{ username: userPattern }, { email: userPattern }],
            }).select("_id").lean();
            matchedUserIds = matchedUsers.map((u) => u._id);
        }

        const filter = buildLogFilter(parsed, { matchedUserIds });
        const [logs, total] = await Promise.all([
            FlightLog.find(filter)
                .sort({ recordedAt: -1, uploadedAt: -1 })
                .skip((parsed.page - 1) * parsed.pageSize)
                .limit(parsed.pageSize)
                .lean(),
            FlightLog.countDocuments(filter),
        ]);

        const ownerIds = [...new Set(logs.map((log) => log.owner?.toString()).filter(Boolean))];
        const owners = ownerIds.length > 0
            ? await User.find({ _id: { $in: ownerIds } }).select("username email").lean()
            : [];
        const ownerMap = new Map(owners.map((u) => [u._id.toString(), u]));

        return res.json({
            pagination: { page: parsed.page, pageSize: parsed.pageSize, total },
            logs: logs.map((log) => safeFlightLog(log, ownerMap.get(log.owner?.toString()))),
        });
    });

    router.post("/logs/bulk-delete", async (req, res) => {
        const rawIds = Array.isArray(req.body?.logIds) ? req.body.logIds : [];
        const logIds = [...new Set(rawIds.filter((id) => OBJECT_ID_PATTERN.test(String(id))))].slice(0, 100);
        if (logIds.length === 0) {
            return res.status(400).json({ message: "Select at least one flight log to delete." });
        }

        const logs = await FlightLog.find({ _id: { $in: logIds } }).lean();
        const deletedCount = await deletedItems.moveToBin("log", logs, req.user);
        if (deletedCount > 0) {
            await recordAudit({
                actor: req.user,
                action: "log.bulk_deleted",
                details: `Moved ${deletedCount} flight log(s) to Deleted Items`,
            });
        }
        return res.json({ deletedCount });
    });

    router.get("/live-flights", async (req, res) => {
        const flights = liveTelemetry ? liveTelemetry.listActiveFlights() : [];
        let savedPlans = [];

        if (FlightPlan) {
            const docs = await FlightPlan.find({})
                .sort({ updatedAt: -1 })
                .limit(100)
                .lean();
            const ownerIds = [...new Set(docs.map((doc) => doc.owner?.toString()).filter(Boolean))];
            const owners = ownerIds.length > 0
                ? await User.find({ _id: { $in: ownerIds } }).select("username email").lean()
                : [];
            const ownerMap = new Map(owners.map((u) => [u._id.toString(), u]));

            savedPlans = docs
                .filter((doc) => Array.isArray(doc.waypoints) && doc.waypoints.length > 0)
                .map((doc) => {
                    const ownerId = doc.owner?.toString() || "";
                    const owner = ownerMap.get(ownerId);
                    return {
                        id: doc._id.toString(),
                        userId: ownerId,
                        username: owner?.username || "Operator",
                        email: owner?.email || "",
                        name: doc.name || "Saved Mission Plan",
                        status: doc.status || "planned",
                        waypoints: doc.waypoints,
                        updatedAt: doc.updatedAt instanceof Date ? doc.updatedAt.toISOString() : null,
                        completedAt: doc.completedAt instanceof Date ? doc.completedAt.toISOString() : null,
                    };
                });

            // Keep the most recent plan per user (savedPlans is sorted updatedAt DESC)
            const planByUser = new Map();
            for (const p of savedPlans) {
                if (!planByUser.has(p.userId)) {
                    planByUser.set(p.userId, p);
                }
            }
            for (const flight of flights) {
                if ((!flight.plan || flight.plan.length === 0) && planByUser.has(flight.userId)) {
                    flight.plan = planByUser.get(flight.userId).waypoints;
                }
            }
        }

        return res.json({ flights, savedPlans });
    });

    router.post("/live-flights/demo", async (req, res) => {
        if (!liveTelemetry) {
            return res.status(503).json({ message: "Live telemetry tracking is unavailable." });
        }
        const missionId = typeof req.body?.missionId === "string" ? req.body.missionId.trim() : "";
        const missionUserId = typeof req.body?.missionUserId === "string" ? req.body.missionUserId.trim() : "";
        let simUser = { _id: req.user._id, username: req.user.username, email: req.user.email };
        let vehicleName = "IZI-Quad-01";
        let waypoints = [
            { lat: 12.9716, lng: 77.5946, alt: 40, command: "TAKEOFF" },
            { lat: 12.9734, lng: 77.5968, alt: 55, command: "WAYPOINT" },
            { lat: 12.9752, lng: 77.5950, alt: 60, command: "WAYPOINT" },
            { lat: 12.9740, lng: 77.5924, alt: 45, command: "RTL" },
        ];

        if (FlightPlan && (missionId || missionUserId)) {
            let planDoc = null;
            if (missionId && OBJECT_ID_PATTERN.test(missionId)) {
                planDoc = await FlightPlan.findById(missionId).lean();
            }
            if (!planDoc && missionUserId && OBJECT_ID_PATTERN.test(missionUserId)) {
                planDoc = await FlightPlan.findOne({ owner: missionUserId }).sort({ updatedAt: -1 }).lean();
            }
            if (planDoc && Array.isArray(planDoc.waypoints) && planDoc.waypoints.length >= 1) {
                waypoints = planDoc.waypoints;
                vehicleName = planDoc.name || "Simulated Mission";
                const ownerId = planDoc.owner?.toString() || missionUserId;
                const ownerUser = ownerId ? await User.findById(ownerId).lean() : null;
                if (ownerUser) {
                    simUser = { _id: ownerUser._id, username: ownerUser.username, email: ownerUser.email };
                }
            }
        }

        if (req.body?.active === false) {
            liveTelemetry.updateTelemetry(simUser, { active: false });
            return res.json({ flight: null });
        }

        const step = Number(req.body?.step ?? 0);
        const totalSteps = Math.max(30, waypoints.length * 2);
        const segCount = Math.max(1, waypoints.length - 1);
        const progress = waypoints.length === 1 ? 0 : (step % totalSteps) / totalSteps;
        const scaled = progress * segCount;
        const segIdx = Math.min(segCount - 1, Math.floor(scaled));
        const t = scaled - segIdx;
        const a = waypoints[segIdx];
        const b = waypoints[Math.min(waypoints.length - 1, segIdx + 1)];
        const lat = a.lat + (b.lat - a.lat) * t;
        const lng = a.lng + (b.lng - a.lng) * t;
        const heading = (Math.atan2(b.lng - a.lng, b.lat - a.lat) * 180) / Math.PI;

        const session = liveTelemetry.updateTelemetry(
            simUser,
            {
                vehicleName,
                lat,
                lng,
                alt: (a.alt || 30) + ((b.alt || 30) - (a.alt || 30)) * t,
                heading,
                groundSpeed: 11.4,
                battery: Math.max(20, 92 - (step % totalSteps)),
                plan: waypoints,
                resetTrail: step === 0 || (step % totalSteps) === 0,
            },
        );
        return res.json({ flight: session });
    });

    /* 1. Dashboard Overview */
    router.get("/dashboard", async (req, res) => {
        const [totalUsers, activeUsers, suspendedUsers, adminUsers, totalLogs] = await Promise.all([
            User.countDocuments({}),
            User.countDocuments({ status: "active" }),
            User.countDocuments({ status: "suspended" }),
            User.countDocuments({ role: "admin" }),
            FlightLog.countDocuments({}),
        ]);

        let totalStorageBytes = 0;
        if (typeof FlightLog.aggregate === "function") {
            const [agg] = await FlightLog.aggregate([{ $group: { _id: null, total: { $sum: "$size" } } }]);
            totalStorageBytes = agg?.total || 0;
        } else {
            const allLogs = await FlightLog.find({}).lean();
            totalStorageBytes = allLogs.reduce((sum, l) => sum + Number(l.size || 0), 0);
        }

        const [
            totalDrones,
            onlineDrones,
            flyingDrones,
            totalMissions,
            openAlerts,
            criticalAlerts,
            recentAlerts,
            recentAuditLogs,
        ] = await Promise.all([
            Drone ? Drone.countDocuments({}) : 0,
            Drone ? Drone.countDocuments({ status: "online" }) : 0,
            Drone ? Drone.countDocuments({ status: "flying" }) : 0,
            FlightPlan ? FlightPlan.countDocuments({}) : 0,
            Alert ? Alert.countDocuments({ status: "open" }) : 0,
            Alert ? Alert.countDocuments({ status: "open", severity: "critical" }) : 0,
            Alert ? Alert.find({ status: "open" }).sort({ createdAt: -1 }).limit(5).lean() : [],
            AuditLog ? AuditLog.find({}).sort({ createdAt: -1 }).limit(8).lean() : [],
        ]);

        const activeFlights = liveTelemetry ? liveTelemetry.listActiveFlights().length : 0;

        return res.json({
            users: { total: totalUsers, active: activeUsers, suspended: suspendedUsers, admins: adminUsers },
            drones: { total: totalDrones, online: onlineDrones, flying: flyingDrones },
            missions: { totalSaved: totalMissions },
            logs: { total: totalLogs, totalStorageBytes },
            alerts: { open: openAlerts, critical: criticalAlerts },
            activeFlights,
            recentAlerts: recentAlerts.map((a) => ({
                id: a._id.toString(),
                severity: a.severity,
                title: a.title,
                droneName: a.droneName || "",
                status: a.status,
                createdAt: a.createdAt instanceof Date ? a.createdAt.toISOString() : null,
            })),
            recentAuditLogs: recentAuditLogs.map((l) => ({
                id: l._id.toString(),
                actorUsername: l.actorUsername,
                targetUsername: l.targetUsername || "",
                action: l.action,
                details: l.details || "",
                createdAt: l.createdAt instanceof Date ? l.createdAt.toISOString() : null,
            })),
        });
    });

    /* 3. Drone Management */
    router.get("/drones", async (req, res) => {
        if (!Drone) {
            return res.json({ drones: [], pagination: { page: 1, pageSize: 25, total: 0 } });
        }

        const usersWithUin = await User.find({ uinNumber: { $exists: true, $ne: "" } }).select("_id uinNumber").lean();
        for (const u of usersWithUin) {
            const uin = String(u.uinNumber || "").trim();
            if (!uin) continue;
            await Drone.findOneAndUpdate(
                { owner: u._id, $or: [{ uinNumber: uin }, { serialNumber: uin }] },
                {
                    $set: { uinNumber: uin },
                    $setOnInsert: { name: `Drone (${uin})`, serialNumber: uin, model: "Multirotor", firmware: "PX4", status: "offline" },
                },
                { upsert: true }
            );
        }

        const page = Math.max(1, Number(req.query.page ?? 1));
        const pageSize = ALLOWED_LOG_PAGE_SIZES.has(Number(req.query.pageSize)) ? Number(req.query.pageSize) : 25;
        const userId = typeof req.query.userId === "string" ? req.query.userId.trim() : "all";
        const status = typeof req.query.status === "string" ? req.query.status : "all";
        const firmware = typeof req.query.firmware === "string" ? req.query.firmware : "all";
        const search = typeof req.query.search === "string" ? req.query.search.trim() : "";

        const filter = {};
        if (userId !== "all" && OBJECT_ID_PATTERN.test(userId)) {
            filter.owner = userId;
        }
        if (status !== "all" && DRONE_STATUSES.has(status)) {
            filter.status = status;
        }
        if (firmware !== "all" && DRONE_FIRMWARES.has(firmware)) {
            filter.firmware = firmware;
        }
        if (search) {
            const pattern = new RegExp(search.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "i");
            filter.$or = [{ name: pattern }, { uinNumber: pattern }, { serialNumber: pattern }, { model: pattern }];
        }

        const [drones, total] = await Promise.all([
            Drone.find(filter).sort({ updatedAt: -1 }).skip((page - 1) * pageSize).limit(pageSize).lean(),
            Drone.countDocuments(filter),
        ]);
        const ownerIds = [...new Set(drones.map((d) => d.owner?.toString()).filter(Boolean))];
        const owners = ownerIds.length > 0
            ? await User.find({ _id: { $in: ownerIds } }).select("username email uinNumber").lean()
            : [];
        const ownerMap = new Map(owners.map((u) => [u._id.toString(), u]));

        return res.json({
            pagination: { page, pageSize, total },
            drones: drones.map((d) => {
                const owner = ownerMap.get(d.owner?.toString());
                return {
                    id: d._id.toString(),
                    userId: d.owner?.toString() || "",
                    username: owner?.username || "Unknown",
                    email: owner?.email || "",
                    name: d.name,
                    uinNumber: d.uinNumber || owner?.uinNumber || "",
                    serialNumber: d.serialNumber || "",
                    model: d.model || "Multirotor",
                    firmware: d.firmware || "PX4",
                    status: d.status || "offline",
                    batteryPercent: d.batteryPercent ?? null,
                    lastSeenAt: d.lastSeenAt instanceof Date ? d.lastSeenAt.toISOString() : null,
                };
            }),
        });
    });

    router.post("/drones", async (req, res) => {
        if (!Drone) {
            return res.status(503).json({ message: "Drone storage is unavailable." });
        }
        const userId = String(req.body?.userId || "");
        const name = typeof req.body?.name === "string" ? req.body.name.trim().slice(0, 80) : "";
        if (!OBJECT_ID_PATTERN.test(userId) || !name) {
            return res.status(400).json({ message: "Select a valid user and enter a drone name." });
        }
        const owner = await User.findById(userId);
        if (!owner) {
            return res.status(404).json({ message: "Selected user not found." });
        }
        const firmware = DRONE_FIRMWARES.has(req.body?.firmware) ? req.body.firmware : "PX4";
        const status = DRONE_STATUSES.has(req.body?.status) ? req.body.status : "offline";
        const drone = await Drone.create({
            owner: owner._id,
            name,
            serialNumber: typeof req.body?.serialNumber === "string" ? req.body.serialNumber.trim().slice(0, 80) : "",
            model: typeof req.body?.model === "string" && req.body.model.trim()
                ? req.body.model.trim().slice(0, 80)
                : "Multirotor",
            firmware,
            status,
        });
        await recordAudit({
            actor: req.user,
            targetUserId: owner._id,
            targetUsername: owner.username,
            action: "drone.created",
            details: `Registered drone ${drone.name} (${drone.firmware})`,
        });
        return res.status(201).json({ id: drone._id.toString() });
    });

    router.patch("/drones/:id", async (req, res) => {
        if (!Drone || !OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "Invalid drone ID." });
        }
        const drone = await Drone.findById(req.params.id);
        if (!drone) {
            return res.status(404).json({ message: "Drone not found." });
        }
        if (DRONE_STATUSES.has(req.body?.status)) {
            drone.status = req.body.status;
        }
        if (DRONE_FIRMWARES.has(req.body?.firmware)) {
            drone.firmware = req.body.firmware;
        }
        await drone.save();
        await recordAudit({
            actor: req.user,
            targetUserId: drone.owner,
            action: "drone.updated",
            details: `Updated ${drone.name} (${drone.status}, ${drone.firmware})`,
        });
        return res.json({ updated: true });
    });

    router.delete("/drones/:id", async (req, res) => {
        if (!Drone || !OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "Invalid drone ID." });
        }
        const drone = await Drone.findById(req.params.id);
        if (!drone) {
            return res.status(404).json({ message: "Drone not found." });
        }
        await drone.deleteOne();
        await recordAudit({
            actor: req.user,
            targetUserId: drone.owner,
            action: "drone.deleted",
            details: `Removed drone ${drone.name}`,
        });
        return res.json({ deleted: true });
    });

    /* 5. Mission Management */
    router.get("/missions", async (req, res) => {
        if (!FlightPlan) {
            return res.json({ missions: [] });
        }
        const userId = typeof req.query.userId === "string" ? req.query.userId.trim() : "all";
        const search = typeof req.query.search === "string" ? req.query.search.trim() : "";
        const page = Number(req.query.page ?? 1);
        const pageSize = Number(req.query.pageSize ?? 100);
        if (!Number.isSafeInteger(page) || page < 1 || page > 100000 || !ALLOWED_LOG_PAGE_SIZES.has(pageSize)) {
            return res.status(400).json({ message: "Choose a valid page and page size." });
        }
        if (search.length > 100) {
            return res.status(400).json({ message: "Search text must be 100 characters or fewer." });
        }

        const filter = {};
        if (userId !== "all" && OBJECT_ID_PATTERN.test(userId)) {
            filter.owner = userId;
        }
        if (search) {
            const pattern = new RegExp(search.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "i");
            const matchedUsers = await User.find({ $or: [{ username: pattern }, { email: pattern }] }).select("_id").lean();
            filter.$or = [{ name: pattern }, { owner: { $in: matchedUsers.map((u) => u._id) } }];
        }

        const [docs, total] = await Promise.all([
            FlightPlan.find(filter).sort({ updatedAt: -1 }).skip((page - 1) * pageSize).limit(pageSize).lean(),
            FlightPlan.countDocuments(filter),
        ]);
        const ownerIds = [...new Set(docs.map((d) => d.owner?.toString()).filter(Boolean))];
        const owners = ownerIds.length > 0
            ? await User.find({ _id: { $in: ownerIds } }).select("username email").lean()
            : [];
        const ownerMap = new Map(owners.map((u) => [u._id.toString(), u]));

        const missions = docs.map((doc) => safeMission(doc, ownerMap.get(doc.owner?.toString())));

        return res.json({ missions, pagination: { page, pageSize, total } });
    });

    router.delete("/missions/:missionId", async (req, res) => {
        if (!FlightPlan || !OBJECT_ID_PATTERN.test(req.params.missionId)) {
            return res.status(400).json({ message: "Invalid mission ID." });
        }
        const [mission] = await FlightPlan.find({ _id: req.params.missionId }).lean();
        // Backwards compatibility if a caller passes userId
        const missions = mission ? [mission] : await FlightPlan.find({ owner: req.params.missionId }).lean();
        const deletedCount = await deletedItems.moveToBin("mission", missions, req.user);
        await recordAudit({
            actor: req.user,
            targetUserId: mission?.owner?.toString() || req.params.missionId,
            action: "mission.deleted",
            details: `Moved ${mission ? `mission ${mission.name}` : `${deletedCount} mission(s)`} to Deleted Items`,
        });
        return res.json({ deletedCount });
    });

    /* 6. Deleted Items */
    router.get("/deleted-items", async (req, res) => {
        const page = Number(req.query.page ?? 1);
        const pageSize = Number(req.query.pageSize ?? 25);
        const { kind = "all" } = req.query;
        if (!Number.isSafeInteger(page) || page < 1 || page > 100000 || !ALLOWED_LOG_PAGE_SIZES.has(pageSize)) {
            return res.status(400).json({ message: "Choose a valid page and page size." });
        }
        if (kind !== "all" && !DELETED_KINDS.has(kind)) {
            return res.status(400).json({ message: "Choose flight logs or missions." });
        }
        if (!DeletedItem) {
            return res.json({ items: [], retentionDays: RETENTION_DAYS, pagination: { page, pageSize, total: 0 } });
        }
        const filter = kind === "all" ? {} : { kind };
        const [items, total] = await Promise.all([
            DeletedItem.find(filter).select("-document").sort({ deletedAt: -1 }).skip((page - 1) * pageSize).limit(pageSize).lean(),
            DeletedItem.countDocuments(filter),
        ]);
        const owners = await User.find({ _id: { $in: [...new Set(items.map((item) => item.owner.toString()))] } })
            .select("username email").lean();
        const ownerMap = new Map(owners.map((user) => [user._id.toString(), user]));
        return res.json({
            retentionDays: RETENTION_DAYS,
            pagination: { page, pageSize, total },
            items: items.map((item) => ({
                id: item._id.toString(),
                kind: item.kind,
                name: item.name,
                size: item.size ?? null,
                username: ownerMap.get(item.owner.toString())?.username || "Unknown",
                deletedBy: item.deletedBy,
                deletedAt: item.deletedAt.toISOString(),
                expiresAt: new Date(item.deletedAt.getTime() + RETENTION_MS).toISOString(),
            })),
        });
    });

    router.post("/deleted-items/:id/restore", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "Invalid deleted item ID." });
        }
        const item = await deletedItems.restore(req.params.id);
        await recordAudit({
            actor: req.user,
            targetUserId: item.owner,
            action: `${item.kind}.restored`,
            details: `Restored ${item.name}`,
        });
        return res.json({ restored: true });
    });

    router.delete("/deleted-items/:id", async (req, res) => {
        if (!OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "Invalid deleted item ID." });
        }
        const item = await deletedItems.purgeOne(req.params.id);
        await recordAudit({
            actor: req.user,
            targetUserId: item.owner,
            action: `${item.kind}.permanently_deleted`,
            details: `Permanently deleted ${item.name}`,
        });
        return res.json({ deleted: true });
    });

    /* Splash Detections */
    router.get("/splashes", async (req, res) => {
        const page = Number(req.query.page ?? 1);
        const pageSize = Number(req.query.pageSize ?? 25);
        const { userId = "all", size = "all" } = req.query;
        if (!Number.isSafeInteger(page) || page < 1 || page > 100000 || !ALLOWED_LOG_PAGE_SIZES.has(pageSize)) {
            return res.status(400).json({ message: "Choose a valid page and page size." });
        }
        if ((userId !== "all" && !OBJECT_ID_PATTERN.test(userId)) || (size !== "all" && !SPLASH_SIZES.has(size))) {
            return res.status(400).json({ message: "Choose a valid user and splash size." });
        }
        if (!SplashDetection) {
            return res.json({ splashes: [], pagination: { page, pageSize, total: 0 } });
        }
        const filter = { ...(userId !== "all" && { owner: userId }), ...(size !== "all" && { size }) };
        const [splashes, total] = await Promise.all([
            SplashDetection.find(filter).sort({ detectedAt: -1 }).skip((page - 1) * pageSize).limit(pageSize).lean(),
            SplashDetection.countDocuments(filter),
        ]);
        const owners = await User.find({ _id: { $in: [...new Set(splashes.map((splash) => splash.owner.toString()))] } })
            .select("username email").lean();
        const ownerMap = new Map(owners.map((user) => [user._id.toString(), user]));
        return res.json({
            pagination: { page, pageSize, total },
            splashes: splashes.map((splash) => ({
                id: splash._id.toString(),
                username: ownerMap.get(splash.owner.toString())?.username || "Unknown",
                droneName: splash.droneName || "",
                detectedAt: splash.detectedAt.toISOString(),
                size: splash.size,
                lat: splash.lat ?? null,
                lng: splash.lng ?? null,
                approximate: Boolean(splash.approximate),
                distanceM: splash.distanceM ?? null,
                hasPhoto: Boolean(splash.photoGridFsId),
            })),
        });
    });

    router.get("/splashes/:id/photo", async (req, res, next) => {
        if (!SplashDetection || !OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "Invalid splash ID." });
        }
        const splash = await SplashDetection.findById(req.params.id);
        if (!splash?.photoGridFsId || !gridFsBucket) {
            return res.status(404).json({ message: "This splash has no photo." });
        }
        res.setHeader("Content-Type", "image/jpeg");
        res.setHeader("Cache-Control", "private, max-age=86400");
        const photo = gridFsBucket.openDownloadStream(splash.photoGridFsId);
        photo.on("error", (error) => (res.headersSent ? res.destroy(error) : next(error)));
        return photo.pipe(res);
    });

    /* Reports */
    router.get("/reports/:type", async (req, res) => {
        const { format, from, to, timeZone } = req.query;
        const userId = req.query.userId === undefined || req.query.userId === "all" ? null : req.query.userId;
        if (userId && !OBJECT_ID_PATTERN.test(userId)) {
            return res.status(400).json({ message: "The selected user ID is invalid." });
        }
        const report = await createReport({ User, FlightLog, FlightPlan }, {
            type: req.params.type, format, userId, from, to, timeZone,
        });
        await recordAudit({
            actor: req.user,
            targetUserId: userId,
            action: "report.exported",
            details: `Exported ${report.name}`,
        });
        res.setHeader("Content-Type", report.contentType);
        res.setHeader("Content-Disposition", `attachment; filename="${report.name}"`);
        return res.send(report.body);
    });

    /* 7. Alerts */
    router.get("/alerts", async (req, res) => {
        if (!Alert) {
            return res.json({ alerts: [], pagination: { page: 1, pageSize: 25, total: 0 } });
        }
        const page = Math.max(1, Number(req.query.page ?? 1));
        const pageSize = ALLOWED_LOG_PAGE_SIZES.has(Number(req.query.pageSize)) ? Number(req.query.pageSize) : 25;
        const userId = typeof req.query.userId === "string" ? req.query.userId.trim() : "all";
        const severity = typeof req.query.severity === "string" ? req.query.severity : "all";
        const status = typeof req.query.status === "string" ? req.query.status : "all";
        const search = typeof req.query.search === "string" ? req.query.search.trim() : "";

        const filter = {};
        if (userId !== "all" && OBJECT_ID_PATTERN.test(userId)) {
            filter.owner = userId;
        }
        if (severity !== "all" && ALERT_SEVERITIES.has(severity)) {
            filter.severity = severity;
        }
        if (status !== "all" && ALERT_STATUSES.has(status)) {
            filter.status = status;
        }
        if (search) {
            const pattern = new RegExp(search.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "i");
            filter.$or = [{ title: pattern }, { message: pattern }, { droneName: pattern }];
        }

        const [alerts, total] = await Promise.all([
            Alert.find(filter).sort({ createdAt: -1 }).skip((page - 1) * pageSize).limit(pageSize).lean(),
            Alert.countDocuments(filter),
        ]);
        const ownerIds = [...new Set(alerts.map((a) => a.owner?.toString()).filter(Boolean))];
        const owners = ownerIds.length > 0
            ? await User.find({ _id: { $in: ownerIds } }).select("username email").lean()
            : [];
        const ownerMap = new Map(owners.map((u) => [u._id.toString(), u]));

        return res.json({
            pagination: { page, pageSize, total },
            alerts: alerts.map((a) => {
                const owner = a.owner ? ownerMap.get(a.owner.toString()) : null;
                return {
                    id: a._id.toString(),
                    userId: a.owner?.toString() || "",
                    username: owner?.username || "System",
                    droneName: a.droneName || "",
                    severity: a.severity,
                    category: a.category || "telemetry",
                    title: a.title,
                    message: a.message || "",
                    status: a.status,
                    acknowledgedBy: a.acknowledgedBy || "",
                    createdAt: a.createdAt instanceof Date ? a.createdAt.toISOString() : null,
                };
            }),
        });
    });

    router.post("/alerts", async (req, res) => {
        if (!Alert) {
            return res.status(503).json({ message: "Alert storage is unavailable." });
        }
        const title = typeof req.body?.title === "string" ? req.body.title.trim().slice(0, 140) : "";
        if (!title) {
            return res.status(400).json({ message: "Alert title is required." });
        }
        const severity = ALERT_SEVERITIES.has(req.body?.severity) ? req.body.severity : "info";
        const category = typeof req.body?.category === "string" && req.body.category.trim()
            ? req.body.category.trim().slice(0, 40)
            : "announcement";
        const message = typeof req.body?.message === "string" ? req.body.message.trim().slice(0, 500) : "";
        const droneName = typeof req.body?.droneName === "string" ? req.body.droneName.trim().slice(0, 80) : "";
        const target = typeof req.body?.target === "string" ? req.body.target.trim() : "all";

        if (target === "all") {
            const activeUsers = await User.find({ status: { $ne: "suspended" } }).select("_id").lean();
            if (activeUsers.length === 0) {
                return res.status(400).json({ message: "No active users found to send this alert to." });
            }
            const docs = activeUsers.map((u) => ({
                owner: u._id,
                droneName,
                severity,
                category,
                title,
                message,
                status: "open",
            }));
            if (typeof Alert.insertMany === "function") {
                await Alert.insertMany(docs);
            } else {
                await Promise.all(docs.map((doc) => Alert.create(doc)));
            }
            await recordAudit({
                actor: req.user,
                action: "alert.broadcast",
                details: `Sent "${title}" (${severity}) to ${docs.length} user(s)`,
            });
            return res.status(201).json({ createdCount: docs.length });
        }

        if (!OBJECT_ID_PATTERN.test(target)) {
            return res.status(400).json({ message: "Select a valid target user or All Users." });
        }
        const user = await User.findById(target);
        if (!user) {
            return res.status(404).json({ message: "Selected user not found." });
        }
        await Alert.create({
            owner: user._id,
            droneName,
            severity,
            category,
            title,
            message,
            status: "open",
        });
        await recordAudit({
            actor: req.user,
            targetUserId: user._id,
            targetUsername: user.username,
            action: "alert.created",
            details: `Sent "${title}" (${severity}) to ${user.username}`,
        });
        return res.status(201).json({ createdCount: 1 });
    });

    router.patch("/alerts/:id", async (req, res) => {
        if (!Alert || !OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "Invalid alert ID." });
        }
        if (!ALERT_STATUSES.has(req.body?.status)) {
            return res.status(400).json({ message: "Choose a valid alert status." });
        }
        const alert = await Alert.findById(req.params.id);
        if (!alert) {
            return res.status(404).json({ message: "Alert not found." });
        }
        alert.status = req.body.status;
        alert.acknowledgedBy = req.user.username;
        await alert.save();
        await recordAudit({
            actor: req.user,
            targetUserId: alert.owner || null,
            action: `alert.${alert.status}`,
            details: `${alert.title} (${alert.status})`,
        });
        return res.json({ updated: true });
    });

    router.delete("/alerts/:id", async (req, res) => {
        if (!Alert || !OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "Invalid alert ID." });
        }
        const alert = await Alert.findById(req.params.id);
        if (!alert) {
            return res.status(404).json({ message: "Alert not found." });
        }
        await alert.deleteOne();
        await recordAudit({
            actor: req.user,
            targetUserId: alert.owner || null,
            action: "alert.deleted",
            details: `Deleted alert "${alert.title}"`,
        });
        return res.json({ deleted: true });
    });

    /* 8. Audit Logs */
    router.get("/audit-logs", async (req, res) => {
        if (!AuditLog) {
            return res.json({ auditLogs: [], pagination: { page: 1, pageSize: 25, total: 0 } });
        }
        const page = Math.max(1, Number(req.query.page ?? 1));
        const pageSize = ALLOWED_LOG_PAGE_SIZES.has(Number(req.query.pageSize)) ? Number(req.query.pageSize) : 25;
        const userId = typeof req.query.userId === "string" ? req.query.userId.trim() : "all";
        const search = typeof req.query.search === "string" ? req.query.search.trim() : "";

        const filter = {};
        if (userId !== "all" && OBJECT_ID_PATTERN.test(userId)) {
            filter.$or = [{ actorId: userId }, { targetUserId: userId }];
        }
        if (search) {
            const pattern = new RegExp(search.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "i");
            const searchOr = [{ actorUsername: pattern }, { targetUsername: pattern }, { action: pattern }, { details: pattern }];
            if (filter.$or) {
                filter.$and = [{ $or: filter.$or }, { $or: searchOr }];
                delete filter.$or;
            } else {
                filter.$or = searchOr;
            }
        }

        const [logs, total] = await Promise.all([
            AuditLog.find(filter).sort({ createdAt: -1 }).skip((page - 1) * pageSize).limit(pageSize).lean(),
            AuditLog.countDocuments(filter),
        ]);

        return res.json({
            pagination: { page, pageSize, total },
            auditLogs: logs.map((l) => ({
                id: l._id.toString(),
                actorUsername: l.actorUsername || "System",
                targetUsername: l.targetUsername || "",
                action: l.action,
                details: l.details || "",
                createdAt: l.createdAt instanceof Date ? l.createdAt.toISOString() : null,
            })),
        });
    });

    /* 9. System Health */
    router.get("/health", (req, res) => {
        const mem = process.memoryUsage();
        const extra = typeof getSystemHealth === "function" ? getSystemHealth() : {};
        const dbStates = ["disconnected", "connected", "connecting", "disconnecting"];
        const dbState = dbStates[mongoose.connection?.readyState ?? 0] || "unknown";

        return res.json({
            status: "healthy",
            uptimeSeconds: Math.round(process.uptime()),
            nodeVersion: process.version,
            platform: `${os.type()} ${os.release()}`,
            databaseState: dbState,
            memory: {
                rssBytes: mem.rss,
                heapUsedBytes: mem.heapUsed,
                heapTotalBytes: mem.heapTotal,
            },
            tileCacheSize: extra.tileCacheSize || 0,
            activeTelemetrySessions: extra.activeTelemetrySessions || 0,
            gridFsReady: Boolean(extra.gridFsReady),
            checkedAt: new Date().toISOString(),
        });
    });

    /* 10. Settings */
    router.get("/settings", async (req, res) => {
        return res.json({ settings: await settings.get() });
    });

    router.patch("/settings", async (req, res) => {
        const next = await settings.update(req.body);
        await recordAudit({
            actor: req.user,
            action: "settings.updated",
            details: `Stale=${next.telemetryStaleSeconds}s, MaxLog=${next.maxLogSizeMb}MB, Archive=${next.autoArchiveDays}d, `
                + `LowBatt=${next.alertLowBatteryPercent}%, Registration=${next.allowRegistration ? "on" : "off"}, `
                + `AlertEmails=${next.emailCriticalAlerts ? "on" : "off"}`,
        });
        return res.json({ settings: next });
    });

    /* 11. Operator Feedback */
    router.get("/feedback", async (req, res) => {
        if (!Feedback) {
            return res.json({ feedback: [] });
        }
        const userId = typeof req.query.userId === "string" ? req.query.userId.trim() : "all";
        const status = typeof req.query.status === "string" ? req.query.status : "all";
        const search = typeof req.query.search === "string" ? req.query.search.trim() : "";

        const filter = {};
        if (userId !== "all" && OBJECT_ID_PATTERN.test(userId)) {
            filter.owner = userId;
        }
        if (["open", "replied", "closed"].includes(status)) {
            filter.status = status;
        }
        if (search) {
            const pattern = new RegExp(search.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "i");
            filter.$or = [{ subject: pattern }, { message: pattern }, { adminReply: pattern }];
        }

        const items = await Feedback.find(filter).sort({ createdAt: -1 }).limit(100).lean();
        const ownerIds = [...new Set(items.map((f) => f.owner?.toString()).filter(Boolean))];
        const owners = ownerIds.length > 0
            ? await User.find({ _id: { $in: ownerIds } }).select("username email").lean()
            : [];
        const ownerMap = new Map(owners.map((u) => [u._id.toString(), u]));

        return res.json({
            feedback: items.map((f) => {
                const owner = ownerMap.get(f.owner?.toString());
                return {
                    id: f._id.toString(),
                    userId: f.owner?.toString() || "",
                    username: owner?.username || "Unknown",
                    email: owner?.email || "",
                    category: f.category || "general",
                    subject: f.subject,
                    message: f.message,
                    status: f.status || "open",
                    adminReply: f.adminReply || "",
                    repliedBy: f.repliedBy || "",
                    repliedAt: f.repliedAt instanceof Date ? f.repliedAt.toISOString() : null,
                    createdAt: f.createdAt instanceof Date ? f.createdAt.toISOString() : null,
                };
            }),
        });
    });

    router.post("/feedback/:id/reply", async (req, res) => {
        if (!Feedback || !OBJECT_ID_PATTERN.test(req.params.id)) {
            return res.status(400).json({ message: "Invalid feedback ID." });
        }
        const reply = typeof req.body?.reply === "string" ? req.body.reply.trim().slice(0, 1000) : "";
        if (!reply) {
            return res.status(400).json({ message: "Reply message cannot be empty." });
        }

        const item = await Feedback.findById(req.params.id);
        if (!item) {
            return res.status(404).json({ message: "Feedback record not found." });
        }

        item.adminReply = reply;
        item.repliedBy = req.user.username;
        item.repliedAt = new Date();
        item.status = "replied";
        item.userReadReply = false;
        await item.save();

        await recordAudit({
            actor: req.user,
            targetUserId: item.owner,
            action: "feedback.replied",
            details: `Replied to "${item.subject}"`,
        });

        return res.json({ updated: true });
    });

    return router;
}

module.exports = { createAdminRouter };
