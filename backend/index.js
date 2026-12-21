require("dotenv").config();

const mongoose = require("mongoose");

const { createApp } = require("./app");
const Alert = require("./models/Alert");
const AuditLog = require("./models/AuditLog");
const Drone = require("./models/Drone");
const Feedback = require("./models/Feedback");
const FlightLog = require("./models/FlightLog");
const FlightPlan = require("./models/FlightPlan");
const SystemSetting = require("./models/SystemSetting");
const User = require("./models/User");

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

async function start() {
    const uri = new URL(mongoUri);
    const hasUriCredentials = Boolean(uri.username || uri.password);
    const mongoOptions = !hasUriCredentials && mongoUsername
        ? { user: mongoUsername, pass: mongoPassword }
        : {};
    await mongoose.connect(mongoUri, mongoOptions);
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
        gridFsBucket,
        jwtSecret,
    });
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
