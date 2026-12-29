const CACHE_MS = 30 * 1000;

const DEFAULT_SETTINGS = Object.freeze({
    telemetryStaleSeconds: 120,
    maxLogSizeMb: 500,
    autoArchiveDays: 90,
    alertLowBatteryPercent: 20,
    allowRegistration: true,
    emailCriticalAlerts: true,
    emailFlightLogs: true,
});

const NUMBER_LIMITS = {
    telemetryStaleSeconds: [10, 3600],
    maxLogSizeMb: [10, 2048],
    autoArchiveDays: [1, 3650],
    alertLowBatteryPercent: [5, 50],
};

function pickSettings(source) {
    return Object.fromEntries(Object.entries(DEFAULT_SETTINGS).map(([key, fallback]) => [key, source?.[key] ?? fallback]));
}

// Cached because live telemetry reads the settings several times a second.
function createSettingsStore({ SystemSetting = null, onChange = () => {} }) {
    let current = { ...DEFAULT_SETTINGS };
    let loadedAt = 0;

    function apply(settings) {
        current = settings;
        loadedAt = Date.now();
        onChange(current);
        return current;
    }

    async function get() {
        if (!SystemSetting || Date.now() - loadedAt < CACHE_MS) {
            return current;
        }
        return apply(pickSettings(await SystemSetting.findOne({ key: "global" }).lean()));
    }

    // Values that are left out keep their current setting.
    async function update(changes) {
        const next = { ...await get() };
        for (const [key, [min, max]] of Object.entries(NUMBER_LIMITS)) {
            if (changes?.[key] !== undefined) {
                const value = Number(changes[key]);
                if (!Number.isFinite(value)) {
                    const error = new Error("Settings must be numbers.");
                    error.statusCode = 400;
                    throw error;
                }
                next[key] = Math.min(max, Math.max(min, value));
            }
        }
        for (const key of ["allowRegistration", "emailCriticalAlerts", "emailFlightLogs"]) {
            if (typeof changes?.[key] === "boolean") {
                next[key] = changes[key];
            }
        }
        if (SystemSetting) {
            await SystemSetting.findOneAndUpdate({ key: "global" }, { $set: next }, { upsert: true });
        }
        return apply(next);
    }

    return { get, update };
}

// Archiving only changes the label shown to administrators; the file is kept.
async function archiveOldLogs(FlightLog, settings) {
    const { autoArchiveDays } = await settings.get();
    const cutoff = new Date(Date.now() - autoArchiveDays * 24 * 60 * 60 * 1000);
    const result = await FlightLog.updateMany(
        { recordedAt: { $lt: cutoff }, lifecycleStatus: { $ne: "archived" } },
        { $set: { lifecycleStatus: "archived" } },
    );
    return result.modifiedCount;
}

module.exports = { archiveOldLogs, createSettingsStore };
