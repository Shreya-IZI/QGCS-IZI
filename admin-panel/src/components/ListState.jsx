import React from "react";

/** What a list shows instead of its rows while it loads, when loading failed, or when it is empty. */
export default function ListState({ loading, error, isEmpty, title, text, onRetry, children }) {
    if (error) {
        return (
            <div className="empty-state" role="alert">
                <p className="empty-title">This could not be loaded</p>
                <p className="muted">{error}</p>
                <button className="button button-primary button-sm" type="button" onClick={onRetry}>Try again</button>
            </div>
        );
    }
    if (!isEmpty) return null;
    if (loading) {
        return (
            <div className="loading-rows" role="status">
                <span className="visually-hidden">Loading…</span>
                <div /><div /><div />
            </div>
        );
    }
    return (
        <div className="empty-state">
            <p className="empty-title">{title}</p>
            {text && <p className="muted">{text}</p>}
            {children}
        </div>
    );
}
