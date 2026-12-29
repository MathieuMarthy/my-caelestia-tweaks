pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

ColumnLayout {
    id: root

    required property PopoutState popouts

    width: Tokens.sizes.bar.networkWidth
    spacing: Tokens.spacing.small

    RowLayout {
        spacing: Tokens.spacing.small

        StyledText {
            Layout.fillWidth: true
            text: Tr.tr("Updates")
            font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
        }

        StyledText {
            text: Updates.checkedText(Time.date)
            color: Colours.palette.onSurfaceVariant
        }

        IconButton {
            type: IconButton.Text
            icon: "refresh"
            disabled: Updates.checking
            onClicked: Updates.check()
        }
    }

    UpdatesProgress {
        Layout.fillWidth: true
    }

    StyledRect {
        Layout.fillWidth: true
        implicitHeight: list.implicitHeight + Tokens.padding.medium * 2
        color: Colours.tPalette.surfaceContainer
        radius: Tokens.rounding.large

        ColumnLayout {
            id: list

            anchors.fill: parent
            anchors.margins: Tokens.padding.medium
            spacing: Tokens.spacing.small

            Repeater {
                model: Updates.listed

                RowLayout {
                    id: row

                    required property var modelData

                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        text: row.modelData.modelData.icon || "package_2"
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: row.modelData.modelData.name
                        elide: Text.ElideRight
                    }

                    StyledText {
                        visible: !!row.modelData.error
                        text: Tr.tr("Check failed")
                        color: Colours.palette.error
                    }

                    StyledText {
                        visible: !row.modelData.error || row.modelData.updates.length > 0
                        text: row.modelData.updates.length
                        font: Tokens.font.body.builders.small.weight(Font.Medium).build()
                    }
                }
            }
        }
    }

    Repeater {
        model: Updates.separate

        StyledRect {
            id: card

            required property var modelData

            Layout.fillWidth: true
            implicitHeight: cardRow.implicitHeight + Tokens.padding.medium * 2
            color: Colours.palette.tertiaryContainer
            radius: Tokens.rounding.large

            RowLayout {
                id: cardRow

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                spacing: Tokens.spacing.small

                MaterialIcon {
                    text: card.modelData.modelData.icon || "package_2"
                    color: Colours.palette.onTertiaryContainer
                    fill: 1
                }

                ColumnLayout {
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("New %1 update").arg(card.modelData.updates.map(u => u.name).join(", "))
                        color: Colours.palette.onTertiaryContainer
                        font: Tokens.font.body.builders.small.weight(Font.Medium).build()
                        wrapMode: Text.WordWrap
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("See the details to install it")
                        color: Colours.palette.onTertiaryContainer
                        wrapMode: Text.WordWrap
                    }
                }
            }
        }
    }

    TextButton {
        Layout.fillWidth: true
        type: TextButton.Tonal
        text: Tr.tr("View details")
        onClicked: root.popouts.detachRequested("updates")
    }

    IconTextButton {
        Layout.fillWidth: true
        visible: Updates.allCommands.length > 0
        icon: "download"
        text: Tr.tr("Update all")
        disabled: Updates.updating
        onClicked: Updates.update(Updates.allCommands)
    }
}
