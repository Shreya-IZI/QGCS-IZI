const mongoose = require("mongoose");

const splashDetectionSchema = new mongoose.Schema({
    owner: {
        type: mongoose.Schema.Types.ObjectId,
        ref: "User",
        required: true,
    },
    // Set by the app, so that a repeated report is stored once
    detectionId: {
        type: String,
        required: true,
        maxlength: 64,
    },
    detectedAt: {
        type: Date,
        required: true,
    },
    size: {
        type: String,
        enum: ["small", "medium", "large"],
        required: true,
    },
    droneName: {
        type: String,
        default: "",
        maxlength: 80,
    },
    // Null when the location could not be worked out
    lat: {
        type: Number,
        default: null,
        min: -90,
        max: 90,
    },
    lng: {
        type: Number,
        default: null,
        min: -180,
        max: 180,
    },
    approximate: {
        type: Boolean,
        default: false,
    },
    distanceM: {
        type: Number,
        default: null,
        min: 0,
    },
    photoGridFsId: {
        type: mongoose.Schema.Types.ObjectId,
        default: null,
    },
}, {
    timestamps: { createdAt: "uploadedAt", updatedAt: false },
});

splashDetectionSchema.index({ owner: 1, detectionId: 1 }, { unique: true });
splashDetectionSchema.index({ detectedAt: -1 });

module.exports = mongoose.model("SplashDetection", splashDetectionSchema);
