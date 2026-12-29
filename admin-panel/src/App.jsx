import React, { useCallback, useEffect, useRef, useState } from "react";
import { apiRequest, SESSION_ENDED_EVENT, THEME_KEY, TOKEN_KEY } from "./api";
import ConfirmModal from "./components/ConfirmModal";
import ErrorBoundary from "./components/ErrorBoundary";
import ListState from "./components/ListState";
import LoginView from "./components/LoginView";
import Sidebar from "./components/Sidebar";
import Topbar from "./components/Topbar";
import UserHeader from "./components/UserHeader";
import { sectionLabel, useRoute } from "./navigation";
import AlertsView from "./views/AlertsView";
import AuditLogsView from "./views/AuditLogsView";
import DashboardView from "./views/DashboardView";
import DeletedItemsView from "./views/DeletedItemsView";
import DroneManagementView from "./views/DroneManagementView";
import FeedbackView from "./views/FeedbackView";
import FlightLogsView from "./views/FlightLogsView";
import LiveFleetMapView from "./views/LiveFleetMapView";
import MissionManagementView from "./views/MissionManagementView";
import ReportsView from "./views/ReportsView";
import SettingsView from "./views/SettingsView";
import SplashDetectionsView from "./views/SplashDetectionsView";
import SystemHealthView from "./views/SystemHealthView";
import UserManagementView from "./views/UserManagementView";
import UserOverviewView from "./views/UserOverviewView";
import UserRecordsPickerView from "./views/UserRecordsPickerView";

const RECORD_SECTIONS = ["accounts", "missions", "logs"];
const USERS_PER_REQUEST = 100;

export default function App() {
    const [token, setToken] = useState(() => sessionStorage.getItem(TOKEN_KEY) || "");
    const [currentUserId, setCurrentUserId] = useState("");
    const [adminName, setAdminName] = useState("");
    const [loginStatus, setLoginStatus] = useState({ text: "", error: false });
    const [route, navigate] = useRoute();
    const [recordsUser, setRecordsUser] = useState(null);
    const [recordsError, setRecordsError] = useState("");
    const [selectedMapPlanId, setSelectedMapPlanId] = useState("");
    const [autoSimulateMissionId, setAutoSimulateMissionId] = useState("");
    const [usersList, setUsersList] = useState([]);
    const [liveFlightCount, setLiveFlightCount] = useState(0);
    const [openAlertsCount, setOpenAlertsCount] = useState(0);
    const [theme, setTheme] = useState(() => localStorage.getItem(THEME_KEY) || "dark");
    const [isMenuOpen, setIsMenuOpen] = useState(false);
    const [confirmModal, setConfirmModal] = useState(null);
    const confirmResolverRef = useRef(null);
    const routeUserId = RECORD_SECTIONS.includes(route.section) ? route.userId : "";

    useEffect(() => {
        const resolved = theme === "light" ? "light" : "dark";
        document.documentElement.dataset.theme = resolved;
        const meta = document.querySelector('meta[name="color-scheme"]');
        if (meta) meta.content = resolved;
        localStorage.setItem(THEME_KEY, resolved);
    }, [theme]);

    useEffect(() => {
        document.title = token ? `${sectionLabel(route.section)} — IZI GCS Admin` : "IZI GCS Admin";
        setIsMenuOpen(false);
    }, [route, token]);

    const signOut = useCallback((message, error = false) => {
        sessionStorage.removeItem(TOKEN_KEY);
        setToken("");
        setCurrentUserId("");
        setRecordsUser(null);
        setUsersList([]);
        setLoginStatus({ text: message, error });
    }, []);

    useEffect(() => {
        const onSessionEnded = () => signOut("Your session has ended. Please sign in again.", true);
        window.addEventListener(SESSION_ENDED_EVENT, onSessionEnded);
        return () => window.removeEventListener(SESSION_ENDED_EVENT, onSessionEnded);
    }, [signOut]);

    const refreshUsersList = useCallback(async () => {
        if (!token) return;
        try {
            const all = [];
            let page = 1;
            let total = 0;
            do {
                const res = await apiRequest(`/api/admin/users?page=${page}&pageSize=${USERS_PER_REQUEST}`, token);
                all.push(...res.users);
                total = res.pagination.total;
                setCurrentUserId(res.currentUserId);
                page += 1;
            } while ((page - 1) * USERS_PER_REQUEST < total);
            setUsersList(all);
        } catch (err) {
            if (err.status === 403) signOut("This account is not an administrator.", true);
        }
    }, [token, signOut]);

    useEffect(() => {
        refreshUsersList();
    }, [refreshUsersList]);

    const refreshOpenAlerts = useCallback(() => {
        apiRequest("/api/admin/dashboard", token)
            .then((d) => {
                setOpenAlertsCount(d.alerts?.open ?? 0);
                setLiveFlightCount(d.activeFlights ?? 0);
            })
            .catch(() => {});
    }, [token]);

    useEffect(() => {
        if (token) refreshOpenAlerts();
    }, [token, refreshOpenAlerts]);

    const loadRecordsUser = useCallback(async () => {
        setRecordsError("");
        try {
            const res = await apiRequest(`/api/admin/users/${encodeURIComponent(routeUserId)}`, token);
            setRecordsUser(res.user);
        } catch (err) {
            setRecordsError(err.message);
        }
    }, [routeUserId, token]);

    useEffect(() => {
        if (token && routeUserId && recordsUser?.id !== routeUserId) loadRecordsUser();
    }, [token, routeUserId, recordsUser, loadRecordsUser]);

    function handleSignedIn({ token: newToken, user }) {
        sessionStorage.setItem(TOKEN_KEY, newToken);
        setToken(newToken);
        setCurrentUserId(user.id);
        setAdminName(user.username);
        setLoginStatus({ text: "", error: false });
    }

    async function handleLogin(identifier, password) {
        setLoginStatus({ text: "Signing in…", error: false });
        try {
            const res = await apiRequest("/api/auth/login", "", {
                method: "POST",
                body: JSON.stringify({ identifier, password }),
            });
            handleSignedIn(res);
        } catch (err) {
            setLoginStatus({ text: err.message, error: true });
        }
    }

    function openRecords(user, tab) {
        setRecordsUser(user);
        navigate(RECORD_SECTIONS.includes(route.section) ? route.section : "accounts", user.id, tab);
    }

    function openSection(section) {
        setSelectedMapPlanId("");
        setAutoSimulateMissionId("");
        navigate(section);
    }

    function openMissionOnMap(mission, simulate = false) {
        setSelectedMapPlanId(mission.id);
        setAutoSimulateMissionId(simulate ? mission.id : "");
        navigate("map");
    }

    function openConfirm(options) {
        return new Promise((resolve) => {
            confirmResolverRef.current = resolve;
            setConfirmModal(options);
        });
    }

    function closeConfirm(confirmed) {
        setConfirmModal(null);
        confirmResolverRef.current?.(confirmed);
        confirmResolverRef.current = null;
    }

    function renderRecords() {
        if (recordsUser?.id !== routeUserId) {
            return <ListState loading isEmpty error={recordsError} onRetry={loadRecordsUser} />;
        }
        const shared = { token, user: recordsUser, onConfirm: openConfirm };
        const openTab = (tab) => navigate(route.section, routeUserId, tab);
        const views = {
            overview: <UserOverviewView {...shared} onOpenTab={openTab} onUserChanged={refreshUsersList} />,
            missions: (
                <MissionManagementView
                    {...shared}
                    onViewOnMap={(mission) => openMissionOnMap(mission)}
                    onSimulateMission={(mission) => openMissionOnMap(mission, true)}
                />
            ),
            logs: <FlightLogsView {...shared} onLogsChanged={refreshUsersList} onViewMissionOnMap={(mission) => openMissionOnMap(mission)} />,
            drones: <DroneManagementView {...shared} users={usersList} />,
            alerts: <AlertsView {...shared} users={usersList} onAlertsChanged={refreshOpenAlerts} />,
        };
        return (
            <>
                <UserHeader
                    user={recordsUser}
                    backLabel={`Back to ${sectionLabel(route.section)}`}
                    activeTab={route.tab}
                    onBack={() => navigate(route.section)}
                    onSelectTab={openTab}
                />
                {views[route.tab]}
            </>
        );
    }

    const shownAdminName = adminName || usersList.find((user) => user.id === currentUserId)?.username;

    function renderSection() {
        if (routeUserId) return renderRecords();
        switch (route.section) {
            case "accounts":
                return (
                    <UserManagementView
                        token={token}
                        currentUserId={currentUserId}
                        onConfirm={openConfirm}
                        onUsersChanged={refreshUsersList}
                        onViewUser={(user) => openRecords(user, "overview")}
                    />
                );
            case "drones":
                return <DroneManagementView token={token} users={usersList} onConfirm={openConfirm} />;
            case "map":
                return (
                    <LiveFleetMapView
                        token={token}
                        initialSelectedPlanId={selectedMapPlanId}
                        initialSimulateMissionId={autoSimulateMissionId}
                        onConsumeAutoSimulate={() => setAutoSimulateMissionId("")}
                        onLiveCountChange={setLiveFlightCount}
                    />
                );
            case "missions":
                return (
                    <UserRecordsPickerView
                        key="missions"
                        token={token}
                        section="missions"
                        description="Choose a user to see the missions they planned and flew."
                        onSelectUser={(user) => openRecords(user, "missions")}
                    />
                );
            case "logs":
                return (
                    <UserRecordsPickerView
                        key="logs"
                        token={token}
                        section="logs"
                        description="Choose a user to see, replay or download their flight recordings."
                        onSelectUser={(user) => openRecords(user, "logs")}
                    />
                );
            case "splashes":
                return <SplashDetectionsView token={token} users={usersList} />;
            case "reports":
                return <ReportsView token={token} users={usersList} />;
            case "deleted":
                return <DeletedItemsView token={token} onConfirm={openConfirm} />;
            case "feedback":
                return <FeedbackView token={token} users={usersList} />;
            case "alerts":
                return <AlertsView token={token} users={usersList} onConfirm={openConfirm} onAlertsChanged={refreshOpenAlerts} />;
            case "audit":
                return <AuditLogsView token={token} users={usersList} />;
            case "health":
                return <SystemHealthView token={token} />;
            case "settings":
                return <SettingsView token={token} />;
            default:
                return (
                    <DashboardView
                        token={token}
                        users={usersList}
                        adminName={shownAdminName}
                        onOpenSection={openSection}
                        onViewUser={(user) => openRecords(user, "overview")}
                        onOpenAlertsCount={setOpenAlertsCount}
                    />
                );
        }
    }

    return (
        <>
            <Topbar
                isAuthenticated={Boolean(token)}
                adminName={shownAdminName}
                theme={theme}
                onToggleTheme={() => setTheme((t) => (t === "light" ? "dark" : "light"))}
                isMenuOpen={isMenuOpen}
                onToggleMenu={() => setIsMenuOpen((open) => !open)}
                onSignOut={() => { setAdminName(""); signOut("You have signed out."); }}
            />

            {!token ? (
                <LoginView
                    onLogin={handleLogin}
                    onSignedIn={handleSignedIn}
                    statusMessage={loginStatus.text}
                    isError={loginStatus.error}
                />
            ) : (
                <div className="console-shell">
                    <Sidebar
                        activeSection={route.section}
                        openAlertsCount={openAlertsCount}
                        liveFlightCount={liveFlightCount}
                        isOpen={isMenuOpen}
                        onClose={() => setIsMenuOpen(false)}
                        onSelect={(section) => { setIsMenuOpen(false); openSection(section); }}
                    />
                    <main className="console-main">
                        <ErrorBoundary key={`${route.section}/${routeUserId}/${route.tab}`}>{renderSection()}</ErrorBoundary>
                    </main>
                </div>
            )}

            <ConfirmModal modal={confirmModal} onClose={closeConfirm} />
        </>
    );
}
