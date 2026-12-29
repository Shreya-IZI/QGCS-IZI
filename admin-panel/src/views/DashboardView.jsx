import React, { useEffect } from "react";
import { formatBytes, formatDateTime, formatRelative } from "../api";
import ListState from "../components/ListState";
import SectionIcon from "../components/SectionIcon";
import { useData } from "../hooks";
import { describeActivity } from "./AuditLogsView";

const MAX_USERS_LISTED = 4;
const MAX_PILOTS_LISTED = 6;

function plural(count, one, many = `${one}s`) {
    return `${count} ${count === 1 ? one : many}`;
}

function listTasks({ users, dashboard, feedback, onOpenSection, onViewUser }) {
    const waiting = users.filter((user) => user.certificationStatus === "pending" || user.editRequestStatus === "pending");
    const critical = dashboard?.alerts?.critical ?? 0;
    const unanswered = feedback?.feedback?.length ?? 0;
    return [
        critical > 0 && {
            id: "critical", tone: "danger", section: "alerts", title: plural(critical, "critical alert"),
            text: "Check these first.", action: "See alerts", onOpen: () => onOpenSection("alerts"),
        },
        ...waiting.slice(0, MAX_USERS_LISTED).map((user) => ({
            id: user.id,
            section: "accounts",
            title: user.username,
            text: user.certificationStatus === "pending" ? "Sent a pilot certificate to check." : "Asks to change their certificate details.",
            action: "Review",
            onOpen: () => onViewUser(user),
        })),
        waiting.length > MAX_USERS_LISTED && {
            id: "more", section: "accounts", title: plural(waiting.length - MAX_USERS_LISTED, "more user"),
            text: "Also waiting for a certificate review.", action: "See users", onOpen: () => onOpenSection("accounts"),
        },
        unanswered > 0 && {
            id: "feedback", section: "feedback", title: plural(unanswered, "message", "messages"),
            text: "Feedback without a reply.", action: "Reply", onOpen: () => onOpenSection("feedback"),
        },
    ].filter(Boolean);
}

function greeting() {
    const hour = new Date().getHours();
    if (hour < 12) return "Good morning";
    return hour < 18 ? "Good afternoon" : "Good evening";
}

function summarize(dashboard, taskCount) {
    const { activeFlights } = dashboard;
    const flying = activeFlights > 0 ? `${plural(activeFlights, "drone is", "drones are")} flying now` : "No drone is flying now";
    const tasks = taskCount > 0 ? `${plural(taskCount, "thing needs", "things need")} your attention` : "nothing needs your attention";
    return `${flying} and ${tasks}.`;
}

function DroneStatus({ drones }) {
    const parts = [
        { id: "flying", label: "Flying", count: drones.flying },
        { id: "online", label: "Online, on the ground", count: drones.online },
        { id: "other", label: "Offline or in maintenance", count: Math.max(0, drones.total - drones.flying - drones.online) },
    ];
    return (
        <>
            <div className="fleet-bar" aria-hidden="true">
                {parts.filter((part) => part.count > 0).map((part) => (
                    <span key={part.id} className={`is-${part.id}`} style={{ flexGrow: part.count }} title={`${part.label}: ${part.count}`} />
                ))}
            </div>
            <ul className="fleet-legend">
                {parts.map((part) => (
                    <li key={part.id}><span className={`fleet-key is-${part.id}`} aria-hidden="true" />{part.label}<strong>{part.count}</strong></li>
                ))}
            </ul>
        </>
    );
}

function PilotHours({ pilots, onViewUser }) {
    const longest = pilots[0]?.totalFlightHours;
    return (
        <div className="hours-list dash-rows">
            {pilots.map((pilot) => (
                <button key={pilot.id} type="button" title={`Open ${pilot.username}`} onClick={() => onViewUser(pilot)}>
                    <span className="hours-name">{pilot.username}</span>
                    <span className="hours-value">{`${pilot.totalFlightHours.toFixed(1)} h`}</span>
                    <span className="hours-track" aria-hidden="true"><span style={{ width: `${(pilot.totalFlightHours / longest) * 100}%` }} /></span>
                </button>
            ))}
        </div>
    );
}

function Panel({ title, action, onAction, className = "", children }) {
    return (
        <section className={`card dash-panel ${className}`}>
            <div className="panel-heading">
                <h2>{title}</h2>
                {action && <button className="link-button dash-link" type="button" aria-label={`${action}: ${title}`} onClick={onAction}>{action}</button>}
            </div>
            {children}
        </section>
    );
}

export default function DashboardView({ token, users, adminName, onOpenSection, onViewUser, onOpenAlertsCount }) {
    const { data, error, loading, reload } = useData("/api/admin/dashboard", token);
    const { data: feedback, reload: reloadFeedback } = useData("/api/admin/feedback?status=open", token);

    useEffect(() => {
        if (data) onOpenAlertsCount(data.alerts?.open ?? 0);
    }, [data, onOpenAlertsCount]);

    const tasks = listTasks({ users, dashboard: data, feedback, onOpenSection, onViewUser });
    const alerts = data?.recentAlerts || [];
    const activity = data?.recentAuditLogs || [];
    const pilots = users
        .filter((user) => user.totalFlightHours > 0)
        .sort((a, b) => b.totalFlightHours - a.totalFlightHours)
        .slice(0, MAX_PILOTS_LISTED);
    const numbers = [
        { section: "map", tone: "green", value: data?.activeFlights, label: "Flying now", note: data && "See the live map" },
        { section: "accounts", tone: "blue", value: data?.users?.total, label: "Users", note: data && (data.users.suspended > 0 ? `${data.users.suspended} suspended` : "All active") },
        { section: "drones", tone: "purple", value: data?.drones?.total, label: "Drones", note: data && `${data.drones.online + data.drones.flying} connected` },
        { section: "missions", tone: "teal", value: data?.missions?.totalSaved, label: "Missions", note: data && "Saved by pilots" },
        { section: "logs", tone: "amber", value: data?.logs?.total, label: "Flight logs", note: data && formatBytes(data.logs.totalStorageBytes) },
        { section: "alerts", tone: "red", value: data?.alerts?.open, label: "Open alerts", note: data && (data.alerts.critical > 0 ? `${data.alerts.critical} critical` : "None critical") },
    ];

    return (
        <div className="dashboard">
            <header className="dash-hero">
                <div>
                    <h1>{adminName ? `${greeting()}, ${adminName}` : greeting()}</h1>
                    <p>{data ? summarize(data, tasks.length) : "What is happening now and what needs your attention."}</p>
                </div>
                <div className="heading-actions">
                    <button className="button hero-button is-main" type="button" onClick={() => onOpenSection("map")}>Open live map</button>
                    <button className="button hero-button" type="button" disabled={loading} onClick={() => { reload(); reloadFeedback(); }}>{loading ? "Loading…" : "Refresh"}</button>
                </div>
            </header>
            {error ? <ListState error={error} onRetry={reload} /> : (
                <>
                    <div className="dash-numbers">
                        {numbers.map((item) => (
                            <button key={item.section} className={`dash-number card tone-${item.tone}`} type="button" onClick={() => onOpenSection(item.section)}>
                                <span className="dash-number-icon" aria-hidden="true"><SectionIcon id={item.section} /></span>
                                <span className="summary-label">{item.label}</span>
                                <strong className="summary-value">{item.value ?? "–"}</strong>
                                <span className="dash-note">{item.note || "\u00a0"}</span>
                            </button>
                        ))}
                    </div>

                    <div className="dash-grid">
                        <div className="dash-column">
                            <Panel title="Needs your attention" className={tasks.length === 0 ? "" : "is-highlighted"}>
                                <div className="task-list">
                                    {tasks.map((task) => (
                                        <div key={task.id} className={`task ${task.tone ? `is-${task.tone}` : ""}`}>
                                            <span className="task-icon" aria-hidden="true"><SectionIcon id={task.section} /></span>
                                            <div className="task-text"><strong>{task.title}</strong><span className="muted">{task.text}</span></div>
                                            <button className={`button button-sm ${task.tone ? "button-primary" : "button-secondary"}`} type="button" aria-label={`${task.action}: ${task.title}`} onClick={task.onOpen}>{task.action}</button>
                                        </div>
                                    ))}
                                </div>
                                <ListState loading={loading} isEmpty={tasks.length === 0} title="✓ All done" text="Nothing needs your attention right now." />
                            </Panel>
                            <Panel title="Latest alerts" action="See all" onAction={() => onOpenSection("alerts")} className="is-filling">
                                <ul className="dash-alerts dash-rows">
                                    {alerts.map((alert) => (
                                        <li key={alert.id}>
                                            <span className={`severity-badge severity-${alert.severity}`}>{alert.severity === "info" ? "Information" : alert.severity}</span>
                                            <span className="task-text"><strong>{alert.title}</strong><span className="muted">{[alert.droneName, formatRelative(alert.createdAt)].filter(Boolean).join(" · ")}</span></span>
                                        </li>
                                    ))}
                                </ul>
                                <ListState loading={loading} isEmpty={alerts.length === 0} title="No open alerts" text="Warnings from flights appear here." />
                            </Panel>
                        </div>

                        <div className="dash-column">
                            <Panel title="Drones" action="See all" onAction={() => onOpenSection("drones")}>
                                {data?.drones?.total > 0 && <DroneStatus drones={data.drones} />}
                                <ListState loading={loading} isEmpty={!data?.drones?.total} title="No drones yet" text="Add one on the Drones page." />
                            </Panel>
                            <Panel title="Most flight hours" action="See all" onAction={() => onOpenSection("accounts")} className="is-filling">
                                <PilotHours pilots={pilots} onViewUser={onViewUser} />
                                <ListState loading={loading} isEmpty={pilots.length === 0} title="No flights yet" text="Hours are counted from saved flight logs." />
                            </Panel>
                        </div>

                        <div className="dash-column">
                            <Panel title="Recent activity" action="See all" onAction={() => onOpenSection("audit")} className="is-filling">
                                <ul className="dash-activity dash-rows">
                                    {activity.map((item) => (
                                        <li key={item.id}>
                                            <span>{describeActivity(item.action)}{item.targetUsername && <strong>{` – ${item.targetUsername}`}</strong>}</span>
                                            <span className="muted" title={formatDateTime(item.createdAt)}>{`${item.actorUsername} · ${formatRelative(item.createdAt)}`}</span>
                                        </li>
                                    ))}
                                </ul>
                                <ListState loading={loading} isEmpty={activity.length === 0} title="No activity yet" text="Changes made by administrators appear here." />
                            </Panel>
                        </div>
                    </div>
                </>
            )}
        </div>
    );
}
