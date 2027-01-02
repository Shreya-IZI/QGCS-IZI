const mongoose = require("mongoose");

const droneSchema = new mongoose.Schema({
    owner: {
        type: mongoose.Schema.Types.ObjectId,
        ref: "User",
        required: true,
        index: true,
    },
    name: {
        type: String,
        required: true,
        trim: true,
        maxlength: 80,
    },
    serialNumber: {
        type: String,
        default: "",
        trim: true,
        maxlength: 80,
    },
    uinNumber: {
        type: String,
        default: "",
        trim: true,
        maxlength: 64,
    },
    model: {
        type: String,
        default: "Multirotor",
        trim: true,
        maxlength: 80,
    },
    firmware: {
        type: String,
        enum: ["PX4", "ArduPilot", "Other"],
        default: "PX4",
    },
    status: {
        type: String,
        enum: ["online", "flying", "offline", "maintenance"],
        default: "offline",
        index: true,
    },
    batteryPercent: {
        type: Number,
        default: null,
        min: 0,
        max: 100,
    },
    lastSeenAt: {
        type: Date,
        default: Date.now,
    },
}, {
    timestamps: true,
});

droneSchema.index({ owner: 1, status: 1 });

module.exports = mongoose.model("Drone", droneSchema);
