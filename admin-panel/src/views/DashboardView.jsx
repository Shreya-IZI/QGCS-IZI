import React, { useCallback, useEffect, useState } from "react";
import { apiRequest, formatDateTime } from "../api";

export default function DashboardView({ token, onJumpSection, onOpenAlertsCount }) {
    const [data, setData] = useState(null);

    const load = useCallback(async () => {
        try {
            const res = await apiRequest("/api/admin/dashboard", token);
            setData(res);
            onOpenAlertsCount?.(res.alerts?.open ?? 0);
        } catch {
            // Handled by global auth if 401
        }
    }, [token, onOpenAlertsCount]);

    useEffect(() => {
        load();
    }, [load]);

    return (
        <div>
            <div className="page-heading">
                <div className="heading-title-wrap">
                    <span className="heading-icon" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                            <rect x="3" y="3" width="7" height="9" rx="1" />
                            <rect x="14" y="3" width="7" height="5" rx="1" />
                            <rect x="14" y="12" width="7" height="9" rx="1" />
                            <rect x="3" y="16" width="7" height="5" rx="1" />
                        </svg>
                    </span>
                    <div>
                        <h1>Dashboard</h1>
                        <p className="muted">Fleet-wide overview across all operators, drones, missions, flight logs, and alerts.</p>
                    </div>
                </div>
                <div className="heading-actions">
                    <button className="button button-secondary" type="button" onClick={load}>Refresh</button>
                </div>
            </div>

            <div className="summary-grid">
                <button className="summary-card card" type="button" onClick={() => onJumpSection("accounts")}>
                    <span className="summary-icon summary-icon-blue" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round">
                            <path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2" />
                            <circle cx="9" cy="7" r="4" />
                        </svg>
                    </span>
                    <div className="summary-meta">
                        <strong className="summary-value">{data?.users?.total ?? 0}</strong>
                        <span className="summary-label">Total Users</span>
                    </div>
                </button>

                <button className="summary-card card" type="button" onClick={() => onJumpSection("drones")}>
                    <span className="summary-icon summary-icon-green" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round">
                            <circle cx="6" cy="6" r="3" /><circle cx="18" cy="6" r="3" />
                            <circle cx="6" cy="18" r="3" /><circle cx="18" cy="18" r="3" />
                            <path d="M8.5 8.5 15.5 15.5M15.5 8.5 8.5 15.5" />
                        </svg>
                    </span>
                    <div className="summary-meta">
                        <strong className="summary-value">{data?.drones?.total ?? 0}</strong>
                        <span className="summary-label">Registered Drones</span>
                    </div>
                </button>

                <button className="summary-card card" type="button" onClick={() => onJumpSection("map")}>
                    <span className="summary-icon summary-icon-purple" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round">
                            <path d="M21 10c0 7-9 13-9 13s-9-6-9-13a9 9 0 0 1 18 0z" />
                            <circle cx="12" cy="10" r="3" />
                        </svg>
                    </span>
                    <div className="summary-meta">
                        <strong className="summary-value">{data?.activeFlights ?? 0}</strong>
                        <span className="summary-label">Active Flights</span>
                    </div>
                </button>

                <button className="summary-card card" type="button" onClick={() => onJumpSection("alerts")}>
                    <span className="summary-icon summary-icon-red" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round">
                            <path d="M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9" />
                            <path d="M13.73 21a2 2 0 0 1-3.46 0" />
                        </svg>
                    </span>
                    <div className="summary-meta">
                        <strong className="summary-value">{data?.alerts?.open ?? 0}</strong>
                        <span className="summary-label">Open Alerts</span>
                    </div>
                </button>
            </div>

            <div className="dash-sub-grid">
                <article className="card info-card">
                    <div className="panel-heading">
                        <h2>Recent Alerts</h2>
                        <button className="button button-ghost button-sm" type="button" onClick={() => onJumpSection("alerts")}>View all</button>
                    </div>
                    <div className="dash-list">
                        {(!data?.recentAlerts || data.recentAlerts.length === 0) ? (
                            <p className="muted">No open alerts.</p>
                        ) : (
                            data.recentAlerts.map((a) => (
                                <div key={a.id} className="dash-list-item">
                                    <span>{a.title}</span>
                                    <span className={`severity-badge severity-${a.severity}`}>{a.severity}</span>
                                </div>
                            ))
                        )}
                    </div>
                </article>

                <article className="card info-card">
                    <div className="panel-heading">
                        <h2>Recent Audit Activity</h2>
                        <button className="button button-ghost button-sm" type="button" onClick={() => onJumpSection("audit")}>View all</button>
                    </div>
                    <div className="dash-list">
                        {(!data?.recentAuditLogs || data.recentAuditLogs.length === 0) ? (
                            <p className="muted">No audit activity yet.</p>
                        ) : (
                            data.recentAuditLogs.map((item) => (
                                <div key={item.id} className="dash-list-item">
                                    <span>{item.actorUsername}: {item.details || item.action}</span>
                                    <span className="muted">{formatDateTime(item.createdAt)}</span>
                                </div>
                            ))
                        )}
                    </div>
                </article>
            </div>
        </div>
    );
}
