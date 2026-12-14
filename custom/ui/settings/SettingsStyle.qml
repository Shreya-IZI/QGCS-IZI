pragma Singleton

import QtQuick

// Visual tokens for the Settings page: neutral graphite surfaces, the IZI red kept for actions,
// and desaturated status colours used only as dots and thin outlines
QtObject {
    id: root

    readonly property color bgPage:      "#0C0E11"
    readonly property color bgSection:   "#14171B"
    readonly property color bgFooter:    "#111317"
    readonly property color bgInput:     "#0E1013"
    readonly property color bgElevated:  "#1C2026"
    readonly property color bgSelected:  "#2A3038"
    readonly property color bgHover:     "#232830"

    readonly property color border:       Qt.rgba(1, 1, 1, 0.06)
    readonly property color borderStrong: Qt.rgba(1, 1, 1, 0.10)

    readonly property color accent:      "#D7262E"
    readonly property color accentHover: "#E43C43"

    readonly property color statusOk:    "#6CC59A"
    readonly property color statusWarn:  "#D8AE5E"
    readonly property color statusError: "#E07A7F"
    readonly property color statusIdle:  "#6B7480"

    readonly property color textPrimary:   "#E9ECEF"
    readonly property color textSecondary: "#9BA4AE"
    readonly property color textMuted:     "#626B76"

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
