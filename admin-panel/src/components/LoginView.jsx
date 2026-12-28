import React, { useState } from "react";
import { apiRequest } from "../api";

export default function LoginView({ onLogin, onSignedIn, statusMessage, isError }) {
    const [identifier, setIdentifier] = useState("");
    const [password, setPassword] = useState("");
    const [showPassword, setShowPassword] = useState(false);
    const [submitting, setSubmitting] = useState(false);
    // "signIn", then "requestCode" and "enterCode" while resetting a password
    const [step, setStep] = useState("signIn");
    const [code, setCode] = useState("");
    const [resetStatus, setResetStatus] = useState({ text: "", error: false });
    const status = step === "signIn" ? { text: statusMessage, error: isError } : resetStatus;

    function openStep(next) {
        setStep(next);
        setCode("");
        setPassword("");
        setResetStatus({ text: "", error: false });
    }

    async function sendCode() {
        const res = await apiRequest("/api/auth/forgot-password", "", {
            method: "POST",
            body: JSON.stringify({ identifier }),
        });
        openStep("enterCode");
        setResetStatus({ text: res.message, error: false });
    }

    async function submitReset() {
        try {
            if (step === "requestCode") {
                await sendCode();
                return;
            }
            onSignedIn(await apiRequest("/api/auth/reset-password", "", {
                method: "POST",
                body: JSON.stringify({ identifier, code, password }),
            }));
        } catch (err) {
            setResetStatus({ text: err.message, error: true });
        }
    }

    async function handleSubmit(event) {
        event.preventDefault();
        setSubmitting(true);
        try {
            await (step === "signIn" ? onLogin(identifier, password) : submitReset());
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
                    <h1>{step === "signIn" ? "Administrator sign in" : "Reset your password"}</h1>
                    <p className="muted">
                        {{
                            signIn: "Authenticate with an IZI GCS administrator account to manage fleet users and access.",
                            requestCode: "We will send a 6-digit code to the email address of your account.",
                            enterCode: "Enter the code from the email and choose a new password.",
                        }[step]}
                    </p>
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
                            disabled={step === "enterCode"}
                            required
                        />
                    </div>
                    {step === "enterCode" && (
                        <div className="field-group">
                            <label htmlFor="reset-code">6-digit code</label>
                            <input
                                id="reset-code"
                                inputMode="numeric"
                                autoComplete="one-time-code"
                                pattern="[0-9]{6}"
                                maxLength={6}
                                placeholder="000000"
                                value={code}
                                onChange={(e) => setCode(e.target.value)}
                                required
                            />
                        </div>
                    )}
                    {step !== "requestCode" && (
                        <div className="field-group">
                            <label htmlFor="password">{step === "signIn" ? "Password" : "New password"}</label>
                            <div className="password-wrap">
                                <input
                                    id="password"
                                    name="password"
                                    type={showPassword ? "text" : "password"}
                                    autoComplete={step === "signIn" ? "current-password" : "new-password"}
                                    minLength={step === "signIn" ? undefined : 12}
                                    placeholder={step === "signIn" ? "Enter your password" : "Minimum 12 characters"}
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
                    )}
                    <button className="button button-primary button-full" type="submit" disabled={submitting}>
                        {submitting ? "Please wait…" : { signIn: "Sign in to console", requestCode: "Send code", enterCode: "Set new password" }[step]}
                    </button>
                    <button
                        className="button button-ghost button-full"
                        type="button"
                        disabled={submitting}
                        onClick={() => openStep(step === "signIn" ? "requestCode" : "signIn")}
                    >
                        {step === "signIn" ? "Forgot password?" : "Back to sign in"}
                    </button>
                </form>

                {status.text && (
                    <p className={`message ${status.error ? "error" : ""}`} role="status" aria-live="polite">
                        {status.text}
                    </p>
                )}
            </div>
        </section>
    );
}
