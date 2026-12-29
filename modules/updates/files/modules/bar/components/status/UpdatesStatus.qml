import QtQuick
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services

// Takes no space when there is nothing to update.
Item {
    id: root

    required property color colour
    property real shown: Updates.shown ? 1 : 0

    implicitWidth: icon.implicitWidth
    implicitHeight: Math.round(icon.implicitHeight * shown)

    // Pulses during an update, until it needs the user.
    SequentialAnimation on opacity {
        running: Updates.updating && !Updates.attention
        loops: Animation.Infinite
        onStopped: root.opacity = 1

        Anim {
            type: Anim.SlowEffects
            duration: 800
            to: 0.4
        }
        Anim {
            type: Anim.SlowEffects
            duration: 800
            to: 1
        }
    }

    Behavior on shown {
        Anim {
            type: Anim.SlowEffects
        }
    }

    MaterialIcon {
        id: icon

        anchors.centerIn: parent
        scale: 0.5 + root.shown / 2
        opacity: root.shown
        text: Updates.attention ? "deployed_code_alert" : "deployed_code_update"
        color: Updates.attention ? Colours.palette.error : root.colour
        fill: 1

        // For an update that is not part of "Update all", such as the BIOS.
        StyledRect {
            objectName: "dot"
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: -Tokens.padding.extraSmall / 2
            visible: Updates.separate.length > 0
            implicitWidth: Tokens.padding.small
            implicitHeight: implicitWidth
            radius: Tokens.rounding.full
            color: Colours.palette.tertiary
        }

        // The updates of "Update all", without those of the dot.
        StyledRect {
            objectName: "count"
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: -Tokens.padding.extraSmall // stays in the gap with the next entry
            visible: Updates.count > 0
            implicitWidth: Math.max(implicitHeight, countText.implicitWidth + Tokens.padding.extraSmall)
            implicitHeight: countText.contentHeight // without the line spacing
            radius: Tokens.rounding.full
            color: icon.color

            StyledText {
                id: countText

                anchors.centerIn: parent
                text: Updates.count > 99 ? "99+" : Updates.count
                font: Tokens.font.label.builders.small.size(8).weight(Font.Bold).build() // covers less of the icon
                color: Colours.palette.surfaceContainer
            }
        }
    }
}
