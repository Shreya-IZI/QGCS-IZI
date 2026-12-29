import React, { useCallback, useEffect, useState } from "react";
import { apiRequest, formatDateTime, missionStatusLabel } from "../api";

const PAGE_SIZE = 25;

export default function MissionManagementView({ token, user, tabs, onBack, onConfirm, onViewOnMap, onSimulateMission }) {
    const [missions, setMissions] = useState([]);
    const [search, setSearch] = useState("");
    const [page, setPage] = useState(1);
    const [total, setTotal] = useState(0);
    const [error, setError] = useState("");
    const pageCount = Math.max(1, Math.ceil(total / PAGE_SIZE));

    const load = useCallback(async () => {
        const query = new URLSearchParams({ search: search.trim(), userId: user.id, page: String(page), pageSize: String(PAGE_SIZE) });
        try {
            const res = await apiRequest(`/api/admin/missions?${query}`, token);
            setMissions(res.missions || []);
            setTotal(res.pagination?.total ?? 0);
            setError("");
        } catch (err) {
            setError(err.message);
        }
    }, [token, search, user.id, page]);

    useEffect(() => {
        load();
    }, [load]);

    async function handleDelete(mission) {
        const ok = await onConfirm({
            title: `Delete ${mission.name}?`,
            description: "It is moved to Deleted Items, where it can be restored for 30 days.",
            confirmLabel: "Delete mission",
            tone: "danger",
        });
        if (!ok) return;
        await apiRequest(`/api/admin/missions/${encodeURIComponent(mission.id)}`, token, { method: "DELETE" });
        if (page > 1 && missions.length === 1) {
            setPage((p) => p - 1);
        } else {
            load();
        }
    }

    return (
        <div>
            <div className="page-heading">
                <div className="heading-title-wrap">
                    <span className="heading-icon" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                            <circle cx="6" cy="19" r="3" />
                            <path d="M9 19h8.5a3.5 3.5 0 0 0 0-7h-11a3.5 3.5 0 0 1 0-7H15" />
                            <circle cx="18" cy="5" r="3" />
                        </svg>
                    </span>
                    <div>
                        <h1>Mission Management</h1>
                        <p className="muted">{`Planned and flown missions for ${user.username} (${user.email}).`}</p>
                    </div>
                </div>
                <div className="heading-actions">
                    <button className="button button-secondary" type="button" onClick={onBack}>Back to Users</button>
                    <button className="button button-secondary" type="button" onClick={load}>Refresh</button>
                </div>
            </div>

            {tabs}

            <section className="users-panel card">
                <form className="records-search" onSubmit={(e) => { e.preventDefault(); load(); }}>
                    <input type="search" maxLength={80} placeholder="Search mission name…" value={search} onChange={(e) => { setSearch(e.target.value); setPage(1); }} />
                    <button className="button button-primary" type="submit">Search</button>
                </form>

                {error && <div className="banner error" role="status"><span>{error}</span></div>}

                <div className="table-wrap">
                    <table>
                        <thead>
                            <tr>
                                <th scope="col">Mission</th>
                                <th scope="col">Status</th>
                                <th scope="col">Waypoints</th>
                                <th scope="col">Date</th>
                                <th scope="col" className="col-actions">Actions</th>
                            </tr>
                        </thead>
                        <tbody>
                            {missions.map((m) => (
                                <tr key={m.id}>
                                    <td>{m.name}</td>
                                    <td>
                                        <span className={`pill ${m.status === "completed" ? "pill-active" : "pill-admin"}`}>
                                            {missionStatusLabel(m.status)}
                                        </span>
                                    </td>
                                    <td>{m.waypointCount} waypoints</td>
                                    <td>{formatDateTime(m.startedAt || m.completedAt || m.updatedAt)}</td>
                                    <td>
                                        <div className="row-actions">
                                            <button className="button button-primary button-sm" type="button" onClick={() => onSimulateMission(m)}>Simulate</button>
                                            <button className="button button-secondary button-sm" type="button" onClick={() => onViewOnMap(m)}>View on Map</button>
                                            <button className="button button-danger button-sm" type="button" onClick={() => handleDelete(m)}>Delete</button>
                                        </div>
                                    </td>
                                </tr>
                            ))}
                        </tbody>
                    </table>
                    {missions.length === 0 && (
                        <div className="empty-state">
                            <p className="empty-title">No missions found</p>
                            <p className="muted">{search.trim() ? "Try a different mission name." : `${user.username} has no planned or flown missions yet.`}</p>
                        </div>
                    )}
                </div>

                <div className="pagination">
                    <div className="pagination-meta">
                        <span className="muted">{`Page: ${page} of ${pageCount} (${total} total)`}</span>
                    </div>
                    <div className="pagination-controls">
                        <button className="button button-secondary button-sm" type="button" disabled={page <= 1} onClick={() => setPage((p) => p - 1)}>Previous</button>
                        <button className="button button-primary button-sm" type="button" disabled={page >= pageCount} onClick={() => setPage((p) => p + 1)}>Next</button>
                    </div>
                </div>
            </section>
        </div>
    );
}
