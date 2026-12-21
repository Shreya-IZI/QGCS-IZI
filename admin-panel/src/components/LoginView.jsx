import React, { useState } from "react";

export default function LoginView({ onLogin, statusMessage, isError }) {
    const [identifier, setIdentifier] = useState("");
    const [password, setPassword] = useState("");
    const [showPassword, setShowPassword] = useState(false);
    const [submitting, setSubmitting] = useState(false);

    async function handleSubmit(event) {
        event.preventDefault();
        setSubmitting(true);
        try {
            await onLogin(identifier, password);
        } finally {
            setSubmitting(false);
        }
    }

    return (
        <section className="login-wrap">
            <div className="login-panel card">
                <div className="login-header">
                    <span className="login-badge" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                            <rect x="3" y="11" width="18" height="11" rx="2" ry="2" />
                            <path d="M7 11V7a5 5 0 0 1 10 0v4" />
                        </svg>
                    </span>
                    <div className="eyebrow">SECURE ADMINISTRATION</div>
                    <h1>Administrator sign in</h1>
                    <p className="muted">Authenticate with an IZI GCS administrator account to manage fleet users and access.</p>
                </div>

                <form className="login-form" onSubmit={handleSubmit}>
                    <div className="field-group">
                        <label htmlFor="identifier">Username or email</label>
                        <input
                            id="identifier"
                            name="identifier"
                            autoComplete="username"
                            placeholder="admin@izigcs.io"
                            value={identifier}
                            onChange={(e) => setIdentifier(e.target.value)}
                            required
                        />
                    </div>
                    <div className="field-group">
                        <label htmlFor="password">Password</label>
                        <div className="password-wrap">
                            <input
                                id="password"
                                name="password"
                                type={showPassword ? "text" : "password"}
                                autoComplete="current-password"
                                placeholder="Enter your password"
                                value={password}
                                onChange={(e) => setPassword(e.target.value)}
                                required
                            />
                            <button
                                className="password-toggle"
                                type="button"
                                aria-label={showPassword ? "Hide password" : "Show password"}
                                aria-pressed={showPassword}
                                onClick={() => setShowPassword((prev) => !prev)}
                            >
                                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                    <path d="M1 12s4-8 11-8 11 8 11 8-4 8-11 8-11-8-11-8z" />
                                    <circle cx="12" cy="12" r="3" />
                                </svg>
                            </button>
                        </div>
                    </div>
                    <button className="button button-primary button-full" type="submit" disabled={submitting}>
                        {submitting ? "Signing in…" : "Sign in to console"}
                    </button>
                </form>

                {statusMessage && (
                    <p className={`message ${isError ? "error" : ""}`} role="status" aria-live="polite">
                        {statusMessage}
                    </p>
                )}
            </div>
        </section>
    );
}
