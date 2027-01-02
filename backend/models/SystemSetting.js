const mongoose = require("mongoose");

const systemSettingSchema = new mongoose.Schema({
    key: {
        type: String,
        required: true,
        unique: true,
        default: "global",
    },
    telemetryStaleSeconds: {
        type: Number,
        default: 120,
        min: 10,
        max: 3600,
    },
    maxLogSizeMb: {
        type: Number,
        default: 500,
        min: 10,
        max: 2048,
    },
    autoArchiveDays: {
        type: Number,
        default: 90,
        min: 1,
        max: 3650,
    },
    alertLowBatteryPercent: {
        type: Number,
        default: 20,
        min: 5,
        max: 50,
    },
    allowRegistration: {
        type: Boolean,
        default: true,
    },
    emailCriticalAlerts: {
        type: Boolean,
        default: true,
    },
    emailFlightLogs: {
        type: Boolean,
        default: true,
    },
}, {
    timestamps: true,
});

module.exports = mongoose.model("SystemSetting", systemSettingSchema);
