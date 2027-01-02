const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { Readable } = require("node:stream");
const { pipeline } = require("node:stream/promises");

const express = require("express");
const multer = require("multer");

const { deleteGridFsSafely } = require("../services/deletedItems");
const { hashFile, readFlightLogTimes } = require("../services/flightLogMetadata");
const { sanitizePlan } = require("../services/liveTelemetry");

// A battery alert becomes critical at this share of the warning level
const CRITICAL_BATTERY_RATIO = 0.6;
const MAX_DRONE_CLOCK_OFFSET_MS = 100 * 365 * 24 * 60 * 60 * 1000;
const MISSION_ID_PATTERN = /^[\w-]{8,64}$/;
const SPLASH_SIZES = new Set(["small", "medium", "large"]);
const MAX_SPLASH_PHOTO_BYTES = 15 * 1024 * 1024;
const ALLOWED_EXTENSIONS = new Set([".bin", ".csv", ".tlog", ".ulg"]);

function serializeUploadedLog(log) {
    return {
        id: log._id.toString(),
        originalName: log.originalName,
        contentType: log.contentType,
        size: log.size,
        logType: log.logType,
        fileFormat: log.fileFormat,
        recordedAt: log.recordedAt.toISOString(),
        durationSeconds: log.durationSeconds,
        storagePath: log.storagePath,
        lifecycleStatus: log.lifecycleStatus,
        uploadedAt: log.uploadedAt.toISOString(),
    };
}

const ZONE_LABELS = {
    red: "RED ZONE",
    innerYellow: "INNER YELLOW ZONE",
    outerYellow: "OUTER YELLOW ZONE",
    approach: "APPROACH ZONE",
    boundary: "BOUNDARY ZONE",
    others: "RESTRICTED ZONE",
};

function findFlightAlerts({ vehicleName, position, geofence, airspace }, { alertLowBatteryPercent }) {
    const alerts = [];
    const place = `(${position.lat.toFixed(5)}, ${position.lng.toFixed(5)})`;
    if (position.battery !== null && position.battery <= alertLowBatteryPercent) {
        const percent = Math.round(position.battery);
        alerts.push({
            severity: position.battery <= alertLowBatteryPercent * CRITICAL_BATTERY_RATIO ? "critical" : "warning",
            category: "battery",
            title: `Low battery (${percent}%)`,
            message: `${vehicleName} reported ${percent}% battery during flight.`,
        });
    }
    if (geofence?.breached === true) {
        const distM = Math.round(geofence.distanceM || 0);
        const limitM = Math.round(geofence.limitM || 0);
        alerts.push({
            severity: "critical",
            category: "geofence",
            title: `GeoFence Breached (${distM} m / ${limitM} m)`,
            message: `${vehicleName} breached the GeoFence boundary at ${distM} m (limit ${limitM} m) near ${place}.`,
        });
    }
    if (airspace?.breached === true) {
        const zone = airspace.zoneType || "restricted";
        const label = ZONE_LABELS[zone] || zone.toUpperCase();
        const facility = airspace.facilityName ? ` — ${airspace.facilityName}` : "";
        alerts.push({
            severity: zone === "red" ? "critical" : "warning",
            category: "airspace",
            title: `Airspace Zone Alert (${label})`,
            message: `${vehicleName} entered restricted airspace (${label}${facility}) near ${place}.`,
        });
    }
    return alerts;
}

function createFleetRouter({
    FlightLog,
    FlightPlan = null,
    Drone = null,
    Feedback = null,
    Alert = null,
    SplashDetection = null,
    gridFsBucket,
    authenticate,
    liveTelemetry,
    settings,
    alertNotifier,
    deletedItems,
    flightLogEmailer,
}) {
    const router = express.Router();
    const uploadOptions = {
        dest: os.tmpdir(),
        fileFilter: (req, file, callback) => {
            const extension = path.extname(file.originalname).toLowerCase();
            if (!ALLOWED_EXTENSIONS.has(extension)) {
                const error = new Error("Choose a .tlog, .ulg, .bin, or .csv flight log.");
                error.statusCode = 400;
                return callback(error);
            }
            return callback(null, true);
        },
    };

    async function receiveLog(req, res, next) {
        const { maxLogSizeMb } = await settings.get();
        const upload = multer({ ...uploadOptions, limits: { fileSize: maxLogSizeMb * 1024 * 1024, files: 1 } });
        upload.single("file")(req, res, (error) => {
            if (error?.code === "LIMIT_FILE_SIZE") {
                return res.status(413).json({ message: `Flight logs can be up to ${maxLogSizeMb} MB.` });
            }
            return next(error);
        });
    }

    const receivePhoto = multer({
        storage: multer.memoryStorage(),
        limits: { fileSize: MAX_SPLASH_PHOTO_BYTES, files: 1 },
    }).single("photo");

    async function raiseAlert(user, session, details) {
        const alert = { droneName: session.vehicleName, ...details };
        if (alert.severity === "critical") {
            alertNotifier.notifyCritical(alert, user, session.position);
        }
        if (!Alert) {
            return;
        }
        const open = await Alert.findOne({
            owner: user._id,
            droneName: alert.droneName,
            category: alert.category,
            status: "open",
        });
        if (!open) {
            await Alert.create({ owner: user._id, ...alert, status: "open" });
        } else if (alert.severity === "critical" && open.severity !== "critical") {
            Object.assign(open, alert);
            await open.save();
        }
    }

    router.use(authenticate);

    router.get("/logs", async (req, res) => {
        const [logs, deletedLogs] = await Promise.all([
            FlightLog.find({ owner: req.user._id }).sort({ uploadedAt: -1 }).limit(250),
            deletedItems.findDeletedLogs(req.user._id),
        ]);
        return res.json({
            logs: logs.map((log) => ({
                id: log._id.toString(),
                originalName: log.originalName,
                contentType: log.contentType,
                size: log.size,
                uploadedAt: log.uploadedAt.toISOString(),
            })),
            // Lets the pilot's app skip these files instead of sending them only to be refused
            deletedLogs: deletedLogs.map((item) => ({ originalName: item.name, size: item.size })),
        });
    });

    router.post("/logs", receiveLog, async (req, res) => {
        if (!req.file) {
            return res.status(400).json({ message: "Choose a flight log to upload." });
        }

        let gridFsId;
        let sha256;
        try {
            const originalName = path.basename(req.file.originalname.replaceAll("\\", "/")).slice(0, 255);
            const fileFormat = path.extname(originalName).toLowerCase();
            const times = await readFlightLogTimes(req.file.path, fileFormat);
            sha256 = await hashFile(req.file.path);
            const existing = await FlightLog.findOne({ owner: req.user._id, sha256 });
            if (existing) {
                return res.json({ log: serializeUploadedLog(existing), duplicate: true });
            }
            if ((await deletedItems.findDeletedLogs(req.user._id, { "document.sha256": sha256 })).length > 0) {
                return res.status(409).json({
                    message: "An administrator deleted this flight log. Ask them to restore it from Deleted Items.",
                });
            }

            const uploadStream = gridFsBucket.openUploadStream(originalName, {
                contentType: req.file.mimetype || "application/octet-stream",
                metadata: { owner: req.user._id.toString() },
            });
            gridFsId = uploadStream.id;
            await pipeline(fs.createReadStream(req.file.path), uploadStream);

            // Times inside the log are preferred over the ones the uploading client reports
            const reportedTime = req.body?.recordedAt ? new Date(req.body.recordedAt) : null;
            const recordedAt = times.recordedAt
                || (reportedTime && !Number.isNaN(reportedTime.getTime()) ? reportedTime : new Date());
            const reportedDuration = req.body?.durationSeconds ? Number(req.body.durationSeconds) : NaN;
            const durationSeconds = times.durationSeconds
                ?? (Number.isFinite(reportedDuration) && reportedDuration >= 0 ? reportedDuration : null);

            const log = await FlightLog.create({
                owner: req.user._id,
                gridFsId,
                originalName,
                contentType: req.file.mimetype || "application/octet-stream",
                size: req.file.size,
                sha256,
                logType: fileFormat === ".tlog" || fileFormat === ".csv" ? "telemetry" : "autopilot",
                fileFormat,
                recordedAt,
                durationSeconds,
                endedAt: times.endedAt,
                storagePath: `gridfs://flightLogs/${gridFsId.toString()}`,
                lifecycleStatus: "saved",
            });

            flightLogEmailer.check();
            return res.status(201).json({ log: serializeUploadedLog(log) });
        } catch (error) {
            if (gridFsId) {
                try {
                    await gridFsBucket.delete(gridFsId);
                } catch (cleanupError) {
                    console.error(`Unable to remove incomplete GridFS upload: ${cleanupError.message}`);
                }
            }
            if (error?.code === 11000 && sha256) {
                // Another request stored the same file first
                const existing = await FlightLog.findOne({ owner: req.user._id, sha256 });
                if (existing) {
                    return res.json({ log: serializeUploadedLog(existing), duplicate: true });
                }
            }
            throw error;
        } finally {
            try {
                await fs.promises.rm(req.file.path, { force: true });
            } catch (cleanupError) {
                console.error(`Unable to remove temporary flight-log upload: ${cleanupError.message}`);
            }
        }
    });

    router.get("/logs/:id/download", async (req, res, next) => {
        const log = await FlightLog.findOne({ _id: req.params.id, owner: req.user._id });
        if (!log) {
            return res.status(404).json({ message: "Flight log not found." });
        }

        const encodedName = encodeURIComponent(log.originalName).replaceAll("'", "%27");
        res.setHeader("Content-Type", log.contentType);
        res.setHeader("Content-Length", log.size);
        res.setHeader("Content-Disposition", `attachment; filename*=UTF-8''${encodedName}`);
        const downloadStream = gridFsBucket.openDownloadStream(log.gridFsId);
        downloadStream.on("error", (error) => {
            if (res.headersSent) {
                res.destroy(error);
            } else {
                next(error);
            }
        });
        return downloadStream.pipe(res);
    });

    function plansMatchWaypoints(a, b) {
        if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length || a.length === 0) {
            return false;
        }
        const eps = 1e-5;
        return a.every((point, i) => Math.abs(point.lat - b[i].lat) < eps && Math.abs(point.lng - b[i].lng) < eps);
    }

    function serializePlan(doc) {
        const toIso = (date) => (date instanceof Date ? date.toISOString() : null);
        return {
            id: doc._id.toString(),
            name: doc.name,
            status: doc.status || "planned",
            waypoints: doc.waypoints || [],
            updatedAt: toIso(doc.updatedAt),
            startedAt: toIso(doc.startedAt),
            completedAt: toIso(doc.completedAt),
        };
    }

    // Each flown mission is one record, even when the same plan is flown again. Reports can arrive
    // late or more than once because the app keeps them until the server confirms.
    async function recordFlownMission(owner, report, name, waypoints) {
        const reportedTime = (value) => {
            const time = value ? new Date(value) : null;
            return time && !Number.isNaN(time.getTime()) ? time : null;
        };
        const completed = report.status === "completed";
        const fields = {
            missionId: report.missionId,
            name,
            waypoints,
            startedAt: reportedTime(report.startedAt) || new Date(),
            ...(Number.isFinite(report.droneClockOffsetMs) && Math.abs(report.droneClockOffsetMs) < MAX_DRONE_CLOCK_OFFSET_MS
                ? { droneClockOffsetMs: report.droneClockOffsetMs }
                : {}),
            ...(completed ? { status: "completed", completedAt: reportedTime(report.completedAt) || new Date() } : {}),
        };

        const existing = await FlightPlan.findOne({ owner, missionId: report.missionId });
        if (completed && existing?.status !== "completed") {
            fields.logsEmailRequestedAt = new Date();
        }
        if (existing) {
            Object.assign(existing, fields);
            return existing.save();
        }
        // The first flight of an uploaded plan turns that plan into the flown mission
        const latest = await FlightPlan.findOne({ owner }).sort({ updatedAt: -1 });
        if (latest && latest.status === "planned" && !latest.missionId && latest.name === name) {
            Object.assign(latest, { status: "in_progress" }, fields);
            return latest.save();
        }
        return FlightPlan.create({ owner, status: "in_progress", ...fields });
    }

    router.get("/plan", async (req, res) => {
        if (!FlightPlan) {
            return res.json({ plan: null });
        }
        const doc = await FlightPlan.findOne({ owner: req.user._id }).sort({ updatedAt: -1 }).lean();
        return res.json({ plan: doc ? serializePlan(doc) : null });
    });

    router.post("/plan", async (req, res) => {
        if (!FlightPlan) {
            return res.status(503).json({ message: "Flight plan storage is unavailable." });
        }
        const waypoints = sanitizePlan(req.body?.waypoints);
        if (!waypoints || waypoints.length === 0) {
            return res.status(400).json({ message: "Provide at least one valid waypoint." });
        }
        const name = typeof req.body?.name === "string" && req.body.name.trim()
            ? req.body.name.trim().slice(0, 100)
            : "Saved Mission Plan";
        if (req.body?.missionId !== undefined) {
            if (typeof req.body.missionId !== "string" || !MISSION_ID_PATTERN.test(req.body.missionId)) {
                return res.status(400).json({ message: "Invalid mission ID." });
            }
            const mission = await recordFlownMission(req.user._id, req.body, name, waypoints);
            flightLogEmailer.check();
            return res.json({ plan: serializePlan(mission) });
        }
        const requestedStatus = req.body?.status === "completed" ? "completed" : "planned";

        const latest = await FlightPlan.findOne({ owner: req.user._id }).sort({ updatedAt: -1 });
        let doc;
        if (latest && latest.status === "planned" && latest.name === name && plansMatchWaypoints(latest.waypoints, waypoints)) {
            latest.waypoints = waypoints;
            if (requestedStatus === "completed") {
                latest.status = "completed";
                latest.completedAt = new Date();
            }
            doc = await latest.save();
        } else {
            doc = await FlightPlan.create({
                owner: req.user._id,
                name,
                status: requestedStatus,
                completedAt: requestedStatus === "completed" ? new Date() : null,
                waypoints,
            });
        }
        return res.json({ plan: serializePlan(doc) });
    });

    router.post("/telemetry", async (req, res) => {
        if (!liveTelemetry) {
            return res.status(503).json({ message: "Live telemetry tracking is unavailable." });
        }
        if (FlightPlan && req.body?.missionCompleted === true) {
            const activePlan = await FlightPlan.findOne({ owner: req.user._id }).sort({ updatedAt: -1 });
            if (activePlan && activePlan.status !== "completed") {
                activePlan.status = "completed";
                activePlan.completedAt = new Date();
                await activePlan.save();
            }
            // Older app versions report completion on its own, without a position
            if (req.body.lat === undefined) {
                return res.json({ active: true, flight: null });
            }
        }
        const session = liveTelemetry.updateTelemetry(req.user, req.body);
        if (session && Drone) {
            await Drone.findOneAndUpdate(
                { owner: req.user._id, name: session.vehicleName },
                {
                    owner: req.user._id,
                    name: session.vehicleName,
                    status: "flying",
                    batteryPercent: session.position.battery,
                    lastSeenAt: new Date(),
                },
                { upsert: true, new: true, setDefaultsOnInsert: true },
            );
        }
        if (session) {
            for (const alert of findFlightAlerts(session, await settings.get())) {
                await raiseAlert(req.user, session, alert);
            }
        }
        return res.json({
            active: Boolean(session),
            flight: session,
        });
    });

    router.get("/drones", async (req, res) => {
        if (!Drone) {
            return res.json({ drones: [] });
        }
        const drones = await Drone.find({ owner: req.user._id }).sort({ updatedAt: -1 }).lean();
        return res.json({
            drones: drones.map((d) => ({
                id: d._id.toString(),
                name: d.name,
                serialNumber: d.serialNumber || "",
                model: d.model || "Multirotor",
                firmware: d.firmware || "PX4",
                status: d.status || "offline",
                batteryPercent: d.batteryPercent ?? null,
                lastSeenAt: d.lastSeenAt instanceof Date ? d.lastSeenAt.toISOString() : null,
            })),
        });
    });

    router.get("/alerts", async (req, res) => {
        if (!Alert) {
            return res.json({ alerts: [] });
        }
        const alerts = await Alert.find({ owner: req.user._id }).sort({ createdAt: -1 }).limit(100).lean();
        return res.json({
            alerts: alerts.map((a) => ({
                id: a._id.toString(),
                severity: a.severity,
                category: a.category || "telemetry",
                title: a.title,
                message: a.message || "",
                droneName: a.droneName || "",
                status: a.status,
                createdAt: a.createdAt instanceof Date ? a.createdAt.toISOString() : null,
            })),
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
        const severity = ["critical", "warning", "info"].includes(req.body?.severity) ? req.body.severity : "warning";
        const alert = await Alert.create({
            owner: req.user._id,
            droneName: typeof req.body?.droneName === "string" ? req.body.droneName.trim().slice(0, 80) : "",
            severity,
            category: typeof req.body?.category === "string" ? req.body.category.trim().slice(0, 40) : "telemetry",
            title,
            message: typeof req.body?.message === "string" ? req.body.message.trim().slice(0, 500) : "",
            status: "open",
        });
        return res.status(201).json({ id: alert._id.toString() });
    });

    // The app repeats a report until it is confirmed, so the same detection is stored once
    router.post("/splashes", receivePhoto, async (req, res) => {
        if (!SplashDetection) {
            return res.status(503).json({ message: "Splash storage is unavailable." });
        }
        const { detectionId, size, droneName } = req.body || {};
        const detectedAt = new Date(req.body?.detectedAt);
        if (typeof detectionId !== "string" || !MISSION_ID_PATTERN.test(detectionId)
            || !SPLASH_SIZES.has(size) || Number.isNaN(detectedAt.getTime())) {
            return res.status(400).json({ message: "Provide a valid splash ID, time and size." });
        }
        const number = (value) => (value === undefined || value === "" ? null : Number(value));
        const lat = number(req.body.lat);
        const lng = number(req.body.lng);
        const distanceM = number(req.body.distanceM);
        const locationKnown = lat !== null && lng !== null;
        if ((lat === null) !== (lng === null) || (locationKnown && !(Math.abs(lat) <= 90 && Math.abs(lng) <= 180))
            || (distanceM !== null && !(distanceM >= 0 && Number.isFinite(distanceM)))) {
            return res.status(400).json({ message: "Provide a valid splash location." });
        }
        const photo = req.file?.buffer;
        if (photo && photo.subarray(0, 3).toString("hex") !== "ffd8ff") {
            return res.status(400).json({ message: "The splash photo must be a JPEG image." });
        }

        const reported = { owner: req.user._id, detectionId };
        const existing = await SplashDetection.findOne(reported);
        if (existing) {
            return res.json({ id: existing._id.toString(), duplicate: true });
        }
        let photoGridFsId = null;
        try {
            if (photo) {
                const upload = gridFsBucket.openUploadStream(`splash-${detectionId}.jpg`, {
                    contentType: "image/jpeg",
                    metadata: { owner: req.user._id.toString() },
                });
                photoGridFsId = upload.id;
                await pipeline(Readable.from([photo]), upload);
            }
            const splash = await SplashDetection.create({
                ...reported,
                detectedAt,
                size,
                droneName: typeof droneName === "string" ? droneName.trim().slice(0, 80) : "",
                lat,
                lng,
                approximate: locationKnown && req.body.approximate === "true",
                distanceM: locationKnown ? distanceM : null,
                photoGridFsId,
            });
            return res.status(201).json({ id: splash._id.toString() });
        } catch (error) {
            if (photoGridFsId) {
                await deleteGridFsSafely(gridFsBucket, photoGridFsId);
            }
            const stored = error?.code === 11000 ? await SplashDetection.findOne(reported) : null;
            if (stored) {
                return res.json({ id: stored._id.toString(), duplicate: true });
            }
            throw error;
        }
    });

    router.get("/feedback", async (req, res) => {
        if (!Feedback) {
            return res.json({ feedback: [] });
        }
        const items = await Feedback.find({ owner: req.user._id }).sort({ createdAt: -1 }).limit(100).lean();
        return res.json({
            feedback: items.map((f) => ({
                id: f._id.toString(),
                category: f.category || "general",
                subject: f.subject,
                message: f.message,
                status: f.status || "open",
                adminReply: f.adminReply || "",
                repliedBy: f.repliedBy || "",
                repliedAt: f.repliedAt instanceof Date ? f.repliedAt.toISOString() : null,
                userReadReply: f.userReadReply !== false,
                createdAt: f.createdAt instanceof Date ? f.createdAt.toISOString() : null,
            })),
        });
    });

    router.post("/feedback", async (req, res) => {
        if (!Feedback) {
            return res.status(503).json({ message: "Feedback service is unavailable." });
        }
        const subject = typeof req.body?.subject === "string" ? req.body.subject.trim().slice(0, 140) : "";
        const message = typeof req.body?.message === "string" ? req.body.message.trim().slice(0, 1000) : "";
        if (!subject || !message) {
            return res.status(400).json({ message: "Enter both a subject and feedback message." });
        }
        const category = ["general", "bug", "feature", "flight"].includes(req.body?.category)
            ? req.body.category
            : "general";

        const doc = await Feedback.create({
            owner: req.user._id,
            category,
            subject,
            message,
            status: "open",
            userReadReply: true,
        });
        return res.status(201).json({
            feedback: {
                id: doc._id.toString(),
                category: doc.category,
                subject: doc.subject,
                message: doc.message,
                status: doc.status,
                createdAt: doc.createdAt instanceof Date ? doc.createdAt.toISOString() : null,
            },
        });
    });

    router.get("/notifications", async (req, res) => {
        const notifications = [];

        if (Feedback) {
            const replied = await Feedback.find({
                owner: req.user._id,
                adminReply: { $ne: "" },
            }).sort({ repliedAt: -1, updatedAt: -1 }).limit(50).lean();

            for (const f of replied) {
                notifications.push({
                    id: `fb-${f._id.toString()}`,
                    type: "feedback_reply",
                    title: `Reply to: ${f.subject}`,
                    message: f.adminReply,
                    sender: f.repliedBy || "Administrator",
                    unread: f.userReadReply === false,
                    createdAt: (f.repliedAt || f.updatedAt) instanceof Date
                        ? (f.repliedAt || f.updatedAt).toISOString()
                        : null,
                });
            }
        }

        if (Alert) {
            const alerts = await Alert.find({
                owner: req.user._id,
                status: { $ne: "resolved" },
            }).sort({ createdAt: -1 }).limit(50).lean();

            for (const a of alerts) {
                notifications.push({
                    id: `al-${a._id.toString()}`,
                    type: "alert",
                    severity: a.severity || "info",
                    title: a.title,
                    message: a.message || "",
                    sender: "System Alert",
                    unread: a.status === "open",
                    createdAt: a.createdAt instanceof Date ? a.createdAt.toISOString() : null,
                });
            }
        }

        notifications.sort((a, b) => (b.createdAt || "").localeCompare(a.createdAt || ""));
        const unreadCount = notifications.filter((n) => n.unread).length;
        return res.json({ notifications, unreadCount });
    });

    router.post("/notifications/mark-read", async (req, res) => {
        if (Feedback) {
            await Feedback.updateMany(
                { owner: req.user._id, userReadReply: false },
                { $set: { userReadReply: true } },
            );
        }
        if (Alert) {
            await Alert.updateMany(
                { owner: req.user._id, status: "open" },
                { $set: { status: "acknowledged", acknowledgedBy: req.user.username } },
            );
        }
        return res.json({ ok: true });
    });

    // A .csv covers the same flight as its .tlog, so it does not add flight time
    async function getUserFlightSeconds(ownerId) {
        if (typeof FlightLog.aggregate === "function") {
            const [row] = await FlightLog.aggregate([
                { $match: { owner: ownerId, fileFormat: { $ne: ".csv" } } },
                { $group: { _id: null, totalSeconds: { $sum: { $ifNull: ["$durationSeconds", 0] } } } },
            ]);
            return Number(row?.totalSeconds || 0);
        }
        const logs = await FlightLog.find({ owner: ownerId }).lean();
        return logs
            .filter((item) => item.fileFormat !== ".csv")
            .reduce((sum, item) => sum + Number(item.durationSeconds || 0), 0);
    }

    function serializeProfileUser(u, totalFlightSeconds = 0) {
        const rpcNumbers = Array.isArray(u.rpcNumbers) && u.rpcNumbers.length > 0
            ? u.rpcNumbers
            : (u.rpcNumber ? [u.rpcNumber] : []);
        const secs = Math.max(0, Number(totalFlightSeconds || 0));
        return {
            id: u._id.toString(),
            username: u.username,
            email: u.email,
            role: u.role || "user",
            status: u.status || "active",
            rpcNumber: rpcNumbers[0] || "",
            rpcNumbers,
            uinNumber: u.uinNumber || "",
            certificationStatus: u.certificationStatus || "unverified",
            certificationVerifiedAt: u.certificationVerifiedAt instanceof Date
                ? u.certificationVerifiedAt.toISOString()
                : null,
            editRequestStatus: u.editRequestStatus || "none",
            totalFlightSeconds: secs,
            totalFlightHours: Number((secs / 3600).toFixed(2)),
        };
    }

    router.get("/profile", async (req, res) => {
        const totalSeconds = await getUserFlightSeconds(req.user._id);
        return res.json({
            user: serializeProfileUser(req.user, totalSeconds),
        });
    });

    router.post("/profile/certification/edit-request", async (req, res) => {
        if (req.user.certificationStatus !== "verified") {
            return res.status(400).json({
                message: "You can already edit your registration without a request.",
            });
        }
        if (req.user.editRequestStatus === "approved") {
            return res.status(400).json({
                message: "Your edit request is already approved. Save your updated details.",
            });
        }

        req.user.editRequestStatus = "pending";
        req.user.editRequestedAt = new Date();
        await req.user.save();

        const totalSeconds = await getUserFlightSeconds(req.user._id);
        return res.json({
            user: serializeProfileUser(req.user, totalSeconds),
        });
    });

    async function handleUpdateCertification(req, res) {
        if (req.user.certificationStatus === "verified" && req.user.editRequestStatus !== "approved") {
            return res.status(403).json({
                message: "Your pilot certification is verified. Request edit access from the administrator first.",
            });
        }

        let rpcList = [];
        if (Array.isArray(req.body?.rpcNumbers)) {
            rpcList = req.body.rpcNumbers;
        } else if (typeof req.body?.rpcNumber === "string" && req.body.rpcNumber.trim()) {
            rpcList = req.body.rpcNumber.split(",");
        }

        const seen = new Set();
        const rpcNumbers = [];
        for (const item of rpcList) {
            if (typeof item !== "string") continue;
            const cleaned = item.trim().slice(0, 64);
            if (!cleaned || seen.has(cleaned)) continue;
            seen.add(cleaned);
            rpcNumbers.push(cleaned);
            if (rpcNumbers.length >= 10) break;
        }

        if (rpcNumbers.length === 0) {
            return res.status(400).json({
                message: "At least one Remote Pilot Certificate (RPC) number is required.",
            });
        }

        const uinNumber = typeof req.body?.uinNumber === "string" ? req.body.uinNumber.trim().slice(0, 64) : "";

        req.user.rpcNumbers = rpcNumbers;
        req.user.rpcNumber = rpcNumbers[0] || "";
        req.user.uinNumber = uinNumber;
        req.user.certificationStatus = "pending";
        req.user.certificationVerifiedAt = null;
        req.user.editRequestStatus = "none";
        req.user.editRequestedAt = null;

        await req.user.save();

        if (uinNumber && Drone) {
            await Drone.findOneAndUpdate(
                { owner: req.user._id, $or: [{ uinNumber }, { serialNumber: uinNumber }] },
                {
                    $set: { uinNumber, serialNumber: uinNumber, lastSeenAt: new Date() },
                    $setOnInsert: { name: `Drone (${uinNumber})`, model: "Multirotor", firmware: "PX4", status: "offline" },
                },
                { upsert: true, new: true }
            );
        }

        const totalSeconds = await getUserFlightSeconds(req.user._id);
        return res.json({
            user: serializeProfileUser(req.user, totalSeconds),
        });
    }

    router.put("/profile/certification", handleUpdateCertification);
    router.post("/profile/certification", handleUpdateCertification);

    return router;
}

module.exports = { createFleetRouter };
