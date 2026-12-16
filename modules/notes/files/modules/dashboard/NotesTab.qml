pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.effects
import qs.services
import qs.utils

Item {
    id: root

    readonly property alias editing: editor.focus

    // Puts the cursor near the given point of the rendered note, without making the text jump.
    // The position is only approximate, as Markdown doesn't have the same height once rendered.
    function edit(x: real, y: real): void {
        const progress = y / Math.max(1, preview.implicitHeight);
        const viewY = y - previewView.contentY;
        editor.forceActiveFocus();
        editor.cursorPosition = editor.positionAt(x, progress * editor.contentHeight);
        editorView.contentY = CUtils.clamp(editor.cursorRectangle.y - viewY, 0, Math.max(0, editorView.contentHeight - editorView.height));
    }

    function render(): void {
        const progress = editorView.contentY / Math.max(1, editor.contentHeight);
        editor.focus = false;
        previewView.contentY = CUtils.clamp(progress * preview.implicitHeight, 0, Math.max(0, preview.implicitHeight - previewView.height));
    }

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
                        list.positionViewAtIndex(Notes.currentIndex, ListView.Contain);
                        root.edit(0, 0);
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

                    // Same look as the empty state of the notifications panel
                    ColumnLayout {
                        anchors.centerIn: parent
                        visible: Notes.loaded && list.count === 0
                        spacing: Tokens.spacing.large

                        Image {
                            Layout.alignment: Qt.AlignHCenter
                            asynchronous: true
                            source: Paths.absolutePath(Config.paths.noNotifsPic)
                            fillMode: Image.PreserveAspectFit
                            sourceSize.width: list.width * 0.8 * ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1)
                            Layout.preferredWidth: list.width * 0.8
                            Layout.preferredHeight: Layout.preferredWidth * implicitHeight / Math.max(1, implicitWidth)

                            layer.enabled: true
                            layer.effect: Colouriser {
                                colorizationColor: Colours.palette.m3outlineVariant
                                brightness: 1
                            }
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: Tr.tr("No notes yet")
                            color: Colours.palette.m3outline
                        }
                    }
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
                    anchors.rightMargin: modeButton.width + Tokens.padding.small * 2
                    opacity: previewView.visible ? 0 : 1 // An item that isn't visible can't take the focus
                    clip: true
                    flickableDirection: Flickable.VerticalFlick

                    ScrollBar.vertical: StyledScrollBar {
                        flickable: editorView
                    }

                    TextArea.flickable: TextArea {
                        id: editor

                        implicitHeight: contentHeight // Not set by the template, and the view needs it to scroll
                        text: Notes.currentText
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.Wrap
                        color: Colours.palette.m3onSurface
                        selectionColor: Qt.alpha(Colours.palette.m3primary, 0.4)
                        selectedTextColor: color
                        font: Tokens.font.body.small
                        renderType: TextEdit.NativeRendering

                        Keys.onEscapePressed: root.render()
                        // Give the keyboard back when the launcher or the session menu takes over.
                        onActiveFocusChanged: {
                            if (!activeFocus && Window.active)
                                focus = false;
                        }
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

                StyledFlickable {
                    id: previewView

                    anchors.fill: editorView
                    visible: !editor.focus && Notes.currentText.trim()
                    clip: true
                    flickableDirection: Flickable.VerticalFlick
                    contentHeight: preview.implicitHeight

                    ScrollBar.vertical: StyledScrollBar {
                        flickable: previewView
                    }

                    MouseArea {
                        width: previewView.width
                        height: Math.max(previewView.height, preview.implicitHeight)
                        cursorShape: preview.hoveredLink ? Qt.PointingHandCursor : Qt.IBeamCursor
                        onClicked: event => root.edit(event.x, event.y)

                        StyledText {
                            id: preview

                            width: parent.width
                            // A zero-width space after "<" keeps text like "<user>" from being hidden as an HTML tag.
                            // Markdown joins lines unless they end with two spaces.
                            text: previewView.visible ? Notes.currentText.replace(/<(?!https?:)/g, "<\u200b").replace(/\n/g, "  \n") : ""
                            textFormat: Text.MarkdownText
                            wrapMode: Text.Wrap
                            onLinkActivated: link => Qt.openUrlExternally(link)
                        }
                    }
                }

                IconButton {
                    id: modeButton

                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: Tokens.padding.small
                    visible: Notes.currentText.trim()
                    type: IconButton.Text
                    icon: editor.focus ? "visibility" : "edit"
                    onClicked: {
                        if (editor.focus)
                            root.render();
                        else
                            root.edit(previewView.width, previewView.contentY + previewView.height);
                    }
                }
            }
        }
    }

    component NoteRow: StyledRect {
        id: row

        required property int index
        required property string content
        required property bool pinned
        property bool confirming

        width: ListView.view.width
        implicitHeight: rowLayout.implicitHeight + Tokens.padding.extraSmall * 2
        radius: Tokens.rounding.medium
        color: index === Notes.currentIndex ? Colours.palette.m3secondaryContainer : "transparent"

        StateLayer {
            onClicked: {
                Notes.currentIndex = row.index;
                editor.focus = false;
                previewView.contentY = 0;
            }
        }

        HoverHandler {
            id: hover
        }

        RowLayout {
            id: rowLayout

            anchors.fill: parent
            anchors.leftMargin: Tokens.padding.medium
            anchors.rightMargin: Tokens.padding.extraSmall
            spacing: 0

            StyledText {
                Layout.fillWidth: true
                text: row.confirming ? Tr.tr("Delete?") : row.content.trim().split("\n")[0].replace(/^(#+|>|[-*+]( \[[ x]\])?) /, "") || Tr.tr("Empty note")
                color: row.confirming ? Colours.palette.m3error : Colours.palette.m3onSurface
                elide: Text.ElideRight
            }

            IconButton {
                visible: !row.confirming && (row.pinned || hover.hovered)
                type: IconButton.Text
                icon: "keep"
                isToggle: true
                checked: row.pinned
                onClicked: Notes.togglePin(row.index)
            }

            IconButton {
                visible: row.confirming
                type: IconButton.Text
                icon: "check"
                inactiveOnColour: Colours.palette.m3error
                onClicked: {
                    if (row.index === Notes.currentIndex)
                        previewView.contentY = 0;
                    Notes.remove(row.index);
                }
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
