import React from "react";
import { capitalize, formatBytes, formatDateTime, formatDuration } from "../api";
import Modal from "./Modal";

export default function LogDetailsModal({ log, onClose, onDownload, onDelete }) {
    if (!log) return null;

    return (
        <Modal label="Flight log details" className="modal modal-lg card" onClose={onClose}>
            <h2 className="modal-title">{log.originalName || "Flight log"}</h2>
            <div className="details-grid">
                <div className="detail-item"><span>Log number</span><code>{log.id || "Unavailable"}</code></div>
                <div className="detail-item"><span>User</span><strong>{log.username || "Unavailable"}</strong></div>
                <div className="detail-item"><span>Recorded</span><strong>{formatDateTime(log.recordedAt || log.uploadedAt)}</strong></div>
                <div className="detail-item"><span>File type</span><strong>{log.fileFormat || "Unavailable"}</strong></div>
                <div className="detail-item"><span>File size</span><strong>{formatBytes(log.size)}</strong></div>
                <div className="detail-item"><span>Duration</span><strong>{formatDuration(log.durationSeconds)}</strong></div>
                <div className="detail-item detail-item-wide"><span>Stored at</span><code>{log.storagePath || "Unavailable"}</code></div>
                <div className="detail-item"><span>Status</span><strong>{capitalize(log.lifecycleStatus || "saved")}</strong></div>
            </div>
            <div className="modal-actions">
                <button className="button button-secondary" type="button" onClick={onClose}>Close</button>
                <button className="button button-danger" type="button" onClick={() => onDelete(log)}>Delete</button>
                <button className="button button-primary" type="button" onClick={() => onDownload(log)}>Download</button>
            </div>
        </Modal>
    );
}
