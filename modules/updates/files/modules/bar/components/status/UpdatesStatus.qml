import QtQuick
import Caelestia.Config
import qs.components
import qs.services

// Takes no space when there is nothing to update.
Item {
    id: root

    required property color colour
    property real shown: Updates.hasUpdates ? 1 : 0

    implicitWidth: icon.implicitWidth
    implicitHeight: Math.round(icon.implicitHeight * shown)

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
        text: "deployed_code_update"
        color: root.colour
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
            color: Colours.palette.m3tertiary
        }
    }
}
