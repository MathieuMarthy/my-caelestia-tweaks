pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services

// Opens in the middle of the screen, from the popout.
Item {
    id: root

    property string current
    readonly property var source: Updates.listed.find(s => s.modelData.name === current) ?? Updates.listed.find(s => s.updates.length) ?? Updates.listed[0] ?? null
    readonly property bool canUpdateSource: !!source && !source.modelData.separate && source.updates.length > 0 && !!source.modelData.update

    readonly property bool asking: Updates.ask !== ""

    signal closed

    // The details keep the keyboard, which the password needs.
    onAskingChanged: {
        if (asking)
            closed();
    }

    implicitWidth: 580
    implicitHeight: layout.implicitHeight + Tokens.padding.extraLarge * 2

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.extraLarge
        spacing: Tokens.spacing.medium

        RowLayout {
            spacing: Tokens.spacing.small

            ColumnLayout {
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Updates")
                    font: Tokens.font.title.large
                }

                StyledText {
                    Layout.fillWidth: true
                    text: `${Tr.trN("%n update", "%n updates", Updates.count)}, ${Updates.checkedText(Time.date).toLowerCase()}`
                    color: Colours.palette.m3onSurfaceVariant
                }
            }

            IconButton {
                type: IconButton.Text
                icon: "refresh"
                disabled: Updates.checking
                onClicked: Updates.check()
            }

            IconButton {
                type: IconButton.Text
                icon: "close"
                onClicked: root.closed()
            }
        }

        UpdatesProgress {
            Layout.fillWidth: true
        }

        Repeater {
            model: Updates.separate

            StyledRect {
                id: card

                required property var modelData
                readonly property bool ready: Updates.canUpdate(modelData)

                Layout.fillWidth: true
                implicitHeight: cardRow.implicitHeight + Tokens.padding.medium * 2
                color: Colours.palette.m3tertiaryContainer
                radius: Tokens.rounding.large

                RowLayout {
                    id: cardRow

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: card.modelData.modelData.icon || "package_2"
                        color: Colours.palette.m3onTertiaryContainer
                        fill: 1
                    }

                    ColumnLayout {
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: card.modelData.updates.map(u => u.from ? `${u.name} ${u.from} → ${u.to}` : `${u.name} ${u.to}`.trim()).join("\n")
                            color: Colours.palette.m3onTertiaryContainer
                            font: Tokens.font.body.builders.small.weight(Font.Medium).build()
                            wrapMode: Text.WordWrap
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: !!text
                            text: card.ready ? card.modelData.modelData.note ?? "" : Tr.tr("Plug in the charger to install it")
                            color: Colours.palette.m3onTertiaryContainer
                            wrapMode: Text.WordWrap
                        }
                    }

                    TextButton {
                        visible: !!card.modelData.modelData.update
                        disabled: !card.ready || Updates.updating
                        text: Tr.tr("Update %1").arg(card.modelData.updates.length === 1 ? card.modelData.updates[0].name : card.modelData.modelData.name)
                        inactiveColour: Colours.palette.m3onTertiaryContainer
                        inactiveOnColour: Colours.palette.m3tertiaryContainer
                        disabledColour: Qt.alpha(Colours.palette.m3onTertiaryContainer, 0.1)
                        disabledOnColour: Qt.alpha(Colours.palette.m3onTertiaryContainer, 0.5)
                        onClicked: {
                            Updates.update([card.modelData.modelData.update]);
                            root.closed();
                        }
                    }
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            Repeater {
                model: Updates.listed

                IconTextButton {
                    required property var modelData
                    readonly property bool selected: root.source === modelData

                    isRound: true
                    icon: modelData.error ? "error" : modelData.modelData.icon || "package_2"
                    text: `${modelData.modelData.name}  ${modelData.updates.length || (modelData.error ? "" : 0)}`.trim()
                    inactiveColour: selected ? Colours.palette.m3secondaryContainer : Colours.tPalette.m3surfaceContainer
                    inactiveOnColour: selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                    onClicked: root.current = modelData.modelData.name
                }
            }
        }

        StyledRect {
            Layout.fillWidth: true
            implicitHeight: 280
            color: Colours.tPalette.m3surfaceContainer
            radius: Tokens.rounding.large
            clip: true

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    visible: !!root.source?.error
                    text: Tr.tr("Check failed: %1").arg(root.source?.error ?? "")
                    color: Colours.palette.m3error
                    wrapMode: Text.Wrap
                    maximumLineCount: 6
                    elide: Text.ElideRight
                }

                StyledText {
                    visible: !root.source?.error && !root.source?.updates.length
                    text: Tr.tr("Nothing to update")
                    color: Colours.palette.m3onSurfaceVariant
                }

                StyledListView {
                    id: list

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: Tokens.spacing.small
                    model: root.source?.updates ?? []

                    StyledScrollBar.vertical: StyledScrollBar {
                        flickable: list
                    }

                    delegate: RowLayout {
                        id: update

                        required property var modelData

                        width: list.width - Tokens.padding.medium
                        spacing: Tokens.spacing.small

                        StyledText {
                            Layout.fillWidth: true
                            text: update.modelData.name
                            elide: Text.ElideRight
                        }

                        StyledText {
                            visible: !!update.modelData.from
                            text: `${update.modelData.from} →`
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.mono.small
                        }

                        StyledText {
                            Layout.maximumWidth: list.width / 2
                            visible: !!update.modelData.to
                            text: update.modelData.to
                            color: Colours.palette.m3primary
                            font: Tokens.font.mono.small
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        RowLayout {
            visible: Updates.allCommands.length > 0
            spacing: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: [root.canUpdateSource ? root.source.modelData.note : "", Updates.separate.length ? Tr.tr("Without %1").arg(Updates.separate.map(s => s.updates.map(u => u.name).join(", ")).join(", ")) : ""].filter(t => t).join("\n")
                color: Colours.palette.m3onSurfaceVariant
                wrapMode: Text.WordWrap
            }

            TextButton {
                visible: root.canUpdateSource
                type: TextButton.Tonal
                disabled: Updates.updating
                text: Tr.tr("Update %1").arg(root.source?.modelData.name ?? "")
                onClicked: {
                    Updates.update([root.source.modelData.update]);
                    root.closed();
                }
            }

            IconTextButton {
                icon: "download"
                text: Tr.tr("Update all")
                disabled: Updates.updating
                onClicked: {
                    Updates.update(Updates.allCommands);
                    root.closed();
                }
            }
        }
    }
}
