import React, { useCallback, useEffect, useState } from "react";
import { apiRequest, formatDateOnly, getAvatarTone, getInitials } from "../api";

const PAGE_SIZE = 25;

export default function UserRecordsPickerView({ token, title, description, onSelectUser }) {
    const [users, setUsers] = useState([]);
    const [search, setSearch] = useState("");
    const [page, setPage] = useState(1);
    const [total, setTotal] = useState(0);
    const [loading, setLoading] = useState(true);
    const [error, setError] = useState("");
    const pageCount = Math.max(1, Math.ceil(total / PAGE_SIZE));

    const load = useCallback(async (isCurrent = () => true) => {
        const query = new URLSearchParams({ search: search.trim(), page: String(page), pageSize: String(PAGE_SIZE) });
        try {
            const res = await apiRequest(`/api/admin/users?${query}`, token);
            if (!isCurrent()) return;
            setUsers(res.users || []);
            setTotal(res.pagination?.total ?? 0);
            setError("");
        } catch (err) {
            if (isCurrent()) setError(err.message);
        } finally {
            if (isCurrent()) setLoading(false);
        }
    }, [token, search, page]);

    useEffect(() => {
        let current = true;
        load(() => current);
        return () => { current = false; };
    }, [load]);

    return (
        <div>
            <div className="page-heading">
                <div>
                    <h1>{title}</h1>
                    <p className="muted">{description}</p>
                </div>
                <div className="heading-actions">
                    <button className="button button-secondary" type="button" onClick={() => load()}>Refresh</button>
                </div>
            </div>

            <section className="users-panel card">
                <div className="records-search">
                    <input
                        type="search"
                        maxLength={100}
                        aria-label="Search users"
                        placeholder="Search username or email…"
                        value={search}
                        onChange={(e) => { setSearch(e.target.value); setPage(1); }}
                    />
                </div>

                {error && <div className="banner error" role="status"><span>{error}</span></div>}

                <div className="table-wrap">
                    <table>
                        <thead>
                            <tr>
                                <th scope="col">User</th>
                                <th scope="col">Missions</th>
                                <th scope="col">Flight Logs</th>
                                <th scope="col">Account Created</th>
                                <th scope="col" className="col-actions">Actions</th>
                            </tr>
                        </thead>
                        <tbody>
                            {users.map((user) => (
                                <tr key={user.id} className="log-row-clickable" onClick={() => onSelectUser(user)}>
                                    <td>
                                        <div className="user-cell">
                                            <span className={`avatar ${getAvatarTone(user.username)}`} aria-hidden="true">{getInitials(user.username)}</span>
                                            <div className="user-meta">
                                                <span className="user-name">{user.username}</span>
                                                <span className="user-email">{user.email}</span>
                                            </div>
                                        </div>
                                    </td>
                                    <td>{user.missionCount ?? 0}</td>
                                    <td>{user.flightLogCount ?? 0}</td>
                                    <td>{formatDateOnly(user.createdAt)}</td>
                                    <td>
                                        <div className="row-actions">
                                            <button
                                                className="button button-primary button-sm"
                                                type="button"
                                                aria-label={`Open ${user.username}'s records`}
                                                onClick={(e) => { e.stopPropagation(); onSelectUser(user); }}
                                            >
                                                Open
                                            </button>
                                        </div>
                                    </td>
                                </tr>
                            ))}
                        </tbody>
                    </table>
                    {!loading && !error && users.length === 0 && (
                        <div className="empty-state">
                            <p className="empty-title">No users found</p>
                            <p className="muted">Try a different username or email.</p>
                        </div>
                    )}
                </div>

                <div className="pagination">
                    <div className="pagination-meta">
                        <span className="muted">{`Page: ${page} of ${pageCount} (${total} total)`}</span>
                    </div>
                    <div className="pagination-controls">
                        <button className="button button-secondary button-sm" type="button" disabled={page <= 1} onClick={() => setPage((p) => p - 1)}>Previous</button>
                        <button className="button button-primary button-sm" type="button" disabled={page >= pageCount} onClick={() => setPage((p) => p + 1)}>Next</button>
                    </div>
                </div>
            </section>
        </div>
    );
}
