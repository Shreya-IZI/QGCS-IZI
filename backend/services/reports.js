const { createPdf } = require("./reportPdf");
const { createSpreadsheet } = require("./spreadsheet");

const MAX_ROWS = 5000;
const REPORT_TITLES = { missions: "Missions", logs: "Flight logs", "flight-hours": "Flight hours" };
const MISSION_STATUS = { completed: "Completed", in_progress: "Started", planned: "Planned" };
const CERTIFICATION = { verified: "Certified", pending: "Pending", rejected: "Rejected", unverified: "Not submitted" };

function badRequest(message) {
    return Object.assign(new Error(message), { statusCode: 400 });
}

function hours(seconds) {
    return Number((seconds / 3600).toFixed(2));
}

function minutes(seconds) {
    return typeof seconds === "number" && Number.isFinite(seconds) ? Number((seconds / 60).toFixed(1)) : "";
}

function checkRowCount(rows) {
    if (rows.length > MAX_ROWS) {
        throw badRequest(`This report has more than ${MAX_ROWS} records. Choose a shorter period or one user.`);
    }
}

async function missionRows({ FlightPlan, filter, range, users, formatTime }) {
    // Planned missions have no flight time, so they are placed by their last change
    const inRange = range ? { $or: [{ startedAt: range }, { startedAt: null, updatedAt: range }] } : {};
    const missions = FlightPlan
        ? await FlightPlan.find({ ...filter, ...inRange }).sort({ updatedAt: -1 }).limit(MAX_ROWS + 1).lean()
        : [];
    checkRowCount(missions);
    return {
        columns: [
            { label: "Pilot", width: 20 },
            { label: "Mission", width: 32 },
            { label: "Status", width: 12 },
            { label: "Waypoints", width: 11 },
            { label: "Started", width: 18 },
            { label: "Completed", width: 18 },
            { label: "Duration (min)", width: 15 },
        ],
        rows: missions.map((mission) => [
            users.get(String(mission.owner))?.username || "Unknown",
            mission.name,
            MISSION_STATUS[mission.status] || "Planned",
            mission.waypoints?.length || 0,
            formatTime(mission.startedAt),
            formatTime(mission.completedAt),
            mission.startedAt && mission.completedAt ? minutes((mission.completedAt - mission.startedAt) / 1000) : "",
        ]),
        summary: `${missions.length} mission(s)`,
    };
}

async function logRows({ FlightLog, filter, range, users, formatTime }) {
    const logs = await FlightLog.find({ ...filter, ...(range ? { recordedAt: range } : {}) })
        .sort({ recordedAt: -1 }).limit(MAX_ROWS + 1).lean();
    checkRowCount(logs);
    return {
        columns: [
            { label: "Pilot", width: 20 },
            { label: "File", width: 44 },
            { label: "Type", width: 12 },
            { label: "Recorded", width: 18 },
            { label: "Duration (min)", width: 15 },
            { label: "Size (MB)", width: 11 },
            { label: "Status", width: 13 },
        ],
        rows: logs.map((log) => [
            users.get(String(log.owner))?.username || "Unknown",
            log.originalName,
            log.logType === "autopilot" ? "Autopilot" : "Telemetry",
            formatTime(log.recordedAt),
            minutes(log.durationSeconds),
            Number((Number(log.size || 0) / 1024 / 1024).toFixed(2)),
            (log.lifecycleStatus || "saved").replace(/^./, (letter) => letter.toUpperCase()),
        ]),
        summary: `${logs.length} flight log(s)`,
    };
}

async function flightHourRows({ FlightLog, FlightPlan, filter, range, users }) {
    const [logs, missions] = await Promise.all([
        FlightLog.find({ ...filter, ...(range ? { recordedAt: range } : {}) }).select("owner fileFormat durationSeconds").lean(),
        FlightPlan ? FlightPlan.find({ ...filter, startedAt: range || { $ne: null } }).select("owner").lean() : [],
    ]);
    const totals = new Map([...users.keys()].map((id) => [id, { logs: 0, missions: 0, seconds: 0 }]));
    for (const log of logs) {
        const total = totals.get(String(log.owner));
        if (total) {
            total.logs += 1;
            // A .csv covers the same flight as its .tlog, so it does not add flight time
            total.seconds += log.fileFormat === ".csv" ? 0 : Number(log.durationSeconds || 0);
        }
    }
    for (const mission of missions) {
        const total = totals.get(String(mission.owner));
        if (total) {
            total.missions += 1;
        }
    }
    const ranked = [...totals].sort(([, left], [, right]) => right.seconds - left.seconds);
    return {
        columns: [
            { label: "Pilot", width: 20 },
            { label: "Email", width: 34 },
            { label: "Certification", width: 16 },
            { label: "Flight hours", width: 13 },
            { label: "Missions flown", width: 15 },
            { label: "Flight logs", width: 12 },
        ],
        rows: ranked.map(([id, total]) => {
            const user = users.get(id);
            return [
                user.username,
                user.email,
                CERTIFICATION[user.certificationStatus] || CERTIFICATION.unverified,
                hours(total.seconds),
                total.missions,
                total.logs,
            ];
        }),
        summary: `${hours(ranked.reduce((sum, [, total]) => sum + total.seconds, 0))} flight hours in total`,
    };
}

const BUILDERS = { missions: missionRows, logs: logRows, "flight-hours": flightHourRows };

function parseTime(value, message) {
    if (!value) {
        return null;
    }
    const time = new Date(String(value));
    if (Number.isNaN(time.getTime())) {
        throw badRequest(message);
    }
    return time;
}

function createTimeFormatter(timeZone) {
    try {
        // The Swedish format is year-month-day, which sorts correctly as text
        const format = new Intl.DateTimeFormat("sv-SE", { timeZone, dateStyle: "short", timeStyle: "short" });
        return (time) => (time instanceof Date ? format.format(time) : "");
    } catch {
        throw badRequest("Choose a valid time zone.");
    }
}

async function createReport({ User, FlightLog, FlightPlan }, { type, format, userId, from, to, timeZone }) {
    if (!Object.hasOwn(BUILDERS, type)) {
        throw badRequest("Choose a valid report.");
    }
    if (!["xlsx", "pdf"].includes(format)) {
        throw badRequest("Choose Excel or PDF.");
    }
    const zone = typeof timeZone === "string" && timeZone ? timeZone : "UTC";
    const formatTime = createTimeFormatter(zone);
    const start = parseTime(from, "Choose a valid start date.");
    const end = parseTime(to, "Choose a valid end date.");
    if (start && end && start > end) {
        throw badRequest("The start date must be before the end date.");
    }
    const range = start || end ? { ...(start && { $gte: start }), ...(end && { $lte: end }) } : null;

    const accounts = await User.find(userId ? { _id: userId } : {}).select("username email certificationStatus").lean();
    if (userId && accounts.length === 0) {
        throw Object.assign(new Error("User not found."), { statusCode: 404 });
    }
    const users = new Map(accounts.map((user) => [String(user._id), user]));
    const { columns, rows, summary } = await BUILDERS[type]({
        FlightLog, FlightPlan, filter: userId ? { owner: userId } : {}, range, users, formatTime,
    });

    const title = REPORT_TITLES[type];
    const name = `${type}_${formatTime(new Date()).slice(0, 10)}.${format}`;
    if (format === "xlsx") {
        return {
            name,
            contentType: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            body: createSpreadsheet({ sheetName: title, columns, rows }),
        };
    }
    const period = range ? `${start ? formatTime(start) : "the beginning"} to ${end ? formatTime(end) : "now"}` : "All dates";
    return {
        name,
        contentType: "application/pdf",
        body: await createPdf({
            title: `IZI GCS - ${title}`,
            details: [
                `Pilot: ${userId ? accounts[0].username : "All users"}`,
                `Period: ${period}`,
                `Created: ${formatTime(new Date())} (${zone})`,
                summary,
            ],
            columns,
            rows,
        }),
    };
}

module.exports = { createReport };
