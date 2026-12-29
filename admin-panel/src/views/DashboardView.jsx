import React, { useEffect } from "react";
import { formatDateTime, formatRelative } from "../api";
import ListState from "../components/ListState";
import PageHeader from "../components/PageHeader";
import SectionIcon from "../components/SectionIcon";
import { useData } from "../hooks";
import { describeActivity } from "./AuditLogsView";

const MAX_USERS_LISTED = 5;

function plural(count, one, many = `${one}s`) {
    return `${count} ${count === 1 ? one : many}`;
}

function listTasks({ users, dashboard, feedback, onOpenSection, onViewUser }) {
    const waiting = users.filter((user) => user.certificationStatus === "pending" || user.editRequestStatus === "pending");
    const { critical = 0, open = 0 } = dashboard?.alerts || {};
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
        open > critical && {
            id: "alerts", section: "alerts", title: plural(open - critical, "other open alert"),
            text: "Warnings and notices.", action: "See alerts", onOpen: () => onOpenSection("alerts"),
        },
    ].filter(Boolean);
}

export default function DashboardView({ token, users, onOpenSection, onViewUser, onOpenAlertsCount }) {
    const { data, error, loading, reload } = useData("/api/admin/dashboard", token);
    const { data: feedback, reload: reloadFeedback } = useData("/api/admin/feedback?status=open", token);

    useEffect(() => {
        if (data) onOpenAlertsCount(data.alerts?.open ?? 0);
    }, [data, onOpenAlertsCount]);

    const tasks = listTasks({ users, dashboard: data, feedback, onOpenSection, onViewUser });
    const numbers = [
        { section: "map", tone: "green", value: data?.activeFlights, label: "Flying now" },
        { section: "accounts", tone: "blue", value: data?.users?.total, label: "Users" },
        { section: "drones", tone: "purple", value: data?.drones?.total, label: "Drones" },
        { section: "alerts", tone: "red", value: data?.alerts?.open, label: "Open alerts" },
    ];

    return (
        <div>
            <PageHeader
                section="dashboard"
                title="Dashboard"
                description="What is happening now and what needs your attention."
                onRefresh={() => { reload(); reloadFeedback(); }}
                refreshing={loading}
            />
            {error ? <ListState error={error} onRetry={reload} /> : (
                <>
                    <div className="summary-grid">
                        {numbers.map((item) => (
                            <button key={item.section} className="summary-card card" type="button" onClick={() => onOpenSection(item.section)}>
                                <span className={`summary-icon summary-icon-${item.tone}`} aria-hidden="true"><SectionIcon id={item.section} /></span>
                                <div className="summary-meta">
                                    <strong className="summary-value">{item.value ?? "–"}</strong>
                                    <span className="summary-label">{item.label}</span>
                                </div>
                            </button>
                        ))}
                    </div>

                    <div className="dash-sub-grid">
                        <section className="card info-card">
                            <h2>Needs your attention</h2>
                            <div className="task-list">
                                {tasks.map((task) => (
                                    <div key={task.id} className={`task ${task.tone ? `is-${task.tone}` : ""}`}>
                                        <span className="task-icon" aria-hidden="true"><SectionIcon id={task.section} /></span>
                                        <div className="task-text"><strong>{task.title}</strong><span className="muted">{task.text}</span></div>
                                        <button className="button button-secondary button-sm" type="button" aria-label={`${task.action}: ${task.title}`} onClick={task.onOpen}>{task.action}</button>
                                    </div>
                                ))}
                            </div>
                            <ListState loading={loading} isEmpty={tasks.length === 0} title="All done" text="Nothing needs your attention right now." />
                        </section>

                        <section className="card info-card">
                            <div className="panel-heading">
                                <h2>Recent activity</h2>
                                <button className="button button-ghost button-sm" type="button" onClick={() => onOpenSection("audit")}>See all</button>
                            </div>
                            <ul className="activity-list">
                                {(data?.recentAuditLogs || []).map((item) => (
                                    <li key={item.id}>
                                        <div><strong>{item.actorUsername}</strong> {describeActivity(item.action).toLowerCase()}{item.targetUsername && <span className="muted">{` – ${item.targetUsername}`}</span>}</div>
                                        <time className="muted" dateTime={item.createdAt} title={formatDateTime(item.createdAt)}>{formatRelative(item.createdAt)}</time>
                                    </li>
                                ))}
                            </ul>
                            <ListState loading={loading} isEmpty={!data?.recentAuditLogs?.length} title="No activity yet" text="Changes made by administrators appear here." />
                        </section>
                    </div>
                </>
            )}
        </div>
    );
}
