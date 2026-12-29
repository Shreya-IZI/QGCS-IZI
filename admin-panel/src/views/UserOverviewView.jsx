import React, { useCallback, useEffect, useState } from "react";
import { apiRequest, capitalize, formatDateOnly, formatDateTime } from "../api";

const CERTIFICATION_LABELS = {
    verified: { text: "✓ Certified Pilot", tone: "is-green" },
    pending: { text: "Pending Verification", tone: "is-amber" },
    rejected: { text: "Rejected", tone: "is-red" },
    unverified: { text: "Not Submitted", tone: "" },
};

export default function UserOverviewView({ token, user, tabs, onBack, onConfirm, onOpenTab }) {
    const [details, setDetails] = useState(null);
    const [banner, setBanner] = useState(null);
    const [saving, setSaving] = useState(false);
    const path = `/api/admin/users/${encodeURIComponent(user.id)}`;

    const load = useCallback(async () => {
        try {
            const res = await apiRequest(path, token);
            setDetails(res.user);
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }, [path, token]);

    useEffect(() => {
        load();
    }, [load]);

    async function save(endpoint, status, successText) {
        setSaving(true);
        try {
            await apiRequest(`${path}/${endpoint}`, token, { method: "PATCH", body: JSON.stringify({ status }) });
            setBanner({ tone: "success", text: successText });
            await load();
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        } finally {
            setSaving(false);
        }
    }

    async function handleReject() {
        const ok = await onConfirm({
            title: `Reject ${user.username}'s certification?`,
            description: "The user will be notified to re-submit.",
            confirmLabel: "Reject",
            tone: "danger",
        });
        if (ok) save("certification", "rejected", "Certification rejected.");
    }

    const counts = details && [
        { label: "Flight Hours", value: details.totalFlightHours.toFixed(1), tab: "logs" },
        { label: "Missions", value: details.missionCount, tab: "missions" },
        { label: "Flight Logs", value: details.flightLogCount, tab: "logs" },
        { label: "Drones", value: details.droneCount, tab: "drones" },
        { label: "Open Alerts", value: details.openAlertCount, tab: "alerts" },
    ];
    const certification = CERTIFICATION_LABELS[details?.certificationStatus] || CERTIFICATION_LABELS.unverified;
    const submitted = details?.rpcNumbers.length > 0;

    return (
        <div>
            <div className="page-heading">
                <div>
                    <h1>{user.username}</h1>
                    <p className="muted">{user.email}</p>
                </div>
                <div className="heading-actions">
                    <button className="button button-secondary" type="button" onClick={onBack}>Back to Users</button>
                    <button className="button button-secondary" type="button" onClick={load}>Refresh</button>
                </div>
            </div>

            {tabs}

            {banner && (
                <div className={`banner ${banner.tone}`} role="status" aria-live="polite">
                    <span>{banner.text}</span>
                    <button className="banner-close" type="button" aria-label="Dismiss" onClick={() => setBanner(null)}>×</button>
                </div>
            )}

            {details && (
                <>
                    <div className="summary-grid overview-grid" aria-label="User totals">
                        {counts.map((item) => (
                            <button key={item.label} className="summary-card card" type="button" onClick={() => onOpenTab(item.tab)}>
                                <div className="summary-meta">
                                    <strong className="summary-value">{item.value}</strong>
                                    <span className="summary-label">{item.label}</span>
                                </div>
                            </button>
                        ))}
                    </div>

                    <div className="info-grid">
                        <section className="card info-card">
                            <h3>Account</h3>
                            <div className="details-grid">
                                <div className="detail-item"><span>Role</span><strong>{details.role === "admin" ? "Administrator" : "User"}</strong></div>
                                <div className="detail-item"><span>Status</span><strong>{capitalize(details.status)}</strong></div>
                                <div className="detail-item"><span>Email</span><strong>{details.emailVerified ? "Verified" : "Not verified"}</strong></div>
                                <div className="detail-item"><span>Created</span><strong>{formatDateOnly(details.createdAt)}</strong></div>
                            </div>
                        </section>

                        <section className="card info-card">
                            <h3>Certification</h3>
                            <div className="details-grid">
                                <div className="detail-item"><span>Status</span><strong><span className={`pill-badge ${certification.tone}`}>{certification.text}</span></strong></div>
                                <div className="detail-item"><span>Verified on</span><strong>{details.certificationVerifiedAt ? formatDateTime(details.certificationVerifiedAt) : "—"}</strong></div>
                                <div className="detail-item"><span>RPC</span><strong>{details.rpcNumbers.join(", ") || "—"}</strong></div>
                                <div className="detail-item"><span>Drone UIN</span><strong>{details.uinNumber || "—"}</strong></div>
                            </div>
                            <div className="row-actions overview-actions">
                                {submitted && details.certificationStatus !== "verified" && (
                                    <button className="button button-primary button-sm" type="button" disabled={saving} onClick={() => save("certification", "verified", `${user.username} is now a Certified Pilot.`)}>Verify</button>
                                )}
                                {submitted && details.certificationStatus === "pending" && (
                                    <button className="button button-secondary button-sm" type="button" disabled={saving} onClick={handleReject}>Reject</button>
                                )}
                                {details.editRequestStatus === "pending" && (
                                    <>
                                        <button className="button button-primary button-sm" type="button" disabled={saving} onClick={() => save("certification-edit", "approved", "Edit access approved.")}>Approve Edit</button>
                                        <button className="button button-secondary button-sm" type="button" disabled={saving} onClick={() => save("certification-edit", "denied", "Edit request denied.")}>Deny Edit</button>
                                    </>
                                )}
                            </div>
                        </section>
                    </div>
                </>
            )}
        </div>
    );
}
