pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n
import qs.utils

// Shared by all screens, and outlives the tab, which is unloaded as soon as the dashboard closes.
Singleton {
    id: root

    readonly property alias notes: notes
    property int currentIndex
    readonly property string currentTitle: currentIndex < notes.count ? notes.get(currentIndex).title : ""
    readonly property string currentText: currentIndex < notes.count ? notes.get(currentIndex).content : ""

    property bool loaded
    property string error

    // Pinned notes always come first.
    function firstUnpinned(): int {
        let i = 0;
        while (i < notes.count && notes.get(i).pinned)
            i++;
        return i;
    }

    function add(): void {
        const index = firstUnpinned();
        if (index === notes.count || notes.get(index).title || notes.get(index).content) {
            notes.insert(index, {
                title: "",
                content: "",
                pinned: false
            });
            saveTimer.start();
        }
        currentIndex = index;
    }

    // field: "title" or "content"
    function edit(field: string, text: string): void {
        if (notes.count === 0)
            add();
        notes.setProperty(currentIndex, field, text);
        saveTimer.start();
    }

    function togglePin(index: int): void {
        const pinned = !notes.get(index).pinned;
        const to = pinned ? 0 : firstUnpinned() - 1;
        notes.setProperty(index, "pinned", pinned);
        notes.move(index, to, 1);
        if (currentIndex === index)
            currentIndex = to;
        else if (index < currentIndex && currentIndex <= to)
            currentIndex--;
        else if (to <= currentIndex && currentIndex < index)
            currentIndex++;
        saveTimer.start();
    }

    function remove(index: int): void {
        // Moved to the end first, or the editor would briefly load another note and lose the cursor.
        const last = notes.count - 1;
        notes.move(index, last, 1);
        if (index < currentIndex || currentIndex === last)
            currentIndex = Math.max(0, currentIndex - 1);
        notes.remove(last);
        saveTimer.start();
    }

    function save(): void {
        const data = [];
        for (let i = 0; i < notes.count; i++) {
            const note = notes.get(i);
            data.push({
                title: note.title,
                content: note.content,
                pinned: note.pinned
            });
        }
        storage.setText(JSON.stringify(data, null, 4));
    }

    ListModel {
        id: notes
    }

    // shortcut: Quickshell runs no hook when it stops, so the last second of typing can be lost.
    // Save on every edit if that becomes a problem. Started with start(), not restart(), or typing
    // without a pause would never be saved.
    Timer {
        id: saveTimer

        interval: 1000
        onTriggered: root.save()
    }

    FileView {
        id: storage

        // Without `loaded`, the tab is read-only, so a file that can't be read is never overwritten.
        function fail(reason: string): void {
            console.warn(`Unable to load notes: ${reason}`);
            root.error = Tr.tr("Unable to read %1. Fix or move the file, then restart the shell.").arg(Paths.shortenHome(path));
        }

        printErrors: false
        path: `${Paths.data}/notes.json`
        onLoaded: {
            try {
                // Notes saved before titles existed don't have one.
                const data = JSON.parse(text()).map(n => ({
                            title: n.title ?? "",
                            content: n.content,
                            pinned: n.pinned === true
                        }));
                if (data.some(n => typeof n.title !== "string" || typeof n.content !== "string"))
                    throw new Error("not a list of notes");
                // Not sort(), which isn't stable here.
                for (const note of [...data.filter(n => n.pinned), ...data.filter(n => !n.pinned)])
                    notes.append(note);
                root.loaded = true;
            } catch (e) {
                fail(e);
            }
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound)
                root.loaded = true;
            else
                fail(FileViewError.toString(err));
        }
        onSaved: root.error = ""
        onSaveFailed: err => {
            console.warn(`Unable to save notes: ${FileViewError.toString(err)}`);
            root.error = Tr.tr("Unable to save to %1. Your last changes will be lost when the shell stops.").arg(Paths.shortenHome(path));
        }
    }
}
