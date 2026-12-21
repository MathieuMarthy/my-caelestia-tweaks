pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia.I18n
import Caelestia.Models
import Caelestia.Services
import qs.services
import qs.utils

// Counts the time spent in the active window. Shared by all screens, and started by shell.qml.
Singleton {
    id: root

    property string window: Hypr.activeToplevel?.lastIpcObject.class ?? ""
    property bool screenOff: Hypr.focusedMonitor?.lastIpcObject.dpmsStatus === false
    readonly property string app: SessionManager.locked || screenOff ? "" : window

    // The app being counted, and since when
    property string counted
    property real since

    readonly property string folder: `${Paths.data}/screentime`
    property list<string> monthKeys: [dayKey(new Date()).slice(0, 7)]
    readonly property string firstDay: [].concat(...months.instances.map(m => Object.keys((m as Month).days))).sort()[0] ?? ""
    readonly property string error: months.instances.map(m => (m as Month).error).find(e => e) ?? ""

    property int countInterval: 60000
    property int saveInterval: 300000

    function dayKey(date: date): string {
        return Qt.formatDate(date, "yyyy-MM-dd");
    }

    // Milliseconds per app
    function day(key: string): var {
        return month(key.slice(0, 7))?.days[key] ?? {};
    }

    function month(key: string): Month {
        return months.instances.find(m => (m as Month).modelData === key) as Month;
    }

    function addMonth(key: string): void {
        if (!monthKeys.includes(key))
            monthKeys = [...monthKeys, key];
    }

    function add(app: string, time: real, date: date): void {
        const key = dayKey(date);
        addMonth(key.slice(0, 7));
        month(key.slice(0, 7)).add(key, app, time);
        saveTimer.start();
    }

    // Counts the time since the last call.
    function update(): void {
        const now = Date.now();
        const time = now - since;
        // It is called every minute, so a longer time means that the computer was asleep or that its clock changed.
        if (counted && time > 0 && time < countInterval * 1.5)
            add(counted, time, new Date(since));
        since = now;
        counted = app;
    }

    function save(): void {
        for (const m of months.instances)
            (m as Month).save();
    }

    onAppChanged: update()
    Component.onCompleted: update()

    Timer {
        interval: root.countInterval
        running: root.window && !SessionManager.locked
        repeat: true
        onTriggered: {
            root.update();
            Hyprland.refreshMonitors(); // Hyprland doesn't tell when it turns the screen off
        }
    }

    // shortcut: Quickshell runs no hook when it stops, so up to 5 minutes can be lost.
    // Save more often if that becomes a problem. Started with start(), not restart(), or it would never end.
    Timer {
        id: saveTimer

        interval: root.saveInterval
        onTriggered: root.save()
    }

    Connections {
        function onLockedChanged(): void {
            if (SessionManager.locked) {
                root.update();
                root.save();
            }
        }

        function onAboutToSleep(): void {
            root.update();
            root.save();
        }

        target: SessionManager
    }

    FileSystemModel {
        path: root.folder
        nameFilters: ["????-??.json"]
        watchChanges: false
        onEntriesChanged: entries.forEach(e => root.addMonth(e.baseName))
    }

    Variants {
        id: months

        model: root.monthKeys

        Month {}
    }

    component Month: FileView {
        id: file

        required property string modelData
        property var days: ({})
        property bool ready // Until then, nothing is saved, so a file that can't be read is never overwritten.
        property bool changed
        property string error

        function add(day: string, app: string, time: real): void {
            const apps = days[day] ?? {};
            apps[app] = (apps[app] ?? 0) + time;
            days[day] = apps;
            daysChanged();
            changed = true;
        }

        function save(): void {
            if (!ready || !changed)
                return;
            const data = {};
            for (const day in days) {
                data[day] = {};
                for (const app in days[day])
                    data[day][app] = Math.round(days[day][app] / 1000);
            }
            changed = false;
            setText(JSON.stringify(data));
        }

        function fail(reason: string): void {
            console.warn(`Unable to load the screen time: ${reason}`);
            error = Tr.tr("Unable to read %1. Fix or move the file, then restart the shell.").arg(Paths.shortenHome(path));
        }

        printErrors: false
        path: `${root.folder}/${modelData}.json`
        onLoaded: {
            if (ready)
                return;
            try {
                const data = JSON.parse(text());
                const times = [];
                for (const day in data)
                    for (const app in data[day])
                        times.push([day, app, data[day][app]]);
                if (!data || data.constructor !== Object || times.some(([day, , seconds]) => !day.startsWith(modelData) || !(seconds >= 0)))
                    throw new Error("not a list of days");
                // Added to what was counted while the file was loading. Not with add(), which updates the page each time.
                for (const [day, app, seconds] of times) {
                    const apps = days[day] ?? {};
                    apps[app] = (apps[app] ?? 0) + seconds * 1000;
                    days[day] = apps;
                }
                daysChanged();
                ready = true;
            } catch (e) {
                fail(e);
            }
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound)
                ready = true;
            else
                fail(FileViewError.toString(err));
        }
        onSaved: error = ""
        onSaveFailed: err => {
            changed = true;
            console.warn(`Unable to save the screen time: ${FileViewError.toString(err)}`);
            error = Tr.tr("Unable to save to %1. The last hours will be lost when the shell stops.").arg(Paths.shortenHome(path));
        }
    }
}
