import React, { useCallback, useEffect, useState } from "react";
import { apiRequest, formatDateTime } from "../api";

export default function AuditLogsView({ token, users }) {
    const [logs, setLogs] = useState([]);
    const [search, setSearch] = useState("");
    const [userId, setUserId] = useState("all");

    const load = useCallback(async () => {
        const query = new URLSearchParams({ search: search.trim(), userId });
        const res = await apiRequest(`/api/admin/audit-logs?${query}`, token);
        setLogs(res.auditLogs || []);
    }, [token, search, userId]);

    useEffect(() => {
        load();
    }, [load]);

    return (
        <div>
            <div className="page-heading">
                <div className="heading-title-wrap">
                    <span className="heading-icon" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                            <path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z" />
                        </svg>
                    </span>
                    <div>
                        <h1>Audit Logs</h1>
                        <p className="muted">Chronological record of administrator actions across every user account.</p>
                    </div>
                </div>
                <div className="heading-actions">
                    <button className="button button-secondary" type="button" onClick={load}>Refresh</button>
                </div>
            </div>

            <section className="users-panel card">
                <form className="filters-3" onSubmit={(e) => { e.preventDefault(); load(); }}>
                    <input type="search" maxLength={80} placeholder="Search actor, target user, or action…" value={search} onChange={(e) => setSearch(e.target.value)} />
                    <label className="select-wrap">
                        <select value={userId} onChange={(e) => setUserId(e.target.value)}>
                            <option value="all">All Users</option>
                            {users.map((u) => <option key={u.id} value={u.id}>{u.username} ({u.email})</option>)}
                        </select>
                    </label>
                    <button className="button button-primary" type="submit">Search</button>
                </form>

                <div className="table-wrap">
                    <table>
                        <thead>
                            <tr>
                                <th scope="col">Timestamp</th>
                                <th scope="col">Actor</th>
                                <th scope="col">Action</th>
                                <th scope="col">Target User</th>
                                <th scope="col">Details</th>
                            </tr>
                        </thead>
                        <tbody>
                            {logs.map((l) => (
                                <tr key={l.id}>
                                    <td>{formatDateTime(l.createdAt)}</td>
                                    <td>{l.actorUsername}</td>
                                    <td><code className="mono-id">{l.action}</code></td>
                                    <td>{l.targetUsername || "—"}</td>
                                    <td>{l.details || "—"}</td>
                                </tr>
                            ))}
                        </tbody>
                    </table>
                    {logs.length === 0 && (
                        <div className="empty-state">
                            <p className="empty-title">No audit records yet</p>
                            <p className="muted">Administrative changes will be logged here automatically.</p>
                        </div>
                    )}
                </div>
            </section>
        </div>
    );
}
