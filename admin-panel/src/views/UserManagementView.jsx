import React, { useState } from "react";
import { apiRequest, formatDateOnly, getAvatarTone, getInitials } from "../api";
import ActionMenu from "../components/ActionMenu";
import Banner from "../components/Banner";
import ListState from "../components/ListState";
import PageHeader from "../components/PageHeader";
import Pagination from "../components/Pagination";
import { useData, useDebounced } from "../hooks";
import { CERTIFICATION_LABELS } from "./UserOverviewView";

const PAGE_SIZE = 25;
const FILTERS = [
    { id: "all", label: "Everyone", count: "totalUsers", role: "all", status: "all" },
    { id: "active", label: "Active", count: "activeUsers", role: "all", status: "active" },
    { id: "suspended", label: "Suspended", count: "suspendedUsers", role: "all", status: "suspended" },
    { id: "admins", label: "Administrators", count: "adminUsers", role: "admin", status: "all" },
];

export default function UserManagementView({ token, currentUserId, onConfirm, onUsersChanged, onViewUser }) {
    const [page, setPage] = useState(1);
    const [search, setSearch] = useState("");
    const [filterId, setFilterId] = useState("all");
    const [banner, setBanner] = useState(null);
    const filter = FILTERS.find((item) => item.id === filterId);
    const query = new URLSearchParams({
        page: String(page),
        pageSize: String(PAGE_SIZE),
        search: useDebounced(search.trim()),
        role: filter.role,
        status: filter.status,
    });
    const { data, error, loading, reload } = useData(`/api/admin/users?${query}`, token);
    const users = data?.users || [];

    function changed() {
        reload();
        onUsersChanged();
    }

    async function handleRoleChange(user, role) {
        if (role === "admin") {
            const ok = await onConfirm({
                title: `Make ${user.username} an administrator?`,
                description: "They will be able to open this admin panel and see, change and delete every account.",
                confirmLabel: "Make administrator",
                tone: "warning",
            });
            if (!ok) return;
        }
        if (role === "user") {
            const ok = await onConfirm({
                title: `Remove ${user.username} as administrator?`,
                description: "They keep their account but can no longer open this admin panel.",
                confirmLabel: "Remove administrator",
                tone: "warning",
            });
            if (!ok) return;
        }
        try {
            await apiRequest(`/api/admin/users/${encodeURIComponent(user.id)}/role`, token, {
                method: "PATCH",
                body: JSON.stringify({ role }),
            });
            setBanner({ tone: "success", text: role === "admin" ? `${user.username} is now an administrator.` : `${user.username} is no longer an administrator.` });
            changed();
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
            changed();
        }
    }

    async function handleStatusChange(user, status) {
        if (status === "suspended") {
            const ok = await onConfirm({
                title: `Suspend ${user.username}?`,
                description: "They are signed out now and cannot use IZI GCS until you reactivate them.",
                confirmLabel: "Suspend account",
                tone: "danger",
            });
            if (!ok) return;
        }
        try {
            await apiRequest(`/api/admin/users/${encodeURIComponent(user.id)}/status`, token, {
                method: "PATCH",
                body: JSON.stringify({ status }),
            });
            setBanner({ tone: "success", text: status === "suspended" ? `${user.username} is suspended.` : `${user.username} can use IZI GCS again.` });
            changed();
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
            changed();
        }
    }

    async function handleResendCode(user) {
        try {
            await apiRequest(`/api/admin/users/${encodeURIComponent(user.id)}/resend-code`, token, { method: "POST" });
            setBanner({ tone: "success", text: `A new verification code was sent to ${user.email}.` });
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }

    async function handleDeleteUser(user) {
        const ok = await onConfirm({
            title: `Delete ${user.username}?`,
            description: "This removes the account and all of its flight logs, missions and sea splashes for good. You cannot undo it.",
            confirmLabel: "Delete account",
            tone: "danger",
        });
        if (!ok) return;
        try {
            const res = await apiRequest(`/api/admin/users/${encodeURIComponent(user.id)}`, token, { method: "DELETE" });
            if (page > 1 && users.length === 1) {
                setPage((p) => p - 1);
            } else {
                changed();
            }
            setBanner({ tone: "success", text: `${user.username} was deleted, along with ${res.deletedLogs} flight ${res.deletedLogs === 1 ? "log" : "logs"}.` });
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }

    return (
        <div>
            <PageHeader section="accounts" title="Users" description="See who uses IZI GCS, check pilot certificates and control access." onRefresh={reload} refreshing={loading} />
            <Banner banner={banner} onClose={() => setBanner(null)} />

            <section className="users-panel card">
                <div className="filter-bar">
                    <input type="search" maxLength={100} aria-label="Search users" placeholder="Search by username or email" value={search} onChange={(e) => { setSearch(e.target.value); setPage(1); }} />
                    <div className="chips" role="group" aria-label="Show">
                        {FILTERS.map((item) => (
                            <button
                                key={item.id}
                                className={`chip ${filterId === item.id ? "is-selected" : ""}`}
                                type="button"
                                aria-pressed={filterId === item.id}
                                onClick={() => { setFilterId(item.id); setPage(1); }}
                            >
                                {item.label}{data?.summary && <span>{data.summary[item.count]}</span>}
                            </button>
                        ))}
                    </div>
                </div>

                {users.length > 0 && (
                    <div className="table-wrap">
                        <table>
                            <thead>
                                <tr>
                                    <th scope="col">User</th>
                                    <th scope="col">Access</th>
                                    <th scope="col">Pilot certificate</th>
                                    <th scope="col">Flights</th>
                                    <th scope="col" className="hide-narrow">Joined</th>
                                    <th scope="col" className="col-actions"><span className="visually-hidden">Actions</span></th>
                                </tr>
                            </thead>
                            <tbody>
                                {users.map((user) => {
                                    const isCurrent = user.id === currentUserId;
                                    const isAdmin = user.role === "admin";
                                    const isSuspended = user.status === "suspended";
                                    const certification = CERTIFICATION_LABELS[user.certificationStatus] || CERTIFICATION_LABELS.unverified;
                                    const editRequested = user.editRequestStatus === "pending";
                                    const needsReview = user.certificationStatus === "pending" || editRequested;
                                    return (
                                        <tr key={user.id}>
                                            <td>
                                                <div className="user-cell">
                                                    <span className={`avatar ${getAvatarTone(user.username)}`} aria-hidden="true">{getInitials(user.username)}</span>
                                                    <div className="user-meta">
                                                        <div className="user-name-row">
                                                            <span className="user-name">{user.username}</span>
                                                            {isCurrent && <span className="you-badge">You</span>}
                                                        </div>
                                                        <span className="user-email">{user.email}</span>
                                                    </div>
                                                </div>
                                            </td>
                                            <td>
                                                <div className="badge-stack">
                                                    <span className={`pill-badge ${isSuspended ? "is-red" : "is-green"}`}>{isSuspended ? "Suspended" : "Active"}</span>
                                                    {isAdmin && <span className="pill-badge is-blue">Administrator</span>}
                                                    {!user.emailVerified && <span className="pill-badge is-amber">Email not verified</span>}
                                                </div>
                                            </td>
                                            <td>
                                                <div className="badge-stack">
                                                    <span className={`pill-badge ${certification.tone}`}>{certification.text}</span>
                                                    {editRequested && <span className="pill-badge is-amber">Asks to edit</span>}
                                                </div>
                                            </td>
                                            <td>
                                                <span className="nowrap">{`${Number(user.totalFlightHours || 0).toFixed(1)} hours`}</span>
                                                <span className="user-email nowrap">{`${user.flightLogCount ?? 0} ${user.flightLogCount === 1 ? "log" : "logs"}`}</span>
                                            </td>
                                            <td className="hide-narrow nowrap">{formatDateOnly(user.createdAt)}</td>
                                            <td>
                                                <div className="row-actions">
                                                    <button
                                                        className={`button button-sm ${needsReview ? "button-primary" : "button-secondary"}`}
                                                        type="button"
                                                        aria-label={`${needsReview ? "Review" : "Open"} ${user.username}`}
                                                        onClick={() => onViewUser(user)}
                                                    >
                                                        {needsReview ? "Review" : "Open"}
                                                    </button>
                                                    <ActionMenu
                                                        label={user.username}
                                                        items={[
                                                            !user.emailVerified && { label: "Send verification code again", onSelect: () => handleResendCode(user) },
                                                            {
                                                                label: isAdmin ? "Remove as administrator" : "Make administrator",
                                                                disabled: isCurrent,
                                                                hint: isCurrent ? "You cannot change your own role" : undefined,
                                                                onSelect: () => handleRoleChange(user, isAdmin ? "user" : "admin"),
                                                            },
                                                            {
                                                                label: isSuspended ? "Reactivate account" : "Suspend account",
                                                                disabled: isCurrent,
                                                                hint: isCurrent ? "You cannot suspend your own account" : undefined,
                                                                onSelect: () => handleStatusChange(user, isSuspended ? "active" : "suspended"),
                                                            },
                                                            {
                                                                label: "Delete account",
                                                                danger: true,
                                                                disabled: isCurrent,
                                                                hint: isCurrent ? "You cannot delete your own account" : undefined,
                                                                onSelect: () => handleDeleteUser(user),
                                                            },
                                                        ]}
                                                    />
                                                </div>
                                            </td>
                                        </tr>
                                    );
                                })}
                            </tbody>
                        </table>
                    </div>
                )}
                <ListState loading={loading} error={error} isEmpty={users.length === 0} onRetry={reload} title="No users found" text="Try a different search, or show everyone.">
                    <button className="button button-secondary button-sm" type="button" onClick={() => { setSearch(""); setFilterId("all"); setPage(1); }}>Show everyone</button>
                </ListState>
                <Pagination page={page} pageSize={PAGE_SIZE} total={data?.pagination?.total ?? 0} onPage={setPage} />
            </section>
        </div>
    );
}
