import React, { useEffect } from "react";
import { capitalize, formatBytes, formatDateTime, formatDuration } from "../api";

export default function LogDetailsModal({ log, onClose, onDownload, onDelete }) {
    useEffect(() => {
        if (!log) return undefined;
        const onKeyDown = (e) => {
            if (e.key === "Escape") onClose();
        };
        document.addEventListener("keydown", onKeyDown);
        return () => document.removeEventListener("keydown", onKeyDown);
    }, [log, onClose]);

    if (!log) return null;

    return (
        <div
            className="modal-backdrop"
            role="dialog"
            aria-modal="true"
            aria-labelledby="ld-title"
            onClick={(e) => {
                if (e.target === e.currentTarget) onClose();
            }}
        >
            <div className="modal modal-lg card">
                <div className="logs-modal-header">
                    <div>
                        <div className="eyebrow">FLIGHT LOG DETAILS</div>
                        <h2 id="ld-title">{log.originalName || "Flight Log"}</h2>
                    </div>
                    <button className="button button-ghost button-sm" type="button" onClick={onClose}>
                        Close
                    </button>
                </div>
                <div className="details-grid">
                    <div className="detail-item"><span>Unique log ID</span><code>{log.id || "Unavailable"}</code></div>
                    <div className="detail-item"><span>Associated user</span><strong>{log.username || "Unavailable"}</strong></div>
                    <div className="detail-item"><span>Recorded timestamp</span><strong>{formatDateTime(log.recordedAt || log.uploadedAt)}</strong></div>
                    <div className="detail-item"><span>File format</span><strong>{log.fileFormat || "Unavailable"}</strong></div>
                    <div className="detail-item"><span>File size</span><strong>{formatBytes(log.size)}</strong></div>
                    <div className="detail-item"><span>Recording duration</span><strong>{formatDuration(log.durationSeconds)}</strong></div>
                    <div className="detail-item detail-item-wide"><span>Storage location</span><code>{log.storagePath || "Unavailable"}</code></div>
                    <div className="detail-item"><span>Lifecycle status</span><strong>{capitalize(log.lifecycleStatus || "saved")}</strong></div>
                </div>
                <div className="modal-actions">
                    <button className="button button-secondary" type="button" onClick={onClose}>Close Details</button>
                    <button className="button button-danger" type="button" onClick={() => onDelete(log)}>Delete Log</button>
                    <button className="button button-primary" type="button" onClick={() => onDownload(log)}>Download Log</button>
                </div>
            </div>
        </div>
    );
}
