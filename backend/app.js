const cors = require("cors");
const express = require("express");
const rateLimit = require("express-rate-limit");
const helmet = require("helmet");
const path = require("node:path");

const { createAuthenticate } = require("./middleware/authenticate");
const { createAdminRouter } = require("./routes/admin");
const { createAuthRouter } = require("./routes/auth");
const { createFleetRouter } = require("./routes/fleet");
const { createAlertNotifier } = require("./services/alertNotifier");
const { createDeletedItems } = require("./services/deletedItems");
const { createEmailVerification } = require("./services/emailVerification");
const { createFlightLogEmailer } = require("./services/flightLogEmailer");
const { createLiveTelemetryStore } = require("./services/liveTelemetry");
const { createSettingsStore } = require("./services/systemSettings");

function createApp({
    User,
    FlightLog,
    FlightPlan = null,
    Drone = null,
    Feedback = null,
    Alert = null,
    AuditLog = null,
    SystemSetting = null,
    DeletedItem = null,
    SplashDetection = null,
    gridFsBucket,
    jwtSecret,
    mailer = null,
    trustedProxies = 0,
    isDatabaseReady = () => true,
}) {
    const app = express();
    // Without this, everyone behind the host's proxy shares one sign-in limit
    app.set("trust proxy", trustedProxies);
    const authenticate = createAuthenticate(User, jwtSecret);
    const liveTelemetry = createLiveTelemetryStore();
    const settings = createSettingsStore({
        SystemSetting,
        onChange: ({ telemetryStaleSeconds }) => liveTelemetry.setStaleSeconds(telemetryStaleSeconds),
    });
    app.locals.settings = settings;
    const deletedItems = createDeletedItems({ DeletedItem, FlightLog, FlightPlan, gridFsBucket });
    app.locals.deletedItems = deletedItems;
    const flightLogEmailer = createFlightLogEmailer({ User, FlightLog, FlightPlan, gridFsBucket, mailer, settings });
    app.locals.flightLogEmailer = flightLogEmailer;
    const authLimiter = rateLimit({
        windowMs: 15 * 60 * 1000,
        limit: 20,
        standardHeaders: "draft-8",
        legacyHeaders: false,
        message: { message: "Too many sign-in attempts. Try again in a few minutes." },
    });

    app.disable("x-powered-by");
    app.use(helmet({
        contentSecurityPolicy: {
            directives: {
                ...helmet.contentSecurityPolicy.getDefaultDirectives(),
                "script-src": [
                    "'self'",
                    "'unsafe-inline'",
                    "'unsafe-eval'",
                    "https://*.mappls.com",
                    "https://*.mapmyindia.com",
                    "blob:",
                ],
                "style-src": [
                    "'self'",
                    "'unsafe-inline'",
                    "https://*.mappls.com",
                    "https://*.mapmyindia.com",
                ],
                "connect-src": [
                    "'self'",
                    "https://*.mappls.com",
                    "https://*.mapmyindia.com",
                    "https://airspacemap-6wzh.onrender.com",
                    "https://ipwho.is",
                ],
                "worker-src": ["'self'", "blob:"],
                "img-src": [
                    "'self'",
                    "data:",
                    "blob:",
                    "https://basemaps.cartocdn.com",
                    "https://*.basemaps.cartocdn.com",
                    "https://tile.openstreetmap.org",
                    "https://*.tile.openstreetmap.org",
                    "https://*.mappls.com",
                    "https://*.mapmyindia.com",
                ],
            },
        },
    }));
    app.use(cors({
        origin: true,
        methods: ["GET", "POST", "PUT", "PATCH", "DELETE"],
        allowedHeaders: ["Content-Type", "Authorization"],
    }));
    app.use(express.json({ limit: "32kb" }));
    app.get("/api/health", (req, res) => {
        const ready = isDatabaseReady();
        return res.status(ready ? 200 : 503).json({ status: ready ? "ok" : "database unavailable" });
    });
    app.use("/api/auth", authLimiter, createAuthRouter({ User, jwtSecret, mailer, settings }));
    app.use("/api/fleet", createFleetRouter({
        FlightLog,
        FlightPlan,
        Drone,
        Feedback,
        Alert,
        SplashDetection,
        authenticate,
        liveTelemetry,
        settings,
        alertNotifier: createAlertNotifier({ User, mailer, settings }),
        deletedItems,
        flightLogEmailer,
        gridFsBucket,
    }));
    app.use("/api/admin", createAdminRouter({
        User,
        FlightLog,
        FlightPlan,
        Drone,
        Feedback,
        Alert,
        AuditLog,
        DeletedItem,
        SplashDetection,
        deletedItems,
        settings,
        emailVerification: createEmailVerification({ User, mailer, secret: jwtSecret }),
        gridFsBucket,
        authenticate,
        liveTelemetry,
        getSystemHealth: () => ({
            tileCacheSize: tileCache.size,
            activeTelemetrySessions: liveTelemetry.listActiveFlights().length,
            gridFsReady: Boolean(gridFsBucket),
        }),
    }));
    const EMPTY_PNG = Buffer.from(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=",
        "base64",
    );
    const tileCache = new Map();
    async function serveCachedTile(res, cacheKey, upstreamUrl, allowEmptyOn404 = false) {
        const cached = tileCache.get(cacheKey);
        if (cached) {
            res.setHeader("Content-Type", cached.contentType);
            res.setHeader("Cache-Control", "public, max-age=86400");
            return res.send(cached.buffer);
        }

        try {
            const upstream = await fetch(upstreamUrl, {
                headers: {
                    "User-Agent": "IZI-GCS-AdminConsole/1.0 (https://github.com/izi-gcs)",
                    Accept: "image/png,image/jpeg,image/*;q=0.8",
                },
            });
            if (!upstream.ok) {
                if (allowEmptyOn404 && upstream.status === 404) {
                    res.setHeader("Content-Type", "image/png");
                    res.setHeader("Cache-Control", "public, max-age=86400");
                    return res.send(EMPTY_PNG);
                }
                return res.status(upstream.status).end();
            }
            const arrayBuffer = await upstream.arrayBuffer();
            const buffer = Buffer.from(arrayBuffer);
            const contentType = upstream.headers.get("content-type") || "image/png";
            if (tileCache.size >= 800) {
                const oldestKey = tileCache.keys().next().value;
                tileCache.delete(oldestKey);
            }
            tileCache.set(cacheKey, { buffer, contentType });
            res.setHeader("Content-Type", contentType);
            res.setHeader("Cache-Control", "public, max-age=86400");
            return res.send(buffer);
        } catch {
            return res.status(502).end();
        }
    }

    app.get("/admin/tiles/:layer/:z/:x/:y.png", async (req, res) => {
        const layer = req.params.layer;
        const z = Number(req.params.z);
        const x = Number(req.params.x);
        const y = Number(req.params.y);
        const maxTile = 2 ** z;
        if (!Number.isInteger(z) || z < 0 || z > 19
            || !Number.isInteger(x) || x < 0 || x >= maxTile
            || !Number.isInteger(y) || y < 0 || y >= maxTile) {
            return res.status(400).end();
        }

        let upstreamUrl;
        if (layer === "satellite") {
            upstreamUrl = `https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/${z}/${y}/${x}`;
        } else if (layer === "labels") {
            upstreamUrl = `https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/${z}/${y}/${x}`;
        } else if (layer === "osm") {
            upstreamUrl = `https://tile.openstreetmap.org/${z}/${x}/${y}.png`;
        } else {
            return res.status(404).end();
        }

        return serveCachedTile(res, `${layer}/${z}/${x}/${y}`, upstreamUrl, layer === "labels");
    });

    app.get("/admin/tiles/:z/:x/:y.png", async (req, res) => {
        const z = Number(req.params.z);
        const x = Number(req.params.x);
        const y = Number(req.params.y);
        const maxTile = 2 ** z;
        if (!Number.isInteger(z) || z < 0 || z > 19
            || !Number.isInteger(x) || x < 0 || x >= maxTile
            || !Number.isInteger(y) || y < 0 || y >= maxTile) {
            return res.status(400).end();
        }
        return serveCachedTile(res, `osm/${z}/${x}/${y}`, `https://tile.openstreetmap.org/${z}/${x}/${y}.png`);
    });

    const reactDistDir = path.join(__dirname, "..", "admin-panel", "dist");
    app.use("/admin", express.static(reactDistDir, { index: "index.html" }));

    app.use((error, req, res, next) => {
        if (res.headersSent) {
            return next(error);
        }
        if (error instanceof SyntaxError && error.status === 400 && "body" in error) {
            return res.status(400).json({ message: "Request body must be valid JSON." });
        }

        const statusCode = error.statusCode || error.status || 500;
        const message = statusCode >= 500 ? "The server could not complete the request." : error.message;
        return res.status(statusCode).json({ message });
    });

    return app;
}

module.exports = { createApp };
