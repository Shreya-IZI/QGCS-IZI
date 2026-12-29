import React from "react";

export default function Topbar({
    isAuthenticated,
    adminName,
    theme,
    onToggleTheme,
    isMenuOpen,
    onToggleMenu,
    onSignOut,
}) {
    const isLight = theme === "light";

    return (
        <header className="topbar">
            <div className="topbar-inner">
                <div className="topbar-start">
                    {isAuthenticated && (
                        <button
                            className="button button-ghost menu-toggle"
                            type="button"
                            aria-label="Menu"
                            aria-expanded={isMenuOpen}
                            aria-controls="console-menu"
                            onClick={onToggleMenu}
                        >
                            <svg className="btn-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden="true">
                                <path d="M4 6h16M4 12h16M4 18h16" />
                            </svg>
                        </button>
                    )}
                    <a className="brand" href="#/dashboard" aria-label="IZI GCS Admin Panel home">
                        <span className="brand-mark" aria-hidden="true">
                            <svg viewBox="0 0 24 24" fill="currentColor">
                                <path d="M21.4 3.2a1 1 0 0 0-1.05-.16l-17 7.5a1 1 0 0 0 .06 1.86l6.72 2.4 2.4 6.72a1 1 0 0 0 .93.66h.03a1 1 0 0 0 .92-.61l7.5-17a1 1 0 0 0-.51-1.37Z" />
                            </svg>
                        </span>
                        <span className="brand-text">
                            <strong>IZI GCS</strong>
                            <small>Admin Panel</small>
                        </span>
                    </a>
                </div>

                <div className="topbar-actions">
                    <button
                        className="button button-ghost button-sm theme-toggle"
                        type="button"
                        onClick={onToggleTheme}
                        aria-label={isLight ? "Switch to dark theme" : "Switch to light theme"}
                        title={isLight ? "Switch to dark theme" : "Switch to light theme"}
                    >
                        {isLight ? (
                            <svg className="btn-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                <path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z" />
                            </svg>
                        ) : (
                            <svg className="btn-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                <circle cx="12" cy="12" r="5" />
                                <line x1="12" y1="1" x2="12" y2="3" />
                                <line x1="12" y1="21" x2="12" y2="23" />
                                <line x1="4.22" y1="4.22" x2="5.64" y2="5.64" />
                                <line x1="18.36" y1="18.36" x2="19.78" y2="19.78" />
                                <line x1="1" y1="12" x2="3" y2="12" />
                                <line x1="21" y1="12" x2="23" y2="12" />
                                <line x1="4.22" y1="19.78" x2="5.64" y2="18.36" />
                                <line x1="18.36" y1="5.64" x2="19.78" y2="4.22" />
                            </svg>
                        )}
                        <span>{isLight ? "Dark mode" : "Light mode"}</span>
                    </button>

                    {isAuthenticated && (
                        <>
                            <div className="identity-pill">
                                <span className="identity-dot" aria-hidden="true" />
                                <span>{adminName || "Administrator"}</span>
                            </div>
                            <button className="button button-ghost" type="button" onClick={onSignOut}>
                                <svg className="btn-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                    <path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4" />
                                    <polyline points="16 17 21 12 16 7" />
                                    <line x1="21" y1="12" x2="9" y2="12" />
                                </svg>
                                <span>Sign Out</span>
                            </button>
                        </>
                    )}
                </div>
            </div>
        </header>
    );
}
