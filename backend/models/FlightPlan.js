const mongoose = require("mongoose");

const waypointSchema = new mongoose.Schema({
    seq: {
        type: Number,
        required: true,
        min: 1,
    },
    lat: {
        type: Number,
        required: true,
        min: -90,
        max: 90,
    },
    lng: {
        type: Number,
        required: true,
        min: -180,
        max: 180,
    },
    alt: {
        type: Number,
        default: 0,
    },
    command: {
        type: String,
        default: "WAYPOINT",
        maxlength: 40,
    },
}, { _id: false });

const flightPlanSchema = new mongoose.Schema({
    owner: {
        type: mongoose.Schema.Types.ObjectId,
        ref: "User",
        required: true,
        index: true,
    },
    name: {
        type: String,
        default: "Saved Mission Plan",
        maxlength: 100,
    },
    status: {
        type: String,
        enum: ["planned", "in_progress", "completed"],
        default: "planned",
    },
    // Set by the app for each flown mission, so that repeated reports update the same record
    missionId: {
        type: String,
        maxlength: 64,
    },
    startedAt: {
        type: Date,
        default: null,
    },
    // Drone GPS time minus the ground station's clock when the mission started
    droneClockOffsetMs: {
        type: Number,
    },
    completedAt: {
        type: Date,
        default: null,
    },
    // Set while the pilot still has to be emailed the logs of this mission
    logsEmailRequestedAt: {
        type: Date,
    },
    logsEmailRetryAt: {
        type: Date,
    },
    waypoints: {
        type: [waypointSchema],
        default: [],
    },
}, {
    timestamps: true,
});

flightPlanSchema.index({ owner: 1, updatedAt: -1 });
flightPlanSchema.index({ logsEmailRequestedAt: 1 }, { sparse: true });
flightPlanSchema.index({ owner: 1, missionId: 1 }, {
    unique: true,
    partialFilterExpression: { missionId: { $type: "string" } },
});

module.exports = mongoose.model("FlightPlan", flightPlanSchema);
