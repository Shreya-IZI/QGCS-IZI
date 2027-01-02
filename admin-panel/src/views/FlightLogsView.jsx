import React, { useEffect, useState } from "react";
import { apiRequest, capitalize, downloadFlightLog, formatBytes, formatDateTime } from "../api";
import ActionMenu from "../components/ActionMenu";
import Banner from "../components/Banner";
import FlightReplay from "../components/FlightReplay";
import ListState from "../components/ListState";
import LogDetailsModal from "../components/LogDetailsModal";
import PageHeader from "../components/PageHeader";
import Pagination from "../components/Pagination";
import { useData, useDebounced } from "../hooks";

const REPLAY_FORMATS = [".tlog", ".csv", ".bin"];
const TYPE_FILTERS = [
    { id: "all", label: "All" },
    { id: "telemetry", label: "From the app" },
    { id: "autopilot", label: "From the drone" },
];

function countLogs(count) {
    return `${count} flight ${count === 1 ? "log" : "logs"}`;
}

export default function FlightLogsView({ token, user, onConfirm, onLogsChanged, onViewMissionOnMap }) {
    const [page, setPage] = useState(1);
    const [pageSize, setPageSize] = useState(25);
    const [search, setSearch] = useState("");
    const [dateFrom, setDateFrom] = useState("");
    const [dateTo, setDateTo] = useState("");
    const [logType, setLogType] = useState("all");
    const [fileFormat, setFileFormat] = useState("all");
    const [lifecycleStatus, setLifecycleStatus] = useState("all");
    const [selectedIds, setSelectedIds] = useState(new Set());
    const [detailLog, setDetailLog] = useState(null);
    const [banner, setBanner] = useState(null);
    const [replay, setReplay] = useState(null);
    const [loadingReplayId, setLoadingReplayId] = useState("");
    const [missionChoices, setMissionChoices] = useState(null);

    const query = new URLSearchParams({
        page: String(page),
        pageSize: String(pageSize),
        search: useDebounced(search.trim()),
        dateFrom,
        dateTo,
        logType,
        fileFormat,
        lifecycleStatus,
    });
    const { data, error, loading, reload } = useData(`/api/admin/users/${encodeURIComponent(user.id)}/logs?${query}`, token);
    const logs = data?.logs || [];
    const isFiltered = [search.trim(), dateFrom, dateTo].some(Boolean) || [logType, fileFormat, lifecycleStatus].some((value) => value !== "all");

    useEffect(() => {
        if (!data) return;
        const visible = new Set(data.logs.map((log) => log.id));
        setSelectedIds((previous) => new Set([...previous].filter((id) => visible.has(id))));
    }, [data]);

    function filterBy(setValue) {
        return (e) => {
            setValue(e.target.value);
            setPage(1);
        };
    }

    async function handleViewMission(log) {
        setMissionChoices(null);
        try {
            const { missions, timeKnown } = await apiRequest(
                `/api/admin/users/${encodeURIComponent(user.id)}/logs/${encodeURIComponent(log.id)}/missions`,
                token,
            );
            if (missions.length === 1) {
                onViewMissionOnMap(missions[0]);
            } else if (missions.length > 1) {
                setBanner(null);
                setMissionChoices({ log, missions });
            } else {
                setBanner({
                    tone: "error",
                    text: timeKnown
                        ? `No mission was flown while ${log.originalName} was recording.`
                        : `${log.originalName} does not say when it was flown, so its mission is not known.`,
                });
            }
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }

    async function handleReplay(log) {
        setLoadingReplayId(log.id);
        setBanner(null);
        try {
            const { flights } = await apiRequest(
                `/api/admin/users/${encodeURIComponent(user.id)}/logs/${encodeURIComponent(log.id)}/flights`,
                token,
            );
            if (flights.length > 0) {
                setReplay({ log, flights });
            } else {
                setBanner({ tone: "error", text: `The drone did not fly while ${log.originalName} was recording.` });
            }
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        } finally {
            setLoadingReplayId("");
        }
    }

    async function handleDownload(log) {
        try {
            await downloadFlightLog(log, token);
            await reload();
            if (detailLog?.id === log.id) {
                setDetailLog((prev) => (prev ? { ...prev, lifecycleStatus: "downloaded" } : null));
            }
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }

    async function handleDeleteSingle(log) {
        const ok = await onConfirm({
            title: `Delete ${log.originalName}?`,
            description: "It moves to Deleted Items. You can restore it for 30 days.",
            confirmLabel: "Delete log",
            tone: "danger",
        });
        if (!ok) return;
        try {
            await apiRequest(`/api/admin/users/${encodeURIComponent(log.userId)}/logs/${encodeURIComponent(log.id)}`, token, {
                method: "DELETE",
            });
            setDetailLog(null);
            if (page > 1 && logs.length === 1) {
                setPage((p) => p - 1);
            } else {
                reload();
            }
            onLogsChanged();
            setBanner({ tone: "success", text: `Moved ${log.originalName} to Deleted Items.` });
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }

    async function handleBulkDownload() {
        const selected = logs.filter((l) => selectedIds.has(l.id));
        try {
            for (const log of selected) {
                await downloadFlightLog(log, token);
            }
            setBanner({ tone: "success", text: `Downloaded ${countLogs(selected.length)}.` });
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
        reload();
    }

    async function handleBulkDelete() {
        const logIds = [...selectedIds];
        if (logIds.length === 0) return;
        const ok = await onConfirm({
            title: `Delete ${countLogs(logIds.length)}?`,
            description: "They move to Deleted Items. You can restore them for 30 days.",
            confirmLabel: "Delete",
            tone: "danger",
        });
        if (!ok) return;
        const endpoint = `/api/admin/users/${encodeURIComponent(user.id)}/logs/bulk-delete`;
        try {
            const res = await apiRequest(endpoint, token, { method: "POST", body: JSON.stringify({ logIds }) });
            setSelectedIds(new Set());
            setBanner({ tone: "success", text: `Moved ${countLogs(res.deletedCount)} to Deleted Items.` });
            if (page > 1 && logIds.length === logs.length) {
                setPage(page - 1);
            } else {
                reload();
            }
            onLogsChanged();
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }

    function resetFilters() {
        setSearch("");
        setDateFrom("");
        setDateTo("");
        setLogType("all");
        setFileFormat("all");
        setLifecycleStatus("all");
        setPage(1);
    }

    function toggleSelected(id) {
        setSelectedIds((previous) => {
            const next = new Set(previous);
            if (!next.delete(id)) next.add(id);
            return next;
        });
    }

    const allSelected = logs.length > 0 && logs.every((log) => selectedIds.has(log.id));
    const stats = data?.stats;

    if (replay) {
        return <FlightReplay log={replay.log} flights={replay.flights} onClose={() => setReplay(null)} />;
    }

    return (
        <div>
            <PageHeader
                title="Flight Logs"
                description={stats ? `${countLogs(stats.totalLogs)}, ${formatBytes(stats.totalStorageBytes)} in total.` : ""}
                isNested
                onRefresh={reload}
                refreshing={loading}
            />
            <Banner banner={banner} onClose={() => setBanner(null)} />

            <section className="users-panel card">
                <div className="filter-bar">
                    <div className="chips" role="group" aria-label="Recorded by">
                        {TYPE_FILTERS.map((item) => (
                            <button key={item.id} className={`chip ${logType === item.id ? "is-selected" : ""}`} type="button" aria-pressed={logType === item.id} onClick={() => { setLogType(item.id); setPage(1); }}>{item.label}</button>
                        ))}
                    </div>
                    <input type="search" maxLength={100} aria-label="Search flight logs" placeholder="Search by file name" value={search} onChange={filterBy(setSearch)} />
                    <label className="date-filter"><span>From</span><input type="date" max={dateTo || undefined} value={dateFrom} onChange={filterBy(setDateFrom)} /></label>
                    <label className="date-filter"><span>To</span><input type="date" min={dateFrom || undefined} value={dateTo} onChange={filterBy(setDateTo)} /></label>
                    <label className="select-wrap">
                        <select aria-label="File type" value={fileFormat} onChange={filterBy(setFileFormat)}>
                            <option value="all">Any file type</option>
                            <option value=".tlog">.tlog</option>
                            <option value=".ulg">.ulg</option>
                            <option value=".bin">.bin</option>
                            <option value=".csv">.csv</option>
                        </select>
                    </label>
                    <label className="select-wrap">
                        <select aria-label="Status" value={lifecycleStatus} onChange={filterBy(setLifecycleStatus)}>
                            <option value="all">Any status</option>
                            <option value="saved">Saved</option>
                            <option value="downloaded">Downloaded</option>
                            <option value="archived">Archived</option>
                        </select>
                    </label>
                    {isFiltered && <button className="button button-ghost" type="button" onClick={resetFilters}>Clear filters</button>}
                </div>

                {selectedIds.size > 0 && (
                    <div className="bulk-bar">
                        <strong>{`${selectedIds.size} selected`}</strong>
                        <div className="bulk-actions">
                            <button className="button button-secondary button-sm" type="button" onClick={handleBulkDownload}>Download</button>
                            <button className="button button-danger button-sm" type="button" onClick={handleBulkDelete}>Delete</button>
                            <button className="button button-ghost button-sm" type="button" onClick={() => setSelectedIds(new Set())}>Cancel</button>
                        </div>
                    </div>
                )}

                {missionChoices && (
                    <div className="mission-choices" role="region" aria-label="Missions in this log">
                        <div className="panel-heading">
                            <strong>{`${missionChoices.missions.length} missions were flown during ${missionChoices.log.originalName}`}</strong>
                            <button className="button button-ghost button-sm" type="button" onClick={() => setMissionChoices(null)}>Close</button>
                        </div>
                        {missionChoices.missions.map((mission) => (
                            <button
                                key={mission.id}
                                className="button button-secondary button-sm"
                                type="button"
                                onClick={() => onViewMissionOnMap(mission)}
                            >
                                {`${mission.name} • ${formatDateTime(mission.startedAt)}`}
                            </button>
                        ))}
                    </div>
                )}

                {logs.length > 0 && (
                    <div className="table-wrap">
                        <table>
                            <thead>
                                <tr>
                                    <th scope="col" className="col-check">
                                        <input type="checkbox" aria-label="Select all logs" checked={allSelected} onChange={() => setSelectedIds(allSelected ? new Set() : new Set(logs.map((log) => log.id)))} />
                                    </th>
                                    <th scope="col">Flight log</th>
                                    <th scope="col">Recorded</th>
                                    <th scope="col">Size</th>
                                    <th scope="col" className="hide-narrow">Status</th>
                                    <th scope="col" className="col-actions"><span className="visually-hidden">Actions</span></th>
                                </tr>
                            </thead>
                            <tbody>
                                {logs.map((log) => (
                                    <tr key={log.id} className={selectedIds.has(log.id) ? "is-selected" : ""}>
                                        <td className="col-check">
                                            <input type="checkbox" aria-label={`Select ${log.originalName}`} checked={selectedIds.has(log.id)} onChange={() => toggleSelected(log.id)} />
                                        </td>
                                        <td>
                                            <button className="link-button" type="button" title="Show details" onClick={() => setDetailLog(log)}>{log.originalName}</button>
                                            <span className="user-email">{log.logType === "autopilot" ? "From the drone" : "From the app"}</span>
                                        </td>
                                        <td>{formatDateTime(log.recordedAt || log.uploadedAt)}</td>
                                        <td className="nowrap">{formatBytes(log.size)}</td>
                                        <td className="hide-narrow">{capitalize(log.lifecycleStatus || "saved")}</td>
                                        <td>
                                            <div className="row-actions">
                                                {REPLAY_FORMATS.includes(log.fileFormat) && (
                                                    <button className="button button-secondary button-sm" type="button" aria-label={`Replay ${log.originalName}`} disabled={loadingReplayId !== ""} onClick={() => handleReplay(log)}>
                                                        {loadingReplayId === log.id ? "Opening…" : "▶ Replay"}
                                                    </button>
                                                )}
                                                <ActionMenu
                                                    label={log.originalName}
                                                    items={[
                                                        { label: "Download", onSelect: () => handleDownload(log) },
                                                        { label: "Show its mission on the map", onSelect: () => handleViewMission(log) },
                                                        { label: "Details", onSelect: () => setDetailLog(log) },
                                                        { label: "Delete log", danger: true, onSelect: () => handleDeleteSingle(log) },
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
                    isEmpty={logs.length === 0}
                    onRetry={reload}
                    title={isFiltered ? "No flight logs match" : "No flight logs yet"}
                    text={isFiltered ? "Try a different search or filter." : `Flight logs appear here after ${user.username} flies while signed in.`}
                />
                <Pagination page={page} pageSize={pageSize} total={data?.pagination?.total ?? 0} onPage={setPage}>
                    <label className="select-wrap page-size-wrap">
                        <select aria-label="Logs per page" value={pageSize} onChange={(e) => { setPageSize(Number(e.target.value)); setPage(1); }}>
                            {[10, 25, 50, 100].map((size) => <option key={size} value={size}>{`${size} per page`}</option>)}
                        </select>
                    </label>
                </Pagination>
            </section>

            <LogDetailsModal
                log={detailLog}
                onClose={() => setDetailLog(null)}
                onDownload={handleDownload}
                onDelete={handleDeleteSingle}
            />
        </div>
    );
}
