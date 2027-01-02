import React, { useState } from "react";
import { apiRequest, formatDateTime, missionStatusLabel } from "../api";
import ActionMenu from "../components/ActionMenu";
import Banner from "../components/Banner";
import ListState from "../components/ListState";
import PageHeader from "../components/PageHeader";
import Pagination from "../components/Pagination";
import { useData, useDebounced } from "../hooks";

const PAGE_SIZE = 25;
const STATUS_TONES = { completed: "is-green", in_progress: "is-blue" };

export default function MissionManagementView({ token, user, onConfirm, onViewOnMap, onSimulateMission }) {
    const [search, setSearch] = useState("");
    const [page, setPage] = useState(1);
    const [banner, setBanner] = useState(null);
    const query = new URLSearchParams({ search: useDebounced(search.trim()), userId: user.id, page: String(page), pageSize: String(PAGE_SIZE) });
    const { data, error, loading, reload } = useData(`/api/admin/missions?${query}`, token);
    const missions = data?.missions || [];

    async function handleDelete(mission) {
        const ok = await onConfirm({
            title: `Delete ${mission.name}?`,
            description: "It moves to Deleted Items. You can restore it for 30 days.",
            confirmLabel: "Delete mission",
            tone: "danger",
        });
        if (!ok) return;
        try {
            await apiRequest(`/api/admin/missions/${encodeURIComponent(mission.id)}`, token, { method: "DELETE" });
            setBanner({ tone: "success", text: `${mission.name} was moved to Deleted Items.` });
            if (page > 1 && missions.length === 1) {
                setPage(page - 1);
            } else {
                reload();
            }
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }

    return (
        <div>
            <PageHeader title="Missions" isNested onRefresh={reload} refreshing={loading} />
            <Banner banner={banner} onClose={() => setBanner(null)} />
            <section className="users-panel card">
                <div className="filter-bar">
                    <input type="search" maxLength={80} aria-label="Search missions" placeholder="Search by mission name" value={search} onChange={(e) => { setSearch(e.target.value); setPage(1); }} />
                </div>
                {missions.length > 0 && (
                    <div className="table-wrap">
                        <table>
                            <thead>
                                <tr>
                                    <th scope="col">Mission</th>
                                    <th scope="col">Status</th>
                                    <th scope="col">Waypoints</th>
                                    <th scope="col">Date</th>
                                    <th scope="col" className="col-actions"><span className="visually-hidden">Actions</span></th>
                                </tr>
                            </thead>
                            <tbody>
                                {missions.map((m) => (
                                    <tr key={m.id}>
                                        <td><span className="user-name">{m.name}</span></td>
                                        <td><span className={`pill-badge ${STATUS_TONES[m.status] || ""}`}>{missionStatusLabel(m.status)}</span></td>
                                        <td>{m.waypointCount}</td>
                                        <td>{formatDateTime(m.startedAt || m.completedAt || m.updatedAt)}</td>
                                        <td>
                                            <div className="row-actions">
                                                <button className="button button-secondary button-sm" type="button" aria-label={`Show ${m.name} on the map`} onClick={() => onViewOnMap(m)}>Show on map</button>
                                                <ActionMenu
                                                    label={m.name}
                                                    items={[
                                                        { label: "Simulate this flight", onSelect: () => onSimulateMission(m) },
                                                        { label: "Delete mission", danger: true, onSelect: () => handleDelete(m) },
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
                    isEmpty={missions.length === 0}
                    onRetry={reload}
                    title={search.trim() ? "No missions match" : "No missions yet"}
                    text={search.trim() ? "Try a different name." : `${user.username} has not planned or flown a mission.`}
                />
                <Pagination page={page} pageSize={PAGE_SIZE} total={data?.pagination?.total ?? 0} onPage={setPage} />
            </section>
        </div>
    );
}
