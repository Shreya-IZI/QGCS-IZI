import React, { useCallback, useEffect, useState } from "react";
import { apiRequest, capitalize, formatBytes, formatDuration } from "../api";

export default function SystemHealthView({ token }) {
    const [health, setHealth] = useState(null);

    const load = useCallback(async () => {
        const res = await apiRequest("/api/admin/health", token);
        setHealth(res);
    }, [token]);

    useEffect(() => {
        load();
    }, [load]);

    return (
        <div>
            <div className="page-heading">
                <div className="heading-title-wrap">
                    <span className="heading-icon" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                            <polyline points="22 12 18 12 15 21 9 3 6 12 2 12" />
                        </svg>
                    </span>
                    <div>
                        <h1>System Health</h1>
                        <p className="muted">Live backend diagnostics, database connectivity, memory usage, and telemetry status.</p>
                    </div>
                </div>
                <div className="heading-actions">
                    <button className="button button-secondary" type="button" onClick={load}>Refresh</button>
                </div>
            </div>

            <div className="info-grid">
                <article className="card info-card">
                    <h3>API &amp; Database</h3>
                    <p className="muted">
                        {health
                            ? `API: ${capitalize(health.status)} · Database: ${capitalize(health.databaseState)} · GridFS: ${health.gridFsReady ? "Ready" : "Unavailable"}`
                            : "Checking…"}
                    </p>
                </article>
                <article className="card info-card">
                    <h3>Server Uptime &amp; Runtime</h3>
                    <p className="muted">
                        {health ? `Uptime: ${formatDuration(health.uptimeSeconds)} · ${health.nodeVersion} (${health.platform})` : "Checking…"}
                    </p>
                </article>
                <article className="card info-card">
                    <h3>Memory Usage</h3>
                    <p className="muted">
                        {health
                            ? `RSS: ${formatBytes(health.memory?.rssBytes)} · Heap Used: ${formatBytes(health.memory?.heapUsedBytes)} / ${formatBytes(health.memory?.heapTotalBytes)}`
                            : "Checking…"}
                    </p>
                </article>
                <article className="card info-card">
                    <h3>Telemetry &amp; Tile Cache</h3>
                    <p className="muted">
                        {health ? `Active Streams: ${health.activeTelemetrySessions} · Cached Map Tiles: ${health.tileCacheSize}` : "Checking…"}
                    </p>
                </article>
            </div>
        </div>
    );
}
