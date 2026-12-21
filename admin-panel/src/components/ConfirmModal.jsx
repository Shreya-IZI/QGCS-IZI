import React, { useEffect } from "react";

export default function ConfirmModal({ modal, onClose }) {
    useEffect(() => {
        if (!modal) return undefined;
        const onKeyDown = (e) => {
            if (e.key === "Escape") onClose(false);
        };
        document.addEventListener("keydown", onKeyDown);
        return () => document.removeEventListener("keydown", onKeyDown);
    }, [modal, onClose]);

    if (!modal) return null;

    const isDanger = modal.tone === "danger";

    return (
        <div
            className="modal-backdrop"
            role="dialog"
            aria-modal="true"
            aria-labelledby="confirm-title"
            aria-describedby="confirm-description"
            onClick={(e) => {
                if (e.target === e.currentTarget) onClose(false);
            }}
        >
            <div className="modal card">
                <div className="modal-header">
                    <span className={`modal-icon ${isDanger ? "is-danger" : "is-warning"}`} aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                            <path d="M10.29 3.86L1.82 18a2 2 0 0 0 1.71 3h16.94a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0z" />
                            <line x1="12" y1="9" x2="12" y2="13" />
                            <line x1="12" y1="17" x2="12.01" y2="17" />
                        </svg>
                    </span>
                    <div>
                        <h2 id="confirm-title">{modal.title}</h2>
                        <p id="confirm-description" className="muted">{modal.description}</p>
                    </div>
                </div>
                <div className="modal-actions">
                    <button className="button button-secondary" type="button" onClick={() => onClose(false)}>
                        Cancel
                    </button>
                    <button
                        className={`button ${isDanger ? "button-danger-solid" : "button-primary"}`}
                        type="button"
                        onClick={() => onClose(true)}
                    >
                        {modal.confirmLabel || "Confirm"}
                    </button>
                </div>
            </div>
        </div>
    );
}
