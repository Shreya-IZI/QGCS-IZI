import React, { useState } from "react";
import { apiRequest, capitalize } from "../api";
import ActionMenu from "../components/ActionMenu";
import Banner from "../components/Banner";
import ListState from "../components/ListState";
import Modal from "../components/Modal";
import PageHeader from "../components/PageHeader";
import Pagination from "../components/Pagination";
import UserSelect from "../components/UserSelect";
import { useData, useDebounced } from "../hooks";

const PAGE_SIZE = 25;
const LOW_BATTERY_PERCENT = 20;
const STATUSES = ["flying", "online", "offline", "maintenance"];
const STATUS_TONES = { flying: "is-green", online: "is-blue", maintenance: "is-amber" };
const FIRMWARES = ["PX4", "ArduPilot", "Other"];

function AddDroneForm({ token, users, user, onClose, onAdded }) {
    const [userId, setUserId] = useState(user?.id || "");
    const [name, setName] = useState("");
    const [serialNumber, setSerialNumber] = useState("");
    const [firmware, setFirmware] = useState("PX4");
    const [error, setError] = useState("");
    const [saving, setSaving] = useState(false);

    async function handleSubmit(e) {
        e.preventDefault();
        setSaving(true);
        try {
            await apiRequest("/api/admin/drones", token, {
                method: "POST",
                body: JSON.stringify({ userId, name: name.trim(), serialNumber: serialNumber.trim(), firmware }),
            });
            onAdded(name.trim());
        } catch (err) {
            setError(err.message);
            setSaving(false);
        }
    }

    return (
        <Modal label="Add a drone" onClose={onClose}>
            <h2>Add a drone</h2>
            <form className="login-form" onSubmit={handleSubmit}>
                <div className="field-group">
                    <label htmlFor="rd-name">Drone name</label>
                    <input id="rd-name" required placeholder="For example IZI-Quad-01" value={name} onChange={(e) => setName(e.target.value)} />
                </div>
                <div className="field-group">
                    <label htmlFor="rd-user">Who flies it</label>
                    <select id="rd-user" value={userId} onChange={(e) => setUserId(e.target.value)} disabled={Boolean(user)} required>
                        <option value="" disabled>Choose a user</option>
                        {(user ? [user] : users).map((u) => <option key={u.id} value={u.id}>{`${u.username} (${u.email})`}</option>)}
                    </select>
                </div>
                <div className="field-group">
                    <label htmlFor="rd-serial">Serial number (optional)</label>
                    <input id="rd-serial" placeholder="For example SN-2026-001" value={serialNumber} onChange={(e) => setSerialNumber(e.target.value)} />
                </div>
                <div className="field-group">
                    <label htmlFor="rd-fw">Autopilot software</label>
                    <select id="rd-fw" value={firmware} onChange={(e) => setFirmware(e.target.value)}>
                        {FIRMWARES.map((item) => <option key={item} value={item}>{item}</option>)}
                    </select>
                </div>
                {error && <p className="message error" role="alert">{error}</p>}
                <div className="modal-actions">
                    <button className="button button-secondary" type="button" onClick={onClose}>Cancel</button>
                    <button className="button button-primary" type="submit" disabled={saving}>{saving ? "Adding…" : "Add drone"}</button>
                </div>
            </form>
        </Modal>
    );
}

export default function DroneManagementView({ token, users, user = null, onConfirm }) {
    const [search, setSearch] = useState("");
    const [userId, setUserId] = useState(user?.id || "all");
    const [status, setStatus] = useState("all");
    const [firmware, setFirmware] = useState("all");
    const [page, setPage] = useState(1);
    const [isAdding, setIsAdding] = useState(false);
    const [banner, setBanner] = useState(null);
    const query = new URLSearchParams({ search: useDebounced(search.trim()), userId, status, firmware, page: String(page), pageSize: String(PAGE_SIZE) });
    const { data, error, loading, reload } = useData(`/api/admin/drones?${query}`, token);
    const drones = data?.drones || [];
    const isFiltered = search.trim() !== "" || status !== "all" || firmware !== "all" || (!user && userId !== "all");

    async function change(drone, options, successText) {
        try {
            await apiRequest(`/api/admin/drones/${encodeURIComponent(drone.id)}`, token, options);
            setBanner({ tone: "success", text: successText });
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
        reload();
    }

    async function handleDelete(drone) {
        const ok = await onConfirm({
            title: `Delete ${drone.name}?`,
            description: `It is removed from ${drone.username}'s drones. Flight logs and missions are kept.`,
            confirmLabel: "Delete drone",
            tone: "danger",
        });
        if (ok) change(drone, { method: "DELETE" }, `${drone.name} was deleted.`);
    }

    return (
        <div>
            <PageHeader section="drones" title="Drones" description={user ? "" : "All registered drones and who flies them."} isNested={Boolean(user)} onRefresh={reload} refreshing={loading}>
                <button className="button button-primary" type="button" onClick={() => setIsAdding(true)}>+ Add drone</button>
            </PageHeader>
            <Banner banner={banner} onClose={() => setBanner(null)} />

            <section className="users-panel card">
                <div className="filter-bar">
                    <input type="search" maxLength={80} aria-label="Search drones" placeholder="Search by name, model or number" value={search} onChange={(e) => { setSearch(e.target.value); setPage(1); }} />
                    {!user && <UserSelect users={users} value={userId} onChange={(id) => { setUserId(id); setPage(1); }} />}
                    <label className="select-wrap">
                        <select aria-label="Status" value={status} onChange={(e) => { setStatus(e.target.value); setPage(1); }}>
                            <option value="all">Any status</option>
                            {STATUSES.map((item) => <option key={item} value={item}>{capitalize(item)}</option>)}
                        </select>
                    </label>
                    <label className="select-wrap">
                        <select aria-label="Autopilot software" value={firmware} onChange={(e) => { setFirmware(e.target.value); setPage(1); }}>
                            <option value="all">Any autopilot</option>
                            {FIRMWARES.map((item) => <option key={item} value={item}>{item}</option>)}
                        </select>
                    </label>
                </div>

                {drones.length > 0 && (
                    <div className="table-wrap">
                        <table>
                            <thead>
                                <tr>
                                    <th scope="col">Drone</th>
                                    {!user && <th scope="col">User</th>}
                                    <th scope="col">Status</th>
                                    <th scope="col">Battery</th>
                                    <th scope="col">Number (UIN)</th>
                                    <th scope="col" className="hide-narrow">Autopilot</th>
                                    <th scope="col" className="col-actions"><span className="visually-hidden">Actions</span></th>
                                </tr>
                            </thead>
                            <tbody>
                                {drones.map((d) => (
                                    <tr key={d.id}>
                                        <td>
                                            <span className="user-name">{d.name}</span>
                                            <span className="user-email">{[d.model, d.serialNumber].filter(Boolean).join(" · ")}</span>
                                        </td>
                                        {!user && <td>{d.username}</td>}
                                        <td><span className={`pill-badge ${STATUS_TONES[d.status] || ""}`}>{capitalize(d.status)}</span></td>
                                        <td className={d.batteryPercent !== null && d.batteryPercent <= LOW_BATTERY_PERCENT ? "is-low" : ""}>{d.batteryPercent === null ? "—" : `${Math.round(d.batteryPercent)}%`}</td>
                                        <td>{d.uinNumber || "—"}</td>
                                        <td className="hide-narrow">{d.firmware}</td>
                                        <td>
                                            <div className="row-actions">
                                                <ActionMenu
                                                    label={d.name}
                                                    items={[
                                                        ...STATUSES.filter((item) => item !== d.status).map((item) => ({
                                                            label: `Mark as ${item === "maintenance" ? "in maintenance" : item}`,
                                                            onSelect: () => change(d, { method: "PATCH", body: JSON.stringify({ status: item }) }, `${d.name} is marked as ${item === "maintenance" ? "in maintenance" : item}.`),
                                                        })),
                                                        { label: "Delete drone", danger: true, onSelect: () => handleDelete(d) },
                                                    ]}
                                                />
                                            </div>
                                        </td>
                                    </tr>
                                ))}
                            </tbody>
                        </table>
                    </div>
                )}
                <ListState
                    loading={loading}
                    error={error}
                    isEmpty={drones.length === 0}
                    onRetry={reload}
                    title={isFiltered ? "No drones match" : "No drones yet"}
                    text={isFiltered ? "Try a different search or filter." : "Add one here, or connect a drone in IZI GCS."}
                />
                <Pagination page={page} pageSize={PAGE_SIZE} total={data?.pagination?.total ?? 0} onPage={setPage} />
            </section>

            {isAdding && (
                <AddDroneForm
                    token={token}
                    users={users}
                    user={user}
                    onClose={() => setIsAdding(false)}
                    onAdded={(name) => { setIsAdding(false); setBanner({ tone: "success", text: `${name} was added.` }); reload(); }}
                />
            )}
        </div>
    );
}
