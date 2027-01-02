pragma Singleton
import Company.UI

import QtQml

QtObject {
    id: root

    // ========================================================================
    // 2. Facility Airspace Zones API
    // ========================================================================
    readonly property string airspaceFacilitiesUrl: "https://airspacemap-6wzh.onrender.com/api/facilities"
    readonly property string authForgotPasswordPath: "/auth/forgot-password"
    readonly property string authLoginPath: "/auth/login"
    readonly property string authRegisterPath: "/auth/register"
    readonly property string authResendCodePath: "/auth/resend-code"
    readonly property string authResetPasswordPath: "/auth/reset-password"
    readonly property string authVerifyEmailPath: "/auth/verify-email"

    // ========================================================================
    // 1. IZI Fleet Backend API
    // ========================================================================
    readonly property string fleetBaseUrl: FleetSyncManager.apiBaseUrl
    readonly property string fleetCertificationEditRequestPath: "/fleet/profile/certification/edit-request"
    readonly property string fleetCertificationPath: "/fleet/profile/certification"
    readonly property string fleetFeedbackPath: "/fleet/feedback"
    readonly property string fleetLogsPath: "/fleet/logs"
    readonly property string fleetNotificationsMarkReadPath: "/fleet/notifications/mark-read"
    readonly property string fleetNotificationsPath: "/fleet/notifications"
    readonly property string fleetProfilePath: "/fleet/profile"
    readonly property string ipGeolocationUrl: "https://ipwho.is/"
    readonly property string openMeteoForecastUrl: "https://api.open-meteo.com/v1/forecast"
    readonly property string openSkyClientId: ""
    readonly property string openSkyClientSecret: ""
    readonly property string openSkyStatesUrl: "https://opensky-network.org/api/states/all"

    // ========================================================================
    // 4. OpenSky Network Aircraft Traffic API
    // ========================================================================
    readonly property string openSkyTokenUrl: "https://auth.opensky-network.org/auth/realms/opensky-network/protocol/openid-connect/token"

    // ========================================================================
    // 3. Weather & Location APIs
    // ========================================================================
    readonly property string openWeatherApiKey: ""
    readonly property string openWeatherCurrentUrl: "https://api.openweathermap.org/data/2.5/weather"
}
