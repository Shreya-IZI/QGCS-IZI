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
        unique: true,
        index: true,
    },
    name: {
        type: String,
        default: "Saved Mission Plan",
        maxlength: 100,
    },
    waypoints: {
        type: [waypointSchema],
        default: [],
    },
}, {
    timestamps: true,
});

module.exports = mongoose.model("FlightPlan", flightPlanSchema);
