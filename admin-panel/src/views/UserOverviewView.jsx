import React, { useState } from "react";
import { apiRequest, capitalize, formatDateOnly, formatDateTime } from "../api";
import Banner from "../components/Banner";
import ListState from "../components/ListState";
import { useData } from "../hooks";

export const CERTIFICATION_LABELS = {
    verified: { text: "✓ Certified pilot", tone: "is-green" },
    pending: { text: "Waiting for review", tone: "is-amber" },
    rejected: { text: "Rejected", tone: "is-red" },
    unverified: { text: "Not sent yet", tone: "" },
};

export default function UserOverviewView({ token, user, onConfirm, onOpenTab, onUserChanged }) {
    const path = `/api/admin/users/${encodeURIComponent(user.id)}`;
    const { data, error, loading, reload } = useData(path, token);
    const [banner, setBanner] = useState(null);
    const [saving, setSaving] = useState(false);
    const details = data?.user;

    async function save(endpoint, status, successText) {
        setSaving(true);
        try {
            await apiRequest(`${path}/${endpoint}`, token, { method: "PATCH", body: JSON.stringify({ status }) });
            setBanner({ tone: "success", text: successText });
            onUserChanged();
            await reload();
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        } finally {
            setSaving(false);
        }
    }

    async function handleReject() {
        const ok = await onConfirm({
            title: `Reject ${user.username}'s certificate?`,
            description: "They are asked to send their details again.",
            confirmLabel: "Reject",
            tone: "danger",
        });
        if (ok) save("certification", "rejected", "The certificate was rejected.");
    }

    const verify = () => save("certification", "verified", `${user.username} is now a certified pilot.`);

    const counts = details && [
        { label: "Flight hours", value: details.totalFlightHours.toFixed(1), tab: "logs" },
        { label: "Missions", value: details.missionCount, tab: "missions" },
        { label: "Flight logs", value: details.flightLogCount, tab: "logs" },
        { label: "Drones", value: details.droneCount, tab: "drones" },
        { label: "Open alerts", value: details.openAlertCount, tab: "alerts" },
    ];
    const certification = CERTIFICATION_LABELS[details?.certificationStatus] || CERTIFICATION_LABELS.unverified;
    const submitted = details?.rpcNumbers.length > 0;

    return (
        <div>
            <Banner banner={banner} onClose={() => setBanner(null)} />
            <ListState loading={loading} error={error} isEmpty={!details} onRetry={reload} title="Not found" />

            {details && (
                <>
                    {submitted && details.certificationStatus === "pending" && (
                        <div className="review-box">
                            <div>
                                <strong>Check this pilot certificate</strong>
                                <p className="muted">{`Certificate ${details.rpcNumbers.join(", ")}${details.uinNumber ? `, drone ${details.uinNumber}` : ""}. Approve it if the numbers are right.`}</p>
                            </div>
                            <div className="row-actions">
                                <button className="button button-secondary" type="button" disabled={saving} onClick={handleReject}>Reject</button>
                                <button className="button button-primary" type="button" disabled={saving} onClick={verify}>Approve</button>
                            </div>
                        </div>
                    )}
                    {details.editRequestStatus === "pending" && (
                        <div className="review-box">
                            <div>
                                <strong>Wants to change their certificate details</strong>
                                <p className="muted">If you allow it, you check the new details afterwards.</p>
                            </div>
                            <div className="row-actions">
                                <button className="button button-secondary" type="button" disabled={saving} onClick={() => save("certification-edit", "denied", "The request was declined.")}>Decline</button>
                                <button className="button button-primary" type="button" disabled={saving} onClick={() => save("certification-edit", "approved", `${user.username} can now change their certificate details.`)}>Allow</button>
                            </div>
                        </div>
                    )}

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

                    <div className="info-grid overview-details">
                        <section className="card info-card">
                            <h3>Account</h3>
                            <div className="details-grid">
                                <div className="detail-item"><span>Role</span><strong>{details.role === "admin" ? "Administrator" : "User"}</strong></div>
                                <div className="detail-item"><span>Access</span><strong>{capitalize(details.status)}</strong></div>
                                <div className="detail-item"><span>Email</span><strong>{details.emailVerified ? "Verified" : "Not verified"}</strong></div>
                                <div className="detail-item"><span>Joined</span><strong>{formatDateOnly(details.createdAt)}</strong></div>
                            </div>
                        </section>

                        <section className="card info-card">
                            <div className="panel-heading">
                                <h3>Pilot certificate</h3>
                                {submitted && ["rejected", "unverified"].includes(details.certificationStatus || "unverified") && (
                                    <button className="button button-secondary button-sm" type="button" disabled={saving} onClick={verify}>Approve</button>
                                )}
                            </div>
                            <div className="details-grid">
                                <div className="detail-item"><span>Status</span><strong><span className={`pill-badge ${certification.tone}`}>{certification.text}</span>{details.editRequestStatus === "approved" && <span className="pill-badge">Can edit details</span>}</strong></div>
                                <div className="detail-item"><span>Approved on</span><strong>{details.certificationVerifiedAt ? formatDateTime(details.certificationVerifiedAt) : "—"}</strong></div>
                                <div className="detail-item"><span>Pilot certificate (RPC)</span><strong>{details.rpcNumbers.join(", ") || "—"}</strong></div>
                                <div className="detail-item"><span>Drone number (UIN)</span><strong>{details.uinNumber || "—"}</strong></div>
                            </div>
                        </section>
                    </div>
                </>
            )}
        </div>
    );
}
