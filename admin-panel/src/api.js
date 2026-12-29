export const TOKEN_KEY = "izi-gcs-admin-token";
export const THEME_KEY = "izi-gcs-admin-theme";

export const SESSION_ENDED_EVENT = "izi-gcs-session-ended";

export class ApiError extends Error {
    constructor(message, status) {
        super(message);
        this.status = status;
    }
}

export async function apiRequest(path, token, options = {}) {
    const headers = new Headers(options.headers || {});
    if (token) {
        headers.set("Authorization", `Bearer ${token}`);
    }
    if (options.body) {
        headers.set("Content-Type", "application/json");
    }

    const response = await fetch(path, { ...options, headers }).catch(() => {
        throw new ApiError("The server cannot be reached. Check the network connection.", 0);
    });
    const body = await response.json().catch(() => ({}));
    if (response.status === 401 && token) {
        window.dispatchEvent(new Event(SESSION_ENDED_EVENT));
    }
    if (!response.ok) {
        throw new ApiError(body.message || "The request could not be completed.", response.status);
    }
    return body;
}

export function missionStatusLabel(status) {
    return { completed: "Completed", in_progress: "Started" }[status] || "Planned";
}

export async function fetchFile(path, token) {
    const response = await fetch(path, { headers: { Authorization: `Bearer ${token}` } });
    if (!response.ok) {
        const body = await response.json().catch(() => ({}));
        throw new ApiError(body.message || "The file could not be downloaded.", response.status);
    }
    return response.blob();
}

export async function downloadFile(path, token, fileName) {
    const url = URL.createObjectURL(await fetchFile(path, token));
    const anchor = document.createElement("a");
    anchor.href = url;
    anchor.download = fileName;
    document.body.append(anchor);
    anchor.click();
    anchor.remove();
    URL.revokeObjectURL(url);
}

export async function downloadFlightLog(log, token) {
    if (!log.userId || !log.id) {
        throw new ApiError("Missing log ownership metadata.", 400);
    }
    await downloadFile(
        `/api/admin/users/${encodeURIComponent(log.userId)}/logs/${encodeURIComponent(log.id)}/download`,
        token,
        log.originalName || "flight-log.tlog",
    );
}

export function formatBytes(bytes) {
    if (!Number.isFinite(bytes) || bytes < 1024) {
        return `${bytes || 0} B`;
    }
    const units = ["KB", "MB", "GB"];
    let value = bytes / 1024;
    let index = 0;
    while (value >= 1024 && index < units.length - 1) {
        value /= 1024;
        index += 1;
    }
    return `${value.toFixed(value >= 10 ? 1 : 2)} ${units[index]}`;
}

export function formatDuration(seconds) {
    if (typeof seconds !== "number" || !Number.isFinite(seconds) || seconds < 0) {
        return "Unavailable";
    }
    const total = Math.round(seconds);
    const hrs = Math.floor(total / 3600);
    const mins = Math.floor((total % 3600) / 60);
    const secs = total % 60;
    return hrs > 0 ? `${hrs}h ${mins}m ${secs}s` : `${mins}m ${secs}s`;
}

export function formatDateTime(iso) {
    if (!iso) {
        return "Unavailable";
    }
    const date = new Date(iso);
    if (Number.isNaN(date.getTime())) {
        return "Unavailable";
    }
    return new Intl.DateTimeFormat(undefined, { dateStyle: "medium", timeStyle: "short" }).format(date);
}

export function formatDateOnly(iso) {
    if (!iso) {
        return "—";
    }
    const date = new Date(iso);
    if (Number.isNaN(date.getTime())) {
        return "—";
    }
    return new Intl.DateTimeFormat(undefined, { dateStyle: "medium" }).format(date);
}

/** A short time that is easy to compare, such as "5 minutes ago". The full date follows after a week. */
export function formatRelative(iso) {
    const seconds = (Date.now() - new Date(iso).getTime()) / 1000;
    if (!iso || !Number.isFinite(seconds)) {
        return "Unavailable";
    }
    if (seconds < 60) return "Just now";
    const relative = new Intl.RelativeTimeFormat(undefined, { numeric: "auto" });
    if (seconds < 3600) return relative.format(-Math.floor(seconds / 60), "minute");
    if (seconds < 86400) return relative.format(-Math.floor(seconds / 3600), "hour");
    if (seconds < 7 * 86400) return relative.format(-Math.floor(seconds / 86400), "day");
    return formatDateOnly(iso);
}

export function capitalize(value) {
    if (!value) {
        return "—";
    }
    return value.charAt(0).toUpperCase() + value.slice(1);
}

export function getInitials(username) {
    const clean = (username || "?").trim();
    const parts = clean.split(/[\s._-]+/).filter(Boolean);
    if (parts.length >= 2) {
        return `${parts[0][0]}${parts[1][0]}`.toUpperCase();
    }
    return clean.slice(0, 2).toUpperCase();
}

export function getAvatarTone(username) {
    let hash = 0;
    for (let i = 0; i < (username || "").length; i += 1) {
        hash = (hash * 31 + username.charCodeAt(i)) >>> 0;
    }
    return `avatar-${hash % 5}`;
}
