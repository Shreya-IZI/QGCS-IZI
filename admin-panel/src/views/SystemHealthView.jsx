import React from "react";
import { capitalize, formatBytes, formatDuration } from "../api";
import ListState from "../components/ListState";
import PageHeader from "../components/PageHeader";
import { useData } from "../hooks";

export default function SystemHealthView({ token }) {
    const { data: health, error, loading, reload } = useData("/api/admin/health", token);
    const isDatabaseReady = health?.databaseState === "connected";
    const checks = health && [
        { label: "Server", ok: health.status === "healthy", good: "Running", bad: capitalize(health.status), text: `Running for ${formatDuration(health.uptimeSeconds)}.` },
        { label: "Database", ok: isDatabaseReady, good: "Connected", bad: capitalize(health.databaseState), text: "Keeps users, missions and alerts." },
        { label: "File storage", ok: health.gridFsReady, good: "Ready", bad: "Not available", text: "Keeps flight logs and photos." },
    ];
    const isHealthy = checks?.every((check) => check.ok);

    return (
        <div>
            <PageHeader section="health" title="System Status" description="Shows whether the IZI GCS server is working." onRefresh={reload} refreshing={loading} />
            <ListState loading={loading} error={error} isEmpty={!health} onRetry={reload} />
            {health && (
                <>
                    <div className={`status-line ${isHealthy ? "is-ok" : "is-bad"}`} role="status">
                        <strong>{isHealthy ? "✓ Everything is working" : "! Something needs attention"}</strong>
                    </div>
                    <div className="info-grid status-grid">
                        {checks.map((check) => (
                            <article key={check.label} className="card info-card">
                                <h2>{check.label}</h2>
                                <span className={`pill-badge ${check.ok ? "is-green" : "is-red"}`}>{check.ok ? check.good : check.bad}</span>
                                <p className="muted">{check.text}</p>
                            </article>
                        ))}
                    </div>
                    <details className="card technical" open>
                        <summary>Technical details</summary>
                        <div className="details-grid">
                            <div className="detail-item"><span>Drones connected now</span><strong>{health.activeTelemetrySessions}</strong></div>
                            <div className="detail-item"><span>Memory used</span><strong>{formatBytes(health.memory?.rssBytes)}</strong></div>
                            <div className="detail-item"><span>Heap memory</span><strong>{`${formatBytes(health.memory?.heapUsedBytes)} of ${formatBytes(health.memory?.heapTotalBytes)}`}</strong></div>
                            <div className="detail-item"><span>Map tiles stored</span><strong>{health.tileCacheSize}</strong></div>
                            <div className="detail-item"><span>Node.js</span><strong>{`${health.nodeVersion} (${health.platform})`}</strong></div>
                        </div>
                    </details>
                </>
            )}
        </div>
    );
}
