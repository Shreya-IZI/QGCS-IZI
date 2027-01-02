const mongoose = require("mongoose");

const alertSchema = new mongoose.Schema({
    owner: {
        type: mongoose.Schema.Types.ObjectId,
        ref: "User",
        default: null,
        index: true,
    },
    droneName: {
        type: String,
        default: "",
        maxlength: 80,
    },
    severity: {
        type: String,
        enum: ["critical", "warning", "info"],
        default: "warning",
        index: true,
    },
    category: {
        type: String,
        default: "telemetry",
        maxlength: 40,
    },
    title: {
        type: String,
        required: true,
        maxlength: 140,
    },
    message: {
        type: String,
        default: "",
        maxlength: 500,
    },
    status: {
        type: String,
        enum: ["open", "acknowledged", "resolved"],
        default: "open",
        index: true,
    },
    acknowledgedBy: {
        type: String,
        default: "",
        maxlength: 64,
    },
}, {
    timestamps: true,
});

alertSchema.index({ owner: 1, status: 1, createdAt: -1 });
alertSchema.index({ status: 1, severity: 1, createdAt: -1 });

module.exports = mongoose.model("Alert", alertSchema);
