import React, { useState } from "react";
import { apiRequest, capitalize, formatDateTime } from "../api";
import Banner from "../components/Banner";
import ListState from "../components/ListState";
import Modal from "../components/Modal";
import PageHeader from "../components/PageHeader";
import UserSelect from "../components/UserSelect";
import { useData, useDebounced } from "../hooks";

const STATUS_FILTERS = [
    { id: "all", label: "All" },
    { id: "open", label: "Waiting for a reply" },
    { id: "replied", label: "Replied" },
];

function ReplyForm({ token, item, onClose, onSent }) {
    const [reply, setReply] = useState(item.adminReply || "");
    const [error, setError] = useState("");
    const [sending, setSending] = useState(false);

    async function handleSubmit(e) {
        e.preventDefault();
        setSending(true);
        try {
            await apiRequest(`/api/admin/feedback/${encodeURIComponent(item.id)}/reply`, token, { method: "POST", body: JSON.stringify({ reply: reply.trim() }) });
            onSent();
        } catch (err) {
            setError(err.message);
            setSending(false);
        }
    }

    return (
        <Modal label={`Reply to ${item.username}`} onClose={onClose}>
            <h2>{`Reply to ${item.username}`}</h2>
            <blockquote className="quote"><strong>{item.subject}</strong><p>{item.message}</p></blockquote>
            <form className="login-form" onSubmit={handleSubmit}>
                <div className="field-group">
                    <label htmlFor="fb-reply-input">Your reply</label>
                    <textarea id="fb-reply-input" rows={4} maxLength={1000} required value={reply} onChange={(e) => setReply(e.target.value)} />
                    <span className="muted hint">{`${item.username} gets it as a notification in IZI GCS.`}</span>
                </div>
                {error && <p className="message error" role="alert">{error}</p>}
                <div className="modal-actions">
                    <button className="button button-secondary" type="button" onClick={onClose}>Cancel</button>
                    <button className="button button-primary" type="submit" disabled={sending}>{sending ? "Sending…" : "Send reply"}</button>
                </div>
            </form>
        </Modal>
    );
}

export default function FeedbackView({ token, users }) {
    const [search, setSearch] = useState("");
    const [userId, setUserId] = useState("all");
    const [status, setStatus] = useState("all");
    const [replyTarget, setReplyTarget] = useState(null);
    const [banner, setBanner] = useState(null);
    const query = new URLSearchParams({ search: useDebounced(search.trim()), userId, status });
    const { data, error, loading, reload } = useData(`/api/admin/feedback?${query}`, token);
    const items = data?.feedback || [];
    const isFiltered = search.trim() !== "" || userId !== "all" || status !== "all";

    return (
        <div>
            <PageHeader section="feedback" title="Feedback" description="Messages from pilots. Your replies reach them in IZI GCS." onRefresh={reload} refreshing={loading} />
            <Banner banner={banner} onClose={() => setBanner(null)} />
            <section className="users-panel card">
                <div className="filter-bar">
                    <div className="chips" role="group" aria-label="Show">
                        {STATUS_FILTERS.map((item) => (
                            <button key={item.id} className={`chip ${status === item.id ? "is-selected" : ""}`} type="button" aria-pressed={status === item.id} onClick={() => setStatus(item.id)}>{item.label}</button>
                        ))}
                    </div>
                    <input type="search" maxLength={80} aria-label="Search feedback" placeholder="Search messages and replies" value={search} onChange={(e) => setSearch(e.target.value)} />
                    <UserSelect users={users} value={userId} onChange={setUserId} />
                </div>
                <div className="message-list">
                    {items.map((item) => (
                        <article key={item.id} className="message-card">
                            <div className="panel-heading">
                                <div>
                                    <strong>{item.subject}</strong>
                                    <span className="user-email">{[item.username, capitalize(item.category), formatDateTime(item.createdAt)].join(" · ")}</span>
                                </div>
                                <button
                                    className={`button button-sm ${item.adminReply ? "button-secondary" : "button-primary"}`}
                                    type="button"
                                    aria-label={`${item.adminReply ? "Edit the reply to" : "Reply to"} ${item.username}: ${item.subject}`}
                                    onClick={() => setReplyTarget(item)}
                                >
                                    {item.adminReply ? "Edit reply" : "Reply"}
                                </button>
                            </div>
                            <p>{item.message}</p>
                            {item.adminReply && (
                                <div className="quote"><span className="muted">{`Reply from ${item.repliedBy || "an administrator"}`}</span><p>{item.adminReply}</p></div>
                            )}
                        </article>
                    ))}
                </div>
                <ListState loading={loading} error={error} isEmpty={items.length === 0} onRetry={reload} title={isFiltered ? "No messages match" : "No feedback yet"} text={isFiltered ? "Try a different search or filter." : "Messages sent from IZI GCS appear here."} />
            </section>
            {replyTarget && (
                <ReplyForm
                    token={token}
                    item={replyTarget}
                    onClose={() => setReplyTarget(null)}
                    onSent={() => { setBanner({ tone: "success", text: `Your reply was sent to ${replyTarget.username}.` }); setReplyTarget(null); reload(); }}
                />
            )}
        </div>
    );
}
