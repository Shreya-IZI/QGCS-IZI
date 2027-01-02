const path = require("node:path");

const LOG_FORMATS = new Set([".tlog", ".ulg", ".bin", ".csv"]);

function inferLogFormat(log) {
    if (log.fileFormat && LOG_FORMATS.has(log.fileFormat)) {
        return log.fileFormat;
    }
    const ext = path.extname(log.originalName || "").toLowerCase();
    return LOG_FORMATS.has(ext) ? ext : "";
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

module.exports = { inferLogFormat, logTimeRange, missionOverlapsLog };
