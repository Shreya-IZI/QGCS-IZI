import React, { useCallback, useEffect, useState } from "react";
import { apiRequest, formatBytes, formatDateTime } from "../api";
import Pagination from "../components/Pagination";

const PAGE_SIZE = 25;
const DAY_MS = 24 * 60 * 60 * 1000;
const FILTERS = [
    { id: "all", label: "All" },
    { id: "log", label: "Flight Logs" },
    { id: "mission", label: "Missions" },
];

function daysLeft(expiresAt) {
    const days = Math.max(0, Math.ceil((new Date(expiresAt) - Date.now()) / DAY_MS));
    return days === 1 ? "1 day" : `${days} days`;
}

export default function DeletedItemsView({ token, onConfirm }) {
    const [items, setItems] = useState([]);
    const [kind, setKind] = useState("all");
    const [page, setPage] = useState(1);
    const [total, setTotal] = useState(0);
    const [retentionDays, setRetentionDays] = useState(30);
    const [banner, setBanner] = useState(null);
    const [busyId, setBusyId] = useState("");

    const load = useCallback(async () => {
        const query = new URLSearchParams({ kind, page: String(page), pageSize: String(PAGE_SIZE) });
        try {
            const res = await apiRequest(`/api/admin/deleted-items?${query}`, token);
            setItems(res.items);
            setTotal(res.pagination.total);
            setRetentionDays(res.retentionDays);
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }, [token, kind, page]);

    useEffect(() => {
        load();
    }, [load]);

    async function act(item, path, method, successText) {
        setBusyId(item.id);
        try {
            await apiRequest(`/api/admin/deleted-items/${encodeURIComponent(item.id)}${path}`, token, { method });
            setBanner({ tone: "success", text: successText });
            if (page > 1 && items.length === 1) {
                setPage((p) => p - 1);
            } else {
                await load();
            }
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        } finally {
            setBusyId("");
        }
    }

    async function handlePurge(item) {
        const ok = await onConfirm({
            title: `Permanently delete ${item.name}?`,
            description: "It cannot be restored after this.",
            confirmLabel: "Delete forever",
            tone: "danger",
        });
        if (ok) act(item, "", "DELETE", `Permanently deleted ${item.name}.`);
    }

    return (
        <div>
            <div className="page-heading">
                <div>
                    <h1>Deleted Items</h1>
                    <p className="muted">{`Deleted flight logs and missions are kept for ${retentionDays} days, then removed permanently.`}</p>
                </div>
                <div className="heading-actions">
                    <button className="button button-secondary" type="button" onClick={load}>Refresh</button>
                </div>
            </div>

            <section className="users-panel card">
                <div className="panel-heading">
                    <div className="quick-filters" role="group" aria-label="Deleted item type">
                        {FILTERS.map((filter) => (
                            <button
                                key={filter.id}
                                className={`button button-sm ${kind === filter.id ? "is-selected" : ""}`}
                                type="button"
                                aria-pressed={kind === filter.id}
                                onClick={() => { setKind(filter.id); setPage(1); }}
                            >
                                {filter.label}
                            </button>
                        ))}
                    </div>
                </div>

                {banner && (
                    <div className={`banner ${banner.tone}`} role="status" aria-live="polite">
                        <span>{banner.text}</span>
                        <button className="banner-close" type="button" aria-label="Dismiss" onClick={() => setBanner(null)}>×</button>
                    </div>
                )}

                <div className="table-wrap">
                    <table>
                        <thead>
                            <tr>
                                <th scope="col">Item</th>
                                <th scope="col">Type</th>
                                <th scope="col">User</th>
                                <th scope="col">Size</th>
                                <th scope="col">Deleted</th>
                                <th scope="col">Time Left</th>
                                <th scope="col" className="col-actions">Actions</th>
                            </tr>
                        </thead>
                        <tbody>
                            {items.map((item) => (
                                <tr key={item.id}>
                                    <td><span className="user-name">{item.name}</span></td>
                                    <td>{item.kind === "log" ? "Flight log" : "Mission"}</td>
                                    <td>{item.username}</td>
                                    <td>{item.size === null ? "—" : formatBytes(item.size)}</td>
                                    <td>
                                        <span className="date-cell">{formatDateTime(item.deletedAt)}</span>
                                        <span className="user-email">{`by ${item.deletedBy}`}</span>
                                    </td>
                                    <td>{daysLeft(item.expiresAt)}</td>
                                    <td>
                                        <div className="row-actions">
                                            <button className="button button-primary button-sm" type="button" disabled={busyId !== ""} onClick={() => act(item, "/restore", "POST", `Restored ${item.name}.`)}>Restore</button>
                                            <button className="button button-danger button-sm" type="button" disabled={busyId !== ""} onClick={() => handlePurge(item)}>Delete Forever</button>
                                        </div>
                                    </td>
                                </tr>
                            ))}
                        </tbody>
                    </table>
                    {items.length === 0 && (
                        <div className="empty-state">
                            <p className="empty-title">Nothing here</p>
                            <p className="muted">Deleted flight logs and missions appear here.</p>
                        </div>
                    )}
                </div>
                <Pagination page={page} pageSize={PAGE_SIZE} total={total} onPage={setPage} />
            </section>
        </div>
    );
}
