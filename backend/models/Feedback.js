const mongoose = require("mongoose");

const feedbackSchema = new mongoose.Schema({
    owner: {
        type: mongoose.Schema.Types.ObjectId,
        ref: "User",
        required: true,
        index: true,
    },
    category: {
        type: String,
        enum: ["general", "bug", "feature", "flight"],
        default: "general",
    },
    subject: {
        type: String,
        required: true,
        trim: true,
        maxlength: 140,
    },
    message: {
        type: String,
        required: true,
        trim: true,
        maxlength: 1000,
    },
    status: {
        type: String,
        enum: ["open", "replied", "closed"],
        default: "open",
        index: true,
    },
    adminReply: {
        type: String,
        default: "",
        maxlength: 1000,
    },
    repliedBy: {
        type: String,
        default: "",
        maxlength: 64,
    },
    repliedAt: {
        type: Date,
        default: null,
    },
    userReadReply: {
        type: Boolean,
        default: true,
    },
}, {
    timestamps: true,
});

feedbackSchema.index({ owner: 1, createdAt: -1 });
feedbackSchema.index({ status: 1, createdAt: -1 });

module.exports = mongoose.model("Feedback", feedbackSchema);
