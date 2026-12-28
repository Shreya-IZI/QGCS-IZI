export const TOKEN_KEY = "izi-gcs-admin-token";
export const THEME_KEY = "izi-gcs-admin-theme";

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

    const response = await fetch(path, { ...options, headers });
    const body = await response.json().catch(() => ({}));
    if (!response.ok) {
        throw new ApiError(body.message || "The request could not be completed.", response.status);
    }
    return body;
}

export function missionStatusLabel(status) {
    return { completed: "Completed", in_progress: "Started" }[status] || "Planned";
}

export async function downloadFlightLog(log, token) {
    const ownerId = log.userId;
    if (!ownerId || !log.id) {
        throw new ApiError("Missing log ownership metadata.", 400);
    }
    const headers = new Headers();
    if (token) {
        headers.set("Authorization", `Bearer ${token}`);
    }
    const response = await fetch(
        `/api/admin/users/${encodeURIComponent(ownerId)}/logs/${encodeURIComponent(log.id)}/download`,
        { headers },
    );
    if (!response.ok) {
        const body = await response.json().catch(() => ({}));
        throw new ApiError(body.message || "Unable to download flight log.", response.status);
    }
    const blob = await response.blob();
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement("a");
    anchor.href = url;
    anchor.download = log.originalName || "flight-log.tlog";
    document.body.append(anchor);
    anchor.click();
    anchor.remove();
    URL.revokeObjectURL(url);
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
