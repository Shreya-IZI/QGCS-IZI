import React, { useEffect, useState } from "react";
import { apiRequest } from "../api";

export default function SettingsView({ token }) {
    const [stale, setStale] = useState(120);
    const [maxLog, setMaxLog] = useState(500);
    const [archiveDays, setArchiveDays] = useState(90);
    const [lowBattery, setLowBattery] = useState(20);
    const [allowReg, setAllowReg] = useState(true);
    const [emailAlerts, setEmailAlerts] = useState(true);
    const [loaded, setLoaded] = useState(false);
    const [msg, setMsg] = useState(null);

    useEffect(() => {
        apiRequest("/api/admin/settings", token).then((res) => {
            const s = res.settings;
            setStale(s.telemetryStaleSeconds);
            setMaxLog(s.maxLogSizeMb);
            setArchiveDays(s.autoArchiveDays);
            setLowBattery(s.alertLowBatteryPercent);
            setAllowReg(Boolean(s.allowRegistration));
            setEmailAlerts(Boolean(s.emailCriticalAlerts));
            setLoaded(true);
        }).catch((err) => setMsg({ error: true, text: err.message }));
    }, [token]);

    async function handleSubmit(e) {
        e.preventDefault();
        try {
            await apiRequest("/api/admin/settings", token, {
                method: "PATCH",
                body: JSON.stringify({
                    telemetryStaleSeconds: Number(stale),
                    maxLogSizeMb: Number(maxLog),
                    autoArchiveDays: Number(archiveDays),
                    alertLowBatteryPercent: Number(lowBattery),
                    allowRegistration: allowReg,
                    emailCriticalAlerts: emailAlerts,
                }),
            });
            setMsg({ error: false, text: "Settings saved." });
        } catch (err) {
            setMsg({ error: true, text: err.message });
        }
    }

    return (
        <div>
            <div className="page-heading">
                <div className="heading-title-wrap">
                    <span className="heading-icon" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                            <circle cx="12" cy="12" r="3" />
                            <path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1 0 2.83 2 2 0 0 1-2.83 0l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83 0 2 2 0 0 1 0-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 0-2.83 2 2 0 0 1 2.83 0l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 0 2 2 0 0 1 0 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z" />
                        </svg>
                    </span>
                    <div>
                        <h1>Settings</h1>
                        <p className="muted">Configure global telemetry thresholds, log limits, and account policies.</p>
                    </div>
                </div>
            </div>

            <section className="users-panel card">
                <form className="settings-form" onSubmit={handleSubmit}>
                    <div className="settings-grid">
                        <div className="field-group"><label htmlFor="set-stale">Telemetry stale timeout (seconds)</label><input id="set-stale" type="number" min={10} max={3600} value={stale} onChange={(e) => setStale(e.target.value)} required /></div>
                        <div className="field-group"><label htmlFor="set-max-log">Max flight log size (MB)</label><input id="set-max-log" type="number" min={10} max={2048} value={maxLog} onChange={(e) => setMaxLog(e.target.value)} required /></div>
                        <div className="field-group"><label htmlFor="set-archive">Auto-archive logs after (days)</label><input id="set-archive" type="number" min={1} max={3650} value={archiveDays} onChange={(e) => setArchiveDays(e.target.value)} required /></div>
                        <div className="field-group"><label htmlFor="set-battery">Low battery alert threshold (%)</label><input id="set-battery" type="number" min={5} max={50} value={lowBattery} onChange={(e) => setLowBattery(e.target.value)} required /></div>
                    </div>
                    <p className="muted">Archived logs are only relabelled. Their files are kept.</p>
                    <label className="checkbox-row">
                        <input type="checkbox" checked={allowReg} onChange={(e) => setAllowReg(e.target.checked)} />
                        <span>Allow new operator registrations</span>
                    </label>
                    <label className="checkbox-row">
                        <input type="checkbox" checked={emailAlerts} onChange={(e) => setEmailAlerts(e.target.checked)} />
                        <span>Email administrators about critical alerts (geofence, red zone, very low battery)</span>
                    </label>
                    <div className="modal-actions">
                        <button className="button button-primary" type="submit" disabled={!loaded}>Save Settings</button>
                    </div>
                </form>
                {msg && <p className={`message ${msg.error ? "error" : ""}`} role="status" aria-live="polite">{msg.text}</p>}
            </section>
        </div>
    );
}
