require("dotenv").config();

const mongoose = require("mongoose");

const User = require("../models/User");

async function promoteAdmin() {
    const email = typeof process.argv[2] === "string" ? process.argv[2].trim().toLowerCase() : "";
    if (!email) {
        console.error("Usage: npm run admin:promote -- <existing-account-email>");
        process.exitCode = 1;
        return;
    }

    const mongoUri = process.env.MONGODB_URI;
    const mongoUsername = process.env.MONGODB_USERNAME;
    const mongoPassword = process.env.MONGODB_PASSWORD;
    if (!mongoUri || !/^mongodb(?:\+srv)?:\/\//.test(mongoUri)
        || Boolean(mongoUsername) !== Boolean(mongoPassword)) {
        console.error("Set a valid MongoDB URI and either both or neither of the separate MongoDB credentials.");
        process.exitCode = 1;
        return;
    }

    try {
        const uri = new URL(mongoUri);
        const hasUriCredentials = Boolean(uri.username || uri.password);
        const mongoOptions = !hasUriCredentials && mongoUsername
            ? { user: mongoUsername, pass: mongoPassword }
            : {};
        await mongoose.connect(mongoUri, mongoOptions);

        const user = await User.findOne({ email });
        if (!user) {
            console.error("Account not found. Register the account before promoting it.");
            process.exitCode = 1;
            return;
        }
        if (user.status === "suspended") {
            console.error("The account is suspended. Reactivate it before promoting it.");
            process.exitCode = 1;
            return;
        }

        user.role = "admin";
        await user.save();
        console.log(`Administrator access enabled for ${user.email}.`);
    } catch (error) {
        const errorType = error instanceof Error ? error.name : "UnknownError";
        console.error(`Admin promotion failed (${errorType}). Check the MongoDB connection and try again.`);
        process.exitCode = 1;
    } finally {
        await mongoose.disconnect();
    }
}

promoteAdmin();
