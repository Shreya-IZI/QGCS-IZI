import React, { useCallback, useEffect, useState } from "react";
import { apiRequest } from "../api";

export default function DroneManagementView({ token, users, user = null, tabs = null, onBack, onConfirm }) {
    const [drones, setDrones] = useState([]);
    const [search, setSearch] = useState("");
    const [userId, setUserId] = useState(user?.id || "all");
    const [status, setStatus] = useState("all");
    const [firmware, setFirmware] = useState("all");
    const [showRegister, setShowRegister] = useState(false);
    const [formUserId, setFormUserId] = useState(user?.id || "");
    const [formName, setFormName] = useState("");
    const [formSerial, setFormSerial] = useState("");
    const [formFirmware, setFormFirmware] = useState("PX4");

    const load = useCallback(async () => {
        const query = new URLSearchParams({ search: search.trim(), userId, status, firmware });
        const res = await apiRequest(`/api/admin/drones?${query}`, token);
        setDrones(res.drones || []);
    }, [token, search, userId, status, firmware]);

    useEffect(() => {
        load();
    }, [load]);

    useEffect(() => {
        if (!formUserId && users.length > 0) {
            setFormUserId(users[0].id);
        }
    }, [users, formUserId]);

    async function handleRegister(e) {
        e.preventDefault();
        await apiRequest("/api/admin/drones", token, {
            method: "POST",
            body: JSON.stringify({ userId: formUserId, name: formName.trim(), serialNumber: formSerial.trim(), firmware: formFirmware }),
        });
        setShowRegister(false);
        setFormName("");
        setFormSerial("");
        load();
    }

    async function handleDelete(drone) {
        const ok = await onConfirm({
            title: `Delete ${drone.name}?`,
            description: "Remove this drone from the operator's fleet.",
            confirmLabel: "Delete drone",
            tone: "danger",
        });
        if (!ok) return;
        await apiRequest(`/api/admin/drones/${encodeURIComponent(drone.id)}`, token, { method: "DELETE" });
        load();
    }

    return (
        <div>
            <div className="page-heading">
                <div className="heading-title-wrap">
                    <span className="heading-icon" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                            <circle cx="6" cy="6" r="3" /><circle cx="18" cy="6" r="3" />
                            <circle cx="6" cy="18" r="3" /><circle cx="18" cy="18" r="3" />
                            <path d="M8.5 8.5 15.5 15.5M15.5 8.5 8.5 15.5" />
                        </svg>
                    </span>
                    <div>
                        <h1>Drone Management</h1>
                        <p className="muted">{user ? `Drones registered to ${user.username} (${user.email}).` : "Manage registered aircraft, firmware profiles, and status for every operator."}</p>
                    </div>
                </div>
                <div className="heading-actions">
                    {user && <button className="button button-secondary" type="button" onClick={onBack}>Back to Users</button>}
                    <button className="button button-primary" type="button" onClick={() => setShowRegister(true)}>+ Register Drone</button>
                    <button className="button button-secondary" type="button" onClick={load}>Refresh</button>
                </div>
            </div>

            {tabs}

            <section className="users-panel card">
                <form className="filters-5" onSubmit={(e) => { e.preventDefault(); load(); }}>
                    <input type="search" maxLength={80} placeholder="Search drone name, UIN, serial, or model…" value={search} onChange={(e) => setSearch(e.target.value)} />
                    {!user && (
                        <label className="select-wrap">
                            <select value={userId} onChange={(e) => setUserId(e.target.value)}>
                                <option value="all">All Users</option>
                                {users.map((u) => <option key={u.id} value={u.id}>{u.username} ({u.email})</option>)}
                            </select>
                        </label>
                    )}
                    <label className="select-wrap">
                        <select value={status} onChange={(e) => setStatus(e.target.value)}>
                            <option value="all">All Statuses</option>
                            <option value="online">Online</option>
                            <option value="flying">Flying</option>
                            <option value="offline">Offline</option>
                            <option value="maintenance">Maintenance</option>
                        </select>
                    </label>
                    <label className="select-wrap">
                        <select value={firmware} onChange={(e) => setFirmware(e.target.value)}>
                            <option value="all">All Firmware</option>
                            <option value="PX4">PX4</option>
                            <option value="ArduPilot">ArduPilot</option>
                            <option value="Other">Other</option>
                        </select>
                    </label>
                    <button className="button button-primary" type="submit">Search</button>
                </form>

                <div className="table-wrap">
                    <table>
                        <thead>
                            <tr>
                                <th scope="col">Drone</th>
                                <th scope="col">UIN Number</th>
                                <th scope="col">Operator</th>
                                <th scope="col">Firmware</th>
                                <th scope="col">Status</th>
                                <th scope="col">Battery</th>
                                <th scope="col" className="col-actions">Actions</th>
                            </tr>
                        </thead>
                        <tbody>
                            {drones.map((d) => (
                                <tr key={d.id}>
                                    <td>
                                        <span className="user-name">{d.name}</span>
                                        <span className="user-email">{[d.model, d.serialNumber].filter(Boolean).join(" · ") || "—"}</span>
                                    </td>
                                    <td>{d.uinNumber ? <span className="count-pill">{d.uinNumber}</span> : "—"}</td>
                                    <td>{d.username}</td>
                                    <td>{d.firmware}</td>
                                    <td>
                                        <div className={`select-wrap table-select-wrap ${d.status === "online" || d.status === "flying" ? "is-active" : ""}`}>
                                            <select
                                                value={d.status}
                                                onChange={async (e) => {
                                                    await apiRequest(`/api/admin/drones/${encodeURIComponent(d.id)}`, token, {
                                                        method: "PATCH",
                                                        body: JSON.stringify({ status: e.target.value }),
                                                    });
                                                    load();
                                                }}
                                            >
                                                <option value="online">Online</option>
                                                <option value="flying">Flying</option>
                                                <option value="offline">Offline</option>
                                                <option value="maintenance">Maintenance</option>
                                            </select>
                                        </div>
                                    </td>
                                    <td>{d.batteryPercent === null ? "—" : `${Math.round(d.batteryPercent)}%`}</td>
                                    <td>
                                        <button className="button button-danger button-sm" type="button" onClick={() => handleDelete(d)}>Delete</button>
                                    </td>
                                </tr>
                            ))}
                        </tbody>
                    </table>
                    {drones.length === 0 && (
                        <div className="empty-state">
                            <p className="empty-title">No drones registered</p>
                            <p className="muted">Register a drone or stream telemetry from QGroundControl.</p>
                        </div>
                    )}
                </div>
            </section>

            {showRegister && (
                <div className="modal-backdrop" role="dialog" aria-modal="true" onClick={(e) => { if (e.target === e.currentTarget) setShowRegister(false); }}>
                    <div className="modal card">
                        <div className="logs-modal-header">
                            <div><div className="eyebrow">FLEET REGISTRATION</div><h2>Register Drone</h2></div>
                            <button className="button button-ghost button-sm" type="button" onClick={() => setShowRegister(false)}>Close</button>
                        </div>
                        <form className="login-form" onSubmit={handleRegister}>
                            <div className="field-group">
                                <label htmlFor="rd-user">Operator</label>
                                <select id="rd-user" value={formUserId} onChange={(e) => setFormUserId(e.target.value)} required>
                                    {(user ? [user] : users).map((u) => <option key={u.id} value={u.id}>{u.username} ({u.email})</option>)}
                                </select>
                            </div>
                            <div className="field-group">
                                <label htmlFor="rd-name">Drone name</label>
                                <input id="rd-name" required placeholder="IZI-Quad-01" value={formName} onChange={(e) => setFormName(e.target.value)} />
                            </div>
                            <div className="field-group">
                                <label htmlFor="rd-serial">Serial number</label>
                                <input id="rd-serial" placeholder="SN-2026-001" value={formSerial} onChange={(e) => setFormSerial(e.target.value)} />
                            </div>
                            <div className="field-group">
                                <label htmlFor="rd-fw">Firmware</label>
                                <select id="rd-fw" value={formFirmware} onChange={(e) => setFormFirmware(e.target.value)}>
                                    <option value="PX4">PX4</option>
                                    <option value="ArduPilot">ArduPilot</option>
                                    <option value="Other">Other</option>
                                </select>
                            </div>
                            <div className="modal-actions">
                                <button className="button button-secondary" type="button" onClick={() => setShowRegister(false)}>Cancel</button>
                                <button className="button button-primary" type="submit">Register</button>
                            </div>
                        </form>
                    </div>
                </div>
            )}
        </div>
    );
}
