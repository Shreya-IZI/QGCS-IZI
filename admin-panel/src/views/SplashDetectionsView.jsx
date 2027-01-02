import React, { useEffect, useState } from "react";
import { capitalize, fetchFile, formatDateTime } from "../api";
import ListState from "../components/ListState";
import Modal from "../components/Modal";
import PageHeader from "../components/PageHeader";
import Pagination from "../components/Pagination";
import UserSelect from "../components/UserSelect";
import { useData } from "../hooks";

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
    const [userId, setUserId] = useState("all");
    const [size, setSize] = useState("all");
    const [page, setPage] = useState(1);
    const [openPhoto, setOpenPhoto] = useState("");
    const query = new URLSearchParams({ userId, size, page: String(page), pageSize: String(PAGE_SIZE) });
    const { data, error, loading, reload } = useData(`/api/admin/splashes?${query}`, token);
    const splashes = data?.splashes || [];
    const isFiltered = userId !== "all" || size !== "all";

    // The photo's address stops working when its card goes away
    useEffect(() => setOpenPhoto(""), [data]);

    return (
        <div>
            <PageHeader section="splashes" title="Sea Splashes" description="Splashes seen by the drone cameras. Click a photo to enlarge it." onRefresh={reload} refreshing={loading} />
            <section className="users-panel card">
                <div className="filter-bar">
                    <UserSelect users={users} value={userId} onChange={(id) => { setUserId(id); setPage(1); }} />
                    <label className="select-wrap">
                        <select aria-label="Size in the picture" value={size} onChange={(e) => { setSize(e.target.value); setPage(1); }}>
                            <option value="all">Any size</option>
                            <option value="small">Small in the picture</option>
                            <option value="medium">Medium in the picture</option>
                            <option value="large">Large in the picture</option>
                        </select>
                    </label>
                </div>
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
                <ListState
                    loading={loading}
                    error={error}
                    isEmpty={splashes.length === 0}
                    onRetry={reload}
                    title={isFiltered ? "No splashes match" : "No splashes yet"}
                    text={isFiltered ? "Try a different user or size." : "Splashes appear here when a signed-in pilot uses Sea Splash Watch."}
                />
                <Pagination page={page} pageSize={PAGE_SIZE} total={data?.pagination?.total ?? 0} onPage={setPage} />
            </section>

            {openPhoto && (
                <Modal label="Splash photo" className="photo-modal" onClose={() => setOpenPhoto("")}>
                    <img className="splash-photo-large" src={openPhoto} alt="Enlarged splash" />
                    <button className="button button-secondary" type="button" onClick={() => setOpenPhoto("")}>Close</button>
                </Modal>
            )}
        </div>
    );
}
