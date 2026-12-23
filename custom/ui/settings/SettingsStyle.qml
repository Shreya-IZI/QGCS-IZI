pragma Singleton

import QtQuick
import Company.UI

// Visual tokens for the Settings page: adapts dynamically between dark tactical
// graphite surfaces and high-contrast sunlight (light) mode via CompanyTheme.
QtObject {
    id: root

    readonly property color bgPage:      CompanyTheme.isSunlightMode ? "#F2F3F5" : "#0C0E11"
    readonly property color bgSection:   CompanyTheme.isSunlightMode ? "#FFFFFF" : "#14171B"
    readonly property color bgFooter:    CompanyTheme.isSunlightMode ? "#F8F9FA" : "#111317"
    readonly property color bgInput:     CompanyTheme.isSunlightMode ? "#FFFFFF" : "#0E1013"
    readonly property color bgElevated:  CompanyTheme.isSunlightMode ? "#E8EAED" : "#1C2026"
    readonly property color bgSelected:  CompanyTheme.isSunlightMode ? "#DCE0E5" : "#2A3038"
    readonly property color bgHover:     CompanyTheme.isSunlightMode ? "#E5E8EC" : "#232830"

    readonly property color border:       CompanyTheme.isSunlightMode ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.06)
    readonly property color borderStrong: CompanyTheme.isSunlightMode ? Qt.rgba(0, 0, 0, 0.18) : Qt.rgba(1, 1, 1, 0.10)

    readonly property color accent:      "#D7262E"
    readonly property color accentHover: "#E43C43"

    readonly property color statusOk:    CompanyTheme.isSunlightMode ? "#1F8A4C" : "#6CC59A"
    readonly property color statusWarn:  CompanyTheme.isSunlightMode ? "#B4690E" : "#D8AE5E"
    readonly property color statusError: CompanyTheme.isSunlightMode ? "#C82333" : "#E07A7F"
    readonly property color statusIdle:  CompanyTheme.isSunlightMode ? "#5B6470" : "#6B7480"

    readonly property color textPrimary:   CompanyTheme.isSunlightMode ? "#111418" : "#E9ECEF"
    readonly property color textSecondary: CompanyTheme.isSunlightMode ? "#4A5361" : "#9BA4AE"
    readonly property color textMuted:     CompanyTheme.isSunlightMode ? "#6B7480" : "#626B76"

    readonly property real radiusSection: 10
    readonly property real radiusControl: 7

    readonly property string fontUi:   _inter.status === FontLoader.Ready ? _inter.name : ""
    readonly property string fontMono: _mono.status === FontLoader.Ready ? _mono.name : "Monospace"

    // Each weight file registers under the same family; the Regular loader supplies the family name
    readonly property FontLoader _inter:         FontLoader { source: "qrc:/res/fonts/Inter-Regular.ttf" }
    readonly property FontLoader _interMedium:   FontLoader { source: "qrc:/res/fonts/Inter-Medium.ttf" }
    readonly property FontLoader _interSemiBold: FontLoader { source: "qrc:/res/fonts/Inter-SemiBold.ttf" }
    readonly property FontLoader _interBold:     FontLoader { source: "qrc:/res/fonts/Inter-Bold.ttf" }
    readonly property FontLoader _mono:          FontLoader { source: "qrc:/res/fonts/JetBrainsMono-Regular.ttf" }
    readonly property FontLoader _monoMedium:    FontLoader { source: "qrc:/res/fonts/JetBrainsMono-Medium.ttf" }
    readonly property FontLoader _monoBold:      FontLoader { source: "qrc:/res/fonts/JetBrainsMono-Bold.ttf" }

    function statusColor(kind) {
        if (kind === "ok") return statusOk
        if (kind === "warn") return statusWarn
        if (kind === "error") return statusError
        return statusIdle
    }
}
