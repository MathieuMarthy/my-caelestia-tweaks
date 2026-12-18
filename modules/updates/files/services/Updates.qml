pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.utils

// Runs the check of each source of updates.json regularly, and their update commands in a hidden terminal.
Singleton {
    id: root

    property var config: ({
            sources: []
        })
    property string configText
    property bool customised // the user has their own updates.json

    readonly property list<var> sources: variants.instances.filter(s => s.available)
    readonly property list<var> main: sources.filter(s => !s.modelData.separate) // updated together
    readonly property list<var> separate: sources.filter(s => s.modelData.separate && s.updates.length)
    readonly property list<var> listed: sources.filter(s => !s.modelData.separate || s.error)
    readonly property int count: main.reduce((sum, s) => sum + s.updates.length, 0)
    // The command that updates everything can be another one, shared by several sources, such as caelestia update.
    readonly property list<string> allCommands: [...new Set(main.filter(s => s.updates.length).map(s => s.modelData.updateAll || s.modelData.update).filter(c => c))]
    readonly property bool hasUpdates: count > 0 || separate.length > 0
    readonly property bool shown: hasUpdates || updating || failed

    readonly property bool checking: variants.instances.filter(s => s.running).length > 0
    property bool checkAgain
    property bool retried
    property bool checked // since the shell started
    property date lastCheck: saved.date ? new Date(saved.date) : new Date(NaN)
    // The result of the last check, shown until the first one ends when the shell starts.
    readonly property var saved: {
        try {
            return JSON.parse(savedFile.text());
        } catch (e) {
            return {};
        }
    }
    readonly property alias timer: timer

    // What assets/updates/run.py says of the update in progress. It is read from a file, so it outlives the shell.
    readonly property string runDir: `${Quickshell.env("XDG_RUNTIME_DIR")}/caelestia-updates`
    property var run: ({})
    property string runText
    property int sameReads // since it last changed
    readonly property bool updating: run.status === "running"
    readonly property bool failed: run.status === "failed"
    // Why the user should look at the terminal, if they should.
    readonly property string attention: failed ? "failed" : updating && run.waiting ? "waiting" : ""
    readonly property bool terminalShown: Hypr.focusedSpecialWorkspace?.name === "special:updates"
    // The request for the password, until it is answered.
    property string answered
    readonly property string ask: updating && run.ask !== answered ? run.ask ?? "" : ""

    // Replaced by the tests.
    property list<string> terminal: GlobalConfig.general.apps.terminal
    property bool onBattery: UPower.onBattery
    property bool hasPasswordWindow: true // it needs Wayland
    property string notifier: "notify-send"
    readonly property list<string> notifyCommand: [notifier, "-a", "caelestia-shell", "-i", "system-software-update"]
    property var dispatch: request => Hypr.dispatch(request)

    function check(): void {
        // FileView doesn't see a file created after it looked for it.
        userConfig.reload();
        if (checking) {
            checkAgain = true;
            return;
        }
        for (const source of variants.instances)
            source.running = true;
    }

    function update(commands: list<string>): void {
        if (updating)
            return;
        runFile.reload();
        runText = runFile.text();
        sameReads = 0;
        run = {
            status: "running"
        };
        const command = [...terminal, "python3", `${Quickshell.shellDir}/assets/updates/run.py`, runDir, ...commands];
        const quoted = command.map(a => `'${a.replace(/'/g, "'\\''")}'`).join(" ");
        dispatch(`hl.dsp.exec_cmd(${Hypr.luaString(quoted)}, { workspace = "special:updates silent" })`);
    }

    function toggleTerminal(): void {
        dispatch('hl.dsp.workspace.toggle_special("updates")');
    }

    function readRun(): void {
        runFile.reload();
        const text = runFile.text();
        if (text === runText) {
            // It changes several times per second, unless the terminal was killed or didn't start.
            if (updating && ++sameReads > (run.pid ? 20 : 100)) {
                run = {};
                Toaster.toast(Tr.tr("Update interrupted"), Tr.tr("Its terminal doesn't answer"), "error", Toast.Error);
                check();
            }
            return;
        }
        const before = run;
        runText = text;
        sameReads = 0;
        run = JSON.parse(text);
        if (before.status !== "running" || updating)
            return;
        check();
        if (run.status === "done")
            Quickshell.execDetached([...notifyCommand, Tr.tr("Updates installed"), reviewText()]);
    }

    function reviewText(): string {
        return run.review.length ? Tr.tr("Configuration files to review:\n%1").arg(run.review.join("\n")) : "";
    }

    // The terminal would cover what the user is doing, so a notification offers to show it.
    function callUser(): void {
        if (notice.running) {
            notice.signal(2); // closes the notification, then this runs again
            return;
        }
        if (attention && attention !== notice.about && !terminalShown) {
            const text = failed ? [Tr.tr("Update failed"), [...run.failed, reviewText()].filter(t => t).join("\n")] : [Tr.tr("The update needs your answer"), run.label];
            // Without -t, which would also end notify-send, and the button with it.
            notice.command = [...notifyCommand, "-A", `show=${Tr.tr("Show terminal")}`, "--", ...text];
            notice.running = true;
        }
        notice.about = attention;
    }

    // An update started before the shell was restarted, which may have ended in the meantime.
    function resume(): void {
        if (updating || !runFile.text())
            return;
        if (Date.now() / 1000 - JSON.parse(runFile.text()).time < 60)
            run = {
                status: "running"
            };
        readRun();
    }

    // An empty password cancels.
    function answer(password: string): void {
        answered = run.ask;
        passwordWriter.password = password;
        passwordWriter.stdinEnabled = true;
        passwordWriter.running = true;
    }

    function canUpdate(source: var): bool {
        return !source.modelData.needsCharger || !onBattery;
    }

    function checkedText(now: date): string {
        if (checking)
            return Tr.tr("Checking...");
        const mins = Math.floor((now.getTime() - lastCheck.getTime()) / 60000);
        if (mins < 1)
            return Tr.tr("Just now");
        return mins < 60 ? Tr.tr("%1 min ago").arg(mins) : Tr.tr("%1 h ago").arg(Math.floor(mins / 60));
    }

    function load(text: string, custom: bool): void {
        if (text === configText)
            return;
        configText = text;
        try {
            const parsed = JSON.parse(text);
            if (!parsed.sources.every(s => s.name && s.check))
                throw new Error(Tr.tr("each source needs a name and a check"));
            customised = custom;
            config = parsed;
        } catch (e) {
            Toaster.toast(Tr.tr("Unable to read updates.json"), e.message, "error", Toast.Error);
            return;
        }
        // The timer makes the first check, unless there was no readable config by then.
        if (!timer.running || checking || checked)
            Qt.callLater(check);
    }

    // One update per line: "name old -> new", "name<tab>version" or any text. Or the JSON of fwupdmgr.
    function parse(text: string): var {
        if (text.startsWith("{")) {
            const reply = JSON.parse(text);
            if (reply.Error)
                throw new Error(reply.Error.Message);
            return reply.Devices.map(d => ({
                        name: d.Name === "System Firmware" ? "BIOS" : d.Name,
                        from: d.Version,
                        to: d.Releases[0].Version
                    }));
        }
        return text.split("\n").filter(l => l.trim() && !l.endsWith("[ignored]")).map(line => {
            const [name, version] = line.split("\t");
            const versions = line.match(/^(.+?)\s+(\S+) -> (\S+)$/);
            return {
                name: versions?.[1] ?? name,
                from: versions?.[2] ?? "",
                to: versions?.[3] ?? version ?? ""
            };
        });
    }

    onAttentionChanged: callUser()
    onCheckingChanged: {
        if (checking)
            return;
        checked = true;
        lastCheck = new Date();
        savedFile.setText(JSON.stringify({
            date: lastCheck,
            sources: sources.reduce((all, s) => Object.assign(all, {
                    [s.modelData.name]: {
                        updates: s.updates,
                        error: s.error
                    }
                }), {})
        }));
        // Tries again soon, but only once, for a check made before the network is up.
        const failed = sources.some(s => s.error);
        timer.interval = (failed && !retried ? 5 : Math.max(5, Number(config.interval) || 120)) * 60000;
        retried = failed;
        timer.restart();
        if (checkAgain) {
            checkAgain = false;
            Qt.callLater(check);
        }
    }

    Timer {
        id: timer

        interval: 30000
        running: true
        onTriggered: root.check()
    }

    Timer {
        interval: 300
        running: root.updating || root.failed
        repeat: true
        onTriggered: root.readRun()
    }

    // Neither Hyprland's data nor the notifications are ready at once.
    Timer {
        interval: 3000
        running: true
        onTriggered: root.resume()
    }

    LazyLoader {
        active: root.hasPasswordWindow && root.ask !== ""
        source: Qt.resolvedUrl("../modules/bar/popouts/UpdatesPasswordWindow.qml")
    }

    Process {
        id: notice

        property string about

        onExited: {
            if (clicked.text.trim() === "show" && root.attention && !root.terminalShown)
                root.toggleTerminal();
            root.callUser();
        }

        stdout: StdioCollector {
            id: clicked
        }
    }

    // Through a pipe, so the password is never in a file or in the list of processes.
    Process {
        id: passwordWriter

        property string password

        command: ["timeout", "5", "dd", `of=${root.runDir}/password`, "conv=nocreat", "status=none"]
        onStarted: {
            write(`${password}\n`);
            password = "";
            stdinEnabled = false;
        }
    }

    Variants {
        id: variants

        model: root.config.sources

        Process {
            required property var modelData
            readonly property var saved: root.saved.sources?.[modelData.name]
            property list<var> updates: saved?.updates ?? []
            property string error: saved?.error ?? ""
            property bool available: root.customised || !root.saved.sources || !!saved

            command: ["timeout", "300", "sh", "-c", modelData.check]
            onExited: code => {
                // "Command not found": the default sources are for tools that may not be installed.
                available = root.customised || code !== 127;
                let found = [];
                error = "";
                // checkupdates and paru also exit with an error code when there is nothing to update.
                if (code === 124)
                    error = Tr.tr("The check took too long.");
                else if (code !== 0)
                    error = errors.text.trim();
                try {
                    found = root.parse(output.text);
                } catch (e) {
                    error = e.message;
                }
                // Keeps the last known updates when the check fails, for example offline.
                if (!error || found.length || !available)
                    updates = found;
            }

            stdout: StdioCollector {
                id: output
            }
            stderr: StdioCollector {
                id: errors
            }
        }
    }

    FileView {
        id: defaultConfig

        path: `${Quickshell.shellDir}/assets/updates/sources.json`
        blockLoading: true
    }

    FileView {
        id: savedFile

        path: `${Paths.state}/updates.json`
        blockLoading: true
        printErrors: false
    }

    FileView {
        id: runFile

        path: `${root.runDir}/state.json`
        blockAllReads: true
        printErrors: false
    }

    FileView {
        id: userConfig

        path: `${Paths.config}/updates.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.load(text(), true)
        onLoadFailed: root.load(defaultConfig.text(), false)
    }

    IpcHandler {
        function check(): void {
            root.check();
        }

        target: "updates"
    }
}
