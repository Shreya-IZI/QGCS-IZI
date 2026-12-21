import React, { useCallback, useEffect, useState } from "react";
import { apiRequest, formatDateTime } from "../api";

export default function MissionManagementView({ token, users, onConfirm, onViewOnMap, onSimulateMission }) {
    const [missions, setMissions] = useState([]);
    const [search, setSearch] = useState("");
    const [userId, setUserId] = useState("all");

    const load = useCallback(async () => {
        const query = new URLSearchParams({ search: search.trim(), userId });
        const res = await apiRequest(`/api/admin/missions?${query}`, token);
        setMissions(res.missions || []);
    }, [token, search, userId]);

    useEffect(() => {
        load();
    }, [load]);

    async function handleDelete(mission) {
        const ok = await onConfirm({
            title: `Delete ${mission.name}?`,
            description: `Remove ${mission.username}'s saved mission plan.`,
            confirmLabel: "Delete mission",
            tone: "danger",
        });
        if (!ok) return;
        await apiRequest(`/api/admin/missions/${encodeURIComponent(mission.userId)}`, token, { method: "DELETE" });
        load();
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
                        <p className="muted">Review saved flight plans across every user and inspect them on the map.</p>
                    </div>
                </div>
                <div className="heading-actions">
                    <button className="button button-secondary" type="button" onClick={load}>Refresh</button>
                </div>
            </div>

            <section className="users-panel card">
                <form className="filters-3" onSubmit={(e) => { e.preventDefault(); load(); }}>
                    <input type="search" maxLength={80} placeholder="Search mission name or operator…" value={search} onChange={(e) => setSearch(e.target.value)} />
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
                                <th scope="col">Mission</th>
                                <th scope="col">Operator</th>
                                <th scope="col">Waypoints</th>
                                <th scope="col">Updated</th>
                                <th scope="col" className="col-actions">Actions</th>
                            </tr>
                        </thead>
                        <tbody>
                            {missions.map((m) => (
                                <tr key={m.id}>
                                    <td>{m.name}</td>
                                    <td>
                                        <span className="user-name">{m.username}</span>
                                        <span className="user-email">{m.email}</span>
                                    </td>
                                    <td>{m.waypointCount} waypoints</td>
                                    <td>{formatDateTime(m.updatedAt)}</td>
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
                            <p className="empty-title">No saved mission plans</p>
                            <p className="muted">Saved flight plans from IZIGCS will appear here.</p>
                        </div>
                    )}
                </div>
            </section>
        </div>
    );
}
