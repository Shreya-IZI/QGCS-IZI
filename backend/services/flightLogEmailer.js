const { Zip, ZipDeflate } = require("fflate");

const { needsVerification } = require("./emailVerification");
const { logTimeRange, missionOverlapsLog } = require("./missionLogs");

const EMAILED_FORMATS = [".csv", ".bin"];
// Mail providers such as Gmail refuse messages over 25 MB, and encoding makes attachments a third larger
const MAX_ATTACHMENT_BYTES = 17 * 1024 * 1024;
// The .bin can take long to arrive because the app first has to download it from the drone
const MISSING_LOG_WAIT_MS = 30 * 60 * 1000;
const RETRY_DELAY_MS = 10 * 60 * 1000;
const GIVE_UP_AFTER_MS = 7 * 24 * 60 * 60 * 1000;
// A log can start long before the mission because the .csv begins when the drone connects
const MAX_LOG_LEAD_MS = 24 * 60 * 60 * 1000;

// Null when the compressed file is larger than the limit.
async function zipStream(stream, name, limit) {
    const chunks = [];
    let size = 0;
    let failure = null;
    const zip = new Zip((error, chunk) => {
        failure ||= error;
        chunks.push(chunk);
        size += chunk?.length || 0;
    });
    const entry = new ZipDeflate(name, { level: 6 });
    zip.add(entry);
    for await (const chunk of stream) {
        entry.push(chunk);
        if (failure) {
            throw failure;
        }
        if (size > limit) {
            return null;
        }
    }
    entry.push(new Uint8Array(0), true);
    zip.end();
    if (failure) {
        throw failure;
    }
    return size > limit ? null : Buffer.concat(chunks);
}

// Emails a pilot the .csv and .bin of each mission they complete. Missions wait in the database, so
// that a restart, a late upload or a mail failure does not lose the email.
function createFlightLogEmailer({ User, FlightLog, FlightPlan, gridFsBucket, mailer, settings }) {
    let running = null;
    let runAgain = false;

    async function attach(logs) {
        const attachments = [];
        const tooLarge = [];
        let remaining = MAX_ATTACHMENT_BYTES;
        for (const log of logs) {
            const content = await zipStream(gridFsBucket.openDownloadStream(log.gridFsId), log.originalName, remaining);
            if (content) {
                remaining -= content.length;
                attachments.push({ filename: `${log.originalName}.zip`, content, contentType: "application/zip" });
            } else {
                tooLarge.push({ name: log.originalName, size: log.size });
            }
        }
        return { attachments, tooLarge };
    }

    async function findLogs(mission) {
        const end = mission.completedAt || mission.startedAt;
        const candidates = await FlightLog.find({
            owner: mission.owner,
            fileFormat: { $in: EMAILED_FORMATS },
            recordedAt: {
                $gte: new Date(mission.startedAt.getTime() - MAX_LOG_LEAD_MS),
                $lte: new Date(end.getTime() + MAX_LOG_LEAD_MS),
            },
        }).lean();
        return candidates
            .filter((log) => {
                const recording = logTimeRange(log);
                return recording && missionOverlapsLog(mission, recording);
            })
            .sort((a, b) => EMAILED_FORMATS.indexOf(a.fileFormat) - EMAILED_FORMATS.indexOf(b.fileFormat));
    }

    // Returns whether the mission needs no more emails.
    async function emailMission(mission, now) {
        const waitedMs = now - mission.logsEmailRequestedAt.getTime();
        const user = await User.findById(mission.owner);
        if (!user || user.status === "suspended" || needsVerification(user) || waitedMs > GIVE_UP_AFTER_MS) {
            return true;
        }
        const logs = await findLogs(mission);
        const missingFormats = EMAILED_FORMATS.filter((format) => !logs.some((log) => log.fileFormat === format));
        if (missingFormats.length > 0 && waitedMs < MISSING_LOG_WAIT_MS) {
            return false;
        }
        // Two missions flown without landing share their logs, which are sent only once
        const unsent = logs.filter((log) => !log.emailedAt);
        if (unsent.length > 0) {
            await mailer.sendFlightLogs({
                to: user.email,
                username: user.username,
                missionName: mission.name,
                completedAt: mission.completedAt,
                missingFormats,
                ...await attach(unsent),
            });
            await FlightLog.updateMany({ _id: { $in: unsent.map((log) => log._id) } }, { $set: { emailedAt: new Date() } });
        }
        return missingFormats.length === 0;
    }

    async function sendDue() {
        const { emailFlightLogs } = await settings.get();
        const now = Date.now();
        const waiting = await FlightPlan.find({ logsEmailRequestedAt: { $ne: null } }).sort({ logsEmailRequestedAt: 1 }).lean();
        for (const mission of waiting) {
            if (emailFlightLogs && mission.logsEmailRetryAt > now) {
                continue;
            }
            let change = null;
            try {
                // Switching the emails off also drops the waiting ones, so that switching them on sends no old logs
                if (!emailFlightLogs || await emailMission(mission, now)) {
                    change = { $unset: { logsEmailRequestedAt: 1, logsEmailRetryAt: 1 } };
                }
            } catch (error) {
                console.error(`Flight logs could not be emailed (${error?.code || error?.name || "UnknownError"}).`);
                change = { $set: { logsEmailRetryAt: new Date(now + RETRY_DELAY_MS) } };
            }
            if (change) {
                // The mission list is ordered by update time, which an email must not change
                await FlightPlan.updateOne({ _id: mission._id }, change, { timestamps: false });
            }
        }
    }

    // Runs one check at a time, so that two uploads finishing together do not send the same email twice.
    function check() {
        if (!mailer || !FlightPlan) {
            return Promise.resolve();
        }
        if (running) {
            runAgain = true;
            return running;
        }
        running = (async () => {
            do {
                runAgain = false;
                await sendDue();
            } while (runAgain);
        })().catch((error) => {
            console.error(`Waiting flight-log emails could not be checked (${error?.name || "UnknownError"}).`);
        }).finally(() => {
            running = null;
        });
        return running;
    }

    return { check };
}

module.exports = { createFlightLogEmailer, zipStream };
