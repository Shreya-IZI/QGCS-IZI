const INCIDENT_GAP_MS = 10 * 60 * 1000;
const RETRY_DELAY_MS = 60 * 1000;

// Emails administrators once for each incident. The same problem counts as a new incident after it
// has been absent for a while, because telemetry repeats it every second while it lasts.
function createAlertNotifier({ User, mailer, settings }) {
    const incidents = new Map();

    async function emailAdministrators(alert, user, position) {
        const { emailCriticalAlerts } = await settings.get();
        if (!emailCriticalAlerts) {
            return;
        }
        const admins = await User.find({ role: "admin", status: "active", emailVerified: { $ne: false } }).select("email").lean();
        const results = await Promise.allSettled(admins.map((admin) => mailer.sendCriticalAlert({
            to: admin.email,
            title: alert.title,
            message: alert.message,
            pilot: user.username,
            droneName: alert.droneName,
            position,
            time: new Date(),
        })));
        if (results.length > 0 && results.every((result) => result.status === "rejected")) {
            throw results[0].reason;
        }
    }

    function notifyCritical(alert, user, position) {
        if (!mailer) {
            return;
        }
        const now = Date.now();
        for (const [key, incident] of incidents) {
            if (now - incident.seenAt > INCIDENT_GAP_MS) {
                incidents.delete(key);
            }
        }
        const key = `${user._id}|${alert.droneName}|${alert.category}`;
        const incident = incidents.get(key) || { retryAt: 0 };
        incident.seenAt = now;
        incidents.set(key, incident);
        if (now < incident.retryAt) {
            return;
        }
        incident.retryAt = Infinity;
        emailAdministrators(alert, user, position).catch((error) => {
            console.error(`A critical alert could not be emailed (${error?.code || error?.name || "UnknownError"}).`);
            incident.retryAt = Date.now() + RETRY_DELAY_MS;
        });
    }

    return { notifyCritical };
}

module.exports = { createAlertNotifier };
