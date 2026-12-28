const mongoose = require("mongoose");

const emailCodeSchema = new mongoose.Schema({
    codeHash: String,
    expiresAt: Date,
    attempts: Number,
    sentAt: Date,
    windowStartedAt: Date,
    sendCount: Number,
}, { _id: false });

const userSchema = new mongoose.Schema({
    username: {
        type: String,
        required: true,
        lowercase: true,
        trim: true,
        minlength: 3,
        maxlength: 32,
        unique: true,
    },
    email: {
        type: String,
        required: true,
        lowercase: true,
        trim: true,
        maxlength: 254,
        unique: true,
    },
    emailVerified: {
        type: Boolean,
    },
    emailVerification: {
        type: emailCodeSchema,
        select: false,
    },
    passwordReset: {
        type: emailCodeSchema,
        select: false,
    },
    // Sessions that started before this time are no longer valid
    passwordChangedAt: {
        type: Date,
    },
    passwordHash: {
        type: String,
        required: true,
        select: false,
    },
    role: {
        type: String,
        enum: ["admin", "user"],
        default: "user",
        required: true,
    },
    status: {
        type: String,
        enum: ["active", "suspended"],
        default: "active",
        required: true,
    },
    rpcNumber: {
        type: String,
        trim: true,
        maxlength: 64,
        default: "",
    },
    rpcNumbers: {
        type: [String],
        default: [],
    },
    uinNumber: {
        type: String,
        trim: true,
        maxlength: 64,
        default: "",
    },
    certificationStatus: {
        type: String,
        enum: ["unverified", "pending", "verified", "rejected"],
        default: "unverified",
    },
    certificationVerifiedAt: {
        type: Date,
        default: null,
    },
    editRequestStatus: {
        type: String,
        enum: ["none", "pending", "approved", "denied"],
        default: "none",
    },
    editRequestedAt: {
        type: Date,
        default: null,
    },
}, {
    timestamps: true,
});

module.exports = mongoose.model("User", userSchema);
