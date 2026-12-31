require("dotenv").config();

const mongoose = require("mongoose");

const { createApp } = require("./app");
const Alert = require("./models/Alert");
const AuditLog = require("./models/AuditLog");
const DeletedItem = require("./models/DeletedItem");
const Drone = require("./models/Drone");
const Feedback = require("./models/Feedback");
const FlightLog = require("./models/FlightLog");
const FlightPlan = require("./models/FlightPlan");
const SplashDetection = require("./models/SplashDetection");
const SystemSetting = require("./models/SystemSetting");
const User = require("./models/User");
const { createMailer } = require("./services/mailer");
const { archiveOldLogs } = require("./services/systemSettings");

const CLEANUP_INTERVAL_MS = 6 * 60 * 60 * 1000;
const LOG_EMAIL_INTERVAL_MS = 5 * 60 * 1000;

const {
    MONGODB_URI: mongoUri,
    MONGODB_USERNAME: mongoUsername,
    MONGODB_PASSWORD: mongoPassword,
    JWT_SECRET: jwtSecret,
} = process.env;
if (!mongoUri || !/^mongodb(?:\+srv)?:\/\//.test(mongoUri)) {
    throw new Error("Set MONGODB_URI to a MongoDB connection string before starting the API.");
}
if (Boolean(mongoUsername) !== Boolean(mongoPassword)) {
    throw new Error("Set both MONGODB_USERNAME and MONGODB_PASSWORD, or leave both empty.");
}
if (!jwtSecret || jwtSecret.length < 32) {
    throw new Error("Set JWT_SECRET to a random value of at least 32 characters before starting the API.");
}

const port = Number(process.env.PORT || 5001);
if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new Error("PORT must be an integer between 1 and 65535.");
}

const trustedProxies = Number(process.env.TRUSTED_PROXIES || 0);
if (!Number.isInteger(trustedProxies) || trustedProxies < 0) {
    throw new Error("TRUSTED_PROXIES must be the number of proxies in front of the API.");
}

const mailer = createMailer();
if (!mailer) {
    console.warn("SMTP_HOST is not set: new accounts cannot be created until verification email is configured.");
}

async function start() {
    const uri = new URL(mongoUri);
    const hasUriCredentials = Boolean(uri.username || uri.password);
    const mongoOptions = !hasUriCredentials && mongoUsername
        ? { user: mongoUsername, pass: mongoPassword }
        : {};
    await mongoose.connect(mongoUri, mongoOptions);
    // Drop legacy unique owner_1 index on FlightPlan so multiple mission plans per user are preserved
    try {
        const indexes = await FlightPlan.collection.indexes();
        const legacyUniqueOwner = indexes.find((idx) => idx.name === "owner_1" && idx.unique);
        if (legacyUniqueOwner) {
            await FlightPlan.collection.dropIndex("owner_1");
            console.log("Dropped legacy unique owner_1 index on flightplans to enable mission history.");
        }
    } catch {
        // Collection may not exist yet on fresh database; safe to ignore
    }
    const gridFsBucket = new mongoose.mongo.GridFSBucket(mongoose.connection.db, { bucketName: "flightLogs" });
    const app = createApp({
        User,
        FlightLog,
        FlightPlan,
        Drone,
        Feedback,
        Alert,
        AuditLog,
        SystemSetting,
        DeletedItem,
        SplashDetection,
        gridFsBucket,
        jwtSecret,
        mailer,
        trustedProxies,
        isDatabaseReady: () => mongoose.connection.readyState === mongoose.ConnectionStates.connected,
    });
    const runCleanup = () => {
        archiveOldLogs(FlightLog, app.locals.settings)
            .catch((error) => console.error(`Old flight logs could not be archived (${error?.name || "UnknownError"}).`));
        app.locals.deletedItems.purgeExpired()
            .catch((error) => console.error(`Old deleted items could not be removed (${error?.name || "UnknownError"}).`));
    };
    runCleanup();
    setInterval(runCleanup, CLEANUP_INTERVAL_MS).unref();
    app.locals.flightLogEmailer.check();
    setInterval(app.locals.flightLogEmailer.check, LOG_EMAIL_INTERVAL_MS).unref();
    const host = process.env.HOST || "127.0.0.1";
    const server = app.listen(port, host, () => {
        console.log(`IZI Fleet API listening on http://${host}:${port}`);
    });

    const stop = async () => {
        server.close(async () => {
            await mongoose.disconnect();
            process.exit(0);
        });
    };
    process.once("SIGINT", stop);
    process.once("SIGTERM", stop);
}

start().catch(async (error) => {
    console.error("Unable to connect to MongoDB or start the IZI Fleet API. Check the local backend configuration.");
    await mongoose.disconnect();
    process.exitCode = 1;
});
