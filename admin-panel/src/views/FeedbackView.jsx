import React, { useCallback, useEffect, useState } from "react";
import { apiRequest, capitalize, formatDateTime } from "../api";

export default function FeedbackView({ token, users }) {
    const [items, setItems] = useState([]);
    const [search, setSearch] = useState("");
    const [userId, setUserId] = useState("all");
    const [status, setStatus] = useState("all");
    const [replyTarget, setReplyTarget] = useState(null);
    const [replyText, setReplyText] = useState("");
    const [submitting, setSubmitting] = useState(false);

    const load = useCallback(async () => {
        const query = new URLSearchParams({ search: search.trim(), userId, status });
        const res = await apiRequest(`/api/admin/feedback?${query}`, token);
        setItems(res.feedback || []);
    }, [token, search, userId, status]);

    useEffect(() => {
        load();
    }, [load]);

    async function handleSendReply(e) {
        e.preventDefault();
        if (!replyTarget || !replyText.trim()) return;
        setSubmitting(true);
        try {
            await apiRequest(`/api/admin/feedback/${encodeURIComponent(replyTarget.id)}/reply`, token, {
                method: "POST",
                body: JSON.stringify({ reply: replyText.trim() }),
            });
            setReplyTarget(null);
            setReplyText("");
            load();
        } finally {
            setSubmitting(false);
        }
    }

    return (
        <div>
            <div className="page-heading">
                <div className="heading-title-wrap">
                    <span className="heading-icon" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                            <path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z" />
                        </svg>
                    </span>
                    <div>
                        <h1>Feedback</h1>
                        <p className="muted">Review operator feedback and send replies directly to users as notifications.</p>
                    </div>
                </div>
                <div className="heading-actions">
                    <button className="button button-secondary" type="button" onClick={load}>Refresh</button>
                </div>
            </div>

            <section className="users-panel card">
                <form className="filters" onSubmit={(e) => { e.preventDefault(); load(); }}>
                    <input
                        type="search"
                        maxLength={80}
                        placeholder="Search subject, message, or reply…"
                        value={search}
                        onChange={(e) => setSearch(e.target.value)}
                    />
                    <label className="select-wrap">
                        <select value={userId} onChange={(e) => setUserId(e.target.value)}>
                            <option value="all">All Users</option>
                            {users.map((u) => <option key={u.id} value={u.id}>{u.username} ({u.email})</option>)}
                        </select>
                    </label>
                    <label className="select-wrap">
                        <select value={status} onChange={(e) => setStatus(e.target.value)}>
                            <option value="all">All Statuses</option>
                            <option value="open">Open</option>
                            <option value="replied">Replied</option>
                        </select>
                    </label>
                    <button className="button button-primary" type="submit">Search</button>
                </form>

                <div className="table-wrap">
                    <table>
                        <thead>
                            <tr>
                                <th scope="col">Operator</th>
                                <th scope="col">Category</th>
                                <th scope="col">Feedback</th>
                                <th scope="col">Admin Reply</th>
                                <th scope="col">Status</th>
                                <th scope="col">Submitted</th>
                                <th scope="col" className="col-actions">Actions</th>
                            </tr>
                        </thead>
                        <tbody>
                            {items.map((item) => (
                                <tr key={item.id}>
                                    <td>
                                        <span className="user-name">{item.username}</span>
                                        <span className="user-email">{item.email}</span>
                                    </td>
                                    <td>{capitalize(item.category)}</td>
                                    <td>
                                        <span className="user-name">{item.subject}</span>
                                        <span className="user-email">{item.message}</span>
                                    </td>
                                    <td>
                                        {item.adminReply ? (
                                            <>
                                                <span className="user-name">{item.adminReply}</span>
                                                <span className="user-email">By {item.repliedBy || "Admin"}</span>
                                            </>
                                        ) : (
                                            <span className="muted">—</span>
                                        )}
                                    </td>
                                    <td>
                                        <span className={`status-badge ${item.status === "replied" ? "is-downloaded" : "is-saved"}`}>
                                            {capitalize(item.status)}
                                        </span>
                                    </td>
                                    <td>{formatDateTime(item.createdAt)}</td>
                                    <td>
                                        <button
                                            className="button button-primary button-sm"
                                            type="button"
                                            onClick={() => {
                                                setReplyTarget(item);
                                                setReplyText(item.adminReply || "");
                                            }}
                                        >
                                            {item.adminReply ? "Edit Reply" : "Reply"}
                                        </button>
                                    </td>
                                </tr>
                            ))}
                        </tbody>
                    </table>
                    {items.length === 0 && (
                        <div className="empty-state">
                            <p className="empty-title">No feedback submitted</p>
                            <p className="muted">Operator feedback sent from QGroundControl will appear here.</p>
                        </div>
                    )}
                </div>
            </section>

            {replyTarget && (
                <div className="modal-backdrop" role="dialog" aria-modal="true" onClick={(e) => { if (e.target === e.currentTarget) setReplyTarget(null); }}>
                    <div className="modal card">
                        <div className="logs-modal-header">
                            <div>
                                <div className="eyebrow">REPLY TO {replyTarget.username.toUpperCase()}</div>
                                <h2>{replyTarget.subject}</h2>
                            </div>
                            <button className="button button-ghost button-sm" type="button" onClick={() => setReplyTarget(null)}>Close</button>
                        </div>
                        <p className="muted" style={{ marginBottom: 12 }}>{replyTarget.message}</p>
                        <form className="login-form" style={{ marginTop: 8 }} onSubmit={handleSendReply}>
                            <div className="field-group">
                                <label htmlFor="fb-reply-input">Reply (sent as notification to user)</label>
                                <textarea
                                    id="fb-reply-input"
                                    rows={4}
                                    maxLength={1000}
                                    required
                                    placeholder="Write your response to the operator…"
                                    value={replyText}
                                    onChange={(e) => setReplyText(e.target.value)}
                                />
                            </div>
                            <div className="modal-actions">
                                <button className="button button-secondary" type="button" onClick={() => setReplyTarget(null)}>Cancel</button>
                                <button className="button button-primary" type="submit" disabled={submitting}>
                                    {submitting ? "Sending…" : "Send Reply"}
                                </button>
                            </div>
                        </form>
                    </div>
                </div>
            )}
        </div>
    );
}
