pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services

Item {
    id: root

    readonly property alias editing: editor.focus

    implicitWidth: 840
    implicitHeight: 400

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.medium

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.large
            Layout.rightMargin: Tokens.padding.large
            visible: text
            text: Notes.error
            color: Colours.palette.m3error
            wrapMode: Text.Wrap
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            enabled: Notes.loaded
            spacing: Tokens.spacing.medium

            ColumnLayout {
                Layout.fillWidth: false
                Layout.preferredWidth: 240
                spacing: Tokens.spacing.medium

                IconTextButton {
                    Layout.fillWidth: true
                    disabled: !Notes.loaded
                    icon: "add"
                    text: Tr.tr("New note")
                    onClicked: {
                        Notes.add();
                        list.positionViewAtBeginning();
                        editor.forceActiveFocus();
                    }
                }

                StyledListView {
                    id: list

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: Tokens.spacing.extraSmall
                    model: Notes.notes
                    currentIndex: Notes.currentIndex

                    ScrollBar.vertical: StyledScrollBar {
                        flickable: list
                    }

                    delegate: NoteRow {}
                }
            }

            StyledRect {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Tokens.rounding.large
                color: Colours.tPalette.m3surfaceContainer

                StyledFlickable {
                    id: editorView

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.large
                    clip: true
                    flickableDirection: Flickable.VerticalFlick

                    ScrollBar.vertical: StyledScrollBar {
                        flickable: editorView
                    }

                    TextArea.flickable: TextArea {
                        id: editor

                        text: Notes.currentText
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.Wrap
                        color: Colours.palette.m3onSurface
                        selectionColor: Qt.alpha(Colours.palette.m3primary, 0.4)
                        selectedTextColor: color
                        font: Tokens.font.body.small
                        renderType: TextEdit.NativeRendering

                        onTextChanged: {
                            if (text !== Notes.currentText)
                                Notes.edit(text);
                        }

                        StyledText {
                            visible: Notes.loaded && !editor.text && !editor.preeditText
                            text: Tr.tr("Write a note...")
                            color: Colours.palette.m3onSurfaceVariant
                        }
                    }
                }
            }
        }
    }

    component NoteRow: StyledRect {
        id: row

        required property int index
        required property string content
        property bool confirming

        width: ListView.view.width
        implicitHeight: rowLayout.implicitHeight + Tokens.padding.extraSmall * 2
        radius: Tokens.rounding.medium
        color: index === Notes.currentIndex ? Colours.palette.m3secondaryContainer : "transparent"

        StateLayer {
            onClicked: {
                Notes.currentIndex = row.index;
                editor.forceActiveFocus();
            }
        }

        RowLayout {
            id: rowLayout

            anchors.fill: parent
            anchors.leftMargin: Tokens.padding.medium
            anchors.rightMargin: Tokens.padding.extraSmall
            spacing: 0

            StyledText {
                Layout.fillWidth: true
                text: row.confirming ? Tr.tr("Delete?") : row.content.trim().split("\n")[0] || Tr.tr("Empty note")
                color: row.confirming ? Colours.palette.m3error : Colours.palette.m3onSurface
                elide: Text.ElideRight
            }

            IconButton {
                visible: row.confirming
                type: IconButton.Text
                icon: "check"
                inactiveOnColour: Colours.palette.m3error
                onClicked: Notes.remove(row.index)
            }

            // Cancel takes the place of delete, so a double click never deletes a note.
            IconButton {
                type: IconButton.Text
                icon: row.confirming ? "close" : "delete"
                onClicked: {
                    if (row.confirming || row.content.trim())
                        row.confirming = !row.confirming;
                    else
                        Notes.remove(row.index);
                }
            }
        }
    }
}
