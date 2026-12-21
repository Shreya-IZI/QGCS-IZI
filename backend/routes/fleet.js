const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { pipeline } = require("node:stream/promises");

const express = require("express");
const multer = require("multer");

const { sanitizePlan } = require("../services/liveTelemetry");

const MAX_LOG_SIZE_BYTES = 500 * 1024 * 1024;
const ALLOWED_EXTENSIONS = new Set([".bin", ".tlog", ".ulg"]);

function createFleetRouter({
    FlightLog,
    FlightPlan = null,
    Drone = null,
    Feedback = null,
    Alert = null,
    gridFsBucket,
    authenticate,
    liveTelemetry,
}) {
    const router = express.Router();
    const upload = multer({
        dest: os.tmpdir(),
        limits: { fileSize: MAX_LOG_SIZE_BYTES, files: 1 },
        fileFilter: (req, file, callback) => {
            const extension = path.extname(file.originalname).toLowerCase();
            if (!ALLOWED_EXTENSIONS.has(extension)) {
                const error = new Error("Choose a .tlog, .ulg, or .bin flight log.");
                error.statusCode = 400;
                return callback(error);
            }
            return callback(null, true);
        },
    });

    router.use(authenticate);

    router.get("/logs", async (req, res) => {
        const logs = await FlightLog.find({ owner: req.user._id }).sort({ uploadedAt: -1 }).limit(250);
        return res.json({
            logs: logs.map((log) => ({
                id: log._id.toString(),
                originalName: log.originalName,
                contentType: log.contentType,
                size: log.size,
                uploadedAt: log.uploadedAt.toISOString(),
            })),
        });
    });

    router.post("/logs", upload.single("file"), async (req, res) => {
        if (!req.file) {
            return res.status(400).json({ message: "Choose a flight log to upload." });
        }

        let gridFsId;
        try {
            const originalName = path.basename(req.file.originalname.replaceAll("\\", "/")).slice(0, 255);
            const uploadStream = gridFsBucket.openUploadStream(originalName, {
                contentType: req.file.mimetype || "application/octet-stream",
                metadata: { owner: req.user._id.toString() },
            });
            gridFsId = uploadStream.id;
            await pipeline(fs.createReadStream(req.file.path), uploadStream);

            const extension = path.extname(originalName).toLowerCase();
            const fileFormat = ALLOWED_EXTENSIONS.has(extension) ? extension : ".tlog";
            const logType = fileFormat === ".tlog" ? "telemetry" : "autopilot";
            const parsedDuration = Number(req.body?.durationSeconds);
            let durationSeconds = Number.isFinite(parsedDuration) && parsedDuration >= 0 ? parsedDuration : null;
            if (durationSeconds === null && fileFormat === ".tlog" && req.file.size >= 18) {
                try {
                    const fd = await fs.promises.open(req.file.path, "r");
                    try {
                        const headBuf = Buffer.alloc(Math.min(4096, req.file.size));
                        await fd.read(headBuf, 0, headBuf.length, 0);
                        let firstTs = 0n;
                        for (let i = 0; i + 9 <= headBuf.length; i++) {
                            const m = headBuf[i + 8];
                            if (m === 0xfd || m === 0xfe) {
                                const ts = headBuf.readBigUInt64BE(i);
                                if (ts > 1500000000000000n && ts < 2200000000000000n) {
                                    firstTs = ts;
                                    break;
                                }
                            }
                        }
                        if (firstTs > 0n) {
                            const tailLen = Math.min(65536, req.file.size);
                            const tailBuf = Buffer.alloc(tailLen);
                            await fd.read(tailBuf, 0, tailLen, req.file.size - tailLen);
                            let lastTs = firstTs;
                            for (let i = tailBuf.length - 9; i >= 0; i--) {
                                const m = tailBuf[i + 8];
                                if (m === 0xfd || m === 0xfe) {
                                    const ts = tailBuf.readBigUInt64BE(i);
                                    if (ts >= firstTs && ts - firstTs <= 43200000000n) {
                                        lastTs = ts;
                                        break;
                                    }
                                }
                            }
                            durationSeconds = Number(lastTs - firstTs) / 1e6;
                        }
                    } finally {
                        await fd.close();
                    }
                } catch (_) {
                    // Leave durationSeconds null if unreadable
                }
            }
            const parsedRecorded = req.body?.recordedAt ? new Date(req.body.recordedAt) : null;
            const recordedAt = parsedRecorded && !Number.isNaN(parsedRecorded.getTime()) ? parsedRecorded : new Date();

            const log = await FlightLog.create({
                owner: req.user._id,
                gridFsId,
                originalName,
                contentType: req.file.mimetype || "application/octet-stream",
                size: req.file.size,
                logType,
                fileFormat,
                recordedAt,
                durationSeconds,
                storagePath: `gridfs://flightLogs/${gridFsId.toString()}`,
                lifecycleStatus: "saved",
            });

            return res.status(201).json({
                log: {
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
                },
            });
        } catch (error) {
            if (gridFsId) {
                try {
                    await gridFsBucket.delete(gridFsId);
                } catch (cleanupError) {
                    console.error(`Unable to remove incomplete GridFS upload: ${cleanupError.message}`);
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

    router.get("/plan", async (req, res) => {
        if (!FlightPlan) {
            return res.json({ plan: null });
        }
        const doc = await FlightPlan.findOne({ owner: req.user._id }).lean();
        return res.json({
            plan: doc ? {
                name: doc.name,
                waypoints: doc.waypoints || [],
                updatedAt: doc.updatedAt instanceof Date ? doc.updatedAt.toISOString() : null,
            } : null,
        });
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

        const doc = await FlightPlan.findOneAndUpdate(
            { owner: req.user._id },
            { owner: req.user._id, name, waypoints },
            { upsert: true, new: true, setDefaultsOnInsert: true },
        );
        return res.json({
            plan: {
                name: doc.name,
                waypoints: doc.waypoints,
                updatedAt: doc.updatedAt instanceof Date ? doc.updatedAt.toISOString() : null,
            },
        });
    });

    router.post("/telemetry", async (req, res) => {
        if (!liveTelemetry) {
            return res.status(503).json({ message: "Live telemetry tracking is unavailable." });
        }
        const session = liveTelemetry.updateTelemetry(req.user, req.body);
        if (session && FlightPlan && Array.isArray(req.body?.plan) && session.plan.length > 0) {
            await FlightPlan.findOneAndUpdate(
                { owner: req.user._id },
                { owner: req.user._id, name: session.vehicleName || "Saved Mission Plan", waypoints: session.plan },
                { upsert: true, new: true, setDefaultsOnInsert: true },
            );
        }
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
        if (session && Alert && session.position.battery !== null && session.position.battery <= 20) {
            const existingOpen = await Alert.findOne({
                owner: req.user._id,
                droneName: session.vehicleName,
                category: "battery",
                status: "open",
            });
            if (!existingOpen) {
                await Alert.create({
                    owner: req.user._id,
                    droneName: session.vehicleName,
                    severity: session.position.battery <= 12 ? "critical" : "warning",
                    category: "battery",
                    title: `Low battery (${Math.round(session.position.battery)}%)`,
                    message: `${session.vehicleName} reported ${Math.round(session.position.battery)}% battery during flight.`,
                    status: "open",
                });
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

    async function getUserFlightSeconds(ownerId) {
        if (typeof FlightLog.aggregate === "function") {
            const [row] = await FlightLog.aggregate([
                { $match: { owner: ownerId } },
                { $group: { _id: null, totalSeconds: { $sum: { $ifNull: ["$durationSeconds", 0] } } } },
            ]);
            return Number(row?.totalSeconds || 0);
        }
        const logs = await FlightLog.find({ owner: ownerId }).lean();
        return logs.reduce((sum, item) => sum + Number(item.durationSeconds || 0), 0);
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
