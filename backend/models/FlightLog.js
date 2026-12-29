const mongoose = require("mongoose");

const flightLogSchema = new mongoose.Schema({
    owner: {
        type: mongoose.Schema.Types.ObjectId,
        ref: "User",
        required: true,
        index: true,
    },
    gridFsId: {
        type: mongoose.Schema.Types.ObjectId,
        required: true,
        unique: true,
    },
    originalName: {
        type: String,
        required: true,
        maxlength: 255,
    },
    contentType: {
        type: String,
        required: true,
    },
    size: {
        type: Number,
        required: true,
        min: 0,
    },
    sha256: {
        type: String,
    },
    logType: {
        type: String,
        enum: ["telemetry", "autopilot"],
        default: "telemetry",
        index: true,
    },
    fileFormat: {
        type: String,
        enum: [".tlog", ".ulg", ".bin", ".csv"],
        default: ".tlog",
    },
    recordedAt: {
        type: Date,
        default: Date.now,
        index: true,
    },
    durationSeconds: {
        type: Number,
        default: null,
        min: 0,
    },
    // Only for .bin logs, whose duration is not counted because the .tlog covers the same flight
    endedAt: {
        type: Date,
    },
    // Flight paths read from the file the first time an administrator opens them
    flights: {
        type: [mongoose.Schema.Types.Mixed],
        default: undefined,
        select: false,
    },
    // When the pilot was sent this log
    emailedAt: {
        type: Date,
    },
    storagePath: {
        type: String,
        default: "",
        maxlength: 512,
    },
    lifecycleStatus: {
        type: String,
        enum: ["saved", "downloaded", "archived"],
        default: "saved",
    },
}, {
    timestamps: { createdAt: "uploadedAt", updatedAt: false },
});

// The same file is stored once per account
flightLogSchema.index({ owner: 1, sha256: 1 }, {
    unique: true,
    partialFilterExpression: { sha256: { $type: "string" } },
});
flightLogSchema.index({ owner: 1, recordedAt: -1 });
flightLogSchema.index({ owner: 1, logType: 1, recordedAt: -1 });
flightLogSchema.index({ owner: 1, lifecycleStatus: 1, recordedAt: -1 });
flightLogSchema.index({ recordedAt: -1 });

module.exports = mongoose.model("FlightLog", flightLogSchema);
