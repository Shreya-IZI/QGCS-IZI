import React, { useState } from "react";
import { downloadFile } from "../api";

const REPORTS = [
    { id: "flight-hours", label: "Flight hours", description: "Hours flown, missions and logs for each pilot." },
    { id: "missions", label: "Missions", description: "Planned and flown missions with their times." },
    { id: "logs", label: "Flight logs", description: "Every flight log with its date, duration and size." },
];

export default function ReportsView({ token, users }) {
    const [type, setType] = useState("flight-hours");
    const [userId, setUserId] = useState("all");
    const [from, setFrom] = useState("");
    const [to, setTo] = useState("");
    const [creating, setCreating] = useState("");
    const [banner, setBanner] = useState(null);

    async function handleExport(format) {
        const query = new URLSearchParams({ format, userId, timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone });
        // The chosen days are in the administrator's time zone
        if (from) query.set("from", new Date(`${from}T00:00:00`).toISOString());
        if (to) query.set("to", new Date(`${to}T23:59:59.999`).toISOString());
        setCreating(format);
        setBanner(null);
        try {
            await downloadFile(`/api/admin/reports/${type}?${query}`, token, `${type}.${format}`);
            setBanner({ tone: "success", text: "The report was downloaded." });
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        } finally {
            setCreating("");
        }
    }

    return (
        <div>
            <div className="page-heading">
                <div>
                    <h1>Reports</h1>
                    <p className="muted">Export missions, flight logs and flight hours to Excel or PDF.</p>
                </div>
            </div>

            <section className="users-panel card">
                <div className="quick-filters" role="group" aria-label="Report">
                    {REPORTS.map((report) => (
                        <button
                            key={report.id}
                            className={`button button-sm ${type === report.id ? "is-selected" : ""}`}
                            type="button"
                            aria-pressed={type === report.id}
                            onClick={() => setType(report.id)}
                        >
                            {report.label}
                        </button>
                    ))}
                </div>
                <p className="muted report-description">{REPORTS.find((report) => report.id === type).description}</p>

                <div className="report-form">
                    <div className="field-group">
                        <label htmlFor="report-user">User</label>
                        <select id="report-user" value={userId} onChange={(e) => setUserId(e.target.value)}>
                            <option value="all">All Users</option>
                            {users.map((u) => <option key={u.id} value={u.id}>{u.username} ({u.email})</option>)}
                        </select>
                    </div>
                    <div className="field-group">
                        <label htmlFor="report-from">From (optional)</label>
                        <input id="report-from" type="date" max={to || undefined} value={from} onChange={(e) => setFrom(e.target.value)} />
                    </div>
                    <div className="field-group">
                        <label htmlFor="report-to">To (optional)</label>
                        <input id="report-to" type="date" min={from || undefined} value={to} onChange={(e) => setTo(e.target.value)} />
                    </div>
                </div>

                {banner && <div className={`banner ${banner.tone}`} role="status" aria-live="polite"><span>{banner.text}</span></div>}

                <div className="heading-actions">
                    <button className="button button-primary" type="button" disabled={creating !== ""} onClick={() => handleExport("xlsx")}>
                        {creating === "xlsx" ? "Creating…" : "Export to Excel"}
                    </button>
                    <button className="button button-secondary" type="button" disabled={creating !== ""} onClick={() => handleExport("pdf")}>
                        {creating === "pdf" ? "Creating…" : "Export to PDF"}
                    </button>
                </div>
            </section>
        </div>
    );
}
