import React, { useEffect, useState } from "react";
import { apiRequest } from "../api";
import Banner from "../components/Banner";
import ListState from "../components/ListState";
import PageHeader from "../components/PageHeader";
import { useData } from "../hooks";

const GROUPS = [
    {
        title: "Accounts",
        fields: [
            { key: "allowRegistration", label: "Let new users create an account", help: "Turn this off to stop new sign-ups. Current users are not affected." },
        ],
    },
    {
        title: "Alerts",
        fields: [
            { key: "alertLowBatteryPercent", label: "Warn about a low battery at", unit: "%", min: 5, max: 50, help: "An alert is raised when a drone's battery drops to this level." },
            { key: "emailCriticalAlerts", label: "Email administrators about critical alerts", help: "Sent for geofence and red zone breaches, and a very low battery." },
        ],
    },
    {
        title: "Flights and logs",
        fields: [
            { key: "emailFlightLogs", label: "Email pilots their flight logs after a mission", help: "The CSV and BIN files are sent to the pilot's own email address." },
            { key: "telemetryStaleSeconds", label: "Remove a drone from the live map after", unit: "seconds without contact", min: 10, max: 3600 },
            { key: "maxLogSizeMb", label: "Largest flight log a user can upload", unit: "MB", min: 10, max: 2048 },
            { key: "autoArchiveDays", label: "Mark flight logs as archived after", unit: "days", min: 1, max: 3650, help: "Only the label changes. The files are kept." },
        ],
    },
];
const FIELDS = GROUPS.flatMap((group) => group.fields);

function pick(settings) {
    return Object.fromEntries(FIELDS.map(({ key, unit }) => [key, unit ? String(settings[key]) : Boolean(settings[key])]));
}

export default function SettingsView({ token }) {
    const { data, error, loading, reload } = useData("/api/admin/settings", token);
    const [saved, setSaved] = useState(null);
    const [values, setValues] = useState(null);
    const [banner, setBanner] = useState(null);
    const [saving, setSaving] = useState(false);
    const hasChanges = values !== null && FIELDS.some(({ key }) => values[key] !== saved[key]);

    useEffect(() => {
        if (!data) return;
        setSaved(pick(data.settings));
        setValues(pick(data.settings));
    }, [data]);

    async function handleSubmit(e) {
        e.preventDefault();
        setSaving(true);
        try {
            await apiRequest("/api/admin/settings", token, {
                method: "PATCH",
                body: JSON.stringify(Object.fromEntries(FIELDS.map(({ key, unit }) => [key, unit ? Number(values[key]) : values[key]]))),
            });
            setSaved(values);
            setBanner({ tone: "success", text: "Your changes were saved." });
        } catch (err) {
            setBanner({ tone: "error", text: err.message });
        } finally {
            setSaving(false);
        }
    }

    return (
        <div>
            <PageHeader section="settings" title="Settings" description="These apply to everyone who uses IZI GCS." />
            <Banner banner={banner} onClose={() => setBanner(null)} />
            <ListState loading={loading} error={error} isEmpty={!values} onRetry={reload} />
            {values && !error && (
                <form onSubmit={handleSubmit}>
                    <div className="settings-grid">
                        {GROUPS.map((group) => (
                            <section key={group.title} className="card settings-group">
                                <h2>{group.title}</h2>
                                {group.fields.map((field) => (
                                    <div key={field.key} className="setting">
                                        <div>
                                            <label htmlFor={`set-${field.key}`}>{field.label}</label>
                                            {field.help && <p id={`help-${field.key}`} className="muted">{field.help}</p>}
                                        </div>
                                        {field.unit ? (
                                            <div className="setting-number">
                                                <input
                                                    id={`set-${field.key}`}
                                                    type="number"
                                                    min={field.min}
                                                    max={field.max}
                                                    required
                                                    aria-describedby={field.help ? `help-${field.key}` : undefined}
                                                    value={values[field.key]}
                                                    onChange={(e) => setValues({ ...values, [field.key]: e.target.value })}
                                                />
                                                <span className="muted">{field.unit}</span>
                                            </div>
                                        ) : (
                                            <input
                                                id={`set-${field.key}`}
                                                className="switch"
                                                type="checkbox"
                                                role="switch"
                                                aria-describedby={field.help ? `help-${field.key}` : undefined}
                                                checked={values[field.key]}
                                                onChange={(e) => setValues({ ...values, [field.key]: e.target.checked })}
                                            />
                                        )}
                                    </div>
                                ))}
                            </section>
                        ))}
                    </div>
                    <div className={`save-bar ${hasChanges ? "has-changes" : ""}`}>
                        <span className="muted">{hasChanges ? "You have unsaved changes." : "No unsaved changes."}</span>
                        <button className="button button-ghost" type="button" disabled={!hasChanges || saving} onClick={() => setValues(saved)}>Undo</button>
                        <button className="button button-primary" type="submit" disabled={!hasChanges || saving}>{saving ? "Saving…" : "Save changes"}</button>
                    </div>
                </form>
            )}
        </div>
    );
}
