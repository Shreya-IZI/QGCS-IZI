import React, { useCallback, useEffect, useState } from "react";
import { apiRequest, capitalize, downloadFlightLog, formatBytes, formatDateOnly, formatDateTime } from "../api";
import FlightReplay from "../components/FlightReplay";
import LogDetailsModal from "../components/LogDetailsModal";

const REPLAY_FORMATS = [".tlog", ".csv", ".bin"];

export default function FlightLogsView({ token, user, tabs = null, backLabel, onBack, onConfirm, onLogsChanged, onViewMissionOnMap }) {
    const [logs, setLogs] = useState([]);
    const [userInfo, setUserInfo] = useState(user);
    const [stats, setStats] = useState({ totalLogs: 0, telemetryLogs: 0, autopilotLogs: 0, totalStorageBytes: 0 });
    const [page, setPage] = useState(1);
    const [pageSize, setPageSize] = useState(25);
    const [total, setTotal] = useState(0);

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

    const pageCount = Math.ceil(total / pageSize);

    const load = useCallback(async () => {
        if (!user?.id) return;
        const query = new URLSearchParams({
            page: String(page),
            pageSize: String(pageSize),
            search: search.trim(),
            dateFrom,
            dateTo,
            logType,
            fileFormat,
            lifecycleStatus,
        });
        const endpoint = `/api/admin/users/${encodeURIComponent(user.id)}/logs?${query}`;
        try {
            const res = await apiRequest(endpoint, token);
            const nextLogs = res.logs || [];
            setLogs(nextLogs);
            setTotal(res.pagination?.total ?? 0);
            if (res.user && res.stats) {
                setUserInfo(res.user);
                setStats(res.stats);
            }
            const visibleSet = new Set(nextLogs.map((l) => l.id));
            setSelectedIds((prev) => new Set([...prev].filter((id) => visibleSet.has(id))));
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }, [token, user, page, pageSize, search, dateFrom, dateTo, logType, fileFormat, lifecycleStatus]);

    useEffect(() => {
        setPage(1);
        setSelectedIds(new Set());
        setReplay(null);
    }, [user?.id]);

    useEffect(() => {
        load();
    }, [load]);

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
            await load();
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
            description: "This permanently deletes the flight log file from storage. This action cannot be undone.",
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
                load();
            }
            onLogsChanged?.();
            setBanner({ tone: "success", text: `Deleted ${log.originalName}.` });
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }

    async function handleBulkDownload() {
        const selected = logs.filter((l) => selectedIds.has(l.id));
        for (const log of selected) {
            await downloadFlightLog(log, token);
        }
        await load();
        setBanner({ tone: "success", text: `Downloaded ${selected.length} flight log(s).` });
    }

    async function handleBulkDelete() {
        const logIds = [...selectedIds];
        if (logIds.length === 0) return;
        const ok = await onConfirm({
            title: `Delete ${logIds.length} selected log(s)?`,
            description: "Selected flight log files will be permanently removed from storage. This cannot be undone.",
            confirmLabel: "Delete selected",
            tone: "danger",
        });
        if (!ok) return;
        const endpoint = `/api/admin/users/${encodeURIComponent(user.id)}/logs/bulk-delete`;
        const res = await apiRequest(endpoint, token, { method: "POST", body: JSON.stringify({ logIds }) });
        setSelectedIds(new Set());
        load();
        onLogsChanged?.();
        setBanner({ tone: "success", text: `Deleted ${res.deletedCount} flight log(s).` });
    }

    function resetFilters() {
        setSearch("");
        setDateFrom("");
        setDateTo("");
        setLogType("all");
        setFileFormat("all");
        setLifecycleStatus("all");
        setPage(1);
        setSelectedIds(new Set());
    }

    const allSelected = logs.length > 0 && logs.every((l) => selectedIds.has(l.id));

    if (replay) {
        return <FlightReplay log={replay.log} flights={replay.flights} onClose={() => setReplay(null)} />;
    }

    return (
        <div>
            <div className="page-heading">
                <div className="heading-title-wrap">
                    <span className="heading-icon" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                            <path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z" />
                            <polyline points="14 2 14 8 20 8" />
                        </svg>
                    </span>
                    <div>
                        <h1>Flight Logs</h1>
                        <p className="muted">
                            Inspect, filter, download, and manage flight log records for this operator.
                        </p>
                    </div>
                </div>
                <div className="heading-actions">
                    <button className="button button-secondary" type="button" onClick={onBack}>{backLabel}</button>
                    <button className="button button-secondary" type="button" onClick={load}>Refresh</button>
                </div>
            </div>

            {tabs}

            {userInfo && (
                <>
                    <section className="card user-info-card" aria-label="User information">
                        <div className="user-info-grid">
                            <div className="user-info-item"><span>Username</span><strong>{userInfo.username}</strong></div>
                            <div className="user-info-item"><span>Email address</span><strong>{userInfo.email}</strong></div>
                            <div className="user-info-item"><span>Account role</span><strong>{userInfo.role === "admin" ? "Administrator" : "User"}</strong></div>
                            <div className="user-info-item"><span>Account status</span><strong>{capitalize(userInfo.status)}</strong></div>
                            <div className="user-info-item"><span>Account created</span><strong>{formatDateOnly(userInfo.createdAt)}</strong></div>
                        </div>
                    </section>

                    <div className="summary-grid" aria-label="Flight log statistics">
                        <article className="summary-card card">
                            <span className="summary-icon summary-icon-blue" aria-hidden="true">
                                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z" /><polyline points="14 2 14 8 20 8" /></svg>
                            </span>
                            <div className="summary-meta"><strong className="summary-value">{stats.totalLogs}</strong><span className="summary-label">Total Logs</span></div>
                        </article>
                        <article className="summary-card card">
                            <span className="summary-icon summary-icon-green" aria-hidden="true">
                                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9"><polyline points="22 12 18 12 15 21 9 3 6 12 2 12" /></svg>
                            </span>
                            <div className="summary-meta"><strong className="summary-value">{stats.telemetryLogs}</strong><span className="summary-label">Telemetry Logs</span></div>
                        </article>
                        <article className="summary-card card">
                            <span className="summary-icon summary-icon-purple" aria-hidden="true">
                                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9"><rect x="4" y="4" width="16" height="16" rx="2" /><rect x="9" y="9" width="6" height="6" /></svg>
                            </span>
                            <div className="summary-meta"><strong className="summary-value">{stats.autopilotLogs}</strong><span className="summary-label">Autopilot Logs</span></div>
                        </article>
                        <article className="summary-card card">
                            <span className="summary-icon summary-icon-blue" aria-hidden="true">
                                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9"><ellipse cx="12" cy="5" rx="9" ry="3" /><path d="M21 12c0 1.66-4 3-9 3s-9-1.34-9-3" /><path d="M3 5v14c0 1.66 4 3 9 3s9-1.34 9-3V5" /></svg>
                            </span>
                            <div className="summary-meta"><strong className="summary-value">{formatBytes(stats.totalStorageBytes)}</strong><span className="summary-label">Total Storage Used</span></div>
                        </article>
                    </div>
                </>
            )}

            <section className="users-panel card">
                <div className="panel-heading">
                    <div className="quick-filters" role="group" aria-label="Quick log filters">
                        {[
                            { val: "all", label: "All Logs" },
                            { val: "telemetry", label: "Telemetry Only" },
                            { val: "autopilot", label: "Autopilot Only" },
                        ].map((q) => (
                            <button
                                key={q.val}
                                className={`button button-sm ${logType === q.val ? "is-selected" : ""}`}
                                type="button"
                                onClick={() => { setLogType(q.val); setPage(1); }}
                            >
                                {q.label}
                            </button>
                        ))}
                    </div>
                    <button className="button button-ghost button-sm" type="button" onClick={resetFilters}>Reset Filters</button>
                </div>

                <form className="logs-filters" onSubmit={(e) => { e.preventDefault(); setPage(1); load(); }}>
                    <label className="search-field">
                        <svg className="search-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" aria-hidden="true">
                            <circle cx="11" cy="11" r="8" /><line x1="21" y1="21" x2="16.65" y2="16.65" />
                        </svg>
                        <input type="search" maxLength={100} placeholder="Search filename or log ID…" value={search} onChange={(e) => setSearch(e.target.value)} />
                    </label>
                    <input type="date" aria-label="Start date" value={dateFrom} onChange={(e) => { setDateFrom(e.target.value); setPage(1); }} />
                    <input type="date" aria-label="End date" value={dateTo} onChange={(e) => { setDateTo(e.target.value); setPage(1); }} />
                    <label className="select-wrap">
                        <select value={logType} onChange={(e) => { setLogType(e.target.value); setPage(1); }}>
                            <option value="all">All Types</option>
                            <option value="telemetry">Telemetry</option>
                            <option value="autopilot">Autopilot</option>
                        </select>
                    </label>
                    <label className="select-wrap">
                        <select value={fileFormat} onChange={(e) => { setFileFormat(e.target.value); setPage(1); }}>
                            <option value="all">All Formats</option>
                            <option value=".tlog">.tlog</option>
                            <option value=".ulg">.ulg</option>
                            <option value=".bin">.bin</option>
                            <option value=".csv">.csv</option>
                        </select>
                    </label>
                    <label className="select-wrap">
                        <select value={lifecycleStatus} onChange={(e) => { setLifecycleStatus(e.target.value); setPage(1); }}>
                            <option value="all">All Statuses</option>
                            <option value="saved">Saved</option>
                            <option value="downloaded">Downloaded</option>
                            <option value="archived">Archived</option>
                        </select>
                    </label>
                    <button className="button button-primary" type="submit">Search</button>
                </form>

                {selectedIds.size > 0 && (
                    <div className="bulk-bar">
                        <span className="muted">{selectedIds.size} selected</span>
                        <div className="bulk-actions">
                            <button className="button button-secondary button-sm" type="button" onClick={handleBulkDownload}>Download Selected</button>
                            <button className="button button-danger button-sm" type="button" onClick={handleBulkDelete}>Delete Selected</button>
                        </div>
                    </div>
                )}

                {banner && (
                    <div className={`banner ${banner.tone || ""}`} role="status" aria-live="polite">
                        <span>{banner.text}</span>
                        <button className="banner-close" type="button" onClick={() => setBanner(null)}>×</button>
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

                <div className="table-wrap">
                    <table>
                        <thead>
                            <tr>
                                <th scope="col" className="col-check">
                                    <input
                                        type="checkbox"
                                        aria-label="Select all logs"
                                        checked={allSelected}
                                        onChange={(e) => {
                                            if (e.target.checked) {
                                                setSelectedIds(new Set(logs.map((l) => l.id)));
                                            } else {
                                                setSelectedIds(new Set());
                                            }
                                        }}
                                    />
                                </th>
                                <th scope="col">Log Name</th>
                                <th scope="col">Log ID</th>
                                <th scope="col">Recorded Date</th>
                                <th scope="col">Log Type</th>
                                <th scope="col">Format</th>
                                <th scope="col">File Size</th>
                                <th scope="col">Status</th>
                                <th scope="col" className="col-actions">Actions</th>
                            </tr>
                        </thead>
                        <tbody>
                            {logs.map((log) => (
                                <tr
                                    key={log.id}
                                    className="log-row-clickable"
                                    onClick={(e) => {
                                        if (!e.target.closest("input, button")) setDetailLog(log);
                                    }}
                                >
                                    <td className="col-check">
                                        <input
                                            type="checkbox"
                                            aria-label={`Select ${log.originalName}`}
                                            checked={selectedIds.has(log.id)}
                                            onChange={(e) => {
                                                setSelectedIds((prev) => {
                                                    const next = new Set(prev);
                                                    if (e.target.checked) next.add(log.id);
                                                    else next.delete(log.id);
                                                    return next;
                                                });
                                            }}
                                        />
                                    </td>
                                    <td><span className="user-name">{log.originalName}</span></td>
                                    <td><span className="mono-id" title={log.id}>{log.id.slice(-8)}</span></td>
                                    <td><span className="date-cell">{formatDateTime(log.recordedAt || log.uploadedAt)}</span></td>
                                    <td>
                                        <span className={`type-badge ${log.logType === "autopilot" ? "is-autopilot" : "is-telemetry"}`}>
                                            {capitalize(log.logType)}
                                        </span>
                                    </td>
                                    <td><span className="mono-id">{log.fileFormat || "—"}</span></td>
                                    <td>{formatBytes(log.size)}</td>
                                    <td><span className={`status-badge is-${log.lifecycleStatus || "saved"}`}>{capitalize(log.lifecycleStatus || "saved")}</span></td>
                                    <td>
                                        <div className="row-actions">
                                            {REPLAY_FORMATS.includes(log.fileFormat) && (
                                                <button className="button button-primary button-sm" type="button" disabled={loadingReplayId !== ""} onClick={() => handleReplay(log)}>
                                                    {loadingReplayId === log.id ? "Opening…" : "Replay"}
                                                </button>
                                            )}
                                            <button className="button button-secondary button-sm" type="button" onClick={() => handleViewMission(log)}>View Mission</button>
                                            <button className="button button-ghost button-sm" type="button" onClick={() => setDetailLog(log)}>Details</button>
                                            <button className="button button-secondary button-sm" type="button" onClick={() => handleDownload(log)}>Download</button>
                                            <button className="button button-danger button-sm" type="button" onClick={() => handleDeleteSingle(log)}>Delete</button>
                                        </div>
                                    </td>
                                </tr>
                            ))}
                        </tbody>
                    </table>
                    {logs.length === 0 && (
                        <div className="empty-state">
                            <p className="empty-title">No flight logs found</p>
                            <p className="muted">Adjust your search or filters to view matching flight logs.</p>
                        </div>
                    )}
                </div>

                <div className="pagination">
                    <div className="pagination-meta">
                        <span className="muted">
                            {pageCount === 0 ? "Page: 0 of 0 (0 total)" : `Page: ${page} of ${pageCount} (${total} total)`}
                        </span>
                        <label className="select-wrap page-size-wrap">
                            <select value={pageSize} onChange={(e) => { setPageSize(Number(e.target.value)); setPage(1); }}>
                                <option value={10}>10 / page</option>
                                <option value={25}>25 / page</option>
                                <option value={50}>50 / page</option>
                                <option value={100}>100 / page</option>
                            </select>
                        </label>
                    </div>
                    <div className="pagination-controls">
                        <button className="button button-secondary button-sm" type="button" disabled={page <= 1} onClick={() => setPage((p) => p - 1)}>Previous</button>
                        <button className="button button-primary button-sm" type="button" disabled={page >= pageCount} onClick={() => setPage((p) => p + 1)}>Next</button>
                    </div>
                </div>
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
