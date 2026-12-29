import { useCallback, useEffect, useState } from "react";

export const NAV_GROUPS = [
    { label: "", items: [
        { id: "dashboard", label: "Dashboard" },
        { id: "map", label: "Live Map" },
    ] },
    { label: "People & drones", items: [
        { id: "accounts", label: "Users" },
        { id: "drones", label: "Drones" },
    ] },
    { label: "Flights", items: [
        { id: "missions", label: "Missions" },
        { id: "logs", label: "Flight Logs" },
        { id: "splashes", label: "Sea Splashes" },
        { id: "reports", label: "Reports" },
    ] },
    { label: "Messages", items: [
        { id: "alerts", label: "Alerts" },
        { id: "feedback", label: "Feedback" },
    ] },
    { label: "System", items: [
        { id: "audit", label: "Activity History" },
        { id: "deleted", label: "Deleted Items" },
        { id: "health", label: "System Status" },
        { id: "settings", label: "Settings" },
    ] },
];

const SECTIONS = NAV_GROUPS.flatMap((group) => group.items);
export const USER_TABS = [
    { id: "overview", label: "Overview" },
    { id: "missions", label: "Missions" },
    { id: "logs", label: "Flight Logs" },
    { id: "drones", label: "Drones" },
    { id: "alerts", label: "Alerts" },
];

export function sectionLabel(id) {
    return SECTIONS.find((section) => section.id === id)?.label || "";
}

function readRoute() {
    const [section, userId = "", tab = ""] = window.location.hash.replace(/^#\/?/, "").split("/");
    return {
        section: SECTIONS.some((item) => item.id === section) ? section : "dashboard",
        userId: /^\w+$/.test(userId) ? userId : "",
        tab: USER_TABS.some((item) => item.id === tab) ? tab : "overview",
    };
}

/** The open page is kept in the address, so refreshing, bookmarks and the Back button work. */
export function useRoute() {
    const [route, setRoute] = useState(readRoute);

    useEffect(() => {
        const onChange = () => {
            setRoute(readRoute());
            window.scrollTo(0, 0);
        };
        window.addEventListener("hashchange", onChange);
        return () => window.removeEventListener("hashchange", onChange);
    }, []);

    const navigate = useCallback((section, userId = "", tab = "overview") => {
        window.location.hash = userId ? `/${section}/${userId}/${tab}` : `/${section}`;
    }, []);

    return [route, navigate];
}
