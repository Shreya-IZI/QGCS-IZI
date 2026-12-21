const mongoose = require("mongoose");

const auditLogSchema = new mongoose.Schema({
    actorId: {
        type: mongoose.Schema.Types.ObjectId,
        ref: "User",
        default: null,
        index: true,
    },
    actorUsername: {
        type: String,
        default: "System",
        maxlength: 64,
    },
    targetUserId: {
        type: mongoose.Schema.Types.ObjectId,
        ref: "User",
        default: null,
        index: true,
    },
    targetUsername: {
        type: String,
        default: "",
        maxlength: 64,
    },
    action: {
        type: String,
        required: true,
        maxlength: 80,
        index: true,
    },
    details: {
        type: String,
        default: "",
        maxlength: 500,
    },
}, {
    timestamps: { createdAt: true, updatedAt: false },
});

auditLogSchema.index({ targetUserId: 1, createdAt: -1 });
auditLogSchema.index({ createdAt: -1 });

module.exports = mongoose.model("AuditLog", auditLogSchema);
