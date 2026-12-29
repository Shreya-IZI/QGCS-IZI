import React from "react";
import { getAvatarTone, getInitials } from "../api";
import { USER_TABS } from "../navigation";

export default function UserHeader({ user, backLabel, activeTab, onBack, onSelectTab }) {
    return (
        <header className="user-header">
            <button className="back-link" type="button" onClick={onBack}>← {backLabel}</button>
            <div className="user-cell">
                <span className={`avatar avatar-lg ${getAvatarTone(user.username)}`} aria-hidden="true">{getInitials(user.username)}</span>
                <div className="user-meta">
                    <h1>{user.username}</h1>
                    <span className="muted">{user.email}</span>
                </div>
            </div>
            <nav className="tab-bar" aria-label={`${user.username}'s records`}>
                {USER_TABS.map((tab) => (
                    <button
                        key={tab.id}
                        className={activeTab === tab.id ? "is-active" : ""}
                        type="button"
                        aria-current={activeTab === tab.id ? "page" : undefined}
                        onClick={() => onSelectTab(tab.id)}
                    >
                        {tab.label}
                    </button>
                ))}
            </nav>
        </header>
    );
}
