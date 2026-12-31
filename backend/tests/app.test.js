const assert = require("node:assert/strict");
const { Readable, Writable } = require("node:stream");
const test = require("node:test");
const { strFromU8, unzipSync } = require("fflate");
const request = require("supertest");

const { createApp } = require("../app");
const { readFlights } = require("../services/flightTrack");
const { archiveOldLogs } = require("../services/systemSettings");

const JWT_SECRET = "test-secret-that-is-long-enough-for-auth-tests";

const sentCodes = new Map();
const resetCodes = new Map();

async function registerVerified(app, credentials) {
    const registration = await request(app).post("/api/auth/register").send(credentials);
    assert.equal(registration.status, 202);
    return request(app).post("/api/auth/verify-email").send({
        identifier: credentials.email,
        password: credentials.password,
        code: sentCodes.get(credentials.email),
    });
}

function createMemoryModel() {
    const items = [];
    const read = (item, path) => path.split(".").reduce((value, key) => value?.[key], item);
    const matches = (filter) => items.filter((item) => Object.entries(filter).every(([key, value]) => (
        value?.$lt ? item[key] < value.$lt : String(read(item, key)) === String(value))));
    const query = (results) => ({
        select() { return this; },
        sort() { return this; },
        skip(count) { results = results.slice(count); return this; },
        limit(count) { results = results.slice(0, count); return this; },
        lean: async () => results,
    });
    return {
        items,
        find: (filter) => query(matches(filter)),
        findOne: async (filter) => matches(filter)[0] || null,
        findById: async (id) => matches({ _id: id })[0] || null,
        countDocuments: async (filter) => matches(filter).length,
        create: async (fields) => {
            const item = { _id: (items.length + 1).toString(16).padStart(24, "d"), ...fields };
            items.push(item);
            return item;
        },
        deleteOne: async (filter) => { items.splice(items.indexOf(matches(filter)[0]), 1); },
        deleteMany: async (filter) => { matches(filter).forEach((item) => items.splice(items.indexOf(item), 1)); },
    };
}

function createTestApp({ mailer, FlightPlan, SystemSetting, SplashDetection, openDownloadStream } = {}) {
    const users = [];
    const logs = [];
    const deletedGridFsIds = [];
    const DeletedItem = createMemoryModel();
    let nextUserId = 1;
    const matchesFilter = (user, filter) => Object.entries(filter).every(([key, value]) => {
        if (key === "$or") {
            return value.some((condition) => Object.entries(condition).every(([field, expected]) =>
                expected instanceof RegExp ? expected.test(user[field]) : user[field] === expected));
        }
        if (value && typeof value === "object" && "$in" in value) {
            return value.$in.some((item) => String(item) === String(user[key]));
        }
        if (value && typeof value === "object" && "$ne" in value) {
            return user[key] !== value.$ne;
        }
        return user[key] === value;
    });

    class TestUser {
        constructor(fields) {
            Object.assign(this, fields);
            this._id = (nextUserId++).toString(16).padStart(24, "0");
            this.role = fields.role || "user";
            this.status = fields.status || "active";
            this.createdAt = fields.createdAt || new Date();
        }

        async save() {
            return this;
        }

        async deleteOne() {
            const userIndex = users.indexOf(this);
            if (userIndex >= 0) {
                users.splice(userIndex, 1);
            }
        }

        static findOne(filter) {
            const user = users.find((candidate) => matchesFilter(candidate, filter)) || null;
            return {
                select: async () => user,
                then: (resolve, reject) => Promise.resolve(user).then(resolve, reject),
            };
        }

        static findOneAndUpdate(filter, update) {
            const read = (user, path) => path.split(".").reduce((value, key) => value?.[key], user);
            const user = users.find((candidate) => Object.entries(filter).every(([path, expected]) => {
                const value = read(candidate, path);
                if (expected?.$gt) return value > expected.$gt;
                if (expected?.$lt) return value < expected.$lt;
                if (expected && "$ne" in Object(expected)) return value !== expected.$ne;
                return value === expected;
            })) || null;
            const write = (path, change) => {
                const keys = path.split(".");
                const last = keys.pop();
                const target = keys.reduce((value, key) => value[key], user);
                target[last] = change(target[last]);
            };
            if (user) {
                Object.entries(update.$set || {}).forEach(([path, value]) => write(path, () => value));
                Object.entries(update.$inc || {}).forEach(([path, value]) => write(path, (old) => old + value));
                Object.keys(update.$unset || {}).forEach((path) => write(path, () => undefined));
            }
            return {
                select: async () => user,
                then: (resolve, reject) => Promise.resolve(user).then(resolve, reject),
            };
        }

        static async deleteOne(filter) {
            const index = users.findIndex((user) => matchesFilter(user, filter));
            if (index >= 0) {
                users.splice(index, 1);
            }
        }

        static async findById(id) {
            return users.find((user) => user._id === String(id)) || null;
        }

        static find(filter = {}) {
            let results = users.filter((user) => matchesFilter(user, filter));
            const query = {
                select: () => query,
                sort: (sortOptions) => {
                    if (sortOptions.createdAt) {
                        results.sort((left, right) => sortOptions.createdAt * (left.createdAt - right.createdAt));
                    }
                    return query;
                },
                skip: (count) => {
                    results = results.slice(count);
                    return query;
                },
                limit: (count) => {
                    results = results.slice(0, count);
                    return query;
                },
                lean: async () => results,
            };
            return query;
        }

        static async countDocuments(filter = {}) {
            return users.filter((user) => matchesFilter(user, filter)).length;
        }

        static async create(fields) {
            const user = new TestUser(fields);
            users.push(user);
            return user;
        }
    }

    const matchesLogFilter = (log, filter = {}) => Object.entries(filter).every(([key, value]) => {
        if (key === "$or") {
            return value.some((condition) => matchesLogFilter(log, condition));
        }
        if (key === "recordedAt" && value && typeof value === "object") {
            const ts = (log.recordedAt || log.uploadedAt || new Date(0)).getTime();
            if (value.$gte && ts < value.$gte.getTime()) return false;
            if (value.$lte && ts > value.$lte.getTime()) return false;
            return true;
        }
        if (value && typeof value === "object" && "$in" in value) {
            return value.$in.some((item) => String(item) === String(log[key]));
        }
        if (value instanceof RegExp) {
            return value.test(log[key] || "");
        }
        return String(log[key]) === String(value);
    });

    const FlightLog = {
        find: (filter = {}) => {
            let results = logs.filter((log) => matchesLogFilter(log, filter));
            const query = {
                sort() { return query; },
                skip(count) {
                    results = results.slice(count);
                    return query;
                },
                limit: (count) => {
                    results = results.slice(0, count);
                    const arr = results;
                    arr.lean = async () => results;
                    return arr;
                },
                select() { return query; },
                lean: async () => results,
            };
            return query;
        },
        countDocuments: async (filter = {}) => logs.filter((log) => matchesLogFilter(log, filter)).length,
        findOne: (filter) => {
            const log = logs.find((candidate) => matchesLogFilter(candidate, filter)) || null;
            return {
                select: async () => log,
                then: (resolve, reject) => Promise.resolve(log).then(resolve, reject),
            };
        },
        updateOne: async (filter, update) => {
            Object.assign(logs.find((log) => matchesLogFilter(log, filter)), update.$set);
        },
        create: async (fields) => {
            const log = { _id: (logs.length + 1).toString(16).padStart(24, "f"), uploadedAt: new Date(), ...fields };
            logs.push(log);
            return log;
        },
        deleteMany: async (filter) => {
            const matchingLogs = logs.filter((log) => matchesLogFilter(log, filter));
            for (const log of matchingLogs) {
                logs.splice(logs.indexOf(log), 1);
            }
            return { deletedCount: matchingLogs.length };
        },
        collection: {
            insertOne: async (log) => {
                if (logs.some((stored) => stored._id === log._id || (log.sha256 && stored.sha256 === log.sha256))) {
                    throw Object.assign(new Error("Duplicate key"), { code: 11000 });
                }
                logs.push(log);
            },
        },
    };

    const app = createApp({
        User: TestUser,
        FlightPlan,
        FlightLog,
        SystemSetting,
        DeletedItem,
        SplashDetection,
        Alert: {
            findOne: async () => null,
            _items: [],
            async create(doc) {
                const item = {
                    _id: `alert-${this._items.length + 1}`.padStart(24, "0"),
                    ...doc,
                    createdAt: new Date(),
                };
                this._items.push(item);
                return item;
            },
            async insertMany(docs) {
                return Promise.all(docs.map((d) => this.create(d)));
            },
            find(filter = {}) {
                const res = this._items.filter((a) => (!filter.owner || String(a.owner) === String(filter.owner))
                    && (!filter.status || (typeof filter.status === "object" && filter.status.$ne ? a.status !== filter.status.$ne : a.status === filter.status)));
                const q = { sort() { return q; }, skip() { return q; }, limit() { return q; }, lean: async () => res };
                return q;
            },
            async countDocuments(filter = {}) {
                return this._items.filter((a) => (!filter.status || a.status === filter.status)).length;
            },
            async updateMany(filter, update) {
                for (const a of this._items) {
                    if (String(a.owner) === String(filter.owner) && a.status === filter.status) {
                        Object.assign(a, update.$set);
                    }
                }
            },
            async deleteMany() {},
        },
        gridFsBucket: {
            delete: async (id) => deletedGridFsIds.push(id),
            openUploadStream: () => {
                const stream = new Writable({ write: (chunk, encoding, callback) => callback() });
                stream.id = `grid-fs-${logs.length + 1}`;
                return stream;
            },
            openDownloadStream: openDownloadStream || ((id) => Readable.from([Buffer.from(`mock-log-content:${id}`)])),
        },
        jwtSecret: JWT_SECRET,
        mailer: mailer === undefined
            ? {
                sendVerificationCode: async ({ to, code }) => { sentCodes.set(to, code); },
                sendPasswordResetCode: async ({ to, code }) => { resetCodes.set(to, code); },
                sendCriticalAlert: async () => {},
            }
            : mailer,
    });
    return { app, users, logs, deletedGridFsIds, DeletedItem };
}

test("registration hashes the password and allows username or email login", async () => {
    const { app, users } = createTestApp();
    const credentials = {
        username: "flight.operator",
        email: "pilot@example.com",
        password: "a-strong-password-123",
        role: "admin",
        status: "suspended",
    };

    const registration = await registerVerified(app, credentials);
    assert.equal(registration.status, 200);
    assert.equal(registration.body.user.username, credentials.username);
    assert.equal(registration.body.user.role, "user");
    assert.equal(registration.body.user.status, "active");
    assert.ok(registration.body.token);
    assert.notEqual(users[0].passwordHash, credentials.password);

    for (const identifier of [credentials.username, credentials.email]) {
        const login = await request(app).post("/api/auth/login").send({
            identifier,
            password: credentials.password,
        });
        assert.equal(login.status, 200);
        assert.equal(login.body.user.email, credentials.email);
        assert.ok(login.body.token);
    }
});

test("registration rejects short passwords and Fleet endpoints require authentication", async () => {
    const { app } = createTestApp();

    const registration = await request(app).post("/api/auth/register").send({
        username: "pilot",
        email: "pilot@example.com",
        password: "short",
    });
    assert.equal(registration.status, 400);

    const logs = await request(app).get("/api/fleet/logs");
    assert.equal(logs.status, 401);
});

test("Fleet log listing and download lookup are scoped to the signed-in user", async () => {
    const { app, logs } = createTestApp();
    const firstAccount = await registerVerified(app, {
        username: "pilotone",
        email: "one@example.com",
        password: "a-strong-password-123",
    });
    const secondAccount = await registerVerified(app, {
        username: "pilottwo",
        email: "two@example.com",
        password: "another-strong-password-123",
    });
    logs.push({
        _id: "111111111111111111111111",
        owner: firstAccount.body.user.id,
        originalName: "first-flight.ulg",
        contentType: "application/octet-stream",
        size: 12,
        uploadedAt: new Date(),
        gridFsId: "grid-fs-first",
    }, {
        _id: "222222222222222222222222",
        owner: secondAccount.body.user.id,
        originalName: "second-flight.tlog",
        contentType: "application/octet-stream",
        size: 24,
        uploadedAt: new Date(),
        gridFsId: "grid-fs-second",
    });

    const response = await request(app)
        .get("/api/fleet/logs")
        .set("Authorization", `Bearer ${firstAccount.body.token}`);
    assert.equal(response.status, 200);
    assert.deepEqual(response.body.logs.map((log) => log.originalName), ["first-flight.ulg"]);

    const foreignDownload = await request(app)
        .get("/api/fleet/logs/222222222222222222222222/download")
        .set("Authorization", `Bearer ${firstAccount.body.token}`);
    assert.equal(foreignDownload.status, 404);
});

test("admin user management is protected and suspensions invalidate existing sessions", async () => {
    const { app, users } = createTestApp();
    const admin = await registerVerified(app, {
        username: "adminuser",
        email: "admin@example.com",
        password: "an-admin-password-123",
    });
    const member = await registerVerified(app, {
        username: "memberuser",
        email: "member@example.com",
        password: "a-member-password-123",
    });
    users[0].role = "admin";

    const forbidden = await request(app)
        .get("/api/admin/users")
        .set("Authorization", `Bearer ${member.body.token}`);
    assert.equal(forbidden.status, 403);

    const listing = await request(app)
        .get("/api/admin/users")
        .set("Authorization", `Bearer ${admin.body.token}`);
    assert.equal(listing.status, 200);
    assert.equal(listing.body.summary.totalUsers, 2);
    assert.equal(listing.body.currentUserId, admin.body.user.id);
    assert.equal(listing.body.users.length, 2);

    const roleChange = await request(app)
        .patch(`/api/admin/users/${member.body.user.id}/role`)
        .set("Authorization", `Bearer ${admin.body.token}`)
        .send({ role: "admin" });
    assert.equal(roleChange.status, 200);
    assert.equal(roleChange.body.user.role, "admin");

    const selfRoleChange = await request(app)
        .patch(`/api/admin/users/${admin.body.user.id}/role`)
        .set("Authorization", `Bearer ${admin.body.token}`)
        .send({ role: "user" });
    assert.equal(selfRoleChange.status, 409);

    const suspension = await request(app)
        .patch(`/api/admin/users/${member.body.user.id}/status`)
        .set("Authorization", `Bearer ${admin.body.token}`)
        .send({ status: "suspended" });
    assert.equal(suspension.status, 200);

    const existingSession = await request(app)
        .get("/api/fleet/logs")
        .set("Authorization", `Bearer ${member.body.token}`);
    assert.equal(existingSession.status, 403);

    const suspendedLogin = await request(app).post("/api/auth/login").send({
        identifier: "member@example.com",
        password: "a-member-password-123",
    });
    assert.equal(suspendedLogin.status, 403);
});

test("admin deletion removes a user's flight logs and prevents deleting the current admin", async () => {
    const { app, users, logs, deletedGridFsIds } = createTestApp();
    const admin = await registerVerified(app, {
        username: "adminuser",
        email: "admin@example.com",
        password: "an-admin-password-123",
    });
    const member = await registerVerified(app, {
        username: "memberuser",
        email: "member@example.com",
        password: "a-member-password-123",
    });
    users[0].role = "admin";
    logs.push({
        _id: "111111111111111111111111",
        owner: member.body.user.id,
        gridFsId: "member-gridfs-file",
    });

    const selfDelete = await request(app)
        .delete(`/api/admin/users/${admin.body.user.id}`)
        .set("Authorization", `Bearer ${admin.body.token}`);
    assert.equal(selfDelete.status, 409);

    const deletion = await request(app)
        .delete(`/api/admin/users/${member.body.user.id}`)
        .set("Authorization", `Bearer ${admin.body.token}`);
    assert.equal(deletion.status, 200);
    assert.equal(deletion.body.deletedLogs, 1);
    assert.deepEqual(deletedGridFsIds, ["member-gridfs-file"]);
    assert.equal(users.length, 1);
    assert.equal(logs.length, 0);
});

test("admin webpage is served without requiring an account session", async () => {
    const { app } = createTestApp();
    const response = await request(app).get("/admin/");
    assert.equal(response.status, 200);
    assert.match(response.headers["content-type"], /text\/html/);
    assert.match(response.text, /IZI GCS/);

    const scriptMatch = response.text.match(/src="(\/admin\/[^"]+\.js)"/);
    assert.ok(scriptMatch, "expected admin HTML to reference a JS bundle");
    const script = await request(app).get(scriptMatch[1]);
    assert.equal(script.status, 200);
    assert.match(script.headers["content-type"], /javascript/);
});

test("admin can list and download a user's flight logs", async () => {
    const { app, users, logs } = createTestApp();
    const admin = await registerVerified(app, {
        username: "adminuser",
        email: "admin@example.com",
        password: "an-admin-password-123",
    });
    const member = await registerVerified(app, {
        username: "pilotone",
        email: "pilot@example.com",
        password: "a-pilot-password-123",
    });
    users[0].role = "admin";

    const logId = "222222222222222222222222";
    const gridFsId = "gridfs-log-222";
    const payload = `mock-log-content:${gridFsId}`;
    logs.push({
        _id: logId,
        owner: member.body.user.id,
        gridFsId,
        originalName: "mission_flight.tlog",
        contentType: "application/octet-stream",
        size: Buffer.byteLength(payload),
        uploadedAt: new Date("2026-12-09T10:00:00Z"),
    });

    const forbidden = await request(app)
        .get(`/api/admin/users/${member.body.user.id}/logs`)
        .set("Authorization", `Bearer ${member.body.token}`);
    assert.equal(forbidden.status, 403);

    const listResponse = await request(app)
        .get(`/api/admin/users/${member.body.user.id}/logs`)
        .set("Authorization", `Bearer ${admin.body.token}`);
    assert.equal(listResponse.status, 200);
    assert.equal(listResponse.body.logs.length, 1);
    assert.equal(listResponse.body.logs[0].originalName, "mission_flight.tlog");

    const downloadResponse = await request(app)
        .get(`/api/admin/users/${member.body.user.id}/logs/${logId}/download`)
        .set("Authorization", `Bearer ${admin.body.token}`);
    assert.equal(downloadResponse.status, 200);
    assert.match(downloadResponse.headers["content-disposition"], /mission_flight\.tlog/);
});

test("live flight telemetry and mission plan are visible in admin live-flights", async () => {
    const { app, users } = createTestApp();
    const admin = await registerVerified(app, {
        username: "adminuser",
        email: "admin@example.com",
        password: "an-admin-password-123",
    });
    const pilot = await registerVerified(app, {
        username: "pilotone",
        email: "pilot@example.com",
        password: "a-pilot-password-123",
    });
    users[0].role = "admin";

    const firstUpdate = await request(app)
        .post("/api/fleet/telemetry")
        .set("Authorization", `Bearer ${pilot.body.token}`)
        .send({
            vehicleName: "IZI-Quad-01",
            lat: 12.9716,
            lng: 77.5946,
            alt: 45.2,
            heading: 90,
            groundSpeed: 8.5,
            battery: 84,
            plan: [
                { lat: 12.9716, lng: 77.5946, alt: 40, command: "TAKEOFF" },
                { lat: 12.9740, lng: 77.5980, alt: 50, command: "WAYPOINT" },
            ],
        });
    assert.equal(firstUpdate.status, 200);
    assert.equal(firstUpdate.body.active, true);

    const secondUpdate = await request(app)
        .post("/api/fleet/telemetry")
        .set("Authorization", `Bearer ${pilot.body.token}`)
        .send({
            lat: 12.9728,
            lng: 77.5962,
            alt: 48.0,
            heading: 55,
            groundSpeed: 9.1,
            battery: 82,
        });
    assert.equal(secondUpdate.status, 200);

    const liveResponse = await request(app)
        .get("/api/admin/live-flights")
        .set("Authorization", `Bearer ${admin.body.token}`);
    assert.equal(liveResponse.status, 200);
    assert.equal(liveResponse.body.flights.length, 1);
    const flight = liveResponse.body.flights[0];
    assert.equal(flight.username, "pilotone");
    assert.equal(flight.trail.length, 2);
    assert.equal(flight.plan.length, 2);

    const suspend = await request(app)
        .patch(`/api/admin/users/${pilot.body.user.id}/status`)
        .set("Authorization", `Bearer ${admin.body.token}`)
        .send({ status: "suspended" });
    assert.equal(suspend.status, 200);

    const afterSuspend = await request(app)
        .get("/api/admin/live-flights")
        .set("Authorization", `Bearer ${admin.body.token}`);
    assert.equal(afterSuspend.status, 200);
    assert.equal(afterSuspend.body.flights.length, 0);
});

test("user-wise and global flight log filtering, pagination, and bulk delete work", async () => {
    const { app, users, logs, deletedGridFsIds } = createTestApp();
    const admin = await registerVerified(app, {
        username: "adminuser",
        email: "admin@example.com",
        password: "an-admin-password-123",
    });
    const pilot = await registerVerified(app, {
        username: "pilotone",
        email: "pilot@example.com",
        password: "a-pilot-password-123",
    });
    users[0].role = "admin";

    logs.push(
        {
            _id: "333333333333333333333331",
            owner: pilot.body.user.id,
            gridFsId: "gfs-1",
            originalName: "flight_alpha.tlog",
            contentType: "application/octet-stream",
            size: 1024,
            logType: "telemetry",
            fileFormat: ".tlog",
            recordedAt: new Date("2026-12-08T10:00:00Z"),
            uploadedAt: new Date("2026-12-08T10:00:00Z"),
            lifecycleStatus: "saved",
        },
        {
            _id: "333333333333333333333332",
            owner: pilot.body.user.id,
            gridFsId: "gfs-2",
            originalName: "autopilot_beta.ulg",
            contentType: "application/octet-stream",
            size: 4096,
            logType: "autopilot",
            fileFormat: ".ulg",
            recordedAt: new Date("2026-12-09T10:00:00Z"),
            uploadedAt: new Date("2026-12-09T10:00:00Z"),
            lifecycleStatus: "saved",
        },
    );

    const usersResp = await request(app)
        .get("/api/admin/users")
        .set("Authorization", `Bearer ${admin.body.token}`);
    assert.equal(usersResp.status, 200);
    const pilotRow = usersResp.body.users.find((u) => u.id === pilot.body.user.id);
    assert.equal(pilotRow.flightLogCount, 2);

    const filteredUserLogs = await request(app)
        .get(`/api/admin/users/${pilot.body.user.id}/logs?logType=autopilot&pageSize=10`)
        .set("Authorization", `Bearer ${admin.body.token}`);
    assert.equal(filteredUserLogs.status, 200);
    assert.equal(filteredUserLogs.body.logs.length, 1);
    assert.equal(filteredUserLogs.body.logs[0].originalName, "autopilot_beta.ulg");
    assert.equal(filteredUserLogs.body.stats.totalLogs, 2);
    assert.equal(filteredUserLogs.body.stats.telemetryLogs, 1);
    assert.equal(filteredUserLogs.body.stats.autopilotLogs, 1);
    assert.equal(filteredUserLogs.body.stats.totalStorageBytes, 5120);

    const globalResp = await request(app)
        .get("/api/admin/logs?search=pilotone&pageSize=10")
        .set("Authorization", `Bearer ${admin.body.token}`);
    assert.equal(globalResp.status, 200);
    assert.equal(globalResp.body.logs.length, 2);
    assert.equal(globalResp.body.logs[0].username, "pilotone");

    const bulkDelete = await request(app)
        .post(`/api/admin/users/${pilot.body.user.id}/logs/bulk-delete`)
        .set("Authorization", `Bearer ${admin.body.token}`)
        .send({ logIds: ["333333333333333333333331"] });
    assert.equal(bulkDelete.status, 200);
    assert.equal(bulkDelete.body.deletedCount, 1);
    assert.deepEqual(deletedGridFsIds, []);
    assert.equal(logs.length, 1);
});

test("dashboard, system health, and settings endpoints work for admins", async () => {
    const { app, users } = createTestApp();
    const admin = await registerVerified(app, {
        username: "adminuser",
        email: "admin@example.com",
        password: "an-admin-password-123",
    });
    users[0].role = "admin";

    const dash = await request(app)
        .get("/api/admin/dashboard")
        .set("Authorization", `Bearer ${admin.body.token}`);
    assert.equal(dash.status, 200);
    assert.equal(dash.body.users.total, 1);

    const health = await request(app)
        .get("/api/admin/health")
        .set("Authorization", `Bearer ${admin.body.token}`);
    assert.equal(health.status, 200);
    assert.equal(health.body.status, "healthy");

    const updatedSettings = await request(app)
        .patch("/api/admin/settings")
        .set("Authorization", `Bearer ${admin.body.token}`)
        .send({
            telemetryStaleSeconds: 180,
            maxLogSizeMb: 250,
            autoArchiveDays: 60,
            alertLowBatteryPercent: 25,
            allowRegistration: false,
        });
    assert.equal(updatedSettings.status, 200);
    assert.equal(updatedSettings.body.settings.telemetryStaleSeconds, 180);
    assert.equal(updatedSettings.body.settings.allowRegistration, false);
});

test("admin broadcast alerts appear in fleet notifications and can be marked read", async () => {
    const { app, users } = createTestApp();
    const admin = await registerVerified(app, {
        username: "adminuser",
        email: "admin@example.com",
        password: "an-admin-password-123",
    });
    const pilot = await registerVerified(app, {
        username: "pilotone",
        email: "pilot@example.com",
        password: "a-pilot-password-123",
    });
    users[0].role = "admin";

    const broadcast = await request(app)
        .post("/api/admin/alerts")
        .set("Authorization", `Bearer ${admin.body.token}`)
        .send({
            target: "all",
            severity: "warning",
            category: "airspace",
            title: "Airspace Notice",
            message: "Stay below 120m AGL today.",
        });
    assert.equal(broadcast.status, 201);
    assert.equal(broadcast.body.createdCount, 2);

    const notifs = await request(app)
        .get("/api/fleet/notifications")
        .set("Authorization", `Bearer ${pilot.body.token}`);
    assert.equal(notifs.status, 200);
    assert.equal(notifs.body.unreadCount, 1);
    assert.equal(notifs.body.notifications[0].title, "Airspace Notice");

    const markRead = await request(app)
        .post("/api/fleet/notifications/mark-read")
        .set("Authorization", `Bearer ${pilot.body.token}`);
    assert.equal(markRead.status, 200);

    const afterRead = await request(app)
        .get("/api/fleet/notifications")
        .set("Authorization", `Bearer ${pilot.body.token}`);
    assert.equal(afterRead.status, 200);
    assert.equal(afterRead.body.unreadCount, 0);
});

const PILOT = { username: "pilot", email: "pilot@example.com", password: "a-strong-password-123" };
const PILOT_LOGIN = { identifier: PILOT.email, password: PILOT.password };

function wrongCode(code) {
    return code === "000000" ? "111111" : "000000";
}

test("a new account cannot sign in until the emailed code is entered", async () => {
    const { app, users } = createTestApp();
    const registration = await request(app).post("/api/auth/register").send(PILOT);
    assert.equal(registration.status, 202);
    assert.equal(registration.body.verificationRequired, true);
    assert.equal(registration.body.token, undefined);
    const code = sentCodes.get(PILOT.email);
    assert.match(code, /^\d{6}$/);
    assert.ok(!JSON.stringify(registration.body).includes(code));
    assert.ok(!JSON.stringify(users[0]).includes(code));

    const login = await request(app).post("/api/auth/login").send(PILOT_LOGIN);
    assert.equal(login.status, 403);
    assert.equal(login.body.verificationRequired, true);

    const wrongPassword = await request(app).post("/api/auth/verify-email")
        .send({ ...PILOT_LOGIN, password: "not-the-right-password", code });
    assert.equal(wrongPassword.status, 401);

    const verified = await request(app).post("/api/auth/verify-email").send({ ...PILOT_LOGIN, code });
    assert.equal(verified.status, 200);
    assert.ok(verified.body.token);
    assert.equal(users[0].emailVerification, undefined);
    assert.equal((await request(app).post("/api/auth/login").send(PILOT_LOGIN)).status, 200);
});

test("a code stops working after five wrong attempts or when it expires", async () => {
    const { app, users } = createTestApp();
    await request(app).post("/api/auth/register").send(PILOT);
    const code = sentCodes.get(PILOT.email);
    const verify = (value) => request(app).post("/api/auth/verify-email").send({ ...PILOT_LOGIN, code: value });

    users[0].emailVerification.expiresAt = new Date(Date.now() - 1);
    assert.equal((await verify(code)).status, 400);
    users[0].emailVerification.expiresAt = new Date(Date.now() + 60000);
    for (let attempt = 0; attempt < 5; attempt += 1) {
        assert.equal((await verify(wrongCode(code))).status, 400);
    }
    assert.equal((await verify(code)).status, 400);
    assert.equal(users[0].emailVerified, false);
});

test("resending is rate limited and replaces the earlier code", async () => {
    const { app, users } = createTestApp();
    await request(app).post("/api/auth/register").send(PILOT);
    const resend = () => request(app).post("/api/auth/resend-code").send(PILOT_LOGIN);

    const tooSoon = await resend();
    assert.equal(tooSoon.status, 429);
    assert.ok(tooSoon.body.retryAfterSeconds > 0);

    const firstHash = users[0].emailVerification.codeHash;
    users[0].emailVerification.sentAt = new Date(Date.now() - 61000);
    assert.equal((await resend()).status, 202);
    assert.notEqual(users[0].emailVerification.codeHash, firstHash);

    users[0].emailVerification.sentAt = new Date(Date.now() - 61000);
    users[0].emailVerification.sendCount = 5;
    assert.equal((await resend()).status, 429);
});

test("accounts created before email verification can still sign in", async () => {
    const { app, users } = createTestApp();
    await registerVerified(app, PILOT);
    delete users[0].emailVerified;
    assert.equal((await request(app).post("/api/auth/login").send(PILOT_LOGIN)).status, 200);
    assert.equal((await request(app).post("/api/auth/register").send(PILOT)).status, 409);
});

test("an unverified registration can be corrected but not taken over by username", async () => {
    const { app, users } = createTestApp();
    await request(app).post("/api/auth/register").send({ ...PILOT, email: "typo@example.com" });
    const stranger = await request(app).post("/api/auth/register")
        .send({ ...PILOT, email: "stranger@example.com", password: "someone-elses-password" });
    assert.equal(stranger.status, 409);

    users[0].emailVerification.sentAt = new Date(Date.now() - 61000);
    const corrected = await registerVerified(app, PILOT);
    assert.equal(corrected.status, 200);
    assert.equal(corrected.body.user.email, PILOT.email);
    assert.equal(users.length, 1);
});

test("registration reports when email is not configured or cannot be sent", async () => {
    const unconfigured = createTestApp({ mailer: null });
    assert.equal((await request(unconfigured.app).post("/api/auth/register").send(PILOT)).status, 503);
    assert.equal(unconfigured.users.length, 0);

    const failing = createTestApp({ mailer: { sendVerificationCode: async () => { throw new Error("offline"); } } });
    const registration = await request(failing.app).post("/api/auth/register").send(PILOT);
    assert.equal(registration.status, 202);
    assert.equal(registration.body.emailSent, false);
    assert.equal(registration.body.retryAfterSeconds, 0);
});

function tlogRecord(isoTime) {
    const record = Buffer.alloc(20);
    record.writeBigUInt64BE(BigInt(new Date(isoTime).getTime()) * 1000n);
    record[8] = 0xfd;
    return record;
}

test("uploaded logs keep their flight time and are stored once per account", async () => {
    const { app, logs } = createTestApp();
    const first = (await registerVerified(app, PILOT)).body;
    const second = (await registerVerified(app, { ...PILOT, username: "copilot", email: "co@example.com" })).body;
    const upload = (session, name, content) => request(app).post("/api/fleet/logs")
        .set("Authorization", `Bearer ${session.token}`)
        .field("recordedAt", "2026-12-09T04:41:12.000Z")
        .attach("file", Buffer.from(content), name);

    const tlog = Buffer.concat([tlogRecord("2026-12-10T08:00:00Z"), tlogRecord("2026-12-10T08:02:00Z")]);
    const stored = await upload(first, "flight.tlog", tlog);
    assert.equal(stored.status, 201);
    assert.equal(stored.body.log.recordedAt, "2026-12-10T08:00:00.000Z");
    assert.equal(stored.body.log.durationSeconds, 120);

    const repeat = await upload(first, "renamed.tlog", tlog);
    assert.equal(repeat.status, 200);
    assert.equal(repeat.body.duplicate, true);
    assert.equal(repeat.body.log.id, stored.body.log.id);
    assert.equal((await upload(second, "flight.tlog", tlog)).status, 201);
    assert.equal(logs.length, 2);

    const bin = await upload(first, "log_1.bin", "dataflash");
    assert.equal(bin.body.log.recordedAt, "2026-12-09T04:41:12.000Z");
    assert.equal(bin.body.log.logType, "autopilot");
});

test("telemetry CSV logs are accepted without adding flight time", async () => {
    const { app } = createTestApp();
    const session = (await registerVerified(app, PILOT)).body;
    const upload = (content) => request(app).post("/api/fleet/logs")
        .set("Authorization", `Bearer ${session.token}`)
        .attach("file", Buffer.from(content), "flight_telemetry.csv");

    const header = "Timestamp,Event,FlightMode\n";
    const csv = await upload(`${header}2026-12-10T08:00:00.000Z,TELEMETRY,Loiter\n2026-12-10T08:00:30.500Z,TELEMETRY,Loiter\n`);
    assert.equal(csv.status, 201);
    assert.equal(csv.body.log.logType, "telemetry");
    assert.equal(csv.body.log.fileFormat, ".csv");
    assert.equal(csv.body.log.recordedAt, "2026-12-10T08:00:00.000Z");
    assert.equal(csv.body.log.durationSeconds, 30.5);

    assert.equal((await upload(header)).status, 400);
    assert.equal((await upload("name,phone\nx,1\n")).status, 400);

    const profile = await request(app).get("/api/fleet/profile").set("Authorization", `Bearer ${session.token}`);
    assert.equal(profile.body.user.totalFlightSeconds, 0);
});

function createFlightPlanModel() {
    const plans = [];
    const matches = (filter) => plans.filter((plan) =>
        Object.entries(filter).every(([key, value]) => (value && "$ne" in Object(value)
            ? (plan[key] ?? null) !== value.$ne
            : String(plan[key]) === String(value))));
    const query = (results) => ({
        sort(order) {
            const [[key, direction]] = Object.entries(order);
            results.sort((left, right) => direction * (left[key] - right[key]));
            return this;
        },
        skip(count) { results = results.slice(count); return this; },
        limit(count) { results = results.slice(0, count); return this; },
        lean: async () => results,
    });
    return {
        plans,
        find: (filter) => query(matches(filter)),
        findOne: (filter) => {
            const pick = () => matches(filter).sort((left, right) => right.updatedAt - left.updatedAt)[0] || null;
            return { sort() { return this; }, then: (resolve, reject) => Promise.resolve(pick()).then(resolve, reject) };
        },
        countDocuments: async (filter) => matches(filter).length,
        aggregate: async ([{ $match }]) => $match.owner.$in
            .map((id) => ({ _id: id, count: matches({ owner: id }).length }))
            .filter((row) => row.count > 0),
        create: async (fields) => {
            const plan = {
                _id: (plans.length + 1).toString(16).padStart(24, "c"),
                updatedAt: new Date(Date.now() + plans.length),
                ...fields,
                async save() { return this; },
            };
            plans.push(plan);
            return plan;
        },
    };
}

test("every flown mission is listed once, including repeats of the same plan", async () => {
    const FlightPlan = createFlightPlanModel();
    const { app, users } = createTestApp({ FlightPlan });
    const pilot = (await registerVerified(app, PILOT)).body;
    const admin = (await registerVerified(app, { ...PILOT, username: "chief", email: "chief@example.com" })).body;
    users[1].role = "admin";
    const send = (path, body) => request(app).post(path).set("Authorization", `Bearer ${pilot.token}`).send(body);
    const plan = {
        name: "Survey",
        waypoints: [{ lat: 20.78, lng: 86.95, alt: 30 }, { lat: 20.79, lng: 86.96, alt: 30 }],
    };
    const flight = (missionId, status, day) => ({
        ...plan,
        missionId,
        status,
        startedAt: `2026-12-${day}T08:00:00.000Z`,
        completedAt: status === "completed" ? `2026-12-${day}T08:10:00.000Z` : undefined,
    });

    assert.equal((await send("/api/fleet/plan", plan)).body.plan.status, "planned");
    assert.equal((await send("/api/fleet/plan", flight("mission-1", "in_progress", 10))).body.plan.status, "in_progress");
    const done = await send("/api/fleet/plan", flight("mission-1", "completed", 10));
    assert.equal(done.body.plan.status, "completed");
    assert.equal(done.body.plan.completedAt, "2026-12-10T08:10:00.000Z");
    // A late repeat of the start report must not reopen the mission
    assert.equal((await send("/api/fleet/plan", flight("mission-1", "in_progress", 10))).body.plan.status, "completed");
    assert.equal(FlightPlan.plans.length, 1);
    // Its logs are emailed once, even when the completion is reported again
    assert.ok(FlightPlan.plans[0].logsEmailRequestedAt);
    FlightPlan.plans[0].logsEmailRequestedAt = undefined;
    await send("/api/fleet/plan", flight("mission-1", "completed", 10));
    assert.equal(FlightPlan.plans[0].logsEmailRequestedAt, undefined);

    await send("/api/fleet/plan", flight("mission-2", "completed", 11));
    assert.equal((await send("/api/fleet/plan", flight("bad id", "completed", 11))).status, 400);

    const listed = await request(app).get("/api/admin/missions?page=1&pageSize=25")
        .set("Authorization", `Bearer ${admin.token}`);
    assert.equal(listed.body.pagination.total, 2);
    assert.deepEqual(listed.body.missions.map((mission) => mission.status), ["completed", "completed"]);

    const asAdmin = (path) => request(app).get(path).set("Authorization", `Bearer ${admin.token}`);
    const directory = (await asAdmin("/api/admin/users")).body.users;
    assert.equal(directory.find((user) => user.id === pilot.user.id).missionCount, 2);
    assert.equal(directory.find((user) => user.id === admin.user.id).missionCount, 0);
    assert.equal((await asAdmin(`/api/admin/missions?userId=${pilot.user.id}`)).body.missions.length, 2);
    assert.equal((await asAdmin(`/api/admin/missions?userId=${admin.user.id}`)).body.missions.length, 0);
});

test("a completion report from older app versions closes the latest mission", async () => {
    const FlightPlan = createFlightPlanModel();
    const { app } = createTestApp({ FlightPlan });
    const pilot = (await registerVerified(app, PILOT)).body;
    const send = (path, body) => request(app).post(path).set("Authorization", `Bearer ${pilot.token}`).send(body);
    await send("/api/fleet/plan", { name: "Survey", waypoints: [{ lat: 20.78, lng: 86.95 }] });
    assert.equal((await send("/api/fleet/telemetry", { missionCompleted: true })).status, 200);
    assert.equal(FlightPlan.plans[0].status, "completed");
});

async function registerAdmin(app, users) {
    const admin = (await registerVerified(app, { ...PILOT, username: "chief", email: "chief@example.com" })).body;
    users.find((user) => user.username === "chief").role = "admin";
    return (method, path) => request(app)[method](path).set("Authorization", `Bearer ${admin.token}`);
}

test("a forgotten password can be reset with an emailed code, which ends earlier sessions", async () => {
    const { app, users } = createTestApp();
    const session = (await registerVerified(app, PILOT)).body;
    const forgot = (identifier) => request(app).post("/api/auth/forgot-password").send({ identifier });
    const reset = (code, password = "a-brand-new-password") => request(app).post("/api/auth/reset-password")
        .send({ identifier: PILOT.username, code, password });

    resetCodes.clear();
    const known = await forgot(PILOT.username);
    const unknown = await forgot("nobody");
    assert.equal(known.status, 202);
    assert.deepEqual(known.body, unknown.body);
    await new Promise((resolve) => { setImmediate(resolve); });
    assert.equal(resetCodes.size, 1);
    const code = resetCodes.get(PILOT.email);

    // A second request within a minute must not send another email
    resetCodes.clear();
    await forgot(PILOT.email);
    await new Promise((resolve) => { setImmediate(resolve); });
    assert.equal(resetCodes.size, 0);

    assert.equal((await reset(wrongCode(code))).status, 400);
    assert.equal((await reset(code, "short")).status, 400);
    users[0].passwordChangedAt = undefined;
    const done = await reset(code);
    assert.equal(done.status, 200);
    assert.ok(done.body.token);
    assert.equal((await reset(code)).status, 400);
    assert.equal((await request(app).post("/api/auth/login").send(PILOT_LOGIN)).status, 401);
    assert.equal((await request(app).post("/api/auth/login")
        .send({ ...PILOT_LOGIN, password: "a-brand-new-password" })).status, 200);

    const profile = (token) => request(app).get("/api/fleet/profile").set("Authorization", `Bearer ${token}`);
    assert.equal((await profile(done.body.token)).status, 200);
    users[0].passwordChangedAt = new Date(Date.now() + 2000);
    assert.equal((await profile(session.token)).status, 401);
});

test("unverified and suspended accounts cannot use a password reset", async () => {
    const { app, users } = createTestApp();
    await request(app).post("/api/auth/register").send(PILOT);
    const forgot = async () => {
        resetCodes.clear();
        assert.equal((await request(app).post("/api/auth/forgot-password").send({ identifier: PILOT.email })).status, 202);
        await new Promise((resolve) => { setImmediate(resolve); });
        return resetCodes.get(PILOT.email);
    };
    assert.equal(await forgot(), undefined);
    users[0].emailVerified = true;
    users[0].status = "suspended";
    assert.equal(await forgot(), undefined);
    users[0].status = "active";
    assert.match(await forgot(), /^\d{6}$/);
});

test("saved settings are applied by the server", async () => {
    let stored = null;
    const { app, users } = createTestApp({
        SystemSetting: {
            findOne: () => ({ lean: async () => stored }),
            findOneAndUpdate: async (filter, update) => { stored = { ...stored, ...update.$set }; },
        },
    });
    const pilot = (await registerVerified(app, PILOT)).body;
    const asAdmin = await registerAdmin(app, users);
    const asPilot = (method, path) => request(app)[method](path).set("Authorization", `Bearer ${pilot.token}`);
    const openAlerts = async () => (await asPilot("get", "/api/fleet/alerts")).body.alerts;
    const fly = (battery) => asPilot("post", "/api/fleet/telemetry").send({ lat: 20.78, lng: 86.95, battery });

    await fly(30);
    assert.equal((await openAlerts()).length, 0);
    const saved = await asAdmin("patch", "/api/admin/settings")
        .send({ alertLowBatteryPercent: 40, maxLogSizeMb: 10, telemetryStaleSeconds: 10, allowRegistration: false });
    assert.equal(saved.body.settings.autoArchiveDays, 90);
    assert.equal(stored.allowRegistration, false);
    assert.equal((await asAdmin("patch", "/api/admin/settings").send({ maxLogSizeMb: "big" })).status, 400);
    assert.equal((await asAdmin("get", "/api/admin/settings")).body.settings.maxLogSizeMb, 10);

    await fly(30);
    assert.deepEqual((await openAlerts()).map((alert) => alert.severity), ["warning"]);
    await fly(24);
    assert.ok((await openAlerts()).some((alert) => alert.severity === "critical"));

    const tooBig = await asPilot("post", "/api/fleet/logs").attach("file", Buffer.alloc(10 * 1024 * 1024 + 1), "big.bin");
    assert.equal(tooBig.status, 413);
    assert.match(tooBig.body.message, /10 MB/);

    const refused = await request(app).post("/api/auth/register")
        .send({ ...PILOT, username: "late", email: "late@example.com" });
    assert.equal(refused.status, 403);

    const flights = async () => (await asAdmin("get", "/api/admin/live-flights")).body.flights.length;
    assert.equal(await flights(), 1);
    const now = Date.now();
    test.mock.method(Date, "now", () => now + 11000);
    assert.equal(await flights(), 0);
    test.mock.restoreAll();
});

test("old logs are archived without deleting them", async () => {
    let call;
    const FlightLog = { updateMany: async (...args) => { call = args; return { modifiedCount: 1 }; } };
    assert.equal(await archiveOldLogs(FlightLog, { get: async () => ({ autoArchiveDays: 60 }) }), 1);
    const ageDays = (Date.now() - call[0].recordedAt.$lt.getTime()) / 86400000;
    assert.ok(Math.abs(ageDays - 60) < 0.01);
    assert.deepEqual(call[1], { $set: { lifecycleStatus: "archived" } });
});

test("administrators see unverified accounts and can resend their code", async () => {
    const { app, users } = createTestApp();
    const asAdmin = await registerAdmin(app, users);
    await request(app).post("/api/auth/register").send(PILOT);
    const pilot = users.find((user) => user.username === PILOT.username.toLowerCase());
    const listed = (await asAdmin("get", "/api/admin/users")).body.users;
    assert.equal(listed.find((user) => user.id === pilot._id).emailVerified, false);
    assert.equal(listed.find((user) => user.username === "chief").emailVerified, true);

    const resend = () => asAdmin("post", `/api/admin/users/${pilot._id}/resend-code`);
    assert.equal((await resend()).status, 429);
    pilot.emailVerification.sentAt = new Date(Date.now() - 61000);
    sentCodes.clear();
    const sent = await resend();
    assert.deepEqual([sent.status, sent.body], [200, { sent: true }]);
    assert.match(sentCodes.get(PILOT.email), /^\d{6}$/);
    pilot.emailVerified = true;
    assert.equal((await resend()).status, 409);
});

// A minimal ArduPilot log: the GPS record description followed by two GPS records
function binLog(...isoTimes) {
    const fmt = Buffer.alloc(89);
    fmt.set([0xa3, 0x95, 0x80, 0x55, 17]);
    fmt.write("GPS", 5);
    fmt.write("QBIH", 9);
    fmt.write("TimeUS,Status,GMS,GWk", 25);
    fmt[4] = 18;
    const records = isoTimes.map((iso) => {
        const gpsMs = new Date(iso).getTime() + 18000 - Date.UTC(1980, 0, 6);
        const record = Buffer.alloc(18);
        record.set([0xa3, 0x95, 0x55]);
        record[11] = 3;
        record.writeUInt32LE(gpsMs % 604800000, 12);
        record.writeUInt16LE(Math.floor(gpsMs / 604800000), 16);
        return record;
    });
    return Buffer.concat([fmt, ...records, Buffer.from([0xa3, 0x95, 0x01])]);
}

test("a log shows the missions flown while it was recording", async () => {
    const FlightPlan = createFlightPlanModel();
    const { app, users } = createTestApp({ FlightPlan });
    const pilot = (await registerVerified(app, PILOT)).body;
    const asAdmin = await registerAdmin(app, users);
    const asPilot = (path) => request(app).post(path).set("Authorization", `Bearer ${pilot.token}`);
    const waypoints = [{ lat: 20.78, lng: 86.95 }];
    // The ground station's clock is one hour behind the drone
    const fly = (name, start, end) => asPilot("/api/fleet/plan").send({
        missionId: `mission-${name}`, name, waypoints, status: "completed", droneClockOffsetMs: 3600000,
        startedAt: `2026-12-10T${start}:00.000Z`, completedAt: `2026-12-10T${end}:00.000Z`,
    });
    await fly("first", "08:01", "08:03");
    await fly("second", "08:05", "08:07");
    await fly("later", "09:30", "09:40");

    const missionsIn = async (name, content) => {
        const { log } = (await asPilot("/api/fleet/logs").attach("file", content, name)).body;
        const res = await asAdmin("get", `/api/admin/users/${pilot.user.id}/logs/${log.id}/missions`);
        assert.equal(res.status, 200);
        return { names: res.body.missions.map((mission) => mission.name), timeKnown: res.body.timeKnown, log };
    };
    const tlog = Buffer.concat([tlogRecord("2026-12-10T08:00:00Z"), tlogRecord("2026-12-10T08:10:00Z")]);
    assert.deepEqual((await missionsIn("a.tlog", tlog)).names, ["first", "second"]);

    const bin = await missionsIn("a.bin", binLog("2026-12-10T09:04:00Z", "2026-12-10T09:06:00Z"));
    assert.deepEqual(bin.names, ["second"]);
    assert.equal(bin.log.recordedAt, "2026-12-10T09:04:00.000Z");
    assert.equal(bin.log.durationSeconds, null);

    const between = await missionsIn("b.bin", binLog("2026-12-10T09:08:00Z", "2026-12-10T09:09:00Z"));
    assert.deepEqual([between.names, between.timeKnown], [[], true]);
    assert.equal((await missionsIn("c.bin", Buffer.from("no gps"))).timeKnown, false);
});

test("administrators can replay the flights in a log", async () => {
    const row = (second, armed, lat, height, battery) =>
        `2026-12-10T08:00:0${second}.000Z,TELEMETRY,${armed},${lat},86.95,${height},4.5,${battery}`;
    const csv = [
        "Timestamp,Event,Armed,Latitude_deg,Longitude_deg,AltRel_m,GroundSpeed_mps,BatteryPercent",
        row(0, 0, 20.78, 0, 90), row(1, 1, 20.78, 0, 90), row(2, 1, 20.7801, 12, 88), row(3, 1, 20.7802, 8, 86), row(4, 0, 20.7802, 0, 86),
    ].join("\n");
    let reads = 0;
    let failure = null;
    const { app, users } = createTestApp({
        openDownloadStream: () => {
            reads += 1;
            // Small chunks split lines and numbers
            return failure
                ? new Readable({ read() { this.destroy(failure); } })
                : Readable.from(csv.match(/[^]{1,37}/g).map((part) => Buffer.from(part)));
        },
    });
    const pilot = (await registerVerified(app, PILOT)).body;
    const asAdmin = await registerAdmin(app, users);
    const upload = async (name, content) => (await request(app).post("/api/fleet/logs")
        .set("Authorization", `Bearer ${pilot.token}`).attach("file", Buffer.from(content), name)).body.log.id;
    const flightsOf = (id) => asAdmin("get", `/api/admin/users/${pilot.user.id}/logs/${id}/flights`);

    const id = await upload("a.csv", csv);
    failure = new Error("FileNotFound: file was not found");
    assert.equal((await flightsOf(id)).status, 404);
    failure = null;
    const { flights } = (await flightsOf(id)).body;
    assert.equal(flights.length, 1);
    const { points, ...summary } = flights[0];
    assert.deepEqual(summary, {
        startedAt: "2026-12-10T08:00:01.000Z", durationSeconds: 3, distanceM: 22, maxAltitudeM: 12, maxSpeedMps: 4.5, batteryStart: 90, batteryEnd: 86,
    });
    assert.deepEqual(points[1], [1, 20.7801, 86.95, 12, 4.5, 88]);
    assert.deepEqual((await flightsOf(id)).body.flights, flights);
    assert.equal(reads, 2);

    assert.equal((await flightsOf(await upload("a.ulg", "ulog"))).status, 422);
    const own = await request(app).get(`/api/admin/users/${pilot.user.id}/logs/${id}/flights`).set("Authorization", `Bearer ${pilot.token}`);
    assert.equal(own.status, 403);
});

test("administrators are emailed once for each critical incident", async () => {
    const mails = [];
    let failing = false;
    let settings = {};
    const { app, users } = createTestApp({
        SystemSetting: {
            findOne: () => ({ lean: async () => settings }),
            findOneAndUpdate: async (filter, update) => { settings = { ...settings, ...update.$set }; },
        },
        mailer: {
            sendVerificationCode: async ({ to, code }) => { sentCodes.set(to, code); },
            sendCriticalAlert: async (mail) => {
                mails.push(mail);
                if (failing) throw new Error("offline");
            },
        },
    });
    const pilot = (await registerVerified(app, PILOT)).body;
    const asAdmin = await registerAdmin(app, users);
    const send = async (fields) => {
        await request(app).post("/api/fleet/telemetry").set("Authorization", `Bearer ${pilot.token}`)
            .send({ lat: 20.78, lng: 86.95, battery: 80, ...fields });
        await new Promise((resolve) => { setImmediate(resolve); });
        return mails.length;
    };
    const start = Date.now();
    const atMinute = (minute) => {
        test.mock.restoreAll();
        test.mock.method(Date, "now", () => start + minute * 60000);
    };
    try {
        assert.equal(await send({ battery: 18 }), 0);
        assert.equal(await send({ battery: 10 }), 1);
        assert.deepEqual([mails[0].to, mails[0].pilot, mails[0].position.lat], [users[1].email, "pilot", 20.78]);
        assert.match(mails[0].title, /Low battery \(10%\)/);
        atMinute(9);
        assert.equal(await send({ battery: 9 }), 1);
        atMinute(18);
        assert.equal(await send({ battery: 9 }), 1);
        atMinute(29);
        failing = true;
        assert.equal(await send({ battery: 9 }), 2);
        assert.equal(await send({ battery: 9 }), 2);
        atMinute(31);
        failing = false;
        assert.equal(await send({ battery: 9 }), 3);

        assert.equal((await asAdmin("patch", "/api/admin/settings").send({ emailCriticalAlerts: false })).body.settings.emailCriticalAlerts, false);
        atMinute(50);
        assert.equal(await send({ battery: 9 }), 3);
    } finally {
        test.mock.restoreAll();
    }
});

test("a second disarmed flight controller with the same ID does not end a flight", async () => {
    const start = Date.parse("2026-12-10T08:00:00Z");
    const message = (second, id, payload) => {
        const record = Buffer.alloc(20 + payload.length);
        record.writeBigUInt64BE(BigInt(start + second * 1000) * 1000n);
        record.set([0xfd, payload.length, 0, 0, 0, 1, 1, id], 8);
        payload.copy(record, 18);
        return record;
    };
    const heartbeat = (second, armed) => message(second, 0, Buffer.from([0, 0, 0, 0, 2, 3, armed ? 0x81 : 0x01, 4, 3]));
    const position = (second, lat, lng, height) => {
        const payload = Buffer.alloc(28);
        [0, lat * 1e7, lng * 1e7, 0, height * 1000].forEach((value, index) => payload.writeInt32LE(Math.round(value), index * 4));
        return message(second, 33, payload);
    };
    const records = [];
    for (let second = 0; second < 20; second += 1) {
        const isFlying = second >= 5 && second < 12;
        records.push(heartbeat(second, isFlying), position(second + 0.2, 20.78, 86.95, isFlying ? 10 : 0));
        records.push(heartbeat(second + 0.5, false), position(second + 0.6, 0, 0, -1));
    }
    const flights = await readFlights({ stream: Readable.from([Buffer.concat(records)]), fileFormat: ".tlog" });
    assert.equal(flights.length, 1);
    assert.deepEqual([flights[0].startedAt, flights[0].durationSeconds, flights[0].maxAltitudeM], ["2026-12-10T08:00:05.000Z", 6.5, 10]);
    assert.ok(flights[0].points.every((point) => point[1] === 20.78 && point[3] === 10));
});

test("deleted logs can be restored for 30 days before their files are removed", async () => {
    const { app, users, logs, deletedGridFsIds, DeletedItem } = createTestApp();
    const as = await registerAdmin(app, users);
    const owner = users[0]._id;
    const log = {
        _id: "444444444444444444444441", owner, gridFsId: "gfs-1", originalName: "flight.tlog", size: 10, sha256: "abc",
        recordedAt: new Date("2026-12-08T10:00:00Z"), uploadedAt: new Date("2026-12-08T11:00:00Z"),
    };
    const remove = async () => assert.equal((await as("delete", `/api/admin/users/${owner}/logs/${log._id}`)).status, 200);
    const listed = async () => (await as("get", "/api/admin/deleted-items")).body.items;
    logs.push(log);

    await remove();
    assert.equal(logs.length, 0);
    assert.deepEqual(deletedGridFsIds, []);
    let [item] = await listed();
    assert.equal(item.name, "flight.tlog");
    assert.equal(new Date(item.expiresAt) - new Date(item.deletedAt), 30 * 24 * 60 * 60 * 1000);

    assert.equal((await as("post", `/api/admin/deleted-items/${item.id}/restore`)).status, 200);
    assert.deepEqual(logs, [log]);
    assert.equal((await listed()).length, 0);

    // A file that was uploaded again cannot be restored over the new copy
    await remove();
    logs.push({ ...log, _id: "444444444444444444444442", gridFsId: "gfs-2" });
    [item] = await listed();
    assert.equal((await as("post", `/api/admin/deleted-items/${item.id}/restore`)).status, 409);
    assert.equal((await listed()).length, 1);

    assert.equal(await app.locals.deletedItems.purgeExpired(), 0);
    DeletedItem.items[0].deletedAt = new Date(Date.now() - 31 * 24 * 60 * 60 * 1000);
    assert.equal(await app.locals.deletedItems.purgeExpired(), 1);
    assert.deepEqual(deletedGridFsIds, ["gfs-1"]);

    logs.pop();
    logs.push(log);
    await remove();
    [item] = await listed();
    assert.equal((await as("delete", `/api/admin/deleted-items/${item.id}`)).status, 200);
    assert.deepEqual(deletedGridFsIds, ["gfs-1", "gfs-1"]);
    assert.equal((await as("post", `/api/admin/deleted-items/${item.id}/restore`)).status, 404);
});

test("a log cannot be uploaded again while it is in Deleted Items", async () => {
    const { app, users, logs } = createTestApp();
    const pilot = (await registerVerified(app, PILOT)).body;
    const pilotId = users[0]._id;
    const as = await registerAdmin(app, users);
    const bearer = `Bearer ${pilot.token}`;
    const upload = (name, text) => request(app).post("/api/fleet/logs").set("Authorization", bearer)
        .attach("file", Buffer.from(text), name);
    const list = async () => (await request(app).get("/api/fleet/logs").set("Authorization", bearer)).body;

    assert.equal((await upload("other.tlog", "flight two")).status, 201);
    assert.equal((await upload("flight.tlog", "flight one")).status, 201);
    assert.equal((await as("delete", `/api/admin/users/${pilotId}/logs/${logs[1]._id}`)).status, 200);

    const refused = await upload("renamed.tlog", "flight one");
    assert.equal(refused.status, 409);
    assert.match(refused.body.message, /Deleted Items/);
    assert.equal(logs.length, 1);
    assert.deepEqual((await list()).deletedLogs, [{ originalName: "flight.tlog", size: 10 }]);

    const [item] = (await as("get", "/api/admin/deleted-items")).body.items;
    assert.equal((await as("post", `/api/admin/deleted-items/${item.id}/restore`)).status, 200);
    assert.equal((await upload("flight.tlog", "flight one")).body.duplicate, true);

    const restored = logs.find((log) => log.originalName === "flight.tlog");
    await as("delete", `/api/admin/users/${pilotId}/logs/${restored._id}`);
    const [again] = (await as("get", "/api/admin/deleted-items")).body.items;
    assert.equal((await as("delete", `/api/admin/deleted-items/${again.id}`)).status, 200);
    assert.equal((await upload("flight.tlog", "flight one")).status, 201);
});

test("splash reports are stored once and shown to administrators with their photo", async () => {
    const SplashDetection = createMemoryModel();
    const { app, users } = createTestApp({ SplashDetection });
    const pilot = (await registerVerified(app, PILOT)).body;
    const as = await registerAdmin(app, users);
    const jpeg = Buffer.from("ffd8ffe000", "hex");
    const report = (fields, photo) => {
        const post = request(app).post("/api/fleet/splashes").set("Authorization", `Bearer ${pilot.token}`);
        Object.entries(fields).forEach(([key, value]) => post.field(key, value));
        return photo ? post.attach("photo", photo, "splash.jpg") : post;
    };
    const splash = { detectionId: "splash-1", detectedAt: "2026-12-10T08:00:00.000Z", size: "medium" };
    const located = { ...splash, lat: "20.78", lng: "86.95", distanceM: "142.5", approximate: "true" };

    assert.equal((await report(located, jpeg)).status, 201);
    assert.equal((await report(located, jpeg)).body.duplicate, true);
    assert.equal((await report({ ...splash, detectionId: "splash-2" })).status, 201);
    assert.equal((await report({ ...splash, detectionId: "splash-3", lat: "20.78" })).status, 400);
    assert.equal((await report({ ...located, detectionId: "splash-3", lat: "120" })).status, 400);
    assert.equal((await report({ ...splash, detectionId: "splash-3", size: "huge" })).status, 400);
    assert.equal((await report({ ...splash, detectionId: "splash-3" }, Buffer.from("<svg/>"))).status, 400);

    const { splashes } = (await as("get", "/api/admin/splashes")).body;
    assert.equal(splashes.length, 2);
    const [first, second] = splashes;
    assert.deepEqual([first.lat, first.lng, first.distanceM, first.approximate, first.size], [20.78, 86.95, 142.5, true, "medium"]);
    assert.equal(first.username, PILOT.username);
    assert.equal(second.lat, null);
    assert.equal((await as("get", `/api/admin/splashes/${first.id}/photo`)).headers["content-type"], "image/jpeg");
    assert.equal((await as("get", `/api/admin/splashes/${second.id}/photo`)).status, 404);
    assert.equal((await as("get", "/api/admin/splashes?size=huge")).status, 400);
});

test("reports are exported to Excel and PDF", async () => {
    const { app, users, logs } = createTestApp();
    const as = await registerAdmin(app, users);
    const owner = users[0]._id;
    const recordedAt = new Date("2026-12-08T20:00:00Z");
    logs.push(
        { _id: "555555555555555555555551", owner, originalName: "=1+1 <a>.tlog", fileFormat: ".tlog", durationSeconds: 5400, recordedAt },
        { _id: "555555555555555555555552", owner, originalName: "same.csv", fileFormat: ".csv", durationSeconds: 5400, recordedAt },
    );
    const download = (path) => as("get", `/api/admin/reports/${path}`).buffer(true).parse((res, done) => {
        const chunks = [];
        res.on("data", (chunk) => chunks.push(chunk));
        res.on("end", () => done(null, Buffer.concat(chunks)));
    });
    const sheet = async (path) => {
        const { status, body } = await download(path);
        assert.equal(status, 200);
        return strFromU8(unzipSync(body)["xl/worksheets/sheet1.xml"]);
    };

    // The .csv covers the same flight as the .tlog
    assert.match(await sheet("flight-hours?format=xlsx"), /<v>1\.5<\/v>/);
    assert.match(await sheet("flight-hours?format=xlsx&from=2026-12-09T00:00:00Z"), /<v>0<\/v>/);
    const logSheet = await sheet("logs?format=xlsx&timeZone=Asia/Kolkata");
    assert.match(logSheet, /=1\+1 &lt;a&gt;\.tlog/);
    assert.doesNotMatch(logSheet, /<f>/);
    assert.match(logSheet, /2026-12-09 01:30/);

    const pdf = await download("logs?format=pdf");
    assert.equal(pdf.headers["content-type"], "application/pdf");
    assert.equal(pdf.body.subarray(0, 5).toString(), "%PDF-");

    for (const path of ["logs?format=doc", "unknown?format=pdf", "logs?format=pdf&timeZone=Mars", "logs?format=pdf&from=x"]) {
        assert.equal((await as("get", `/api/admin/reports/${path}`)).status, 400);
    }
    assert.equal((await as("get", `/api/admin/reports/logs?format=pdf&userId=${"9".repeat(24)}`)).status, 404);
});

test("health check follows the database connection", async () => {
    let ready = true;
    const app = createApp({ jwtSecret: JWT_SECRET, isDatabaseReady: () => ready });
    assert.equal((await request(app).get("/api/health")).status, 200);
    ready = false;
    assert.equal((await request(app).get("/api/health")).status, 503);
});

test("sign-in limit counts visitors separately only behind a trusted proxy", async () => {
    const remaining = async (app, forwardedFor) => {
        const { headers } = await request(app).post("/api/auth/login").set("X-Forwarded-For", forwardedFor).send({});
        return Number(/r=(\d+)/.exec(headers.ratelimit)[1]);
    };

    const hosted = createApp({ jwtSecret: JWT_SECRET, trustedProxies: 1 });
    assert.equal(await remaining(hosted, "203.0.113.1"), 19);
    assert.equal(await remaining(hosted, "203.0.113.2"), 19);
    // The part before the proxy's own entry is written by the visitor
    assert.equal(await remaining(hosted, "198.51.100.9, 203.0.113.1"), 18);

    const direct = createApp({ jwtSecret: JWT_SECRET });
    assert.equal(await remaining(direct, "203.0.113.1"), 19);
    assert.equal(await remaining(direct, "203.0.113.2"), 18);
});
