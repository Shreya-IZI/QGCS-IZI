import React, { useCallback, useEffect, useState } from "react";
import { apiRequest, capitalize, formatDateTime } from "../api";

export default function AlertsView({ token, users, user = null, tabs = null, onBack, onConfirm, onAlertsChanged }) {
    const [alerts, setAlerts] = useState([]);
    const [search, setSearch] = useState("");
    const [userId, setUserId] = useState(user?.id || "all");
    const [severity, setSeverity] = useState("all");
    const [showCreate, setShowCreate] = useState(false);
    const [banner, setBanner] = useState(null);

    const [caTarget, setCaTarget] = useState(user?.id || "all");
    const [caSeverity, setCaSeverity] = useState("warning");
    const [caCategory, setCaCategory] = useState("announcement");
    const [caTitle, setCaTitle] = useState("");
    const [caMessage, setCaMessage] = useState("");
    const [sending, setSending] = useState(false);

    const load = useCallback(async () => {
        const query = new URLSearchParams({ search: search.trim(), userId, severity });
        try {
            const res = await apiRequest(`/api/admin/alerts?${query}`, token);
            setAlerts(res.alerts || []);
            onAlertsChanged?.();
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }, [token, search, userId, severity, onAlertsChanged]);

    useEffect(() => {
        load();
    }, [load]);

    async function handleCreate(e) {
        e.preventDefault();
        setSending(true);
        try {
            const res = await apiRequest("/api/admin/alerts", token, {
                method: "POST",
                body: JSON.stringify({
                    target: caTarget,
                    severity: caSeverity,
                    category: caCategory,
                    title: caTitle.trim(),
                    message: caMessage.trim(),
                }),
            });
            setShowCreate(false);
            setCaTitle("");
            setCaMessage("");
            setBanner({
                tone: "success",
                text: `Alert sent to ${res.createdCount} user(s). It will appear in their GCS Notifications.`,
            });
            load();
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        } finally {
            setSending(false);
        }
    }

    async function handleDelete(alert) {
        if (onConfirm) {
            const ok = await onConfirm({
                title: `Delete "${alert.title}"?`,
                description: "Remove this alert record.",
                confirmLabel: "Delete alert",
                tone: "danger",
            });
            if (!ok) return;
        }
        try {
            await apiRequest(`/api/admin/alerts/${encodeURIComponent(alert.id)}`, token, { method: "DELETE" });
            setBanner({ tone: "success", text: `Deleted alert "${alert.title}".` });
            load();
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }

    const criticalCount = alerts.filter((a) => a.severity === "critical").length;
    const warningCount = alerts.filter((a) => a.severity === "warning").length;
    const infoCount = alerts.filter((a) => a.severity === "info").length;

    return (
        <div>
            <div className="page-heading">
                <div className="heading-title-wrap">
                    <span className="heading-icon" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                            <path d="M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9" />
                            <path d="M13.73 21a2 2 0 0 1-3.46 0" />
                        </svg>
                    </span>
                    <div>
                        <h1>{user ? "Alerts" : "Alerts & Broadcasts"}</h1>
                        <p className="muted">{user ? `Alerts for ${user.username} (${user.email}).` : "Send broadcast messages and operational alerts directly to operator GCS notifications."}</p>
                    </div>
                </div>
                <div className="heading-actions">
                    {user && <button className="button button-secondary" type="button" onClick={onBack}>Back to Users</button>}
                    <button className="button button-primary" type="button" onClick={() => setShowCreate(true)}>
                        + Send Alert
                    </button>
                    <button className="button button-secondary" type="button" onClick={load}>Refresh</button>
                </div>
            </div>

            {tabs}

            <div className="summary-grid" aria-label="Alert summary">
                <article className="summary-card card">
                    <span className="summary-icon summary-icon-blue" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9"><path d="M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9" /><path d="M13.73 21a2 2 0 0 1-3.46 0" /></svg>
                    </span>
                    <div className="summary-meta"><strong className="summary-value">{alerts.length}</strong><span className="summary-label">Total Alerts</span></div>
                </article>
                <article className="summary-card card">
                    <span className="summary-icon summary-icon-red" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9"><path d="M10.29 3.86L1.82 18a2 2 0 0 0 1.71 3h16.94a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0z" /><line x1="12" y1="9" x2="12" y2="13" /><line x1="12" y1="17" x2="12.01" y2="17" /></svg>
                    </span>
                    <div className="summary-meta"><strong className="summary-value">{criticalCount}</strong><span className="summary-label">Critical</span></div>
                </article>
                <article className="summary-card card">
                    <span className="summary-icon summary-icon-purple" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9"><circle cx="12" cy="12" r="10" /><line x1="12" y1="8" x2="12" y2="12" /><line x1="12" y1="16" x2="12.01" y2="16" /></svg>
                    </span>
                    <div className="summary-meta"><strong className="summary-value">{warningCount}</strong><span className="summary-label">Warnings</span></div>
                </article>
                <article className="summary-card card">
                    <span className="summary-icon summary-icon-green" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9"><path d="M22 11.08V12a10 10 0 1 1-5.93-9.14" /><polyline points="22 4 12 14.01 9 11.01" /></svg>
                    </span>
                    <div className="summary-meta"><strong className="summary-value">{infoCount}</strong><span className="summary-label">Info Notices</span></div>
                </article>
            </div>

            <section className="users-panel card">
                <form className="filters" onSubmit={(e) => { e.preventDefault(); load(); }}>
                    <input type="search" maxLength={80} placeholder="Search alert title, drone, or message…" value={search} onChange={(e) => setSearch(e.target.value)} />
                    {!user && (
                        <label className="select-wrap">
                            <select value={userId} onChange={(e) => setUserId(e.target.value)}>
                                <option value="all">All Users</option>
                                {users.map((u) => <option key={u.id} value={u.id}>{u.username} ({u.email})</option>)}
                            </select>
                        </label>
                    )}
                    <label className="select-wrap">
                        <select value={severity} onChange={(e) => setSeverity(e.target.value)}>
                            <option value="all">All Severities</option>
                            <option value="critical">Critical</option>
                            <option value="warning">Warning</option>
                            <option value="info">Info</option>
                        </select>
                    </label>
                    <button className="button button-primary" type="submit">Search</button>
                </form>

                {banner && (
                    <div className={`banner ${banner.tone || ""}`} role="status" aria-live="polite">
                        <span>{banner.text}</span>
                        <button className="banner-close" type="button" onClick={() => setBanner(null)}>×</button>
                    </div>
                )}

                <div className="table-wrap">
                    <table>
                        <thead>
                            <tr>
                                <th scope="col">Severity</th>
                                <th scope="col">Title &amp; Message</th>
                                <th scope="col">Recipient</th>
                                <th scope="col">Category</th>
                                <th scope="col">Sent</th>
                                <th scope="col" className="col-actions">Actions</th>
                            </tr>
                        </thead>
                        <tbody>
                            {alerts.map((a) => (
                                <tr key={a.id}>
                                    <td><span className={`severity-badge severity-${a.severity}`}>{a.severity}</span></td>
                                    <td>
                                        <span className="user-name">{a.title}</span>
                                        <span className="user-email">{[a.droneName, a.message].filter(Boolean).join(" · ") || "—"}</span>
                                    </td>
                                    <td>{a.username}</td>
                                    <td>{capitalize(a.category || "general")}</td>
                                    <td>{formatDateTime(a.createdAt)}</td>
                                    <td>
                                        <button className="button button-danger button-sm" type="button" onClick={() => handleDelete(a)}>Delete</button>
                                    </td>
                                </tr>
                            ))}
                        </tbody>
                    </table>
                    {alerts.length === 0 && (
                        <div className="empty-state">
                            <p className="empty-title">No alerts found</p>
                            <p className="muted">Click “+ Send Alert” to broadcast a message to all users in QGroundControl.</p>
                        </div>
                    )}
                </div>
            </section>

            {showCreate && (
                <div className="modal-backdrop" role="dialog" aria-modal="true" onClick={(e) => { if (e.target === e.currentTarget) setShowCreate(false); }}>
                    <div className="modal card">
                        <div className="logs-modal-header">
                            <div><div className="eyebrow">GCS BROADCAST</div><h2>Send Alert to Users</h2></div>
                            <button className="button button-ghost button-sm" type="button" onClick={() => setShowCreate(false)}>Close</button>
                        </div>
                        <form className="login-form" onSubmit={handleCreate}>
                            <div className="field-group">
                                <label htmlFor="ca-target">Recipients</label>
                                <select id="ca-target" value={caTarget} onChange={(e) => setCaTarget(e.target.value)} required>
                                    {!user && <option value="all">All Users (Broadcast to GCS)</option>}
                                    {(user ? [user] : users).map((u) => <option key={u.id} value={u.id}>{u.username} ({u.email})</option>)}
                                </select>
                            </div>
                            <div className="field-group">
                                <label htmlFor="ca-severity">Severity</label>
                                <select id="ca-severity" value={caSeverity} onChange={(e) => setCaSeverity(e.target.value)}>
                                    <option value="info">Info</option>
                                    <option value="warning">Warning</option>
                                    <option value="critical">Critical</option>
                                </select>
                            </div>
                            <div className="field-group">
                                <label htmlFor="ca-category">Category</label>
                                <select id="ca-category" value={caCategory} onChange={(e) => setCaCategory(e.target.value)}>
                                    <option value="announcement">General Notice</option>
                                    <option value="airspace">Flight / Airspace</option>
                                    <option value="weather">Weather Advisory</option>
                                    <option value="maintenance">System Maintenance</option>
                                    <option value="telemetry">Battery / Telemetry</option>
                                    <option value="security">Security</option>
                                </select>
                            </div>
                            <div className="field-group">
                                <label htmlFor="ca-title">Alert Title</label>
                                <input id="ca-title" maxLength={140} required placeholder="e.g. Airspace restriction notice" value={caTitle} onChange={(e) => setCaTitle(e.target.value)} />
                            </div>
                            <div className="field-group">
                                <label htmlFor="ca-message">Message</label>
                                <textarea id="ca-message" rows={3} maxLength={500} required placeholder="Write the notification message for operators…" value={caMessage} onChange={(e) => setCaMessage(e.target.value)} />
                            </div>
                            <div className="modal-actions">
                                <button className="button button-secondary" type="button" onClick={() => setShowCreate(false)}>Cancel</button>
                                <button className="button button-primary" type="submit" disabled={sending}>
                                    {sending ? "Sending…" : "Send Alert"}
                                </button>
                            </div>
                        </form>
                    </div>
                </div>
            )}
        </div>
    );
}
