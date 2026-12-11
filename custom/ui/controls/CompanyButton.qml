import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Company.UI

// Pill button in the IZI brand theme. Built on the Templates Button so the platform
// style (e.g. the native Windows style) cannot drop the custom background.
T.Button {
    id: root

    property bool isPrimary: false
    property bool isDanger: false
    property bool isOutline: false
    property color customColor: "transparent"
    property string iconText: ""

    readonly property bool _isFilled: isPrimary || isDanger || customColor.a > 0

    implicitHeight: 34
    implicitWidth: Math.max(90, buttonLayout.implicitWidth + CompanyTheme.spacingLg * 2)
    hoverEnabled: true

    contentItem: Item {
        RowLayout {
            id: buttonLayout
            anchors.centerIn: parent
            spacing: 6

            Text {
                text: root.iconText
                color: root._textColor
                font.pointSize: CompanyTheme.fontBody
                visible: root.iconText !== ""
            }

            Text {
                text: root.text
                color: root._textColor
                font.pointSize: CompanyTheme.fontBody
                font.bold: true
                font.letterSpacing: 0.4
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }
    }

    readonly property color _baseColor: {
        if (customColor.a > 0) return customColor
        if (isDanger) return CompanyTheme.danger
        if (isPrimary) return CompanyTheme.primary
        return CompanyTheme.tintSoft
    }

    readonly property color _textColor: {
        if (!root.enabled) return CompanyTheme.textMuted
        if (root._isFilled) return CompanyTheme.textLight
        if (root.hovered) return CompanyTheme.textPrimary
        if (isOutline) return CompanyTheme.accent
        return CompanyTheme.textPrimary
    }

    background: Rectangle {
        radius: height / 2
        color: {
            if (!root.enabled) return CompanyTheme.tintFaint
            if (root._isFilled) {
                if (root.pressed) return Qt.darker(root._baseColor, 1.3)
                if (root.hovered) return Qt.darker(root._baseColor, 1.15)
                return root._baseColor
            }
            if (root.pressed) return CompanyTheme.primary
            if (root.hovered) return CompanyTheme.hoverRed
            return root._baseColor
        }

        Behavior on color { ColorAnimation { duration: 120 } }
    }
}
