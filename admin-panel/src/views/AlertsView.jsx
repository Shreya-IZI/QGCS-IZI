import React, { useState } from "react";
import { apiRequest, formatDateTime, formatRelative } from "../api";
import ActionMenu from "../components/ActionMenu";
import Banner from "../components/Banner";
import ListState from "../components/ListState";
import Modal from "../components/Modal";
import PageHeader from "../components/PageHeader";
import Pagination from "../components/Pagination";
import UserSelect from "../components/UserSelect";
import { useData, useDebounced } from "../hooks";

const PAGE_SIZE = 25;
const STATUS_FILTERS = [
    { id: "open", label: "Open" },
    { id: "resolved", label: "Resolved" },
    { id: "all", label: "All" },
];
const CATEGORIES = [
    { id: "announcement", label: "General notice" },
    { id: "airspace", label: "Flight or airspace" },
    { id: "weather", label: "Weather" },
    { id: "maintenance", label: "Maintenance" },
    { id: "telemetry", label: "Battery or connection" },
    { id: "security", label: "Security" },
];

function SendAlertForm({ token, users, user, onClose, onSent }) {
    const [target, setTarget] = useState(user?.id || "all");
    const [severity, setSeverity] = useState("info");
    const [category, setCategory] = useState("announcement");
    const [title, setTitle] = useState("");
    const [message, setMessage] = useState("");
    const [error, setError] = useState("");
    const [sending, setSending] = useState(false);

    async function handleSubmit(e) {
        e.preventDefault();
        setSending(true);
        try {
            const res = await apiRequest("/api/admin/alerts", token, {
                method: "POST",
                body: JSON.stringify({ target, severity, category, title: title.trim(), message: message.trim() }),
            });
            onSent(res.createdCount);
        } catch (err) {
            setError(err.message);
            setSending(false);
        }
    }

    return (
        <Modal label="Send an alert" onClose={onClose}>
            <h2>Send an alert</h2>
            <p className="muted">It appears in the notifications of IZI GCS.</p>
            <form className="login-form" onSubmit={handleSubmit}>
                <div className="field-group">
                    <label htmlFor="ca-target">Send to</label>
                    <select id="ca-target" value={target} onChange={(e) => setTarget(e.target.value)} disabled={Boolean(user)} required>
                        {!user && <option value="all">All active users</option>}
                        {(user ? [user] : users).map((u) => <option key={u.id} value={u.id}>{`${u.username} (${u.email})`}</option>)}
                    </select>
                </div>
                <div className="field-row">
                    <div className="field-group">
                        <label htmlFor="ca-severity">Importance</label>
                        <select id="ca-severity" value={severity} onChange={(e) => setSeverity(e.target.value)}>
                            <option value="info">Information</option>
                            <option value="warning">Warning</option>
                            <option value="critical">Critical</option>
                        </select>
                    </div>
                    <div className="field-group">
                        <label htmlFor="ca-category">Topic</label>
                        <select id="ca-category" value={category} onChange={(e) => setCategory(e.target.value)}>
                            {CATEGORIES.map((item) => <option key={item.id} value={item.id}>{item.label}</option>)}
                        </select>
                    </div>
                </div>
                <div className="field-group">
                    <label htmlFor="ca-title">Title</label>
                    <input id="ca-title" data-autofocus maxLength={140} required placeholder="For example: No flying near the harbour today" value={title} onChange={(e) => setTitle(e.target.value)} />
                </div>
                <div className="field-group">
                    <label htmlFor="ca-message">Message</label>
                    <textarea id="ca-message" rows={3} maxLength={500} required value={message} onChange={(e) => setMessage(e.target.value)} />
                </div>
                {error && <p className="message error" role="alert">{error}</p>}
                <div className="modal-actions">
                    <button className="button button-secondary" type="button" onClick={onClose}>Cancel</button>
                    <button className="button button-primary" type="submit" disabled={sending}>{sending ? "Sending…" : "Send alert"}</button>
                </div>
            </form>
        </Modal>
    );
}

export default function AlertsView({ token, users, user = null, onConfirm, onAlertsChanged }) {
    const [search, setSearch] = useState("");
    const [userId, setUserId] = useState(user?.id || "all");
    const [severity, setSeverity] = useState("all");
    const [status, setStatus] = useState("open");
    const [page, setPage] = useState(1);
    const [isSending, setIsSending] = useState(false);
    const [banner, setBanner] = useState(null);
    const query = new URLSearchParams({ search: useDebounced(search.trim()), userId, severity, status, page: String(page), pageSize: String(PAGE_SIZE) });
    const { data, error, loading, reload } = useData(`/api/admin/alerts?${query}`, token);
    const alerts = data?.alerts || [];
    const isFiltered = search.trim() !== "" || severity !== "all" || (!user && userId !== "all");

    async function change(alert, options, successText) {
        try {
            await apiRequest(`/api/admin/alerts/${encodeURIComponent(alert.id)}`, token, options);
            setBanner({ tone: "success", text: successText });
            if (page > 1 && alerts.length === 1) {
                setPage(page - 1);
            } else {
                reload();
            }
            onAlertsChanged();
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }

    const setAlertStatus = (alert, next) => change(
        alert,
        { method: "PATCH", body: JSON.stringify({ status: next }) },
        next === "resolved" ? `"${alert.title}" is resolved.` : `"${alert.title}" is open again.`,
    );

    async function handleDelete(alert) {
        const ok = await onConfirm({
            title: `Delete "${alert.title}"?`,
            description: "The alert is removed for good, also from the pilot's notifications.",
            confirmLabel: "Delete alert",
            tone: "danger",
        });
        if (ok) change(alert, { method: "DELETE" }, `"${alert.title}" was deleted.`);
    }

    return (
        <div>
            <PageHeader
                section="alerts"
                title="Alerts"
                description={user ? "" : "Warnings from flights and notices you send to pilots."}
                isNested={Boolean(user)}
                onRefresh={reload}
                refreshing={loading}
            >
                <button className="button button-primary" type="button" onClick={() => setIsSending(true)}>+ Send alert</button>
            </PageHeader>
            <Banner banner={banner} onClose={() => setBanner(null)} />

            <section className="users-panel card">
                <div className="filter-bar">
                    <div className="chips" role="group" aria-label="Show">
                        {STATUS_FILTERS.map((item) => (
                            <button key={item.id} className={`chip ${status === item.id ? "is-selected" : ""}`} type="button" aria-pressed={status === item.id} onClick={() => { setStatus(item.id); setPage(1); }}>{item.label}</button>
                        ))}
                    </div>
                    <input type="search" maxLength={80} aria-label="Search alerts" placeholder="Search by title, message or drone" value={search} onChange={(e) => { setSearch(e.target.value); setPage(1); }} />
                    {!user && <UserSelect users={users} value={userId} onChange={(id) => { setUserId(id); setPage(1); }} />}
                    <label className="select-wrap">
                        <select aria-label="Importance" value={severity} onChange={(e) => { setSeverity(e.target.value); setPage(1); }}>
                            <option value="all">Any importance</option>
                            <option value="critical">Critical</option>
                            <option value="warning">Warning</option>
                            <option value="info">Information</option>
                        </select>
                    </label>
                </div>
                {status === "open" && <p className="muted hint">Resolving an alert also removes it from the pilot's notifications.</p>}

                <ul className="alert-list">
                    {alerts.map((alert) => (
                        <li key={alert.id} className={`alert-item is-${alert.severity}`}>
                            <div className="alert-text">
                                <div className="alert-title">
                                    <strong>{alert.title}</strong>
                                    <span className={`severity-badge severity-${alert.severity}`}>{alert.severity === "info" ? "Information" : alert.severity}</span>
                                    {status === "all" && alert.status !== "open" && <span className="pill-badge">{alert.status === "resolved" ? "Resolved" : "Seen"}</span>}
                                </div>
                                {alert.message && <p>{alert.message}</p>}
                                <span className="muted" title={formatDateTime(alert.createdAt)}>
                                    {[!user && alert.username, alert.droneName, formatRelative(alert.createdAt)].filter(Boolean).join(" · ")}
                                </span>
                            </div>
                            <div className="row-actions">
                                {alert.status !== "resolved" && (
                                    <button className="button button-secondary button-sm" type="button" aria-label={`Mark ${alert.title} as resolved`} onClick={() => setAlertStatus(alert, "resolved")}>Mark as resolved</button>
                                )}
                                <ActionMenu
                                    label={alert.title}
                                    items={[
                                        alert.status === "resolved" && { label: "Open again", onSelect: () => setAlertStatus(alert, "open") },
                                        { label: "Delete alert", danger: true, onSelect: () => handleDelete(alert) },
                                    ]}
                                />
                            </div>
                        </li>
                    ))}
                </ul>
                <ListState
                    loading={loading}
                    error={error}
                    isEmpty={alerts.length === 0}
                    onRetry={reload}
                    title={isFiltered ? "No alerts match" : status === "open" ? "No open alerts" : "No alerts here"}
                    text={isFiltered ? "Try a different search or filter." : "New alerts appear here when something needs attention."}
                />
                <Pagination page={page} pageSize={PAGE_SIZE} total={data?.pagination?.total ?? 0} onPage={setPage} />
            </section>

            {isSending && (
                <SendAlertForm
                    token={token}
                    users={users}
                    user={user}
                    onClose={() => setIsSending(false)}
                    onSent={(count) => {
                        setIsSending(false);
                        setBanner({ tone: "success", text: `The alert was sent to ${count} ${count === 1 ? "user" : "users"}.` });
                        reload();
                        onAlertsChanged();
                    }}
                />
            )}
        </div>
    );
}
