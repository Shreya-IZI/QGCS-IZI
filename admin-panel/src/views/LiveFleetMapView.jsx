import React, { useCallback, useEffect, useRef, useState } from "react";
import { apiRequest, missionStatusLabel } from "../api";

const TILE_SIZE = 256;
const MAPPLS_API_KEY = import.meta.env.VITE_MAPPLS_API_KEY || "";
let mapplsLoadPromise = null;

function loadMapplsAirspaceSdk(apiKey) {
    if (!apiKey) {
        return Promise.reject(new Error("Mappls API key is not configured (set VITE_MAPPLS_API_KEY)."));
    }
    if (window.mappls && window.mappls.Map) {
        return Promise.resolve(window.mappls);
    }
    if (mapplsLoadPromise) {
        return mapplsLoadPromise;
    }
    mapplsLoadPromise = new Promise((resolve, reject) => {
        const existing = document.querySelector('script[data-mappls-airspace="true"]');
        if (existing && window.mappls && window.mappls.Map) {
            resolve(window.mappls);
            return;
        }
        window.initmap = () => {
            if (window.mappls && window.mappls.Map) {
                resolve(window.mappls);
            } else {
                mapplsLoadPromise = null;
                reject(new Error("Mappls SDK initialized without mappls.Map"));
            }
        };
        const script = document.createElement("script");
        script.src = `https://apis.mappls.com/advancedmaps/api/${encodeURIComponent(apiKey)}/map_sdk?layer=vector&v=3.0&libraries=geoanalytics&callback=initmap&airspacelayers`;
        script.async = true;
        script.defer = true;
        script.dataset.mapplsAirspace = "true";
        script.onerror = () => {
            mapplsLoadPromise = null;
            reject(new Error("Failed to load Mappls Airspace SDK. Check API key or network."));
        };
        document.head.appendChild(script);
    });
    return mapplsLoadPromise;
}

function latLngToWorld(lat, lng, zoom) {
    const scale = TILE_SIZE * Math.pow(2, zoom);
    const clampedLat = Math.max(-85.0511, Math.min(85.0511, lat));
    const sinLat = Math.sin((clampedLat * Math.PI) / 180);
    return {
        x: ((lng + 180) / 360) * scale,
        y: (0.5 - Math.log((1 + sinLat) / (1 - sinLat)) / (4 * Math.PI)) * scale,
    };
}

function worldToLatLng(x, y, zoom) {
    const scale = TILE_SIZE * Math.pow(2, zoom);
    const lng = (x / scale) * 360 - 180;
    const n = Math.PI - (2 * Math.PI * y) / scale;
    const lat = (180 / Math.PI) * Math.atan(0.5 * (Math.exp(n) - Math.exp(-n)));
    return { lat, lng };
}

export default function LiveFleetMapView({
    token,
    initialSelectedPlanId = "",
    initialSimulateMissionId = "",
    onConsumeAutoSimulate,
    onLiveCountChange,
}) {
    const [flights, setFlights] = useState([]);
    const [savedPlans, setSavedPlans] = useState([]);
    const [selectedFlightUserId, setSelectedFlightUserId] = useState("");
    const [selectedPlanId, setSelectedPlanId] = useState(initialSelectedPlanId);
    const [layer, setLayer] = useState("satellite");
    const [zoom, setZoom] = useState(12);
    const [center, setCenter] = useState({ lat: 12.9716, lng: 77.5946 });
    const [currentLocation, setCurrentLocation] = useState(null);
    const [simulating, setSimulating] = useState(false);
    const [simulatingMissionId, setSimulatingMissionId] = useState("");

    const canvasRef = useRef(null);
    const mapplsContainerRef = useRef(null);
    const mapplsMapRef = useRef(null);
    const mapplsOverlaysRef = useRef([]);
    const [mapplsState, setMapplsState] = useState({ loading: false, error: "", ready: false });
    const tilesRef = useRef(new Map());
    const dragRef = useRef({ active: false, startX: 0, startY: 0, originLat: 12.9716, originLng: 77.5946 });
    const hasAutoFittedRef = useRef(false);
    const demoStepRef = useRef(0);

    useEffect(() => {
        const canvas = canvasRef.current;
        if (!canvas) return undefined;
        const handleWheel = (e) => {
            e.preventDefault();
            setZoom((z) => Math.max(2, Math.min(18, z + (e.deltaY < 0 ? 1 : -1))));
        };
        canvas.addEventListener("wheel", handleWheel, { passive: false });
        return () => canvas.removeEventListener("wheel", handleWheel);
    }, [layer]);

    const fitAll = useCallback((fl = flights, sp = savedPlans) => {
        const points = [];
        for (const f of fl) {
            if (f.position) points.push(f.position);
            for (const p of f.trail || []) points.push(p);
            for (const w of f.plan || []) points.push(w);
        }
        for (const s of sp) {
            for (const w of s.waypoints || []) points.push(w);
        }
        if (points.length === 0) return;

        let minLat = Infinity;
        let maxLat = -Infinity;
        let minLng = Infinity;
        let maxLng = -Infinity;
        for (const pt of points) {
            minLat = Math.min(minLat, pt.lat);
            maxLat = Math.max(maxLat, pt.lat);
            minLng = Math.min(minLng, pt.lng);
            maxLng = Math.max(maxLng, pt.lng);
        }
        setCenter({ lat: (minLat + maxLat) / 2, lng: (minLng + maxLng) / 2 });
        const span = Math.max(maxLat - minLat, maxLng - minLng);
        setZoom(span < 0.002 ? 16 : span < 0.01 ? 14 : span < 0.05 ? 12 : span < 0.25 ? 10 : 8);
    }, [flights, savedPlans]);

    const loadLiveFlights = useCallback(async () => {
        try {
            const res = await apiRequest("/api/admin/live-flights", token);
            const fl = res.flights || [];
            const sp = res.savedPlans || [];
            setFlights(fl);
            setSavedPlans(sp);
            onLiveCountChange?.(fl.length);
            if ((fl.length > 0 || sp.length > 0) && !hasAutoFittedRef.current) {
                hasAutoFittedRef.current = true;
                const focusedPlan = selectedPlanId ? sp.find((p) => p.id === selectedPlanId) : null;
                if (focusedPlan && Array.isArray(focusedPlan.waypoints) && focusedPlan.waypoints.length > 0) {
                    fitAll([], [focusedPlan]);
                } else {
                    if (fl.length > 0) setSelectedFlightUserId(fl[0].userId);
                    fitAll(fl, sp);
                }
            }
        } catch {
            // Ignore transient polling errors
        }
    }, [token, onLiveCountChange, fitAll, selectedPlanId]);

    const centerOnCurrentLocation = useCallback((forceCenter = false) => {
        const applyLocation = (lat, lng) => {
            if (!Number.isFinite(lat) || !Number.isFinite(lng)) return;
            const loc = { lat, lng };
            setCurrentLocation(loc);
            if (forceCenter || !hasAutoFittedRef.current) {
                setCenter(loc);
            }
        };

        const fetchIpFallback = () => {
            fetch("https://ipwho.is/")
                .then((r) => (r.ok ? r.json() : null))
                .then((geo) => {
                    if (geo?.success && typeof geo.latitude === "number" && typeof geo.longitude === "number") {
                        applyLocation(geo.latitude, geo.longitude);
                    }
                })
                .catch(() => {
                    // Ignore geolocation fallback errors
                });
        };

        if (typeof navigator !== "undefined" && navigator.geolocation) {
            navigator.geolocation.getCurrentPosition(
                (pos) => applyLocation(pos.coords.latitude, pos.coords.longitude),
                () => fetchIpFallback(),
                { enableHighAccuracy: true, timeout: 6000, maximumAge: 60000 }
            );
        } else {
            fetchIpFallback();
        }
    }, []);

    useEffect(() => {
        centerOnCurrentLocation(false);
    }, [centerOnCurrentLocation]);

    useEffect(() => {
        loadLiveFlights();
        const timer = window.setInterval(loadLiveFlights, 3000);
        return () => window.clearInterval(timer);
    }, [loadLiveFlights]);

    useEffect(() => {
        if (!initialSimulateMissionId) return;
        demoStepRef.current = 0;
        hasAutoFittedRef.current = false;
        setSelectedPlanId(initialSimulateMissionId);
        setSimulatingMissionId(initialSimulateMissionId);
        setSimulating(true);
        onConsumeAutoSimulate?.();
    }, [initialSimulateMissionId, onConsumeAutoSimulate]);

    useEffect(() => {
        if (!simulating) return undefined;
        let cancelled = false;
        const step = async () => {
            if (cancelled) return;
            await apiRequest("/api/admin/live-flights/demo", token, {
                method: "POST",
                body: JSON.stringify({
                    step: demoStepRef.current++,
                    missionId: simulatingMissionId || selectedPlanId || undefined,
                }),
            });
            loadLiveFlights();
        };
        step();
        const timer = window.setInterval(step, 1200);
        return () => {
            cancelled = true;
            window.clearInterval(timer);
        };
    }, [simulating, simulatingMissionId, selectedPlanId, token, loadLiveFlights]);

    useEffect(() => {
        if (layer !== "airspace") {
            mapplsOverlaysRef.current.forEach((o) => {
                try { o?.remove?.(); } catch { /* ignore */ }
            });
            mapplsOverlaysRef.current = [];
            if (mapplsMapRef.current) {
                try { mapplsMapRef.current.remove?.(); } catch { /* ignore */ }
                mapplsMapRef.current = null;
            }
            setMapplsState({ loading: false, error: "", ready: false });
            return undefined;
        }

        let cancelled = false;
        setMapplsState({ loading: true, error: "", ready: false });

        loadMapplsAirspaceSdk(MAPPLS_API_KEY)
            .then((mappls) => {
                if (cancelled || !mapplsContainerRef.current) return;
                const map = new mappls.Map(mapplsContainerRef.current, {
                    center: [center.lat, center.lng],
                    zoom,
                    zoomControl: false,
                    location: false,
                });
                mapplsMapRef.current = map;
                const markReady = () => {
                    if (!cancelled) {
                        setMapplsState({ loading: false, error: "", ready: true });
                    }
                };
                if (typeof map.on === "function") {
                    map.on("load", markReady);
                } else {
                    markReady();
                }
            })
            .catch((err) => {
                if (!cancelled) {
                    setMapplsState({
                        loading: false,
                        error: err?.message || "Unable to load Mappls India Airspace Map.",
                        ready: false,
                    });
                }
            });

        return () => {
            cancelled = true;
            mapplsOverlaysRef.current.forEach((o) => {
                try { o?.remove?.(); } catch { /* ignore */ }
            });
            mapplsOverlaysRef.current = [];
            if (mapplsMapRef.current) {
                try { mapplsMapRef.current.remove?.(); } catch { /* ignore */ }
                mapplsMapRef.current = null;
            }
        };
    }, [layer]);

    useEffect(() => {
        if (layer !== "airspace" || !mapplsMapRef.current || !mapplsState.ready) return;
        const map = mapplsMapRef.current;
        try {
            map.setCenter?.([center.lat, center.lng]);
            map.setZoom?.(zoom);
        } catch {
            // Ignore transient map state errors
        }
    }, [layer, center, zoom, mapplsState.ready]);

    useEffect(() => {
        if (layer !== "airspace" || !mapplsMapRef.current || !mapplsState.ready || !window.mappls) return;
        const map = mapplsMapRef.current;

        mapplsOverlaysRef.current.forEach((o) => {
            try { o?.remove?.(); } catch { /* ignore */ }
        });
        mapplsOverlaysRef.current = [];

        const created = [];
        const addPolyline = (points, color, weight, opacity) => {
            if (!points || points.length < 2 || !window.mappls.Polyline) return;
            try {
                const line = new window.mappls.Polyline({
                    map,
                    path: points.map((p) => ({ lat: p.lat, lng: p.lng })),
                    strokeColor: color,
                    strokeWeight: weight,
                    strokeOpacity: opacity,
                    fitbounds: false,
                });
                created.push(line);
            } catch {
                // Ignore overlay errors
            }
        };

        const activeIds = new Set(flights.map((f) => f.userId));
        for (const s of savedPlans) {
            if (!activeIds.has(s.userId)) {
                addPolyline(s.waypoints, "#a78bfa", s.id === selectedPlanId ? 3 : 2, 0.7);
            }
        }

        for (const f of flights) {
            const isSel = f.userId === selectedFlightUserId;
            addPolyline(f.plan, "#a78bfa", isSel ? 3 : 2, 0.8);
            addPolyline(f.trail, "#22c55e", isSel ? 4 : 3, 0.9);
            if (f.position && window.mappls.Marker) {
                try {
                    const marker = new window.mappls.Marker({
                        map,
                        position: { lat: f.position.lat, lng: f.position.lng },
                        draggable: false,
                        popupHtml: `<strong>${f.username}</strong><br/>Alt: ${Math.round(f.position.alt)} m<br/>Speed: ${f.position.groundSpeed.toFixed(1)} m/s`,
                    });
                    created.push(marker);
                } catch {
                    // Ignore marker errors
                }
            }
        }

        mapplsOverlaysRef.current = created;
    }, [layer, mapplsState.ready, flights, savedPlans, selectedFlightUserId, selectedPlanId]);

    const drawMap = useCallback(() => {
        if (layer === "airspace") return;
        const canvas = canvasRef.current;
        if (!canvas) return;
        const rect = canvas.getBoundingClientRect();
        if (rect.width === 0 || rect.height === 0) return;

        const dpr = window.devicePixelRatio || 1;
        const width = Math.round(rect.width);
        const height = Math.round(rect.height);
        if (canvas.width !== width * dpr || canvas.height !== height * dpr) {
            canvas.width = width * dpr;
            canvas.height = height * dpr;
        }

        const ctx = canvas.getContext("2d");
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
        ctx.fillStyle = "#06090f";
        ctx.fillRect(0, 0, width, height);

        const tileZoom = Math.max(2, Math.min(18, Math.round(zoom)));
        const centerWorld = latLngToWorld(center.lat, center.lng, tileZoom);
        const topLeftX = centerWorld.x - width / 2;
        const topLeftY = centerWorld.y - height / 2;
        const startX = Math.floor(topLeftX / TILE_SIZE);
        const endX = Math.floor((topLeftX + width) / TILE_SIZE);
        const startY = Math.floor(topLeftY / TILE_SIZE);
        const endY = Math.floor((topLeftY + height) / TILE_SIZE);

        const getTile = (lyr, z, x, y) => {
            const maxTile = Math.pow(2, z);
            const wx = ((x % maxTile) + maxTile) % maxTile;
            if (y < 0 || y >= maxTile) return null;
            const key = `${lyr}/${z}/${wx}/${y}`;
            if (tilesRef.current.has(key)) return tilesRef.current.get(key);
            const img = new Image();
            const entry = { img, loaded: false, failed: false };
            img.onload = () => {
                entry.loaded = true;
                drawMap();
            };
            img.onerror = () => {
                entry.failed = true;
            };
            img.src = `/admin/tiles/${lyr}/${z}/${wx}/${y}.png`;
            tilesRef.current.set(key, entry);
            return entry;
        };

        let anyTile = false;
        const baseLayer = layer === "satellite" ? "satellite" : "osm";
        for (let tx = startX; tx <= endX; tx += 1) {
            for (let ty = startY; ty <= endY; ty += 1) {
                const tile = getTile(baseLayer, tileZoom, tx, ty);
                if (tile?.loaded && !tile.failed) {
                    anyTile = true;
                    ctx.drawImage(tile.img, Math.round(tx * TILE_SIZE - topLeftX), Math.round(ty * TILE_SIZE - topLeftY), TILE_SIZE, TILE_SIZE);
                }
                if (baseLayer === "satellite") {
                    const lbl = getTile("labels", tileZoom, tx, ty);
                    if (lbl?.loaded && !lbl.failed) {
                        ctx.drawImage(lbl.img, Math.round(tx * TILE_SIZE - topLeftX), Math.round(ty * TILE_SIZE - topLeftY), TILE_SIZE, TILE_SIZE);
                    }
                }
            }
        }

        if (!anyTile) {
            ctx.strokeStyle = "rgba(148, 163, 184, 0.08)";
            ctx.lineWidth = 1;
            for (let x = (width / 2) % 48; x < width; x += 48) {
                ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, height); ctx.stroke();
            }
            for (let y = (height / 2) % 48; y < height; y += 48) {
                ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(width, y); ctx.stroke();
            }
        }

        const toScreen = (lat, lng) => {
            const c = latLngToWorld(center.lat, center.lng, zoom);
            const p = latLngToWorld(lat, lng, zoom);
            return { x: p.x - c.x + width / 2, y: p.y - c.y + height / 2 };
        };

        const drawPlanLine = (waypoints, highlighted) => {
            if (!waypoints || waypoints.length === 0) return;
            ctx.save();
            ctx.strokeStyle = highlighted ? "rgba(167, 139, 250, 0.95)" : "rgba(167, 139, 250, 0.55)";
            ctx.lineWidth = highlighted ? 2.5 : 1.8;
            ctx.setLineDash([7, 6]);
            ctx.beginPath();
            waypoints.forEach((wp, idx) => {
                const pt = toScreen(wp.lat, wp.lng);
                if (idx === 0) ctx.moveTo(pt.x, pt.y);
                else ctx.lineTo(pt.x, pt.y);
            });
            ctx.stroke();
            ctx.setLineDash([]);
            waypoints.forEach((wp, idx) => {
                const pt = toScreen(wp.lat, wp.lng);
                ctx.fillStyle = "#141b27";
                ctx.strokeStyle = "#a78bfa";
                ctx.lineWidth = 2;
                ctx.beginPath(); ctx.arc(pt.x, pt.y, 7, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
                ctx.fillStyle = "#ddd6fe";
                ctx.font = "600 9px Inter, system-ui, sans-serif";
                ctx.textAlign = "center";
                ctx.textBaseline = "middle";
                ctx.fillText(String(wp.seq || idx + 1), pt.x, pt.y + 0.5);
            });
            ctx.restore();
        };

        const activeIds = new Set(flights.map((f) => f.userId));
        for (const s of savedPlans) {
            if (!activeIds.has(s.userId)) {
                drawPlanLine(s.waypoints, s.id === selectedPlanId);
            }
        }

        for (const f of flights) {
            const isSel = f.userId === selectedFlightUserId;
            drawPlanLine(f.plan, isSel);
            if ((f.trail || []).length > 1) {
                ctx.save();
                ctx.strokeStyle = isSel ? "#22c55e" : "rgba(34, 197, 94, 0.65)";
                ctx.lineWidth = isSel ? 3.2 : 2.2;
                ctx.lineJoin = "round";
                ctx.lineCap = "round";
                ctx.beginPath();
                f.trail.forEach((p, idx) => {
                    const pt = toScreen(p.lat, p.lng);
                    if (idx === 0) ctx.moveTo(pt.x, pt.y);
                    else ctx.lineTo(pt.x, pt.y);
                });
                ctx.stroke();
                ctx.restore();
            }
            if (f.position) {
                const pos = toScreen(f.position.lat, f.position.lng);
                ctx.save();
                ctx.translate(pos.x, pos.y);
                ctx.fillStyle = isSel ? "rgba(34, 197, 94, 0.22)" : "rgba(59, 130, 246, 0.18)";
                ctx.beginPath(); ctx.arc(0, 0, isSel ? 18 : 14, 0, Math.PI * 2); ctx.fill();
                ctx.rotate(((f.position.heading || 0) * Math.PI) / 180);
                ctx.fillStyle = isSel ? "#22c55e" : "#60a5fa";
                ctx.strokeStyle = "#070a10";
                ctx.lineWidth = 2;
                ctx.beginPath(); ctx.moveTo(0, -11); ctx.lineTo(8, 8); ctx.lineTo(0, 4); ctx.lineTo(-8, 8); ctx.closePath();
                ctx.fill(); ctx.stroke();
                ctx.restore();

                const label = `${f.username} · ${Math.round(f.position.alt)}m`;
                ctx.save();
                ctx.font = "600 11px Inter, system-ui, sans-serif";
                const tw = ctx.measureText(label).width;
                const pw = tw + 14;
                ctx.fillStyle = "rgba(10, 14, 22, 0.9)";
                ctx.strokeStyle = isSel ? "rgba(34, 197, 94, 0.65)" : "rgba(255, 255, 255, 0.18)";
                ctx.beginPath(); ctx.roundRect(pos.x - pw / 2, pos.y + 18, pw, 20, 6); ctx.fill(); ctx.stroke();
                ctx.fillStyle = "#f0f6fc";
                ctx.textAlign = "center";
                ctx.textBaseline = "middle";
                ctx.fillText(label, pos.x, pos.y + 28.5);
                ctx.restore();
            }
        }

        if (currentLocation) {
            const locPt = toScreen(currentLocation.lat, currentLocation.lng);
            ctx.save();
            ctx.fillStyle = "rgba(59, 130, 246, 0.22)";
            ctx.beginPath();
            ctx.arc(locPt.x, locPt.y, 14, 0, Math.PI * 2);
            ctx.fill();
            ctx.fillStyle = "#3b82f6";
            ctx.strokeStyle = "#ffffff";
            ctx.lineWidth = 2.5;
            ctx.beginPath();
            ctx.arc(locPt.x, locPt.y, 6, 0, Math.PI * 2);
            ctx.fill();
            ctx.stroke();
            ctx.restore();
        }
    }, [center, zoom, layer, flights, savedPlans, selectedFlightUserId, selectedPlanId, currentLocation]);

    useEffect(() => {
        drawMap();
    }, [drawMap]);

    useEffect(() => {
        const onResize = () => drawMap();
        window.addEventListener("resize", onResize);
        return () => window.removeEventListener("resize", onResize);
    }, [drawMap]);

    const metersPerPixel = (156543.03392 * Math.cos((center.lat * Math.PI) / 180)) / Math.pow(2, zoom);
    const niceSteps = [50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000, 50000, 100000];
    let chosenScale = niceSteps[0];
    for (const s of niceSteps) {
        if (s <= metersPerPixel * 80 * 1.4) chosenScale = s;
    }
    const scaleWidth = Math.max(36, Math.min(120, Math.round(chosenScale / metersPerPixel)));
    const scaleLabel = chosenScale >= 1000 ? `${chosenScale / 1000} km` : `${chosenScale} m`;

    const selectedFlight = flights.find((f) => f.userId === selectedFlightUserId) || flights[0];

    return (
        <div>
            <div className="page-heading">
                <div className="heading-title-wrap">
                    <span className="heading-icon heading-icon-glow" aria-hidden="true">
                        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                            <polygon points="1 6 1 22 8 18 16 22 23 18 23 2 16 6 8 2 1 6" />
                            <line x1="8" y1="2" x2="8" y2="18" /><line x1="16" y1="6" x2="16" y2="22" />
                        </svg>
                    </span>
                    <div>
                        <h1>Live Flight Map</h1>
                        <p className="muted">Monitor active pilots in real time with their flight path and mission status.</p>
                    </div>
                </div>
                <div className="heading-actions">
                    <span className="live-status-pill"><span className="identity-dot" aria-hidden="true" /><span>Live · 3s</span></span>
                    <button className="button button-secondary" type="button" onClick={() => fitAll()}>Fit All</button>
                    <button
                        className={`button ${simulating ? "button-primary" : "button-secondary"}`}
                        type="button"
                        onClick={() => {
                            if (simulating) {
                                setSimulating(false);
                                apiRequest("/api/admin/live-flights/demo", token, {
                                    method: "POST",
                                    body: JSON.stringify({
                                        active: false,
                                        missionId: simulatingMissionId || selectedPlanId || undefined,
                                    }),
                                }).then(() => loadLiveFlights()).catch(() => {});
                                setSimulatingMissionId("");
                            } else {
                                demoStepRef.current = 0;
                                setSimulating(true);
                            }
                        }}
                    >
                        {simulating ? "Stop Simulation" : "Simulate Flight"}
                    </button>
                    <button className="button button-secondary" type="button" onClick={loadLiveFlights}>Refresh</button>
                </div>
            </div>

            <div className="map-layout">
                <aside className="map-sidebar-stack">
                    <section className="map-side-card card">
                        <div className="side-card-header">
                            <div className="side-card-title">
                                <span className="side-icon side-icon-blue" aria-hidden="true">
                                    <svg viewBox="0 0 24 24" fill="currentColor"><path d="M21 16v-2l-8-5V3.5a1.5 1.5 0 0 0-3 0V9l-8 5v2l8-2.5V19l-2 1.5V22l3.5-1 3.5 1v-1.5L13 19v-5.5l8 2.5Z" /></svg>
                                </span>
                                <h2>Active Pilots</h2>
                            </div>
                            <span className="count-pill">{flights.length} flying</span>
                        </div>

                        {flights.length === 0 ? (
                            <div className="side-card-summary">
                                <div className="side-card-stat">
                                    <strong className="side-stat-value">0</strong>
                                    <span className="muted">No active flights</span>
                                </div>
                            </div>
                        ) : (
                            <div className="flights-list">
                                {flights.map((f) => (
                                    <button
                                        key={f.userId}
                                        type="button"
                                        className={`flight-item ${f.userId === selectedFlightUserId ? "is-selected" : ""}`}
                                        onClick={() => {
                                            setSelectedFlightUserId(f.userId);
                                            setSelectedPlanId("");
                                            setCenter({ lat: f.position.lat, lng: f.position.lng });
                                        }}
                                    >
                                        <div className="flight-item-top">
                                            <span className="flight-item-name"><span className="identity-dot" /><span>{f.username}</span></span>
                                            {f.geofence?.breached ? (
                                                <span className="pill pill-suspended">FENCE BREACHED</span>
                                            ) : f.airspace?.breached ? (
                                                <span className="pill pill-suspended">AIRSPACE ALERT</span>
                                            ) : (
                                                <span className="count-pill">{f.vehicleName || "Vehicle"}</span>
                                            )}
                                        </div>
                                        <div className="flight-item-stats">
                                            <span>Alt {f.position.alt.toFixed(0)}m</span>
                                            <span>{f.position.groundSpeed.toFixed(1)} m/s</span>
                                            {f.geofence?.breached ? (
                                                <span style={{ color: "#ef4444", fontWeight: 700 }}>
                                                    {Math.round(f.geofence.distanceM)}m / {Math.round(f.geofence.limitM)}m
                                                </span>
                                            ) : f.airspace?.breached ? (
                                                <span style={{ color: "#f59e0b", fontWeight: 700 }}>
                                                    {f.airspace.zoneType}
                                                </span>
                                            ) : (
                                                <span>{(f.plan || []).length} WP</span>
                                            )}
                                        </div>
                                    </button>
                                ))}
                            </div>
                        )}

                        {selectedFlight && (
                            <div className="telemetry-card">
                                <div className="telemetry-header">
                                    <strong>{selectedFlight.username}</strong>
                                    {selectedFlight.geofence?.breached ? (
                                        <span className="pill pill-suspended">FENCE BREACHED</span>
                                    ) : selectedFlight.airspace?.breached ? (
                                        <span className="pill pill-suspended">AIRSPACE ALERT</span>
                                    ) : (
                                        <span className="count-pill">{selectedFlight.vehicleName || "Vehicle"}</span>
                                    )}
                                </div>
                                {selectedFlight.geofence?.breached && (
                                    <div className="banner error" style={{ marginBottom: 8 }}>
                                        <span>
                                            GeoFence breached: {Math.round(selectedFlight.geofence.distanceM)} m / {Math.round(selectedFlight.geofence.limitM)} m
                                        </span>
                                    </div>
                                )}
                                {selectedFlight.airspace?.breached && (
                                    <div className="banner error" style={{ marginBottom: 8 }}>
                                        <span>
                                            Entered restricted airspace: {selectedFlight.airspace.zoneType}
                                            {selectedFlight.airspace.facilityName ? ` (${selectedFlight.airspace.facilityName})` : ""}
                                        </span>
                                    </div>
                                )}
                                <div className="telemetry-grid">
                                    <div className="tel-item"><span>Coordinates</span><strong>{selectedFlight.position.lat.toFixed(5)}, {selectedFlight.position.lng.toFixed(5)}</strong></div>
                                    <div className="tel-item"><span>Altitude</span><strong>{selectedFlight.position.alt.toFixed(1)} m</strong></div>
                                    <div className="tel-item"><span>Ground speed</span><strong>{selectedFlight.position.groundSpeed.toFixed(1)} m/s</strong></div>
                                    <div className="tel-item"><span>Heading</span><strong>{Math.round(selectedFlight.position.heading)}°</strong></div>
                                </div>
                            </div>
                        )}
                    </section>

                    <section className="map-side-card card">
                        <div className="side-card-header">
                            <div className="side-card-title">
                                <span className="side-icon side-icon-green" aria-hidden="true">
                                    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2"><path d="M22 11.08V12a10 10 0 1 1-5.93-9.14" /><polyline points="22 4 12 14.01 9 11.01" /></svg>
                                </span>
                                <h2>Saved Flight Plans</h2>
                            </div>
                            <span className="count-pill">{savedPlans.length} saved</span>
                        </div>
                        {savedPlans.length === 0 ? (
                            <div className="side-card-summary">
                                <div className="side-card-stat">
                                    <strong className="side-stat-value">0</strong>
                                    <span className="muted">No saved mission plans yet.</span>
                                </div>
                            </div>
                        ) : (
                            <div className="flights-list">
                                {savedPlans.map((s) => (
                                    <button
                                        key={s.id || s.userId}
                                        type="button"
                                        className={`flight-item ${s.id === selectedPlanId ? "is-plan-selected" : ""}`}
                                        onClick={() => {
                                            setSelectedPlanId(s.id);
                                            if (s.waypoints?.[0]) setCenter({ lat: s.waypoints[0].lat, lng: s.waypoints[0].lng });
                                        }}
                                    >
                                        <div className="flight-item-top">
                                            <span className="flight-item-name">{s.username}</span>
                                            <span className="count-pill">{(s.waypoints || []).length} WP</span>
                                        </div>
                                        <div className="flight-item-stats">
                                            <span>{s.name || "Saved Mission Plan"}</span>
                                            <span>{missionStatusLabel(s.status)}</span>
                                        </div>
                                    </button>
                                ))}
                            </div>
                        )}
                    </section>

                    <section className="map-side-card card map-legend-card">
                        <div className="side-card-title"><h2>Map Legend</h2></div>
                        <div className="legend-list">
                            <div className="legend-row"><span className="legend-dot" /><span>Live Location</span></div>
                            <div className="legend-row"><span className="legend-line legend-trail" /><span>Current Flight Path</span></div>
                            <div className="legend-row"><span className="legend-line legend-plan" /><span>Mission Plan</span></div>
                        </div>
                    </section>
                </aside>

                <div className="map-stage card">
                    {layer === "airspace" ? (
                        <>
                            <div ref={mapplsContainerRef} className="mappls-container" />
                            {mapplsState.loading && (
                                <div className="map-airspace-status">Loading Mappls India Airspace layers...</div>
                            )}
                            {mapplsState.error && (
                                <div className="map-airspace-status is-error">{mapplsState.error}</div>
                            )}
                        </>
                    ) : (
                        <canvas
                            ref={canvasRef}
                            className="flight-map-canvas"
                            onMouseDown={(e) => {
                                dragRef.current = { active: true, startX: e.clientX, startY: e.clientY, originLat: center.lat, originLng: center.lng };
                            }}
                            onMouseMove={(e) => {
                                if (!dragRef.current.active) return;
                                const origin = latLngToWorld(dragRef.current.originLat, dragRef.current.originLng, zoom);
                                const next = worldToLatLng(origin.x - (e.clientX - dragRef.current.startX), origin.y - (e.clientY - dragRef.current.startY), zoom);
                                setCenter(next);
                            }}
                            onMouseUp={() => { dragRef.current.active = false; }}
                            onMouseLeave={() => { dragRef.current.active = false; }}
                        />
                    )}
                    <div className="map-controls">
                        <button className="button button-secondary button-sm map-ctrl-btn" type="button" onClick={() => setZoom((z) => Math.min(18, z + 1))}>+</button>
                        <button className="button button-secondary button-sm map-ctrl-btn" type="button" onClick={() => setZoom((z) => Math.max(2, z - 1))}>−</button>
                        <button className="button button-secondary button-sm map-ctrl-btn" type="button" title="Fit all flights & plans" onClick={() => fitAll()}>⌖</button>
                        <button className="button button-secondary button-sm map-ctrl-btn" type="button" title="Center on current location" onClick={() => centerOnCurrentLocation(true)}>◎</button>
                        <button
                            className="button button-secondary button-sm map-layer-btn"
                            type="button"
                            onClick={() => setLayer((l) => (l === "satellite" ? "osm" : l === "osm" ? "airspace" : "satellite"))}
                        >
                            {layer === "satellite" ? "Satellite" : layer === "osm" ? "OSM" : "India Airspace"}
                        </button>
                    </div>
                    <div className="map-scale-bar">
                        <span>{scaleLabel}</span>
                        <div className="map-scale-line" style={{ width: `${scaleWidth}px` }} />
                    </div>
                    {flights.length === 0 && savedPlans.length === 0 && (
                        <div className="map-empty-overlay">
                            <div className="map-empty-box">
                                <p className="empty-title">No Active Flight</p>
                                <p className="muted">When a user is actively flying, their live path and mission plan will be drawn on this map.</p>
                            </div>
                        </div>
                    )}
                </div>
            </div>
        </div>
    );
}
