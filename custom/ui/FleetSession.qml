pragma Singleton

import QtCore
import QtQml
import Company.UI

QtObject {
    id: root

    readonly property string apiBaseUrl: ApiConfig.fleetBaseUrl
    property string accessToken: ""
    property var user: null
    property bool busy: false
    property string errorMessage: ""
    property bool rememberSession: true
    property bool isGuest: false
    // Set while an account is waiting for its emailed code
    property string verificationEmail: ""
    // Set while a password reset code is waiting to be entered
    property string resetIdentifier: ""
    property string noticeMessage: ""
    property int resendWaitSeconds: 0
    readonly property bool authenticated: accessToken.length > 0 || isGuest

    // Held in memory only, so the code can be submitted without asking for the password again
    property string _verificationPassword: ""

    property Timer _resendTimer: Timer {
        interval: 1000
        repeat: true
        running: root.resendWaitSeconds > 0
        onTriggered: root.resendWaitSeconds--
    }

    property Settings _sessionSettings: Settings {
        category: "FleetSession"
        property string accessToken: ""
        property string userJson: ""
        property bool rememberSession: true
    }

    Component.onCompleted: {
        rememberSession = _sessionSettings.rememberSession
        if (rememberSession && _sessionSettings.accessToken.length > 0) {
            accessToken = _sessionSettings.accessToken
            if (_sessionSettings.userJson.length > 0) {
                try {
                    user = JSON.parse(_sessionSettings.userJson)
                } catch (e) {
                    user = null
                }
            }
            _verifyStoredSession()
        }
    }

    function _verifyStoredSession() {
        refreshProfile()
    }

    function refreshProfile() {
        if (!apiBaseUrl || !accessToken) {
            return
        }
        var request = new XMLHttpRequest()
        request.open("GET", apiBaseUrl + ApiConfig.fleetProfilePath)
        request.setRequestHeader("Authorization", "Bearer " + accessToken)
        request.onreadystatechange = function() {
            if (request.readyState !== XMLHttpRequest.DONE) {
                return
            }
            if (request.status === 401 || request.status === 403) {
                logout()
                return
            }
            if (request.status >= 200 && request.status < 300) {
                try {
                    var data = JSON.parse(request.responseText)
                    if (data && data.user) {
                        root.user = data.user
                        if (root.rememberSession) {
                            _sessionSettings.userJson = JSON.stringify(data.user)
                        }
                    }
                } catch (e) {}
            }
        }
        request.send()
    }

    function updateCertification(rpcNumbers, uinNumber, callback) {
        if (!apiBaseUrl || !accessToken) {
            if (callback) callback(false, qsTr("Sign in to save pilot certification details."))
            return
        }
        var cleanedRpc = []
        if (Array.isArray(rpcNumbers)) {
            for (var i = 0; i < rpcNumbers.length; i++) {
                var val = String(rpcNumbers[i] || "").trim()
                if (val.length > 0 && cleanedRpc.indexOf(val) < 0) {
                    cleanedRpc.push(val)
                }
            }
        } else if (typeof rpcNumbers === "string" && rpcNumbers.trim().length > 0) {
            cleanedRpc.push(rpcNumbers.trim())
        }
        if (cleanedRpc.length === 0) {
            if (callback) callback(false, qsTr("At least one RPC number is required."))
            return
        }

        var request = new XMLHttpRequest()
        request.open("POST", apiBaseUrl + ApiConfig.fleetCertificationPath)
        request.setRequestHeader("Authorization", "Bearer " + accessToken)
        request.setRequestHeader("Content-Type", "application/json")
        request.onreadystatechange = function() {
            if (request.readyState !== XMLHttpRequest.DONE) {
                return
            }
            if (request.status === 0) {
                if (callback) callback(false, qsTr("Cannot reach the Fleet API."))
                return
            }
            try {
                var data = JSON.parse(request.responseText)
                if (request.status >= 200 && request.status < 300 && data && data.user) {
                    root.user = data.user
                    if (root.rememberSession) {
                        _sessionSettings.userJson = JSON.stringify(data.user)
                    }
                    if (callback) callback(true, qsTr("Saved & submitted for admin verification."))
                } else {
                    if (callback) callback(false, (data && data.message) ? data.message : qsTr("Server returned HTTP %1.").arg(request.status))
                }
            } catch (e) {
                if (callback) callback(false, qsTr("Invalid server response (HTTP %1).").arg(request.status))
            }
        }
        request.onerror = function() {
            if (callback) callback(false, qsTr("Cannot reach the Fleet API."))
        }
        request.send(JSON.stringify({
            rpcNumbers: cleanedRpc,
            uinNumber: (uinNumber || "").trim()
        }))
    }

    function requestCertificationEdit(callback) {
        if (!apiBaseUrl || !accessToken) {
            if (callback) callback(false, qsTr("Sign in to request edit access."))
            return
        }
        var request = new XMLHttpRequest()
        request.open("POST", apiBaseUrl + ApiConfig.fleetCertificationEditRequestPath)
        request.setRequestHeader("Authorization", "Bearer " + accessToken)
        request.setRequestHeader("Content-Type", "application/json")
        request.onreadystatechange = function() {
            if (request.readyState !== XMLHttpRequest.DONE) {
                return
            }
            if (request.status === 0) {
                if (callback) callback(false, qsTr("Cannot reach the Fleet API."))
                return
            }
            try {
                var data = JSON.parse(request.responseText)
                if (request.status >= 200 && request.status < 300 && data && data.user) {
                    root.user = data.user
                    if (root.rememberSession) {
                        _sessionSettings.userJson = JSON.stringify(data.user)
                    }
                    if (callback) callback(true, qsTr("Edit request sent to administrator."))
                } else {
                    if (callback) callback(false, (data && data.message) ? data.message : qsTr("Server returned HTTP %1.").arg(request.status))
                }
            } catch (e) {
                if (callback) callback(false, qsTr("Invalid server response (HTTP %1).").arg(request.status))
            }
        }
        request.onerror = function() {
            if (callback) callback(false, qsTr("Cannot reach the Fleet API."))
        }
        request.send(JSON.stringify({}))
    }

    function login(identifier, password, keepSignedIn) {
        if (keepSignedIn !== undefined) {
            rememberSession = keepSignedIn
            _sessionSettings.rememberSession = keepSignedIn
        }
        _authenticate(ApiConfig.authLoginPath, {
            identifier: identifier.trim(),
            password: password
        })
    }

    function registerAccount(username, email, password, keepSignedIn) {
        if (keepSignedIn !== undefined) {
            rememberSession = keepSignedIn
            _sessionSettings.rememberSession = keepSignedIn
        }
        _authenticate(ApiConfig.authRegisterPath, {
            username: username.trim(),
            email: email.trim(),
            password: password
        })
    }

    function verifyEmail(code) {
        if (!/^\d{6}$/.test(code)) {
            noticeMessage = ""
            errorMessage = qsTr("Enter the 6-digit code from the email.")
            return
        }
        _authenticate(ApiConfig.authVerifyEmailPath, {
            identifier: verificationEmail,
            password: _verificationPassword,
            code: code
        })
    }

    function resendVerificationCode() {
        _authenticate(ApiConfig.authResendCodePath, {
            identifier: verificationEmail,
            password: _verificationPassword
        })
    }

    function cancelVerification() {
        verificationEmail = ""
        _verificationPassword = ""
        resendWaitSeconds = 0
        noticeMessage = ""
        errorMessage = ""
    }

    function requestPasswordReset(identifier) {
        _authenticate(ApiConfig.authForgotPasswordPath, { identifier: identifier.trim() })
    }

    function resetPassword(code, password) {
        if (!/^\d{6}$/.test(code)) {
            noticeMessage = ""
            errorMessage = qsTr("Enter the 6-digit code from the email.")
            return
        }
        _authenticate(ApiConfig.authResetPasswordPath, {
            identifier: resetIdentifier,
            code: code,
            password: password
        })
    }

    function cancelPasswordReset() {
        resetIdentifier = ""
        resendWaitSeconds = 0
        noticeMessage = ""
        errorMessage = ""
    }

    function loginAsGuest() {
        if (busy) {
            return
        }
        cancelVerification()
        cancelPasswordReset()
        accessToken = ""
        isGuest = true
        user = {
            username: "Guest",
            email: "offline@guest.local",
            role: "guest",
            totalFlightHours: 0
        }
        errorMessage = ""
    }

    function logout() {
        accessToken = ""
        isGuest = false
        user = null
        errorMessage = ""
        _sessionSettings.accessToken = ""
        _sessionSettings.userJson = ""
    }

    function _authenticate(path, payload) {
        if (busy) {
            return
        }
        if (!apiBaseUrl) {
            errorMessage = FleetSyncManager.errorMessage || qsTr("The Fleet API address is not configured.")
            return
        }
        if (path === ApiConfig.authLoginPath && (!payload.identifier || !payload.password)) {
            errorMessage = qsTr("Enter your username or email and password.")
            return
        }
        if (path === ApiConfig.authRegisterPath && (!payload.username || !payload.email || !payload.password)) {
            errorMessage = qsTr("Complete each field to create an account.")
            return
        }

        if (path === ApiConfig.authForgotPasswordPath && !payload.identifier) {
            errorMessage = qsTr("Enter your username or email.")
            return
        }

        busy = true
        errorMessage = ""
        noticeMessage = ""
        var request = new XMLHttpRequest()
        var completed = false
        function finishError(message) {
            if (completed) {
                return
            }
            completed = true
            root.errorMessage = message
            root.busy = false
        }

        request.open("POST", apiBaseUrl + path)
        request.setRequestHeader("Content-Type", "application/json")
        request.onreadystatechange = function() {
            if (request.readyState !== XMLHttpRequest.DONE || completed) {
                return
            }
            var response
            try {
                response = JSON.parse(request.responseText)
            } catch (error) {
                finishError(request.status === 0
                    ? qsTr("Cannot reach the Fleet API. Check that the backend is running.")
                    : qsTr("The Fleet API returned an invalid response."))
                return
            }
            if (response.verificationRequired && response.email) {
                root.verificationEmail = response.email
                root._verificationPassword = payload.password
                root.resendWaitSeconds = response.retryAfterSeconds || 0
                if (response.emailSent) {
                    root.noticeMessage = response.message
                    finishError("")
                } else {
                    finishError(response.message || qsTr("Verify your email address before signing in."))
                }
                return
            }
            if (response.resetRequested) {
                root.resetIdentifier = payload.identifier
                root.resendWaitSeconds = 60
                root.noticeMessage = response.message
                finishError("")
                return
            }
            if (request.status < 200 || request.status >= 300) {
                finishError(response.message || qsTr("Sign-in failed. Please try again."))
                return
            }
            if (!response.token || !response.user) {
                finishError(qsTr("The Fleet API response is missing account information."))
                return
            }

            completed = true
            root.cancelVerification()
            root.cancelPasswordReset()
            root.isGuest = false
            root.accessToken = response.token
            root.user = response.user
            if (root.rememberSession) {
                _sessionSettings.accessToken = response.token
                _sessionSettings.userJson = JSON.stringify(response.user)
            } else {
                _sessionSettings.accessToken = ""
                _sessionSettings.userJson = ""
            }
            root.errorMessage = ""
            root.busy = false
        }
        request.onerror = function() {
            finishError(qsTr("Cannot reach the Fleet API. Check that the backend is running."))
        }
        request.send(JSON.stringify(payload))
    }
}
