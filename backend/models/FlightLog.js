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
    logType: {
        type: String,
        enum: ["telemetry", "autopilot"],
        default: "telemetry",
        index: true,
    },
    fileFormat: {
        type: String,
        enum: [".tlog", ".ulg", ".bin"],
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

flightLogSchema.index({ owner: 1, recordedAt: -1 });
flightLogSchema.index({ owner: 1, logType: 1, recordedAt: -1 });
flightLogSchema.index({ owner: 1, lifecycleStatus: 1, recordedAt: -1 });
flightLogSchema.index({ recordedAt: -1 });

module.exports = mongoose.model("FlightLog", flightLogSchema);
