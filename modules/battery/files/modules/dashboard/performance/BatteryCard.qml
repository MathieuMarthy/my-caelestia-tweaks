pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import Caelestia.Services
import qs.components
import qs.utils

// The stock BatteryTank, with a horizontal layout, and green while plugged in.
ClipRect {
    id: root

    property var device: UPower.displayDevice // Replaced in the tests
    property bool horizontal
    property real animPerc: device.percentage

    readonly property bool charging: device.state === UPowerDeviceState.Charging
    readonly property bool pluggedIn: charging || [UPowerDeviceState.FullyCharged, UPowerDeviceState.PendingCharge].includes(device.state)
    readonly property bool light: Colours.mode === ColoursImpl.Light
    // Not success, which is almost grey in many schemes.
    readonly property color fillColour: pluggedIn ? (root.light ? "#2d6a44" : "#74d68d") : Colours.palette.secondary
    readonly property color backColour: pluggedIn ? (root.light ? "#b1f1c1" : "#1d4029") : Colours.palette.secondaryContainer

    color: backColour
    radius: Tokens.rounding.large

    implicitWidth: Config.dashboard.performance.showCpu || (Config.dashboard.performance.showGpu && Gpu.type !== GpuType.None) || Config.dashboard.performance.showStorage || Config.dashboard.performance.showMemory ? Tokens.sizes.dashboard.perfBattWidth : Tokens.sizes.dashboard.perfBattWidthSingle
    implicitHeight: horizontal ? layout.implicitHeight + layout.anchors.margins * 2 : Tokens.sizes.dashboard.perfBattHeight

    Behavior on animPerc {
        Anim {}
    }

    Contents {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.medium

        accentColour: root.pluggedIn ? root.fillColour : Colours.palette.primary
        textColour: Colours.palette.onSurface
        subTextColour: Colours.palette.onSurfaceVariant
    }

    StyledRect {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        implicitWidth: parent.width * (root.horizontal ? root.animPerc : 1)
        implicitHeight: parent.height * (root.horizontal ? 1 : root.animPerc)

        color: root.fillColour
        radius: Tokens.rounding.extraSmall
        clip: true

        Rectangle {
            id: shine

            property real progress: -1

            x: root.horizontal ? width * progress : 0
            y: root.horizontal ? 0 : -height * progress
            width: parent.width
            height: parent.height
            visible: root.charging

            gradient: Gradient {
                orientation: root.horizontal ? Gradient.Horizontal : Gradient.Vertical

                GradientStop {
                    position: 0
                    color: Qt.alpha("white", 0)
                }
                GradientStop {
                    position: 0.5
                    color: Qt.alpha("white", root.light ? 0.2 : 0.5) // The text on it is light in light mode
                }
                GradientStop {
                    position: 1
                    color: Qt.alpha("white", 0)
                }
            }

            SequentialAnimation on progress {
                running: shine.visible
                loops: Animation.Infinite

                NumberAnimation {
                    from: -1
                    to: 1
                    duration: 1800
                    easing.type: Easing.InOutSine
                }
                PauseAnimation {
                    duration: 600
                }
            }
        }

        Contents {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.margins: layout.anchors.margins
            width: layout.width
            height: layout.height

            accentColour: root.pluggedIn ? root.backColour : Colours.palette.primaryContainer
            textColour: root.pluggedIn ? root.backColour : Colours.palette.onSecondary
            subTextColour: root.backColour
        }
    }

    component Contents: ColumnLayout {
        id: contents

        required property color accentColour
        required property color textColour
        required property color subTextColour

        spacing: 0

        MaterialIcon {
            Layout.leftMargin: -Tokens.padding.extraSmall
            text: "battery_full"
            color: contents.accentColour
            fontStyle: Tokens.font.icon.large
        }

        StyledText {
            Layout.fillWidth: true
            text: Tr.tr("Battery")
            color: contents.textColour
            font: Tokens.font.body.medium
        }

        Item {
            Layout.fillHeight: true
        }

        StyledText {
            Layout.alignment: Qt.AlignRight
            visible: !root.horizontal
            text: {
                if (root.device.state === UPowerDeviceState.FullyCharged)
                    return Tr.trCtx("Full", "battery state");

                if (root.pluggedIn)
                    return Tr.trCtx("Charging", "battery state");

                const s = root.device.timeToEmpty;
                if (s === 0)
                    return "...";

                const hr = Math.floor(s / 3600);
                const min = Math.floor((s % 3600) / 60);
                if (hr > 0)
                    // TRANSLATORS: %1 = hours, %2 = minutes
                    return Tr.trCtx("%1h %2m", "battery time remaining").arg(hr).arg(min);

                // TRANSLATORS: %1 = minutes
                return Tr.trCtx("%1m", "battery time remaining").arg(min);
            }
            color: contents.subTextColour
            font: Tokens.font.body.small
            animate: true
        }

        RowLayout {
            Layout.topMargin: -Tokens.padding.extraSmall
            Layout.bottomMargin: -Tokens.padding.small
            Layout.rightMargin: -Tokens.padding.extraSmall
            Layout.alignment: Qt.AlignRight
            spacing: Tokens.spacing.extraSmall

            MaterialIcon {
                text: "bolt"
                color: contents.accentColour
                fontStyle: Tokens.font.icon.large
                fill: 1

                scale: root.pluggedIn ? 1 : 0
                opacity: root.pluggedIn ? 1 : 0

                Behavior on scale {
                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                Behavior on opacity {
                    Anim {
                        type: Anim.FastEffects
                    }
                }
            }

            StyledText {
                text: Strings.percentOne(root.device.percentage)
                color: contents.accentColour
                font: Tokens.font.headline.medium
            }
        }
    }
}
