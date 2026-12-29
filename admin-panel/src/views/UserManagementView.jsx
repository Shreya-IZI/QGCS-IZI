import React, { useCallback, useEffect, useState } from "react";
import { apiRequest, formatDateOnly, getAvatarTone, getInitials } from "../api";

const PAGE_SIZE = 25;

export default function UserManagementView({ token, currentUserId, onAuthError, onConfirm, onViewUser }) {
    const [users, setUsers] = useState([]);
    const [summary, setSummary] = useState({ totalUsers: 0, activeUsers: 0, suspendedUsers: 0, adminUsers: 0 });
    const [page, setPage] = useState(1);
    const [total, setTotal] = useState(0);
    const [search, setSearch] = useState("");
    const [roleFilter, setRoleFilter] = useState("all");
    const [statusFilter, setStatusFilter] = useState("all");
    const [banner, setBanner] = useState(null);
    const [loading, setLoading] = useState(false);

    const pageCount = Math.ceil(total / PAGE_SIZE);

    const loadUsers = useCallback(async () => {
        setLoading(true);
        const query = new URLSearchParams({
            page: String(page),
            pageSize: String(PAGE_SIZE),
            search: search.trim(),
            role: roleFilter,
            status: statusFilter,
        });
        try {
            const res = await apiRequest(`/api/admin/users?${query}`, token);
            setUsers(res.users || []);
            setSummary(res.summary || { totalUsers: 0, activeUsers: 0, suspendedUsers: 0, adminUsers: 0 });
            setTotal(res.pagination?.total ?? 0);
        } catch (err) {
            if (err.status === 401 || err.status === 403) {
                onAuthError(err.status === 403 ? "This account does not have administrator access." : "Your session expired. Please sign in again.");
                return;
            }
            setBanner({ tone: "error", text: err.message });
        } finally {
            setLoading(false);
        }
    }, [token, page, search, roleFilter, statusFilter, onAuthError]);

    useEffect(() => {
        loadUsers();
    }, [loadUsers]);

    async function handleRoleChange(user, role) {
        if (role === "admin") {
            const ok = await onConfirm({
                title: "Grant administrator access?",
                description: `${user.username} will be able to view, modify, suspend, and delete other user accounts.`,
                confirmLabel: "Grant admin",
                tone: "warning",
            });
            if (!ok) return;
        }
        try {
            await apiRequest(`/api/admin/users/${encodeURIComponent(user.id)}/role`, token, {
                method: "PATCH",
                body: JSON.stringify({ role }),
            });
            setBanner({ tone: "success", text: `${user.username}'s role was updated.` });
            loadUsers();
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
            loadUsers();
        }
    }

    async function handleStatusChange(user, status) {
        if (status === "suspended") {
            const ok = await onConfirm({
                title: `Suspend ${user.username}?`,
                description: "They will be signed out immediately and unable to access IZI GCS until reactivated.",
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
            setBanner({ tone: "success", text: `${user.username}'s account status was updated.` });
            loadUsers();
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
            loadUsers();
        }
    }

    async function handleVerifyCertification(user, certStatus) {
        if (certStatus === "rejected") {
            const ok = await onConfirm({
                title: `Reject ${user.username}'s certification?`,
                description: `RPC: ${user.rpcNumber || "--"} | UIN: ${user.uinNumber || "--"}. The user will be notified to re-submit.`,
                confirmLabel: "Reject",
                tone: "danger",
            });
            if (!ok) return;
        }
        try {
            await apiRequest(`/api/admin/users/${encodeURIComponent(user.id)}/certification`, token, {
                method: "PATCH",
                body: JSON.stringify({ status: certStatus }),
            });
            setBanner({
                tone: "success",
                text: certStatus === "verified"
                    ? `${user.username} is now a Certified Pilot.`
                    : `${user.username}'s certification status updated to ${certStatus}.`,
            });
            loadUsers();
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }

    async function handleEditRequestDecision(user, decision) {
        try {
            await apiRequest(`/api/admin/users/${encodeURIComponent(user.id)}/certification-edit`, token, {
                method: "PATCH",
                body: JSON.stringify({ status: decision }),
            });
            setBanner({
                tone: "success",
                text: decision === "approved"
                    ? `Edit access approved for ${user.username}. They can now update and re-submit for verification.`
                    : `Edit request denied for ${user.username}.`,
            });
            loadUsers();
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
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
            description: "This permanently removes the account and all of its flight logs, missions and splash detections, including deleted items. This action cannot be undone.",
            confirmLabel: "Delete account",
            tone: "danger",
        });
        if (!ok) return;
        try {
            const res = await apiRequest(`/api/admin/users/${encodeURIComponent(user.id)}`, token, { method: "DELETE" });
            if (page > 1 && users.length === 1) {
                setPage((p) => p - 1);
            } else {
                loadUsers();
            }
            setBanner({ tone: "success", text: `Account deleted. ${res.deletedLogs} stored flight log(s) were removed.` });
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        }
    }

    const hasFilters = Boolean(search.trim()) || roleFilter !== "all" || statusFilter !== "all";
    const activeQuick = roleFilter === "admin" && statusFilter === "all" && !search.trim()
        ? "role:admin"
        : statusFilter !== "all" && roleFilter === "all" && !search.trim()
            ? `status:${statusFilter}`
            : !hasFilters
                ? "all"
                : "";

    function applyQuickFilter(target) {
        setSearch("");
        setRoleFilter(target === "role:admin" ? "admin" : "all");
        setStatusFilter(target.startsWith("status:") ? target.split(":")[1] : "all");
        setPage(1);
    }

    function resetFilters() {
        setSearch("");
        setRoleFilter("all");
        setStatusFilter("all");
        setPage(1);
    }

    return (
        <div>
            <div className="page-heading">
                <div className="heading-title-wrap">
                    <span className="heading-icon" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                            <path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2" />
                            <circle cx="9" cy="7" r="4" />
                            <path d="M23 21v-2a4 4 0 0 0-3-3.87" />
                            <path d="M16 3.13a4 4 0 0 1 0 7.75" />
                        </svg>
                    </span>
                    <div>
                        <h1>User Management</h1>
                        <p className="muted">Review operator accounts, assign access roles, and control account status.</p>
                    </div>
                </div>
                <div className="heading-actions">
                    <button className={`button button-secondary ${loading ? "is-spinning" : ""}`} type="button" onClick={loadUsers}>
                        <svg className="btn-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                            <polyline points="23 4 23 10 17 10" />
                            <polyline points="1 20 1 14 7 14" />
                            <path d="M3.51 9a9 9 0 0 1 14.85-3.36L23 10M1 14l4.64 4.36A9 9 0 0 0 20.49 15" />
                        </svg>
                        <span>Refresh</span>
                    </button>
                </div>
            </div>

            <div className="summary-grid" aria-label="Account summary">
                <button className={`summary-card card ${activeQuick === "all" ? "is-selected" : ""}`} type="button" onClick={() => applyQuickFilter("all")}>
                    <span className="summary-icon summary-icon-blue" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round">
                            <path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2" />
                            <circle cx="9" cy="7" r="4" />
                            <path d="M23 21v-2a4 4 0 0 0-3-3.87" />
                            <path d="M16 3.13a4 4 0 0 1 0 7.75" />
                        </svg>
                    </span>
                    <div className="summary-meta"><strong className="summary-value">{summary.totalUsers}</strong><span className="summary-label">Total Users</span></div>
                </button>
                <button className={`summary-card card ${activeQuick === "status:active" ? "is-selected" : ""}`} type="button" onClick={() => applyQuickFilter("status:active")}>
                    <span className="summary-icon summary-icon-green" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                            <path d="M22 11.08V12a10 10 0 1 1-5.93-9.14" /><polyline points="22 4 12 14.01 9 11.01" />
                        </svg>
                    </span>
                    <div className="summary-meta"><strong className="summary-value">{summary.activeUsers}</strong><span className="summary-label">Active</span></div>
                </button>
                <button className={`summary-card card ${activeQuick === "status:suspended" ? "is-selected" : ""}`} type="button" onClick={() => applyQuickFilter("status:suspended")}>
                    <span className="summary-icon summary-icon-red" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                            <circle cx="12" cy="12" r="10" /><line x1="4.93" y1="4.93" x2="19.07" y2="19.07" />
                        </svg>
                    </span>
                    <div className="summary-meta"><strong className="summary-value">{summary.suspendedUsers}</strong><span className="summary-label">Suspended</span></div>
                </button>
                <button className={`summary-card card ${activeQuick === "role:admin" ? "is-selected" : ""}`} type="button" onClick={() => applyQuickFilter("role:admin")}>
                    <span className="summary-icon summary-icon-purple" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round">
                            <path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z" />
                        </svg>
                    </span>
                    <div className="summary-meta"><strong className="summary-value">{summary.adminUsers}</strong><span className="summary-label">Administrators</span></div>
                </button>
            </div>

            <section className="users-panel card">
                <div className="panel-heading">
                    <div className="panel-title-group">
                        <h2>Accounts</h2>
                        <span className="count-pill">{total} {total === 1 ? "account" : "accounts"}</span>
                    </div>
                    {hasFilters && (
                        <button className="button button-ghost button-sm" type="button" onClick={resetFilters}>Clear filters</button>
                    )}
                </div>

                <form className="filters" onSubmit={(e) => { e.preventDefault(); setPage(1); loadUsers(); }}>
                    <label className="search-field">
                        <span className="visually-hidden">Search by username or email</span>
                        <svg className="search-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                            <circle cx="11" cy="11" r="8" /><line x1="21" y1="21" x2="16.65" y2="16.65" />
                        </svg>
                        <input type="search" maxLength={100} placeholder="Search by username or email…" value={search} onChange={(e) => setSearch(e.target.value)} />
                    </label>
                    <label className="select-wrap">
                        <select value={roleFilter} onChange={(e) => { setRoleFilter(e.target.value); setPage(1); }}>
                            <option value="all">All Roles</option>
                            <option value="admin">Administrator</option>
                            <option value="user">User</option>
                        </select>
                    </label>
                    <label className="select-wrap">
                        <select value={statusFilter} onChange={(e) => { setStatusFilter(e.target.value); setPage(1); }}>
                            <option value="all">All Statuses</option>
                            <option value="active">Active</option>
                            <option value="suspended">Suspended</option>
                        </select>
                    </label>
                    <button className="button button-primary" type="submit">Search</button>
                </form>

                {banner && (
                    <div className={`banner ${banner.tone || ""}`} role="status" aria-live="polite">
                        <span>{banner.text}</span>
                        <button className="banner-close" type="button" onClick={() => setBanner(null)}>×</button>
                    </div>
                )}

                <div className="table-wrap">
                    <table>
                        <thead>
                            <tr>
                                <th scope="col">User</th>
                                <th scope="col">Created</th>
                                <th scope="col">Role</th>
                                <th scope="col">Status</th>
                                <th scope="col">RPC / Drone UIN</th>
                                <th scope="col">Flight Hours</th>
                                <th scope="col">Flight Logs</th>
                                <th scope="col" className="col-actions">Actions</th>
                            </tr>
                        </thead>
                        <tbody>
                            {users.map((user) => {
                                const isCurrent = user.id === currentUserId;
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
                                                    {!user.emailVerified && (
                                                        <div><span className="pill-badge is-amber">Email not verified</span></div>
                                                    )}
                                                </div>
                                            </div>
                                        </td>
                                        <td><span className="date-cell">{formatDateOnly(user.createdAt)}</span></td>
                                        <td>
                                            <div className={`select-wrap table-select-wrap ${user.role === "admin" ? "is-admin" : ""}`}>
                                                <select value={user.role} disabled={isCurrent} onChange={(e) => handleRoleChange(user, e.target.value)}>
                                                    <option value="user">User</option>
                                                    <option value="admin">Administrator</option>
                                                </select>
                                            </div>
                                        </td>
                                        <td>
                                            <div className={`select-wrap table-select-wrap is-status-pill ${user.status === "suspended" ? "is-suspended" : "is-active"}`}>
                                                <span className="status-dot" aria-hidden="true" />
                                                <select value={user.status} disabled={isCurrent} onChange={(e) => handleStatusChange(user, e.target.value)}>
                                                    <option value="active">Active</option>
                                                    <option value="suspended">Suspended</option>
                                                </select>
                                            </div>
                                        </td>
                                        <td>
                                            <div className="user-meta" style={{ gap: "4px" }}>
                                                <span style={{ fontSize: "12px" }}>
                                                    <strong>RPC:</strong>{" "}
                                                    {(Array.isArray(user.rpcNumbers) && user.rpcNumbers.length > 0)
                                                        ? user.rpcNumbers.join(", ")
                                                        : (user.rpcNumber || "—")}
                                                </span>
                                                <span style={{ fontSize: "12px" }}>
                                                    <strong>UIN:</strong> {user.uinNumber || "—"}
                                                </span>
                                                <div>
                                                    {user.certificationStatus === "verified" && (
                                                        <span className="pill-badge is-green">✓ Certified Pilot</span>
                                                    )}
                                                    {user.certificationStatus === "pending" && (
                                                        <span className="pill-badge is-amber">Pending Verification</span>
                                                    )}
                                                    {user.certificationStatus === "rejected" && (
                                                        <span className="pill-badge is-red">Rejected</span>
                                                    )}
                                                    {(!user.certificationStatus || user.certificationStatus === "unverified") && (
                                                        <span className="pill-badge">Not Submitted</span>
                                                    )}
                                                    {user.editRequestStatus === "pending" && (
                                                        <span className="pill-badge is-amber" style={{ marginLeft: "4px" }}>Edit Requested</span>
                                                    )}
                                                    {user.editRequestStatus === "approved" && (
                                                        <span className="pill-badge" style={{ marginLeft: "4px" }}>Edit Unlocked</span>
                                                    )}
                                                </div>
                                            </div>
                                        </td>
                                        <td><span className="log-count-pill">{Number(user.totalFlightHours || 0).toFixed(1)} hrs</span></td>
                                        <td><span className="log-count-pill">{user.flightLogCount ?? 0}</span></td>
                                        <td>
                                            <div className="row-actions">
                                                {user.editRequestStatus === "pending" && (
                                                    <>
                                                        <button
                                                            className="button button-primary button-sm"
                                                            type="button"
                                                            onClick={() => handleEditRequestDecision(user, "approved")}
                                                        >
                                                            Approve Edit
                                                        </button>
                                                        <button
                                                            className="button button-secondary button-sm"
                                                            type="button"
                                                            onClick={() => handleEditRequestDecision(user, "denied")}
                                                        >
                                                            Deny Edit
                                                        </button>
                                                    </>
                                                )}
                                                {((Array.isArray(user.rpcNumbers) && user.rpcNumbers.length > 0) || user.rpcNumber) && user.certificationStatus !== "verified" && (
                                                    <button
                                                        className="button button-primary button-sm"
                                                        type="button"
                                                        onClick={() => handleVerifyCertification(user, "verified")}
                                                    >
                                                        Verify
                                                    </button>
                                                )}
                                                {((Array.isArray(user.rpcNumbers) && user.rpcNumbers.length > 0) || user.rpcNumber) && user.certificationStatus === "pending" && (
                                                    <button
                                                        className="button button-secondary button-sm"
                                                        type="button"
                                                        onClick={() => handleVerifyCertification(user, "rejected")}
                                                    >
                                                        Reject
                                                    </button>
                                                )}
                                                {!user.emailVerified && (
                                                    <button className="button button-primary button-sm" type="button" onClick={() => handleResendCode(user)}>
                                                        Resend Code
                                                    </button>
                                                )}
                                                <button className="button button-secondary button-sm" type="button" onClick={() => onViewUser(user)}>
                                                    View
                                                </button>
                                                <button
                                                    className="button button-danger button-sm"
                                                    type="button"
                                                    disabled={isCurrent}
                                                    title={isCurrent ? "You cannot delete your own account" : undefined}
                                                    onClick={() => handleDeleteUser(user)}
                                                >
                                                    Delete
                                                </button>
                                            </div>
                                        </td>
                                    </tr>
                                );
                            })}
                        </tbody>
                    </table>
                    {users.length === 0 && (
                        <div className="empty-state">
                            <p className="empty-title">No accounts match these filters</p>
                            <button className="button button-secondary button-sm" type="button" onClick={resetFilters}>Reset filters</button>
                        </div>
                    )}
                </div>

                <div className="pagination">
                    <span className="muted">{pageCount === 0 ? "Page: 0 of 0" : `Page: ${page} of ${pageCount}`}</span>
                    <div className="pagination-controls">
                        <button className="button button-secondary button-sm" type="button" disabled={page <= 1} onClick={() => setPage((p) => p - 1)}>Previous</button>
                        <button className="button button-primary button-sm" type="button" disabled={page >= pageCount} onClick={() => setPage((p) => p + 1)}>Next</button>
                    </div>
                </div>
            </section>
        </div>
    );
}
