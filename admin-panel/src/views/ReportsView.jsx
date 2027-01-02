import React, { useState } from "react";
import { downloadFile } from "../api";
import Banner from "../components/Banner";
import PageHeader from "../components/PageHeader";
import SectionIcon from "../components/SectionIcon";

const REPORTS = [
    { id: "flight-hours", icon: "accounts", label: "Flight hours", description: "Hours flown, missions and logs for each pilot." },
    { id: "missions", icon: "missions", label: "Missions", description: "Planned and flown missions with their times." },
    { id: "logs", icon: "logs", label: "Flight logs", description: "Every flight log with its date, duration and size." },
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
            <PageHeader section="reports" title="Reports" description="Choose a report and download it as an Excel or PDF file." />
            <Banner banner={banner} onClose={() => setBanner(null)} />

            <section className="users-panel card">
                <h2>1. Choose a report</h2>
                <div className="choice-grid" role="group" aria-label="Report">
                    {REPORTS.map((report) => (
                        <button key={report.id} className={`choice ${type === report.id ? "is-selected" : ""}`} type="button" aria-pressed={type === report.id} onClick={() => setType(report.id)}>
                            <span className="heading-icon" aria-hidden="true"><SectionIcon id={report.icon} /></span>
                            <strong>{report.label}</strong>
                            <span className="muted">{report.description}</span>
                        </button>
                    ))}
                </div>

                <h2>2. Choose who and when</h2>
                <div className="report-form">
                    <div className="field-group">
                        <label htmlFor="report-user">User</label>
                        <select id="report-user" value={userId} onChange={(e) => setUserId(e.target.value)}>
                            <option value="all">All users</option>
                            {users.map((u) => <option key={u.id} value={u.id}>{`${u.username} (${u.email})`}</option>)}
                        </select>
                    </div>
                    <div className="field-group">
                        <label htmlFor="report-from">From (empty = the beginning)</label>
                        <input id="report-from" type="date" max={to || undefined} value={from} onChange={(e) => setFrom(e.target.value)} />
                    </div>
                    <div className="field-group">
                        <label htmlFor="report-to">To (empty = today)</label>
                        <input id="report-to" type="date" min={from || undefined} value={to} onChange={(e) => setTo(e.target.value)} />
                    </div>
                </div>

                <h2>3. Download</h2>
                <div className="heading-actions report-actions">
                    <button className="button button-primary" type="button" disabled={creating !== ""} onClick={() => handleExport("xlsx")}>
                        {creating === "xlsx" ? "Creating…" : "Download Excel"}
                    </button>
                    <button className="button button-secondary" type="button" disabled={creating !== ""} onClick={() => handleExport("pdf")}>
                        {creating === "pdf" ? "Creating…" : "Download PDF"}
                    </button>
                </div>
            </section>
        </div>
    );
}
