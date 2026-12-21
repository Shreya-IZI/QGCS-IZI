const assert = require("node:assert/strict");
const { Readable } = require("node:stream");
const test = require("node:test");
const request = require("supertest");

const { createApp } = require("../app");

const JWT_SECRET = "test-secret-that-is-long-enough-for-auth-tests";

function createTestApp() {
    const users = [];
    const logs = [];
    const deletedGridFsIds = [];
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
            const user = users.find((candidate) => filter.$or.some((condition) =>
                Object.entries(condition).every(([key, value]) => candidate[key] === value))) || null;
            return {
                select: async () => user,
                then: (resolve, reject) => Promise.resolve(user).then(resolve, reject),
            };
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
        findOne: async (filter) => logs.find((log) =>
            log._id === filter._id && log.owner === filter.owner) || null,
        deleteMany: async (filter) => {
            const matchingLogs = logs.filter((log) => matchesLogFilter(log, filter));
            for (const log of matchingLogs) {
                logs.splice(logs.indexOf(log), 1);
            }
            return { deletedCount: matchingLogs.length };
        },
    };

    const app = createApp({
        User: TestUser,
        FlightLog,
        Alert: {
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
            openDownloadStream: (id) => Readable.from([Buffer.from(`mock-log-content:${id}`)]),
        },
        jwtSecret: JWT_SECRET,
    });
    return { app, users, logs, deletedGridFsIds };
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

    const registration = await request(app).post("/api/auth/register").send(credentials);
    assert.equal(registration.status, 201);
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
    const firstAccount = await request(app).post("/api/auth/register").send({
        username: "pilotone",
        email: "one@example.com",
        password: "a-strong-password-123",
    });
    const secondAccount = await request(app).post("/api/auth/register").send({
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
    const admin = await request(app).post("/api/auth/register").send({
        username: "adminuser",
        email: "admin@example.com",
        password: "an-admin-password-123",
    });
    const member = await request(app).post("/api/auth/register").send({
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
    const admin = await request(app).post("/api/auth/register").send({
        username: "adminuser",
        email: "admin@example.com",
        password: "an-admin-password-123",
    });
    const member = await request(app).post("/api/auth/register").send({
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
    const admin = await request(app).post("/api/auth/register").send({
        username: "adminuser",
        email: "admin@example.com",
        password: "an-admin-password-123",
    });
    const member = await request(app).post("/api/auth/register").send({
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
    const admin = await request(app).post("/api/auth/register").send({
        username: "adminuser",
        email: "admin@example.com",
        password: "an-admin-password-123",
    });
    const pilot = await request(app).post("/api/auth/register").send({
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
    const admin = await request(app).post("/api/auth/register").send({
        username: "adminuser",
        email: "admin@example.com",
        password: "an-admin-password-123",
    });
    const pilot = await request(app).post("/api/auth/register").send({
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
    assert.ok(deletedGridFsIds.includes("gfs-1"));
    assert.equal(logs.length, 1);
});

test("dashboard, system health, and settings endpoints work for admins", async () => {
    const { app, users } = createTestApp();
    const admin = await request(app).post("/api/auth/register").send({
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
    const admin = await request(app).post("/api/auth/register").send({
        username: "adminuser",
        email: "admin@example.com",
        password: "an-admin-password-123",
    });
    const pilot = await request(app).post("/api/auth/register").send({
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
