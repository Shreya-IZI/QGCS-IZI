import React, { useCallback, useEffect, useRef, useState } from "react";
import { apiRequest, THEME_KEY, TOKEN_KEY } from "./api";
import ConfirmModal from "./components/ConfirmModal";
import LoginView from "./components/LoginView";
import Sidebar from "./components/Sidebar";
import Topbar from "./components/Topbar";
import AlertsView from "./views/AlertsView";
import AuditLogsView from "./views/AuditLogsView";
import DashboardView from "./views/DashboardView";
import DroneManagementView from "./views/DroneManagementView";
import FeedbackView from "./views/FeedbackView";
import FlightLogsView from "./views/FlightLogsView";
import LiveFleetMapView from "./views/LiveFleetMapView";
import MissionManagementView from "./views/MissionManagementView";
import SettingsView from "./views/SettingsView";
import SystemHealthView from "./views/SystemHealthView";
import UserManagementView from "./views/UserManagementView";

export default function App() {
    const [token, setToken] = useState(() => sessionStorage.getItem(TOKEN_KEY) || "");
    const [currentUserId, setCurrentUserId] = useState("");
    const [adminName, setAdminName] = useState("Administrator");
    const [loginStatus, setLoginStatus] = useState({ text: "", error: false });
    const [activeTab, setActiveTab] = useState("dashboard");
    const [selectedLogUser, setSelectedLogUser] = useState(null);
    const [selectedMapPlanUserId, setSelectedMapPlanUserId] = useState("");
    const [autoSimulateMissionUserId, setAutoSimulateMissionUserId] = useState("");
    const [usersList, setUsersList] = useState([]);
    const [liveFlightCount, setLiveFlightCount] = useState(0);
    const [openAlertsCount, setOpenAlertsCount] = useState(0);
    const [theme, setTheme] = useState(() => localStorage.getItem(THEME_KEY) || "dark");
    const [confirmModal, setConfirmModal] = useState(null);
    const confirmResolverRef = useRef(null);

    useEffect(() => {
        const resolved = theme === "light" ? "light" : "dark";
        document.documentElement.dataset.theme = resolved;
        const meta = document.querySelector('meta[name="color-scheme"]');
        if (meta) meta.content = resolved;
        localStorage.setItem(THEME_KEY, resolved);
    }, [theme]);

    const handleAuthFailure = useCallback((message = "Sign in to continue.") => {
        sessionStorage.removeItem(TOKEN_KEY);
        setToken("");
        setCurrentUserId("");
        setLoginStatus({ text: message, error: Boolean(message) });
    }, []);

    const refreshUsersList = useCallback(async () => {
        if (!token) return;
        try {
            const res = await apiRequest("/api/admin/users?page=1&pageSize=100", token);
            setUsersList(res.users || []);
            if (res.currentUserId) setCurrentUserId(res.currentUserId);
        } catch {
            // Handled elsewhere
        }
    }, [token]);

    useEffect(() => {
        if (!token) return;
        apiRequest("/api/admin/users?page=1&pageSize=1", token)
            .then((res) => {
                setCurrentUserId(res.currentUserId || "");
                refreshUsersList();
            })
            .catch(() => handleAuthFailure("Sign in to continue."));
    }, [token, handleAuthFailure, refreshUsersList]);

    async function handleLogin(identifier, password) {
        setLoginStatus({ text: "Signing in…", error: false });
        try {
            const res = await apiRequest("/api/auth/login", "", {
                method: "POST",
                body: JSON.stringify({ identifier, password }),
            });
            sessionStorage.setItem(TOKEN_KEY, res.token);
            setToken(res.token);
            setCurrentUserId(res.user.id);
            setAdminName(res.user.username);
            setLoginStatus({ text: "", error: false });
        } catch (err) {
            setLoginStatus({ text: err.message, error: true });
        }
    }

    function openConfirm(options) {
        return new Promise((resolve) => {
            confirmResolverRef.current = resolve;
            setConfirmModal(options);
        });
    }

    function closeConfirm(confirmed) {
        setConfirmModal(null);
        if (confirmResolverRef.current) {
            const resolve = confirmResolverRef.current;
            confirmResolverRef.current = null;
            resolve(confirmed);
        }
    }

    return (
        <>
            <Topbar
                isAuthenticated={Boolean(token)}
                adminName={adminName}
                activeTab={activeTab}
                liveFlightCount={liveFlightCount}
                theme={theme}
                onToggleTheme={() => setTheme((t) => (t === "light" ? "dark" : "light"))}
                onSelectTab={(tab) => setActiveTab(tab)}
                onSignOut={() => handleAuthFailure("You have signed out.")}
            />

            {!token ? (
                <LoginView
                    onLogin={handleLogin}
                    statusMessage={loginStatus.text}
                    isError={loginStatus.error}
                />
            ) : (
                <div className="console-shell">
                    <Sidebar
                        activeTab={activeTab}
                        openAlertsCount={openAlertsCount}
                        onSelectTab={(tab) => setActiveTab(tab)}
                    />
                    <main className="console-main">
                        {activeTab === "dashboard" && (
                            <DashboardView
                                token={token}
                                onJumpSection={(tab) => setActiveTab(tab)}
                                onOpenAlertsCount={setOpenAlertsCount}
                            />
                        )}
                        {activeTab === "accounts" && (
                            <UserManagementView
                                token={token}
                                currentUserId={currentUserId}
                                onAuthError={handleAuthFailure}
                                onConfirm={openConfirm}
                                onViewUserLogs={(user) => {
                                    setSelectedLogUser(user);
                                    setActiveTab("user-logs");
                                }}
                            />
                        )}
                        {activeTab === "user-logs" && (
                            <FlightLogsView
                                token={token}
                                user={selectedLogUser}
                                onBack={() => setActiveTab("accounts")}
                                onConfirm={openConfirm}
                                onLogsChanged={refreshUsersList}
                            />
                        )}
                        {activeTab === "drones" && (
                            <DroneManagementView
                                token={token}
                                users={usersList}
                                onConfirm={openConfirm}
                            />
                        )}
                        {activeTab === "map" && (
                            <LiveFleetMapView
                                token={token}
                                initialSelectedPlanUserId={selectedMapPlanUserId}
                                initialSimulateMissionUserId={autoSimulateMissionUserId}
                                onConsumeAutoSimulate={() => setAutoSimulateMissionUserId("")}
                                onLiveCountChange={setLiveFlightCount}
                            />
                        )}
                        {activeTab === "missions" && (
                            <MissionManagementView
                                token={token}
                                users={usersList}
                                onConfirm={openConfirm}
                                onViewOnMap={(mission) => {
                                    setSelectedMapPlanUserId(mission.userId);
                                    setAutoSimulateMissionUserId("");
                                    setActiveTab("map");
                                }}
                                onSimulateMission={(mission) => {
                                    setSelectedMapPlanUserId(mission.userId);
                                    setAutoSimulateMissionUserId(mission.userId);
                                    setActiveTab("map");
                                }}
                            />
                        )}
                        {activeTab === "logs" && (
                            <FlightLogsView
                                token={token}
                                user={null}
                                onConfirm={openConfirm}
                                onLogsChanged={refreshUsersList}
                            />
                        )}
                        {activeTab === "feedback" && (
                            <FeedbackView token={token} users={usersList} />
                        )}
                        {activeTab === "alerts" && (
                            <AlertsView
                                token={token}
                                users={usersList}
                                onConfirm={openConfirm}
                                onAlertsChanged={() => {
                                    apiRequest("/api/admin/dashboard", token)
                                        .then((d) => setOpenAlertsCount(d.alerts?.open ?? 0))
                                        .catch(() => {});
                                }}
                            />
                        )}
                        {activeTab === "audit" && (
                            <AuditLogsView token={token} users={usersList} />
                        )}
                        {activeTab === "health" && (
                            <SystemHealthView token={token} />
                        )}
                        {activeTab === "settings" && (
                            <SettingsView token={token} />
                        )}
                    </main>
                </div>
            )}

            <ConfirmModal modal={confirmModal} onClose={closeConfirm} />
        </>
    );
}
