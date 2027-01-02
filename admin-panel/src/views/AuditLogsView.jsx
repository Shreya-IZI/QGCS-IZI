import React, { useState } from "react";
import { formatDateTime } from "../api";
import ListState from "../components/ListState";
import PageHeader from "../components/PageHeader";
import Pagination from "../components/Pagination";
import UserSelect from "../components/UserSelect";
import { useData, useDebounced } from "../hooks";

const PAGE_SIZE = 25;
const ACTIVITY_LABELS = {
    "alert.acknowledged": "Acknowledged an alert",
    "alert.broadcast": "Sent an alert to everyone",
    "alert.created": "Sent an alert",
    "alert.deleted": "Deleted an alert",
    "alert.open": "Reopened an alert",
    "alert.resolved": "Resolved an alert",
    "drone.created": "Added a drone",
    "drone.deleted": "Deleted a drone",
    "drone.updated": "Changed a drone",
    "feedback.replied": "Replied to feedback",
    "log.bulk_deleted": "Deleted flight logs",
    "log.deleted": "Deleted a flight log",
    "log.permanently_deleted": "Deleted a flight log for good",
    "log.restored": "Restored a flight log",
    "mission.deleted": "Deleted a mission",
    "mission.permanently_deleted": "Deleted a mission for good",
    "mission.restored": "Restored a mission",
    "report.exported": "Exported a report",
    "settings.updated": "Changed the settings",
    "user.certification.pending": "Set a pilot certificate to waiting",
    "user.certification.rejected": "Rejected a pilot certificate",
    "user.certification.unverified": "Reset a pilot certificate",
    "user.certification.verified": "Approved a pilot certificate",
    "user.certification_edit.approved": "Allowed a certificate change",
    "user.certification_edit.denied": "Declined a certificate change",
    "user.deleted": "Deleted a user",
    "user.role.updated": "Changed a user's role",
    "user.status.updated": "Changed a user's access",
    "user.verification_resent": "Sent a verification code",
};

export function describeActivity(action) {
    const words = action.replace(/[._]+/g, " ");
    return ACTIVITY_LABELS[action] || words.charAt(0).toUpperCase() + words.slice(1);
}

export default function AuditLogsView({ token, users }) {
    const [search, setSearch] = useState("");
    const [userId, setUserId] = useState("all");
    const [page, setPage] = useState(1);
    const query = new URLSearchParams({ search: useDebounced(search.trim()), userId, page: String(page), pageSize: String(PAGE_SIZE) });
    const { data, error, loading, reload } = useData(`/api/admin/audit-logs?${query}`, token);
    const logs = data?.auditLogs || [];

    return (
        <div>
            <PageHeader section="audit" title="Activity History" description="Every change made by administrators, newest first." onRefresh={reload} refreshing={loading} />
            <section className="users-panel card">
                <div className="filter-bar">
                    <input type="search" maxLength={80} aria-label="Search activity" placeholder="Search by person or details" value={search} onChange={(e) => { setSearch(e.target.value); setPage(1); }} />
                    <UserSelect users={users} value={userId} onChange={(id) => { setUserId(id); setPage(1); }} />
                </div>
                {logs.length > 0 && (
                    <div className="table-wrap">
                        <table>
                            <thead><tr><th scope="col">When</th><th scope="col">Who</th><th scope="col">What</th><th scope="col">Affected user</th></tr></thead>
                            <tbody>
                                {logs.map((log) => (
                                    <tr key={log.id}>
                                        <td className="nowrap">{formatDateTime(log.createdAt)}</td>
                                        <td>{log.actorUsername}</td>
                                        <td><span className="user-name">{describeActivity(log.action)}</span><span className="user-email">{log.details}</span></td>
                                        <td>{log.targetUsername || "—"}</td>
                                    </tr>
                                ))}
                            </tbody>
                        </table>
                    </div>
                )}
                <ListState loading={loading} error={error} isEmpty={logs.length === 0} onRetry={reload} title="No activity found" text={search || userId !== "all" ? "Try a different search or user." : "Changes made by administrators appear here."} />
                <Pagination page={page} pageSize={PAGE_SIZE} total={data?.pagination?.total ?? 0} onPage={setPage} />
            </section>
        </div>
    );
}
