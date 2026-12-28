const MAX_TRAIL_POINTS = 500;
const MAX_PLAN_WAYPOINTS = 200;
const DEFAULT_STALE_FLIGHT_MS = 2 * 60 * 1000;

function isValidCoordinate(lat, lng) {
    return typeof lat === "number"
        && Number.isFinite(lat)
        && lat >= -90
        && lat <= 90
        && typeof lng === "number"
        && Number.isFinite(lng)
        && lng >= -180
        && lng <= 180;
}

function sanitizeNumber(value, fallback = 0) {
    return typeof value === "number" && Number.isFinite(value) ? value : fallback;
}

function sanitizePlan(rawPlan) {
    if (!Array.isArray(rawPlan)) {
        return null;
    }
    const waypoints = [];
    for (const item of rawPlan.slice(0, MAX_PLAN_WAYPOINTS)) {
        const lat = Number(item?.lat);
        const lng = Number(item?.lng);
        if (!isValidCoordinate(lat, lng)) {
            continue;
        }
        waypoints.push({
            seq: waypoints.length + 1,
            lat,
            lng,
            alt: sanitizeNumber(Number(item?.alt), 0),
            command: typeof item?.command === "string" ? item.command.slice(0, 40) : "WAYPOINT",
        });
    }
    return waypoints;
}

function createLiveTelemetryStore() {
    const sessions = new Map();
    let staleFlightMs = DEFAULT_STALE_FLIGHT_MS;

    function setStaleSeconds(seconds) {
        staleFlightMs = seconds * 1000;
    }

    function updateTelemetry(user, payload) {
        const userId = user._id.toString();
        const active = payload?.active !== false;

        if (!active) {
            sessions.delete(userId);
            return null;
        }

        const lat = Number(payload?.lat);
        const lng = Number(payload?.lng);
        if (!isValidCoordinate(lat, lng)) {
            const error = new Error("Valid latitude (-90..90) and longitude (-180..180) are required.");
            error.statusCode = 400;
            throw error;
        }

        const now = Date.now();
        const existing = sessions.get(userId);
        const alt = sanitizeNumber(Number(payload?.alt), 0);
        const heading = ((sanitizeNumber(Number(payload?.heading), 0) % 360) + 360) % 360;
        const groundSpeed = Math.max(0, sanitizeNumber(Number(payload?.groundSpeed), 0));
        const battery = payload?.battery === undefined || payload?.battery === null
            ? null
            : Math.min(100, Math.max(0, sanitizeNumber(Number(payload.battery), 0)));
        const vehicleName = typeof payload?.vehicleName === "string" && payload.vehicleName.trim()
            ? payload.vehicleName.trim().slice(0, 64)
            : existing?.vehicleName || "Primary Vehicle";

        let plan = existing ? existing.plan : [];
        let planChanged = false;
        if (payload?.clearPlan === true) {
            planChanged = plan.length > 0;
            plan = [];
        } else if (Array.isArray(payload?.plan)) {
            const nextPlan = sanitizePlan(payload.plan) || [];
            if (nextPlan.length !== plan.length) {
                planChanged = true;
            } else if (nextPlan.length > 0) {
                const f0 = plan[0];
                const n0 = nextPlan[0];
                const fL = plan[plan.length - 1];
                const nL = nextPlan[nextPlan.length - 1];
                if (
                    Math.abs(f0.lat - n0.lat) > 1e-5
                    || Math.abs(f0.lng - n0.lng) > 1e-5
                    || Math.abs(fL.lat - nL.lat) > 1e-5
                    || Math.abs(fL.lng - nL.lng) > 1e-5
                ) {
                    planChanged = true;
                }
            }
            plan = nextPlan;
        }

        const shouldResetTrail = payload?.resetTrail === true
            || planChanged
            || (existing && now - existing.updatedAtMs > 20000);
        const trail = existing && !shouldResetTrail ? [...existing.trail] : [];
        const lastPoint = trail[trail.length - 1];
        const moved = !lastPoint
            || Math.abs(lastPoint.lat - lat) > 1e-6
            || Math.abs(lastPoint.lng - lng) > 1e-6
            || Math.abs(lastPoint.alt - alt) > 0.5;
        if (moved) {
            trail.push({ lat, lng, alt, timestamp: new Date(now).toISOString() });
            if (trail.length > MAX_TRAIL_POINTS) {
                trail.splice(0, trail.length - MAX_TRAIL_POINTS);
            }
        }

        const rawGf = payload?.geofence;
        const geofence = rawGf && typeof rawGf === "object"
            ? {
                enabled: Boolean(rawGf.enabled),
                breached: Boolean(rawGf.breached),
                distanceM: Math.max(0, sanitizeNumber(Number(rawGf.distanceM), 0)),
                limitM: Math.max(0, sanitizeNumber(Number(rawGf.limitM), 0)),
            }
            : (existing?.geofence || { enabled: false, breached: false, distanceM: 0, limitM: 0 });

        const rawAir = payload?.airspace;
        const airspace = rawAir && typeof rawAir === "object"
            ? {
                breached: Boolean(rawAir.breached),
                zoneType: typeof rawAir.zoneType === "string" ? rawAir.zoneType.slice(0, 40) : "green",
                facilityName: typeof rawAir.facilityName === "string" ? rawAir.facilityName.slice(0, 120) : "",
            }
            : (existing?.airspace || { breached: false, zoneType: "green", facilityName: "" });

        const session = {
            userId,
            username: user.username,
            email: user.email,
            vehicleName,
            position: { lat, lng, alt, heading, groundSpeed, battery },
            geofence,
            airspace,
            trail,
            plan,
            updatedAtMs: now,
            updatedAt: new Date(now).toISOString(),
        };

        sessions.set(userId, session);
        return session;
    }

    function listActiveFlights() {
        const now = Date.now();
        const flights = [];
        for (const [userId, session] of sessions.entries()) {
            if (now - session.updatedAtMs > staleFlightMs) {
                sessions.delete(userId);
                continue;
            }
            flights.push({
                userId: session.userId,
                username: session.username,
                email: session.email,
                vehicleName: session.vehicleName,
                position: session.position,
                geofence: session.geofence || { enabled: false, breached: false, distanceM: 0, limitM: 0 },
                airspace: session.airspace || { breached: false, zoneType: "green", facilityName: "" },
                trail: session.trail,
                plan: session.plan,
                updatedAt: session.updatedAt,
            });
        }
        flights.sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));
        return flights;
    }

    function removeUser(userId) {
        sessions.delete(String(userId));
    }

    return {
        setStaleSeconds,
        updateTelemetry,
        listActiveFlights,
        removeUser,
    };
}

module.exports = { createLiveTelemetryStore, sanitizePlan };
