import React from "react";

export default function Pagination({ page, pageSize, total, onPage, children }) {
    const pageCount = Math.max(1, Math.ceil(total / pageSize));
    if (total === 0 || (pageCount === 1 && !children)) return null;
    const first = (page - 1) * pageSize + 1;
    return (
        <div className="pagination">
            <div className="pagination-meta">
                <span className="muted">{`Showing ${first}–${Math.min(total, page * pageSize)} of ${total}`}</span>
                {children}
            </div>
            {pageCount > 1 && (
                <div className="pagination-controls">
                    <button className="button button-secondary button-sm" type="button" disabled={page <= 1} onClick={() => onPage(page - 1)}>Previous</button>
                    <button className="button button-secondary button-sm" type="button" disabled={page >= pageCount} onClick={() => onPage(page + 1)}>Next</button>
                </div>
            )}
        </div>
    );
}
