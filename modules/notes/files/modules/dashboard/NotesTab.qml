pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.effects
import qs.services
import qs.utils

Item {
    id: root

    readonly property bool editing: title.focus || editor.focus

    function lineStart(position: int): int {
        return editor.text.slice(0, position).lastIndexOf("\n") + 1;
    }

    // Unlike remove() then insert(), this is a single step to undo. The cursor and the selection stay on the same text.
    function replace(start: int, end: int, text: string): void {
        const moved = p => p < end ? Math.min(p, start + text.length) : p + text.length - (end - start);
        const from = moved(editor.selectionStart);
        const to = moved(editor.selectionEnd);
        editor.select(start, end);
        editor.cursorSelection.text = text;
        editor.select(from, to);
    }

    // Turns "- " into a bullet and "[] " into a box, when typed at the start of a line.
    function startItem(): bool {
        const start = lineStart(editor.cursorPosition);
        const typed = editor.text.slice(start, editor.cursorPosition);
        if (!/^(-|(• )?\[ ?\])$/.test(typed))
            return false;
        replace(start, editor.cursorPosition, typed === "-" ? "• " : "☐ ");
        return true;
    }

    // Enter adds an item after the current one, or ends the list if the current one is empty.
    function continueItem(): bool {
        const start = lineStart(editor.cursorPosition);
        const line = editor.text.slice(start).split("\n")[0];
        if (!/^[•☐☑] /.test(line) || editor.cursorPosition < start + 2)
            return false;
        if (line.slice(2).trim())
            editor.insert(editor.cursorPosition, line[0] === "•" ? "\n• " : "\n☐ ");
        else
            editor.remove(start, start + line.length);
        return true;
    }

    // Adds a box to the current line or removes it. If the text isn't being edited, adds one at the end.
    function toggleBox(): void {
        if (!editor.focus) {
            editor.cursorPosition = editor.length;
            replace(editor.length, editor.length, editor.length > lineStart(editor.length) ? "\n☐ " : "☐ ");
            editor.forceActiveFocus();
            return;
        }
        const start = lineStart(editor.cursorPosition);
        const line = editor.text.slice(start);
        replace(start, /^[•☐☑] /.test(line) ? start + 2 : start, /^[☐☑] /.test(line) ? "" : "☐ ");
    }

    // Position of the box at the given point, or -1.
    function boxAt(x: real, y: real): int {
        const start = lineStart(editor.positionAt(x, y));
        const left = editor.positionToRectangle(start);
        const right = editor.positionToRectangle(start + 1);
        return /^[☐☑] /.test(editor.text.slice(start)) && x <= right.x && y >= left.y && y < left.y + left.height ? start : -1;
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
            color: Colours.palette.error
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
                        title.forceActiveFocus();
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
                                colorizationColor: Colours.palette.outlineVariant
                                brightness: 1
                            }
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: Tr.tr("No notes yet")
                            color: Colours.palette.outline
                        }
                    }
                }
            }

            StyledRect {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Tokens.rounding.large
                color: Colours.tPalette.surfaceContainer

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Tokens.padding.large
                    spacing: Tokens.spacing.small

                    RowLayout {
                        Layout.fillWidth: true

                        TextFieldBase {
                            id: title

                            Layout.fillWidth: true
                            clip: true
                            autoScroll: activeFocus // Otherwise a long title shows its end
                            text: Notes.currentTitle
                            font: Tokens.font.body.builders.large.weight(Font.Medium).build()

                            Keys.onEscapePressed: focus = false
                            onAccepted: editor.forceActiveFocus()
                            // Give the keyboard back when the launcher or the session menu takes over.
                            onActiveFocusChanged: {
                                if (!activeFocus && Window.active)
                                    focus = false;
                            }
                            onTextEdited: Notes.edit("title", text)

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: Notes.loaded && !title.text && !title.preeditText
                                text: Tr.tr("Title")
                                color: Colours.palette.onSurfaceVariant
                                font: title.font
                            }
                        }

                        IconButton {
                            type: IconButton.Text
                            disabled: !Notes.loaded
                            icon: "checklist"
                            onClicked: root.toggleBox()
                        }
                    }

                    StyledFlickable {
                        id: editorView

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        flickableDirection: Flickable.VerticalFlick

                        ScrollBar.vertical: StyledScrollBar {
                            flickable: editorView
                        }

                        TextArea.flickable: TextArea {
                            id: editor

                            implicitHeight: contentHeight // Not set by the template, and the view needs it to scroll
                            rightPadding: Tokens.padding.small // Room for the scroll bar
                            text: Notes.currentText
                            textFormat: TextEdit.PlainText
                            wrapMode: TextEdit.Wrap
                            color: Colours.palette.onSurface
                            selectionColor: Qt.alpha(Colours.palette.primary, 0.4)
                            selectedTextColor: color
                            font: Tokens.font.body.small
                            renderType: TextEdit.NativeRendering

                            Keys.onEscapePressed: focus = false
                            Keys.onPressed: event => {
                                if (selectedText)
                                    return;
                                // AltGr, needed for "]" on some layouts, turns the space into a non-breaking one.
                                if (event.text === " " || event.text === "\u00a0")
                                    event.accepted = root.startItem();
                                else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier))
                                    event.accepted = root.continueItem();
                            }
                            onActiveFocusChanged: {
                                if (!activeFocus && Window.active)
                                    focus = false;
                            }
                            onTextChanged: {
                                if (text !== Notes.currentText)
                                    Notes.edit("content", text);
                            }

                            StyledText {
                                visible: Notes.loaded && !editor.text && !editor.preeditText
                                text: Tr.tr("Write a note...")
                                color: Colours.palette.onSurfaceVariant
                            }

                            // Only takes clicks on boxes, so checking one doesn't start editing.
                            MouseArea {
                                property int box

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: containsMouse && root.boxAt(mouseX, mouseY) >= 0 ? Qt.PointingHandCursor : Qt.IBeamCursor
                                preventStealing: true // Or dragging from a box would switch tabs
                                onPressed: event => {
                                    box = root.boxAt(event.x, event.y);
                                    event.accepted = box >= 0;
                                }
                                onClicked: event => {
                                    if (root.boxAt(event.x, event.y) !== box)
                                        return;
                                    const checked = editor.text[box] === "☑";
                                    const scroll = editorView.contentY;
                                    root.replace(box, box + 1, checked ? "☐" : "☑");
                                    editorView.contentY = scroll; // Editing scrolls to the cursor, which may be far away
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    component NoteRow: StyledRect {
        id: row

        required property int index
        required property string title
        required property string content
        required property bool pinned
        property bool confirming

        width: ListView.view.width
        implicitHeight: rowLayout.implicitHeight + Tokens.padding.extraSmall * 2
        radius: Tokens.rounding.medium
        color: index === Notes.currentIndex ? Colours.palette.secondaryContainer : "transparent"

        StateLayer {
            onClicked: {
                Notes.currentIndex = row.index;
                editor.forceActiveFocus();
                editor.cursorPosition = editor.length;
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
                text: row.confirming ? Tr.tr("Delete?") : (row.title.trim() || row.content.trim()).split("\n")[0] || Tr.tr("Empty note")
                color: row.confirming ? Colours.palette.error : Colours.palette.onSurface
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
                inactiveOnColour: Colours.palette.error
                onClicked: Notes.remove(row.index)
            }

            // Cancel takes the place of delete, so a double click never deletes a note.
            IconButton {
                type: IconButton.Text
                icon: row.confirming ? "close" : "delete"
                onClicked: {
                    if (row.confirming || row.title.trim() || row.content.trim())
                        row.confirming = !row.confirming;
                    else
                        Notes.remove(row.index);
                }
            }
        }
    }
}
