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
    readonly property string currentText: currentIndex < notes.count ? notes.get(currentIndex).content : ""

    property bool loaded
    property string error

    function add(): void {
        if (notes.count === 0 || notes.get(0).content) {
            notes.insert(0, {
                content: ""
            });
            saveTimer.start();
        }
        currentIndex = 0;
    }

    function edit(text: string): void {
        if (notes.count === 0)
            add();
        notes.setProperty(currentIndex, "content", text);
        saveTimer.start();
    }

    function remove(index: int): void {
        notes.remove(index);
        if (index < currentIndex || currentIndex === notes.count)
            currentIndex = Math.max(0, currentIndex - 1);
        saveTimer.start();
    }

    function save(): void {
        const data = [];
        for (let i = 0; i < notes.count; i++)
            data.push(notes.get(i).content);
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
                const data = JSON.parse(text());
                if (!Array.isArray(data) || data.some(n => typeof n !== "string"))
                    throw new Error("not a list of strings");
                for (const content of data)
                    notes.append({
                        content
                    });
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
