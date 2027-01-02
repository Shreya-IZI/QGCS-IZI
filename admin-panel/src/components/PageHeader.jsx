import React from "react";
import SectionIcon from "./SectionIcon";

/** Pages inside a user's record are a level below the user's name. */
export default function PageHeader({ section, title, description, isNested = false, onRefresh, refreshing = false, children }) {
    const Title = isNested ? "h2" : "h1";
    return (
        <div className={`page-heading ${isNested ? "is-nested" : ""}`}>
            <div className="heading-title-wrap">
                {!isNested && <span className="heading-icon" aria-hidden="true"><SectionIcon id={section} /></span>}
                <div>
                    <Title>{title}</Title>
                    {description && <p className="muted">{description}</p>}
                </div>
            </div>
            <div className="heading-actions">
                {children}
                {onRefresh && (
                    <button className="button button-secondary" type="button" disabled={refreshing} onClick={onRefresh}>
                        {refreshing ? "Loading…" : "Refresh"}
                    </button>
                )}
            </div>
        </div>
    );
}
