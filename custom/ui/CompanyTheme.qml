pragma Singleton

import QtQuick

QtObject {
    id: theme

    // Operational Mode: High-Contrast Sunlight Visibility
    property bool isSunlightMode: false

    // ------------------------------------------------------------------------
    // Colors - IZI GCS brand identity (dark glass, red accent, near-borderless)
    // Palette:
    // - Main background:      #07090C
    // - Secondary background: #0E1116
    // - Card background:      #171B21
    // - Primary accent:       #E3131B (IZI red)
    // - Primary text:         #FFFFFF
    // - Secondary text:       #A7B0B8
    // - Borders:              soft white hairline (6% alpha)
    // - Success:              green (#8BEA68)
    // - Warning:              amber (#F59E0B)
    // - Critical:             red (#EF4444)
    // STRICT DESIGN RULE: No blue, cyan, purple or blue gradients anywhere.
    // ------------------------------------------------------------------------
    readonly property color bgApp:           isSunlightMode ? "#F2F3F5" : "#07090C"  // App canvas
    readonly property color bgSidebar:       isSunlightMode ? "#FFFFFF" : "#0E1116"  // Drawer / side panel
    readonly property color bgTopBar:        isSunlightMode ? "#FFFFFF" : "#0E1116"  // Header bar
    readonly property color bgWorkspace:     isSunlightMode ? "#F2F3F5" : "#07090C"  // Primary workspace
    readonly property color bgCard:          isSunlightMode ? "#FFFFFF" : "#171B21"  // Primary instrument card
    readonly property color bgCardSecondary: isSunlightMode ? "#F1F2F4" : "#12161B"  // Secondary container
    readonly property color bgCardElevated:  isSunlightMode ? "#E8EAED" : "#1D2229"  // Elevated control / active card
    readonly property color bgCardHover:     isSunlightMode ? "#F6C9CB" : "#A8141A"  // Hover: a red distinct from the selected red
    readonly property color bgInput:         isSunlightMode ? "#FFFFFF" : "#0B0E12"  // Inset input field
    readonly property color bgOverlay:       isSunlightMode ? Qt.rgba(1, 1, 1, 0.92) : Qt.rgba(0.03, 0.035, 0.047, 0.88)  // Translucent overlay
    readonly property color bgOverlayDark:   isSunlightMode ? Qt.rgba(1, 1, 1, 0.96) : Qt.rgba(0.03, 0.035, 0.047, 0.96)  // High-contrast overlay

    // Border Tokens (soft neutral hairlines; the brand theme is near-borderless)
    readonly property color borderCard:      isSunlightMode ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.06)  // Soft neutral hairline
    readonly property color borderActive:    "#E3131B"                               // IZI red active border
    readonly property color borderSubtle:    isSunlightMode ? Qt.rgba(0, 0, 0, 0.05) : Qt.rgba(1, 1, 1, 0.04)  // Internal divider

    // Neutral tints laid over a surface (rest / raised / pressed) and the modal scrim
    readonly property color tintFaint:       isSunlightMode ? Qt.rgba(0, 0, 0, 0.04) : Qt.rgba(1, 1, 1, 0.05)
    readonly property color tintSoft:        isSunlightMode ? Qt.rgba(0, 0, 0, 0.07) : Qt.rgba(1, 1, 1, 0.08)
    readonly property color tintStrong:      isSunlightMode ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.14)
    readonly property color scrim:           isSunlightMode ? Qt.rgba(0.95, 0.95, 0.96, 0.70) : Qt.rgba(0, 0, 0, 0.55)

    // Primary & Interactive Accent Tokens (IZI brand red)
    readonly property color primary:         "#E3131B"  // IZI brand red (selected)
    readonly property color primaryHover:    "#F2333A"
    readonly property color hoverRed:        bgCardHover
    readonly property color primaryDim:      Qt.rgba(0.89, 0.075, 0.106, 0.16)
    readonly property color secondaryBlue:   "#6A7785"  // Technical slate grey (no blue)
    readonly property color accent:          "#E3131B"
    readonly property color accentHover:     "#F2333A"
    readonly property color accentDim:       Qt.rgba(0.89, 0.075, 0.106, 0.16)
    readonly property color djiBlue:         "#E3131B"  // Aliased to IZI red
    readonly property color djiBlueHover:    "#F2333A"
    readonly property color djiBlueDim:      Qt.rgba(0.89, 0.075, 0.106, 0.16)
    readonly property color djiCyan:         "#E3131B"  // Aliased to IZI red
    readonly property color djiCyanDim:      Qt.rgba(0.89, 0.075, 0.106, 0.16)
    readonly property color bgGlass:         isSunlightMode ? Qt.rgba(1, 1, 1, 0.92) : Qt.rgba(0.055, 0.067, 0.086, 0.88)  // Glass panel
    readonly property color borderGlass:     Qt.rgba(1, 1, 1, 0)                // Borderless glass

    // IZI brand surfaces (landing page and connect card)
    readonly property color brandRed:        "#E3131B"  // IZI brand red accent
    readonly property color brandRedHover:   "#F2333A"
    readonly property color glassPanel:      isSunlightMode ? Qt.rgba(1, 1, 1, 0.92) : Qt.rgba(0.06, 0.07, 0.08, 0.86)  // Translucent panel
    readonly property color glassBorder:     isSunlightMode ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.10)  // Neutral hairline edge

    // Status Colors (Strictly Restrained Military Telemetry Standards)
    readonly property color success:         isSunlightMode ? "#2F9E1F" : "#8BEA68"  // Operational / Ready Green
    readonly property color successDim:      Qt.rgba(0.545, 0.918, 0.408, 0.15)
    readonly property color warning:         isSunlightMode ? "#C77700" : "#F59E0B"  // Caution Amber
    readonly property color warningDim:      Qt.rgba(0.96, 0.62, 0.04, 0.15)
    readonly property color danger:          "#EF4444"  // Alert / Armed / Fault Red
    readonly property color dangerDim:       Qt.rgba(0.94, 0.27, 0.27, 0.15)
    readonly property color error:           danger
    readonly property color errorDim:        dangerDim
    readonly property color info:            isSunlightMode ? "#5B6470" : "#A7B0B8"  // Informational slate grey

    // Typography Colors (textLight stays white: it sits on red fills and over video)
    readonly property color textPrimary:     isSunlightMode ? "#111418" : "#FFFFFF"
    readonly property color textSecondary:   isSunlightMode ? "#4A5361" : "#A7B0B8"
    readonly property color textMuted:       isSunlightMode ? "#6B7480" : "#6A7785"
    readonly property color textLight:       "#FFFFFF"

    // ------------------------------------------------------------------------
    // Primary Flight Display (PFD) HUD Tokens (Aviation Grade)
    // ------------------------------------------------------------------------
    readonly property color pfdSkyGradientStart:    "#0B1118"
    readonly property color pfdSkyGradientEnd:      "#101720"

    readonly property color pfdGroundGradientStart: "#17212C"
    readonly property color pfdGroundGradientEnd:   "#0B1118"

    readonly property color pfdHorizonLine:         "#8BEA68"  // Tactical HUD Green Horizon
    readonly property color pfdTapeBg:              Qt.rgba(0.043, 0.067, 0.094, 0.94)
    readonly property color pfdTapeTick:            "#6A7785"
    readonly property color pfdTapeText:            "#FFFFFF"

    readonly property color pfdPointerBox:          "#101720"
    readonly property color pfdPointerBorder:       "#8BEA68"

    // ------------------------------------------------------------------------
    // Typography Scale (Industrial Technical Sans-Serif & Monospace)
    // ------------------------------------------------------------------------
    readonly property string fontMono:       "Monospace"
    readonly property real fontMetricValue:  22
    readonly property real fontTitle:        15
    readonly property real fontH1:           14
    readonly property real fontH2:           12
    readonly property real fontH3:           11
    readonly property real fontBody:         11
    readonly property real fontSmall:        10
    readonly property real fontTiny:         9

    // ------------------------------------------------------------------------
    // Spacing & Geometric Sharp Radius Tokens (No rounded pill cards)
    // ------------------------------------------------------------------------
    readonly property real spacingXs:        4
    readonly property real spacingSm:        8
    readonly property real spacingMd:        12
    readonly property real spacingLg:        16
    readonly property real spacingXl:        20

    // Refined Aerospace Corner Radii (DJI Professional Specification)
    readonly property real radiusSm:         4
    readonly property real radiusMd:         6
    readonly property real radiusLg:         8
    readonly property real radiusPill:       16  // Smooth pill tags

    readonly property real topBarHeight:         52
    readonly property real bottomBarHeight:      38
    readonly property real sidebarWidth:         56
    readonly property real sidebarWidthCompact:  56
    readonly property real sidebarWidthExpanded: 196
}
