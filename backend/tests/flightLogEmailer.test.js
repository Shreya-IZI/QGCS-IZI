const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const { Readable } = require("node:stream");
const test = require("node:test");
const { strFromU8, unzipSync } = require("fflate");

const { createFlightLogEmailer } = require("../services/flightLogEmailer");
const { createMailer } = require("../services/mailer");

const MINUTE = 60 * 1000;
const START = Date.parse("2026-12-10T08:00:00Z");

function setUp({ user = {}, missionFields = {} } = {}) {
    const pilot = { _id: "u1", username: "pilot", email: "pilot@example.com", status: "active", emailVerified: true, ...user };
    const mission = {
        _id: "m1", owner: "u1", name: "Harbour survey", status: "completed",
        startedAt: new Date(START), completedAt: new Date(START + 10 * MINUTE), logsEmailRequestedAt: new Date(), ...missionFields,
    };
    const logs = [];
    const files = new Map();
    const messages = [];
    const state = { emailFlightLogs: true, failure: null };
    const transport = {
        sendMail: async (message) => {
            if (state.failure) {
                throw state.failure;
            }
            messages.push(message);
        },
    };
    const emailer = createFlightLogEmailer({
        User: { findById: async (id) => (id === pilot._id ? pilot : null) },
        FlightLog: {
            find: ({ owner, fileFormat, recordedAt }) => ({
                lean: async () => logs.filter((log) => log.owner === owner && fileFormat.$in.includes(log.fileFormat)
                    && log.recordedAt >= recordedAt.$gte && log.recordedAt <= recordedAt.$lte).map((log) => ({ ...log })),
            }),
            updateMany: async ({ _id }, { $set }) => logs.filter((log) => _id.$in.includes(log._id)).forEach((log) => Object.assign(log, $set)),
        },
        FlightPlan: {
            find: () => ({ sort: () => ({ lean: async () => (mission.logsEmailRequestedAt ? [{ ...mission }] : []) }) }),
            updateOne: async (filter, { $set = {}, $unset = {} }) => {
                Object.assign(mission, $set);
                Object.keys($unset).forEach((key) => delete mission[key]);
            },
        },
        gridFsBucket: { openDownloadStream: (id) => Readable.from(files.get(id)) },
        mailer: createMailer({ SMTP_HOST: "smtp.example.com", MAIL_FROM: "noreply@example.com" }, () => transport),
        settings: { get: async () => state },
    });
    function addLog(originalName, content, fields = {}) {
        const fileFormat = originalName.slice(originalName.lastIndexOf("."));
        files.set(originalName, [content]);
        logs.push({
            _id: originalName, gridFsId: originalName, owner: "u1", originalName, fileFormat, size: content.length,
            recordedAt: new Date(START - 5 * MINUTE), durationSeconds: 20 * 60, ...fields,
        });
    }
    return { addLog, emailer, logs, messages, mission, state };
}

const names = (message) => message.attachments.map((attachment) => attachment.filename);

test("a completed mission is emailed to its pilot once with both logs", async () => {
    const { addLog, emailer, messages, mission } = setUp();
    addLog("flight.csv", Buffer.from("Timestamp,Event\n"));
    addLog("flight.tlog", Buffer.from("not wanted"));
    addLog("other-day.csv", Buffer.from("x"), { recordedAt: new Date(START - 600 * MINUTE) });
    addLog("someone-else.bin", Buffer.from("x"), { owner: "u2" });
    await emailer.check();
    assert.equal(messages.length, 0);

    addLog("flight.bin", Buffer.from([0xa3, 0x95, 1]), { durationSeconds: null, endedAt: new Date(START + 12 * MINUTE) });
    await Promise.all([emailer.check(), emailer.check(), emailer.check()]);
    await emailer.check();
    assert.equal(messages.length, 1);
    assert.equal(messages[0].to.address, "pilot@example.com");
    assert.match(messages[0].subject, /Harbour survey/);
    assert.match(messages[0].text, /2026-12-10 08:10:00 UTC/);
    assert.deepEqual(names(messages[0]), ["flight.csv.zip", "flight.bin.zip"]);
    assert.equal(strFromU8(unzipSync(messages[0].attachments[0].content)["flight.csv"]), "Timestamp,Event\n");
    assert.deepEqual([...unzipSync(messages[0].attachments[1].content)["flight.bin"]], [0xa3, 0x95, 1]);
    assert.equal(mission.logsEmailRequestedAt, undefined);
});

test("a log that takes too long is sent in a second email", async () => {
    const { addLog, emailer, messages, mission } = setUp({ missionFields: { logsEmailRequestedAt: new Date(Date.now() - 31 * MINUTE) } });
    addLog("flight.csv", Buffer.from("a"));
    await emailer.check();
    await emailer.check();
    assert.deepEqual(messages.map(names), [["flight.csv.zip"]]);
    assert.match(messages[0].text, /\.bin log has not arrived yet/);

    addLog("flight.bin", Buffer.from("b"));
    await emailer.check();
    assert.deepEqual(messages.map(names), [["flight.csv.zip"], ["flight.bin.zip"]]);
    assert.equal(mission.logsEmailRequestedAt, undefined);
});

test("a log that is too large for email is named instead of attached", async () => {
    const { addLog, emailer, messages } = setUp();
    addLog("flight.csv", Buffer.from("a"));
    addLog("flight.bin", crypto.randomBytes(20 * 1024 * 1024));
    await emailer.check();
    assert.deepEqual(names(messages[0]), ["flight.csv.zip"]);
    assert.match(messages[0].text, /flight\.bin \(20\.0 MB\)/);
});

test("a failed email is tried again later", async () => {
    const { addLog, emailer, logs, messages, mission, state } = setUp();
    const logged = test.mock.method(console, "error", () => {});
    addLog("flight.csv", Buffer.from("a"));
    addLog("flight.bin", Buffer.from("b"));
    state.failure = Object.assign(new Error("offline"), { code: "ECONNECTION" });
    await emailer.check();
    logged.mock.restore();
    assert.ok(mission.logsEmailRetryAt > new Date());
    assert.equal(logs[0].emailedAt, undefined);

    state.failure = null;
    await emailer.check();
    assert.equal(messages.length, 0);
    mission.logsEmailRetryAt = new Date(Date.now() - 1);
    await emailer.check();
    assert.equal(messages.length, 1);
});

test("no logs are emailed when the setting is off or the account may not sign in", async () => {
    for (const options of [{ user: { status: "suspended" } }, { user: { emailVerified: false } }, {}]) {
        const { addLog, emailer, messages, mission, state } = setUp(options);
        state.emailFlightLogs = Object.keys(options).length > 0;
        addLog("flight.csv", Buffer.from("a"));
        addLog("flight.bin", Buffer.from("b"));
        await emailer.check();
        assert.equal(messages.length, 0);
        assert.equal(mission.logsEmailRequestedAt, undefined);
    }
});
