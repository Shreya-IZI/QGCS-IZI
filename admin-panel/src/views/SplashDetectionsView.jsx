import React, { useCallback, useEffect, useState } from "react";
import { apiRequest, capitalize, fetchFile, formatDateTime } from "../api";
import Pagination from "../components/Pagination";

const PAGE_SIZE = 10;

function SplashPhoto({ token, splash, onOpen }) {
    const [url, setUrl] = useState("");
    const [failed, setFailed] = useState(false);

    useEffect(() => {
        if (!splash.hasPhoto) return undefined;
        let objectUrl = "";
        let current = true;
        fetchFile(`/api/admin/splashes/${encodeURIComponent(splash.id)}/photo`, token)
            .then((blob) => {
                if (!current) return;
                objectUrl = URL.createObjectURL(blob);
                setUrl(objectUrl);
            })
            .catch(() => current && setFailed(true));
        return () => {
            current = false;
            if (objectUrl) URL.revokeObjectURL(objectUrl);
        };
    }, [token, splash.id, splash.hasPhoto]);

    if (!url) {
        const text = !splash.hasPhoto ? "No photo" : failed ? "Photo could not be loaded" : "Loading photo…";
        return <div className="splash-photo splash-photo-empty muted">{text}</div>;
    }
    return (
        <button className="splash-photo" type="button" aria-label="Enlarge photo" onClick={() => onOpen(url)}>
            <img src={url} alt={`Splash at ${formatDateTime(splash.detectedAt)}`} />
        </button>
    );
}

function SplashLocation({ splash }) {
    if (splash.lat === null) return <span className="muted">Location unknown</span>;
    const coordinates = `${splash.lat.toFixed(6)}, ${splash.lng.toFixed(6)}`;
    const mapUrl = `https://www.openstreetmap.org/?mlat=${splash.lat}&mlon=${splash.lng}#map=15/${splash.lat}/${splash.lng}`;
    return (
        <>
            <a href={mapUrl} target="_blank" rel="noreferrer">{coordinates}</a>
            {splash.approximate && <span className="muted"> (approximate)</span>}
        </>
    );
}

export default function SplashDetectionsView({ token, users }) {
    const [splashes, setSplashes] = useState([]);
    const [userId, setUserId] = useState("all");
    const [size, setSize] = useState("all");
    const [page, setPage] = useState(1);
    const [total, setTotal] = useState(0);
    const [error, setError] = useState("");
    const [openPhoto, setOpenPhoto] = useState("");

    const load = useCallback(async () => {
        const query = new URLSearchParams({ userId, size, page: String(page), pageSize: String(PAGE_SIZE) });
        try {
            const res = await apiRequest(`/api/admin/splashes?${query}`, token);
            setOpenPhoto("");
            setSplashes(res.splashes);
            setTotal(res.pagination.total);
            setError("");
        } catch (err) {
            setError(err.message);
        }
    }, [token, userId, size, page]);

    useEffect(() => {
        load();
    }, [load]);

    useEffect(() => {
        if (!openPhoto) return undefined;
        const onKeyDown = (e) => e.key === "Escape" && setOpenPhoto("");
        document.addEventListener("keydown", onKeyDown);
        return () => document.removeEventListener("keydown", onKeyDown);
    }, [openPhoto]);

    return (
        <div>
            <div className="page-heading">
                <div>
                    <h1>Splash Detections</h1>
                    <p className="muted">Splashes found by the drone cameras. Size is how much of the picture the splash fills.</p>
                </div>
                <div className="heading-actions">
                    <button className="button button-secondary" type="button" onClick={load}>Refresh</button>
                </div>
            </div>

            <section className="users-panel card">
                <div className="report-form">
                    <label className="select-wrap">
                        <select aria-label="User" value={userId} onChange={(e) => { setUserId(e.target.value); setPage(1); }}>
                            <option value="all">All Users</option>
                            {users.map((u) => <option key={u.id} value={u.id}>{u.username} ({u.email})</option>)}
                        </select>
                    </label>
                    <label className="select-wrap">
                        <select aria-label="Size" value={size} onChange={(e) => { setSize(e.target.value); setPage(1); }}>
                            <option value="all">All Sizes</option>
                            <option value="small">Small</option>
                            <option value="medium">Medium</option>
                            <option value="large">Large</option>
                        </select>
                    </label>
                </div>

                {error && <div className="banner error" role="status"><span>{error}</span></div>}

                <div className="splash-grid">
                    {splashes.map((splash) => (
                        <article key={splash.id} className="splash-card">
                            <SplashPhoto token={token} splash={splash} onOpen={setOpenPhoto} />
                            <div className="splash-details">
                                <strong>{formatDateTime(splash.detectedAt)}</strong>
                                <span>{`${capitalize(splash.size)} splash`}{splash.distanceM !== null && ` • ${Math.round(splash.distanceM)} m from the drone`}</span>
                                <span><SplashLocation splash={splash} /></span>
                                <span className="muted">{[splash.username, splash.droneName].filter(Boolean).join(" • ")}</span>
                            </div>
                        </article>
                    ))}
                </div>
                {splashes.length === 0 && !error && (
                    <div className="empty-state">
                        <p className="empty-title">No splashes found</p>
                        <p className="muted">Splashes appear here after a signed-in pilot detects one with Sea Splash Watch.</p>
                    </div>
                )}
                <Pagination page={page} pageSize={PAGE_SIZE} total={total} onPage={setPage} />
            </section>

            {openPhoto && (
                <div className="modal-backdrop" role="dialog" aria-modal="true" aria-label="Splash photo" onClick={() => setOpenPhoto("")}>
                    <img className="splash-photo-large" src={openPhoto} alt="Enlarged splash" />
                </div>
            )}
        </div>
    );
}
