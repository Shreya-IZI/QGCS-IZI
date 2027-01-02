import React, { useEffect } from "react";

const SUCCESS_VISIBLE_MS = 6000;

/** Shows the result of an action in view, wherever the page is scrolled. Errors stay until dismissed. */
export default function Banner({ banner, onClose }) {
    useEffect(() => {
        if (banner?.tone !== "success") return undefined;
        const timer = setTimeout(onClose, SUCCESS_VISIBLE_MS);
        return () => clearTimeout(timer);
    }, [banner]);

    if (!banner) return null;
    return (
        <div className={`banner toast ${banner.tone}`} role={banner.tone === "error" ? "alert" : "status"}>
            <span>{banner.text}</span>
            <button className="banner-close" type="button" aria-label="Dismiss" onClick={onClose}>×</button>
        </div>
    );
}
