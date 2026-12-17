pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates
import QtTest
import Quickshell
import Quickshell.Io
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.filedialog
import qs.modules.dashboard
import qs.services
import qs.utils

// Runs in the real dashboard. check.sh gives it an empty home folder, so there are no notes at first.
ShellRoot {
    ScreenState {
        id: dashState

        modelData: Quickshell.screens[0]
        dashboard: true
    }

    FileDialog {
        id: dialog
    }

    FileView {
        id: file

        path: `${Paths.data}/notes.json`
        blockAllReads: true
        blockWrites: true
        printErrors: false
    }

    FloatingWindow {
        implicitWidth: 1100
        implicitHeight: 900

        Loader {
            id: dashboard

            active: false
            sourceComponent: Content {
                screenState: dashState
                facePicker: dialog
            }
        }

        Item {
            id: elsewhere
        }

        TestCase {
            id: test

            readonly property Content content: dashboard.item as Content
            readonly property int notesTab: content?.dashboardTabs.findIndex(t => t.iconName === "edit_note") ?? 0
            readonly property bool ready: dashboard.Window.window?.visible ?? false

            function find(item: Item, matches: var): Item {
                if (matches(item))
                    return item;
                for (const child of item.children) {
                    const found = find(child, matches);
                    if (found)
                        return found;
                }
                return null;
            }

            function tab(): NotesTab {
                return find(dashboard, i => i instanceof NotesTab) as NotesTab;
            }

            function editor(): TextArea {
                return find(tab(), i => i instanceof TextArea) as TextArea;
            }

            function title(): TextFieldBase {
                return find(tab(), i => i instanceof TextFieldBase) as TextFieldBase;
            }

            function row(index: int): Item {
                const list = find(tab(), i => i instanceof StyledListView) as StyledListView;
                return list.itemAtIndex(index);
            }

            function findText(item: Item, text: string): Item {
                return find(item, i => i.visible && i instanceof StyledText && i.text === text);
            }

            function button(item: Item, icon: string): Item {
                return find(item, i => i.visible && i instanceof IconButton && i.icon === icon);
            }

            // The buttons of a row depend on the mouse being over it.
            function clickInRow(index: int, icon: string): void {
                mouseMove(row(index), 20, 10);
                tryVerify(() => button(row(index), icon));
                wait(100); // the layout updates on the next frame
                mouseClick(button(row(index), icon));
                wait(100);
            }

            function clickNew(): void {
                mouseClick(find(tab(), i => i instanceof IconTextButton));
            }

            function clickBox(line: int): void {
                const start = editor().text.split("\n").slice(0, line).join("\n").length + (line ? 1 : 0);
                const box = editor().positionToRectangle(start);
                mouseClick(editor(), box.x + 3, box.y + box.height / 2);
            }

            function type(text: string): void {
                for (const c of text)
                    c === "\n" ? keyClick(Qt.Key_Return) : keyClick(c);
            }

            function undo(): void {
                keyClick(Qt.Key_Z, Qt.ControlModifier);
            }

            function setNotes(...notes): void {
                Notes.notes.clear();
                for (const [title, content, pinned] of notes)
                    Notes.notes.append({
                        title,
                        content,
                        pinned: pinned ?? false
                    });
                Notes.currentIndex = 0;
                wait(100); // the list creates its rows on the next frame
            }

            function titles(): string {
                return Array.from({
                    length: Notes.notes.count
                }, (_, i) => Notes.notes.get(i).title).join();
            }

            function readFile(): string {
                file.reload();
                return file.text();
            }

            // A second service, which loads the file as when the shell starts.
            function load(text: string): var {
                file.setText(text);
                const service = Qt.createComponent("services/Notes.qml").createObject(test);
                tryVerify(() => service.loaded || service.error);
                return service;
            }

            function check(actual: var, expected: var): void {
                if (actual !== expected)
                    throw new Error(`got ${JSON.stringify(actual)}, expected ${JSON.stringify(expected)}`);
            }

            // QtTest's own runner prints nothing outside qmltestrunner, which can't load caelestia.
            function run(): void {
                let failed = 0;
                Weather.ipApiBlockedUntil = Infinity; // no request
                dashboard.Window.window.requestActivate(); // the notes only give up the focus in an active window
                tryVerify(() => dashboard.Window.active);
                for (const name in test) {
                    if (!name.startsWith("test_"))
                        continue;
                    try {
                        init();
                        test[name]();
                        console.info("PASS", name);
                    } catch (error) {
                        failed++;
                        console.error("FAIL", name, error.message, error.stack);
                    }
                    dashboard.active = false;
                }
                Qt.exit(failed ? 1 : 0);
            }

            function init(): void {
                setNotes();
                dashboard.active = true;
                dashState.dashboardTab = notesTab;
                tryVerify(() => tab()?.width > 0);
                wait(1000); // opening animations
            }

            function test_first_note(): void {
                check(Notes.loaded, true); // without a file
                check(!!findText(tab(), "No notes yet"), true);
                mouseClick(editor());
                type("a");
                check(Notes.notes.count, 1);
                check(Notes.currentText, "a");
                tryVerify(() => !findText(tab(), "No notes yet"));
            }

            function test_lists(): void {
                mouseClick(editor());
                type("- a\nb\n\n");
                check(editor().text, "• a\n• b\n");
                type("[] c\nd\n\n[ ] e");
                check(editor().text, "• a\n• b\n☐ c\n☐ d\n☐ e");
                setNotes(["", ""]);
                type("- [] a");
                check(editor().text, "☐ a");
                setNotes(["", ""]);
                type("a - [] b\nc"); // only at the start of a line
                check(editor().text, "a - [] b\nc");
            }

            // AltGr, needed for "]" on some layouts, turns the space into a non-breaking one.
            function test_non_breaking_space(): void {
                mouseClick(editor());
                type("[]\u00a0a");
                check(editor().text, "☐ a");
            }

            function test_continue_item(): void {
                setNotes(["", "☑ ab"]);
                mouseClick(editor(), 300, 5);
                editor().cursorPosition = 3;
                type("\n");
                check(editor().text, "☑ a\n☐ b");
                editor().cursorPosition = 0;
                type("\n"); // before the box, so a plain new line
                check(editor().text, "\n☑ a\n☐ b");
                editor().cursorPosition = editor().length;
                keyClick(Qt.Key_Return, Qt.ShiftModifier);
                check(/^\n☑ a\n☐ b[\n\u2028]$/.test(editor().text), true);
            }

            function test_click_box(): void {
                setNotes(["", "a\n☐ b"]);
                clickBox(1);
                check(Notes.currentText, "a\n☑ b");
                check(content.editingNote, false);
                clickBox(1);
                check(Notes.currentText, "a\n☐ b");
                clickBox(0); // no box on this line
                check(Notes.currentText, "a\n☐ b");
                check(content.editingNote, true);
            }

            function test_click_box_keeps_cursor(): void {
                setNotes(["", `☐ a${"\nb".repeat(100)}`]);
                const view = editor().parent.parent as Flickable;
                mouseClick(editor(), 300, 5);
                for (const position of [0, 1, 3, editor().length]) {
                    editor().cursorPosition = position;
                    view.contentY = 0;
                    clickBox(0);
                    check(editor().cursorPosition, position);
                    check(view.contentY, 0);
                }
            }

            function test_click_box_keeps_selection(): void {
                setNotes(["", "☐ a\nbcd"]);
                mouseClick(editor(), 300, 5);
                editor().select(4, 6);
                clickBox(0);
                check(editor().text, "☑ a\nbcd");
                check(editor().selectedText, "bc");
            }

            function test_undo(): void {
                setNotes(["", "☐ a"]);
                mouseClick(editor(), 300, 5);
                clickBox(0);
                check(editor().text, "☑ a");
                undo();
                check(editor().text, "☐ a");
                setNotes(["", ""]);
                type("- ");
                check(editor().text, "• ");
                undo();
                check(editor().text, "-");
                setNotes(["", "• a"]);
                mouseClick(button(tab(), "checklist"));
                check(editor().text, "☐ a");
                undo();
                check(editor().text, "• a");
                keyClick(Qt.Key_Escape);
                mouseClick(button(tab(), "checklist")); // on a new line
                check(editor().text, "• a\n☐ ");
                undo();
                check(editor().text, "• a");
            }

            function test_box_button(): void {
                const toggle = () => mouseClick(button(tab(), "checklist"));
                setNotes(["", "a"]);
                toggle(); // on a new line, as the text isn't being edited
                check(editor().text, "a\n☐ ");
                type("b");
                check(editor().text, "a\n☐ b");
                toggle();
                check(editor().text, "a\nb");
                setNotes(["", "• abc"]);
                editor().cursorPosition = 3;
                toggle();
                check(editor().text, "☐ abc");
                check(editor().cursorPosition, 3);
                toggle();
                check(editor().text, "abc");
                check(editor().cursorPosition, 1);
            }

            function test_new_note(): void {
                setNotes(["pinned", "", true], ["a", ""]);
                clickNew();
                check(title().activeFocus, true);
                type("b\nc");
                check(titles(), "pinned,b,a");
                check(Notes.currentText, "c");
                clickNew();
                clickNew(); // reuses the empty note
                check(titles(), "pinned,,b,a");
            }

            function test_list(): void {
                setNotes(["a", "b"], ["", "\nc\nd"], ["", ""]);
                for (const [index, text] of [[0, "a"], [1, "c"], [2, "Empty note"]])
                    check(!!findText(row(index), text), true);
                mouseClick(row(1), 20, 10);
                check(title().text, "");
                check(editor().text, "\nc\nd");
                check(editor().activeFocus, true);
                type("e");
                check(Notes.notes.get(1).content, "\nc\nde");
                check(Notes.notes.get(0).content, "b");
            }

            function test_pin(): void {
                setNotes(["a", ""], ["b", ""], ["c", ""]);
                Notes.currentIndex = 1;
                const steps = [[2, "c,a,b"], [1, "a,c,b"], [0, "c,a,b"], [0, "c,a,b"]];
                for (const [index, expected] of steps) {
                    clickInRow(index, "keep");
                    check(titles(), expected);
                    check(Notes.currentTitle, "b"); // still the same note
                }
                clickInRow(2, "keep");
                check(titles(), "b,c,a");
                check(Notes.currentTitle, "b");
            }

            function test_delete(): void {
                setNotes(["a", ""], ["b", ""], ["", ""], ["c", ""]);
                Notes.currentIndex = 1;
                clickInRow(2, "delete"); // empty, so no confirmation
                check(titles(), "a,b,c");
                clickInRow(0, "delete");
                check(!!findText(row(0), "Delete?"), true);
                clickInRow(0, "close");
                check(titles(), "a,b,c");
                clickInRow(0, "delete");
                clickInRow(0, "check");
                check(titles(), "b,c");
                check(Notes.currentTitle, "b");
                Notes.currentIndex = 1;
                clickInRow(1, "delete");
                clickInRow(1, "check");
                check(Notes.currentTitle, "b");
            }

            // While this is true, the notes have the keyboard.
            function test_editing(): void {
                setNotes(["a", "b"]);
                check(content.editingNote, false);
                for (const field of [title(), editor()]) {
                    mouseClick(field, 100, 5);
                    check(content.editingNote, true);
                    keyClick(Qt.Key_Escape);
                    check(content.editingNote, false);
                    mouseClick(field, 100, 5);
                    elsewhere.forceActiveFocus(); // like the launcher
                    check(content.editingNote, false);
                }
                mouseClick(editor(), 100, 5);
                dashState.dashboardTab = 0;
                tryVerify(() => !content.editingNote);
            }

            function test_save(): void {
                mouseClick(editor());
                // Without a pause, which must not delay the save.
                for (let i = 0; i < 15; i++) {
                    type("a");
                    wait(100);
                }
                check(JSON.parse(readFile())[0].content.startsWith("aaaaa"), true);
                setNotes(["a", "b", true], ["c", "d"]);
                Notes.edit("title", "e");
                wait(1500);
                check(JSON.stringify(JSON.parse(readFile())), JSON.stringify([
                    {
                        title: "e",
                        content: "b",
                        pinned: true
                    },
                    {
                        title: "c",
                        content: "d",
                        pinned: false
                    }
                ]));
            }

            function test_load(): void {
                // The first one is from before titles and pins existed.
                const service = load(`[{"content": "a"}, {"title": "b", "content": "", "pinned": true}]`);
                check(service.error, "");
                check(service.notes.count, 2);
                check(service.notes.get(0).title, "b");
                check(service.notes.get(1).title, "");
                check(service.notes.get(1).content, "a");
            }

            // The tab is then read-only, so the file is never overwritten.
            function test_unreadable_file(): void {
                for (const text of ["{", `{"content": "a"}`, `[{"title": "a"}]`]) {
                    const service = load(text);
                    check(service.loaded, false);
                    check(service.error.startsWith("Unable to read"), true);
                }
                Notes.error = "Unable to read";
                Notes.loaded = false;
                wait(100);
                check(!!findText(tab(), "Unable to read"), true);
                const button = find(tab(), i => i instanceof IconButton && i.icon === "checklist");
                for (const item of [find(tab(), i => i instanceof IconTextButton), button, title(), editor()]) {
                    mouseClick(item);
                    type("a");
                }
                check(Notes.notes.count, 0);
                Notes.error = "";
                Notes.loaded = true;
            }

            when: false
            onReadyChanged: Qt.callLater(run)
        }
    }
}
