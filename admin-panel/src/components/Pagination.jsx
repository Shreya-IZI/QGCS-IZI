import React from "react";

export default function Pagination({ page, pageSize, total, onPage }) {
    const pageCount = Math.max(1, Math.ceil(total / pageSize));
    return (
        <div className="pagination">
            <div className="pagination-meta">
                <span className="muted">{`Page: ${page} of ${pageCount} (${total} total)`}</span>
            </div>
            <div className="pagination-controls">
                <button className="button button-secondary button-sm" type="button" disabled={page <= 1} onClick={() => onPage(page - 1)}>Previous</button>
                <button className="button button-primary button-sm" type="button" disabled={page >= pageCount} onClick={() => onPage(page + 1)}>Next</button>
            </div>
        </div>
    );
}
