import React from "react";
import { NAV_GROUPS } from "../navigation";
import SectionIcon from "./SectionIcon";

function Badge({ count, text, tone = "" }) {
    if (!count) return null;
    return <span className={`nav-badge ${tone}`} title={`${count} ${text}`}>{count}</span>;
}

export default function Sidebar({ activeSection, openAlertsCount, liveFlightCount, isOpen, onClose, onSelect }) {
    return (
        <>
            {isOpen && <div className="sidebar-backdrop" onClick={onClose} />}
            <aside id="console-menu" className={`console-sidebar ${isOpen ? "is-open" : ""}`}>
                <nav aria-label="Main menu">
                    {NAV_GROUPS.map((group) => (
                        <div key={group.label} className="sidebar-nav">
                            {group.label && <div className="sidebar-group">{group.label}</div>}
                            {group.items.map((item) => (
                                <button
                                    key={item.id}
                                    type="button"
                                    className={`sidebar-link ${activeSection === item.id ? "is-active" : ""}`}
                                    aria-current={activeSection === item.id ? "page" : undefined}
                                    onClick={() => onSelect(item.id)}
                                >
                                    <SectionIcon id={item.id} />
                                    <span>{item.label}</span>
                                    {item.id === "alerts" && <Badge count={openAlertsCount} text="open alerts" tone="nav-badge-danger" />}
                                    {item.id === "map" && <Badge count={liveFlightCount} text="flying now" />}
                                </button>
                            ))}
                        </div>
                    ))}
                </nav>
            </aside>
        </>
    );
}
