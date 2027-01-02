const mongoose = require("mongoose");

// A deleted flight log or mission, kept so that it can be restored. A log's file stays in GridFS.
const deletedItemSchema = new mongoose.Schema({
    kind: {
        type: String,
        enum: ["log", "mission"],
        required: true,
    },
    owner: {
        type: mongoose.Schema.Types.ObjectId,
        ref: "User",
        required: true,
        index: true,
    },
    name: {
        type: String,
        default: "",
        maxlength: 255,
    },
    size: {
        type: Number,
        default: null,
    },
    gridFsId: {
        type: mongoose.Schema.Types.ObjectId,
        default: null,
    },
    deletedBy: {
        type: String,
        default: "",
        maxlength: 64,
    },
    deletedAt: {
        type: Date,
        required: true,
        index: true,
    },
    // The record exactly as it was stored
    document: {
        type: mongoose.Schema.Types.Mixed,
        required: true,
    },
}, { minimize: false });

module.exports = mongoose.model("DeletedItem", deletedItemSchema);
