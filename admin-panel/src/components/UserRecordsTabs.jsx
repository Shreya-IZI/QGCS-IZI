import React from "react";

const TABS = [
    { id: "missions", label: "Missions" },
    { id: "logs", label: "Flight Logs" },
];

export default function UserRecordsTabs({ active, onSelect }) {
    return (
        <div className="quick-filters records-tabs" role="group" aria-label="User records">
            {TABS.map((tab) => (
                <button
                    key={tab.id}
                    className={`button button-sm ${active === tab.id ? "is-selected" : ""}`}
                    type="button"
                    aria-pressed={active === tab.id}
                    onClick={() => onSelect(tab.id)}
                >
                    {tab.label}
                </button>
            ))}
        </div>
    );
}
