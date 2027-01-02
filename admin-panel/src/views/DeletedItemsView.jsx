import React, { useState } from "react";
import { apiRequest, formatBytes, formatDateTime } from "../api";
import ActionMenu from "../components/ActionMenu";
import Banner from "../components/Banner";
import ListState from "../components/ListState";
import PageHeader from "../components/PageHeader";
import Pagination from "../components/Pagination";
import { useData } from "../hooks";

const PAGE_SIZE = 25;
const DAY_MS = 24 * 60 * 60 * 1000;
const FILTERS = [
    { id: "all", label: "All" },
    { id: "log", label: "Flight logs" },
    { id: "mission", label: "Missions" },
];

function daysLeft(expiresAt) {
    const days = Math.max(0, Math.ceil((new Date(expiresAt) - Date.now()) / DAY_MS));
    return days === 1 ? "1 day" : `${days} days`;
}

export default function DeletedItemsView({ token, onConfirm }) {
    const [kind, setKind] = useState("all");
    const [page, setPage] = useState(1);
    const [banner, setBanner] = useState(null);
    const [busyId, setBusyId] = useState("");
    const query = new URLSearchParams({ kind, page: String(page), pageSize: String(PAGE_SIZE) });
    const { data, error, loading, reload } = useData(`/api/admin/deleted-items?${query}`, token);
    const items = data?.items || [];

    async function act(item, path, method, successText) {
        setBusyId(item.id);
        try {
            await apiRequest(`/api/admin/deleted-items/${encodeURIComponent(item.id)}${path}`, token, { method });
            setBanner({ tone: "success", text: successText });
            if (page > 1 && items.length === 1) {
                setPage((p) => p - 1);
            } else {
                await reload();
            }
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        } finally {
            setBusyId("");
        }
    }

    async function handlePurge(item) {
        const ok = await onConfirm({
            title: `Delete ${item.name} forever?`,
            description: "You cannot restore it after this.",
            confirmLabel: "Delete forever",
            tone: "danger",
        });
        if (ok) act(item, "", "DELETE", `${item.name} was deleted forever.`);
    }

    return (
        <div>
            <PageHeader
                section="deleted"
                title="Deleted Items"
                description={`Deleted flight logs and missions stay here for ${data?.retentionDays ?? 30} days, then they are removed for good.`}
                onRefresh={reload}
                refreshing={loading}
            />
            <Banner banner={banner} onClose={() => setBanner(null)} />

            <section className="users-panel card">
                <div className="filter-bar">
                    <div className="chips" role="group" aria-label="Show">
                        {FILTERS.map((filter) => (
                            <button key={filter.id} className={`chip ${kind === filter.id ? "is-selected" : ""}`} type="button" aria-pressed={kind === filter.id} onClick={() => { setKind(filter.id); setPage(1); }}>{filter.label}</button>
                        ))}
                    </div>
                </div>
                {items.length > 0 && (
                    <div className="table-wrap">
                        <table>
                            <thead>
                                <tr>
                                    <th scope="col">Item</th>
                                    <th scope="col">User</th>
                                    <th scope="col">Deleted</th>
                                    <th scope="col">Removed for good in</th>
                                    <th scope="col" className="col-actions"><span className="visually-hidden">Actions</span></th>
                                </tr>
                            </thead>
                            <tbody>
                                {items.map((item) => (
                                    <tr key={item.id}>
                                        <td>
                                            <span className="user-name">{item.name}</span>
                                            <span className="user-email">{[item.kind === "log" ? "Flight log" : "Mission", item.size !== null && formatBytes(item.size)].filter(Boolean).join(" · ")}</span>
                                        </td>
                                        <td>{item.username}</td>
                                        <td>
                                            {formatDateTime(item.deletedAt)}
                                            <span className="user-email">{`by ${item.deletedBy}`}</span>
                                        </td>
                                        <td>{daysLeft(item.expiresAt)}</td>
                                        <td>
                                            <div className="row-actions">
                                                <button className="button button-secondary button-sm" type="button" aria-label={`Restore ${item.name}`} disabled={busyId !== ""} onClick={() => act(item, "/restore", "POST", `${item.name} was restored.`)}>Restore</button>
                                                <ActionMenu label={item.name} items={[{ label: "Delete forever", danger: true, disabled: busyId !== "", onSelect: () => handlePurge(item) }]} />
                                            </div>
                                        </td>
                                    </tr>
                                ))}
                            </tbody>
                        </table>
                    </div>
                )}
                <ListState loading={loading} error={error} isEmpty={items.length === 0} onRetry={reload} title="Nothing here" text="Flight logs and missions you delete can be restored from here." />
                <Pagination page={page} pageSize={PAGE_SIZE} total={data?.pagination?.total ?? 0} onPage={setPage} />
            </section>
        </div>
    );
}
