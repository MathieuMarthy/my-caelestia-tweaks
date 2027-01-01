pragma ComponentBehavior: Bound

import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.modules.bar
import qs.modules.bar.popouts
import qs.services
import qs.utils

// Runs in the real bar and popouts, with fake commands. Each source prints a file that the tests write.
// check.sh gives it an empty home folder, so the default sources are used at first.
ShellRoot {
    ScreenState {
        id: barState

        modelData: Quickshell.screens[0]
    }

    Component {
        id: fileComponent

        FileView {
            blockLoading: true
            blockWrites: true
            printErrors: false
        }
    }

    Component {
        id: processComponent

        Process {}
    }

    FloatingWindow {
        id: window

        implicitWidth: 1200
        implicitHeight: 900

        BarWrapper {
            id: bar

            height: parent.height
            screen: Quickshell.screens[0]
            screenState: barState
            popouts: popoutsWrapper.content
            fullscreen: false
        }

        Item {
            anchors.fill: parent
            anchors.leftMargin: bar.implicitWidth

            ClipWrapper {
                id: popoutsWrapper

                screen: Quickshell.screens[0]
                borderThickness: 0
            }
        }

        // Its own window needs Wayland.
        Loader {
            id: password

            anchors.centerIn: parent
            active: Updates.ask !== ""
            sourceComponent: UpdatesPassword {}
        }

        TestCase {
            id: test

            readonly property Wrapper popouts: popoutsWrapper.content
            readonly property bool ready: bar.Window.window?.visible ?? false
            readonly property string dir: `${Paths.cache}/updates-test`
            property int toggles // of the workspace of the terminal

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

            function findText(item: Item, text: string): Item {
                return find(item, i => i.visible && i instanceof StyledText && i.text === text);
            }

            function shows(text: string): bool {
                return !!findText(popouts, text);
            }

            function button(text: string): ButtonBase {
                return find(popouts, i => i.visible && i instanceof ButtonBase && (i.text === text || i.icon === text)) as ButtonBase;
            }

            function icon(): Item {
                return glyph().parent;
            }

            function glyph(): MaterialIcon {
                return find(bar, i => i instanceof MaterialIcon && i.text.startsWith("deployed_code_")) as MaterialIcon;
            }

            function write(name: string, text: string): void {
                const file = fileComponent.createObject(test, {
                    path: name.startsWith("/") ? name : `${dir}/${name}`
                }) as FileView;
                file.setText(text);
                file.destroy();
            }

            function read(name: string): string {
                const file = fileComponent.createObject(test, {
                    path: name.startsWith("/") ? name : `${dir}/${name}`
                }) as FileView;
                const text = file.text();
                file.destroy();
                return text;
            }

            function exec(...command): void {
                const process = processComponent.createObject(test, {
                    command
                }) as Process;
                let code = -1;
                process.exited.connect(c => code = c);
                process.running = true;
                tryVerify(() => code !== -1, 20000);
                process.destroy();
                check(code, 0);
            }

            // What the check of a source prints on each output, and its exit code.
            function reply(source: string, output: string, error = "", code = 0): void {
                write(source, `${output}\n`); // FileView doesn't create an empty file
                write(`${source}.err`, `${error}\n`);
                write(`${source}.code`, `${code}`);
            }

            function source(name: string, options: var): var {
                return Object.assign({
                    name,
                    check: `echo x >> '${dir}/${name}.runs'; sleep $(cat '${dir}/${name}.delay' 2> /dev/null || echo 0); cat '${dir}/${name}'; cat '${dir}/${name}.err' >&2; exit $(cat '${dir}/${name}.code')`
                }, options);
            }

            function configure(sources: var): void {
                write(`${Paths.config}/updates.json`, JSON.stringify({
                    sources
                }));
                Updates.check(); // also reads the file again
                tryVerify(() => Updates.sources.map(s => s.modelData.name).join() === sources.map(s => s.name).join());
                tryVerify(() => Updates.configText === JSON.stringify({
                        sources
                    }));
                wait(50);
                tryVerify(() => !Updates.checking && !Updates.checkAgain);
            }

            // Processes don't start at once, so Updates.checking isn't enough.
            function refresh(): void {
                const last = Updates.lastCheck.getTime() || 0;
                Updates.check();
                tryVerify(() => Updates.lastCheck.getTime() > last && !Updates.checking);
            }

            // Moves the mouse over the icon, as Interactions does.
            function hover(): void {
                tryVerify(() => icon().height > 10);
                wait(500); // it grows to its full size
                bar.checkPopout(icon().mapToItem(bar, 0, icon().height / 2).y);
                tryVerify(() => shows("View details"));
                wait(800);
            }

            function openDetails(): void {
                hover();
                mouseClick(button("View details"));
                tryVerify(() => popouts.detachedMode === "updates" && !!button("close"));
                wait(1500);
            }

            // What Hyprland does with the requests, without showing the terminal. Its output is in a file.
            function hyprland(request: string): void {
                if (request === 'hl.dsp.workspace.toggle_special("updates")') {
                    toggles++;
                    return;
                }
                const command = request.match(/^hl\.dsp\.exec_cmd\("([^"]*)", \{ workspace = "special:updates silent" \}\)$/)[1];
                Quickshell.execDetached(["sh", "-c", command.replace(/\\(\d{3})/g, (_, c) => String.fromCharCode(c))]);
            }

            // Types in the terminal.
            function type(text: string): void {
                exec("sh", "-c", `printf '%s' "$1" > '${dir}/keys'`, "sh", text);
            }

            function finish(): void {
                if (Updates.failed)
                    type("\n");
                tryVerify(() => !Updates.updating && !Updates.failed);
            }

            function dialog(): Item {
                return password.item as Item;
            }

            function dialogButton(text: string): ButtonBase {
                return find(dialog(), i => i instanceof ButtonBase && i.text === text) as ButtonBase;
            }

            function runs(name: string): int {
                return read(`${name}.runs`).length / 2;
            }

            function check(actual: var, expected: var): void {
                if (actual !== expected)
                    throw new Error(`got ${actual}, expected ${expected}`);
            }

            function init(): void {
                popouts.close();
                finish();
                toggles = 0;
                Updates.onBattery = false;
                reply("Pacman", "gdb 18.1-2.1 -> 18.1-3\nffmpeg 2:9.1-3.1 -> 2:9.1-4.1\n");
                reply("AUR", "", "", 1);
                reply("Caelestia", "feat(hypr): add a keybind\n");
                reply("Flatpak", "LibreOffice\t26.8.3.1\nMesa (Extra)\t\n");
                reply("Firmware", JSON.stringify({
                    Devices: []
                }, null, 2));
                refresh();
                wait(600); // the popouts close
            }

            function newBios(): void {
                reply("Firmware", JSON.stringify({
                    Devices: [
                        {
                            Name: "System Firmware",
                            Version: "2.19.0",
                            Releases: [
                                {
                                    Version: "2.20.0"
                                },
                                {
                                    Version: "2.19.5"
                                }
                            ]
                        }
                    ]
                }, null, 2));
                refresh();
            }

            // QtTest's own runner prints nothing outside qmltestrunner, which can't load caelestia.
            function run(): void {
                let failed = 0;
                const attempt = (name, body) => {
                    try {
                        body();
                        console.info("PASS", name);
                    } catch (error) {
                        failed++;
                        console.error("FAIL", name, error.message, error.stack);
                    }
                };
                exec("mkdir", "-p", dir, Paths.config);
                // The container doesn't have the font of the icons, so it shows their names, which are too wide for the bar.
                icon().implicitWidth = 20;
                for (const entry of GlobalConfig.bar.statusIcons.values)
                    entry.enabled = false;
                for (const entry of GlobalConfig.bar.entries.values)
                    entry.enabled = entry.id === "statusIcons";
                attempt("config_fixed_after_the_first_check", configFixedLate);
                attempt("defaults_without_the_tools", defaultsWithoutTheTools);
                attempt("default_commands", defaultCommands);
                configure([source("Pacman", {
                        update: `echo pacman >> '${dir}/updated'`,
                        updateAll: `echo system >> '${dir}/updated'`
                    }), source("AUR", {
                        update: `echo aur >> '${dir}/updated'`,
                        updateAll: `echo system >> '${dir}/updated'`
                    }), source("Caelestia", {
                        update: `echo system >> '${dir}/updated'`,
                        note: "Updates Pacman first"
                    }), source("Flatpak", {
                        update: `echo flatpak >> '${dir}/updated'; false`
                    }), source("Firmware", {
                        update: `echo firmware >> '${dir}/updated'`,
                        separate: true,
                        needsCharger: true,
                        note: "It may restart"
                    })]);
                exec("mkfifo", `${dir}/keys`);
                Updates.terminal = ["sh", "-c", `exec "$@" <> '${dir}/keys' > '${dir}/terminal' 2>&1`, "sh"];
                Updates.dispatch = hyprland;
                Updates.hasPasswordWindow = false;
                write("notify", `#!/bin/sh\necho "$@" > '${dir}/notified'
                    case "$*" in *" -t "*) exit ;; *show=*) ;; *) exit ;; esac
                    trap "echo closed > '${dir}/closed'; exit" INT
                    while sleep 0.1; do mv '${dir}/click' '${dir}/clicked' 2> /dev/null && echo show && exit; done\n`);
                exec("chmod", "+x", `${dir}/notify`);
                Updates.notifier = `${dir}/notify`;
                for (const name in test)
                    if (name.startsWith("test_"))
                        attempt(name, () => {
                            init();
                            test[name]();
                        });
                Qt.exit(failed ? 1 : 0);
            }

            // A broken file when the shell starts, so the timer ends without a check.
            function configFixedLate(): void {
                check(Updates.checked, false);
                Updates.timer.stop();
                Updates.configText = "";
                Updates.load(read(`${Quickshell.shellDir}/assets/updates/sources.json`), false);
                tryVerify(() => Updates.checked);
            }

            // The container has none of them, and no home folder.
            function defaultsWithoutTheTools(): void {
                refresh();
                check(Updates.config.sources.length, 5);
                check(Updates.sources.map(s => s.modelData.name).join(), "");
                check(Updates.hasUpdates, false);
                check(icon().height, 0);
            }

            // With real git repositories and a fake paru.
            function defaultCommands(): void {
                const command = name => Updates.config.sources.find(s => s.name === name).check;
                exec("sh", "-euc", `
                    cd "$1" && mkdir bin state state/caelestia
                    export XDG_STATE_HOME="$1/state" PATH="$1/bin:$PATH"
                    export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=a GIT_AUTHOR_EMAIL=a GIT_COMMITTER_NAME=a GIT_COMMITTER_EMAIL=a
                    git init -qb main origin
                    git -C origin commit -qm old --allow-empty
                    git clone -q origin state/caelestia/dots
                    printf '{"aur_helper": "paru", "applied_rev": "%s", "packages": {}}' "$(git -C origin rev-parse HEAD)" > state/caelestia/dots-state.json
                    [ -z "$(sh -c "$2")" ]
                    git -C origin commit -qm 'feat: one' --allow-empty
                    git -C origin commit -qm 'fix: two' --allow-empty
                    [ "$(sh -c "$2")" = "$(printf 'fix: two\\nfeat: one')" ]
                    # caelestia-cli 2.0 renamed the key, and moves the clone even when the update is cancelled.
                    printf '{\\n    "appliedRev": "%s"\\n}' "$(git -C origin rev-parse HEAD~2)" > state/caelestia/dots-state.json
                    git -C state/caelestia/dots reset -q --hard origin/main
                    [ "$(sh -c "$2")" = "$(printf 'fix: two\\nfeat: one')" ]

                    # A git package that doesn't answer must not hide the others.
                    echo '#!/bin/sh
                    [ "$*" = "-Qua --nodevel" ] && echo "yay 1 -> 2" || { echo "error: timed out" >&2; exit 1; }' > bin/paru
                    chmod +x bin/paru
                    [ "$(sh -c "$3" 2>&1)" = "yay 1 -> 2" ]

                    # remote-ls also lists the masked updates, which flatpak update leaves out.
                    echo '#!/bin/sh
                    case "$*" in
                        "remote-ls --system "*) printf "org.a.App\\tstable\\tApp\\t2.0\\norg.a.Platform\\t1\\tPlatform\\norg.a.Platform\\t2\\tPlatform\\t2.1\\n" ;;
                        "remote-ls --user "*) printf "org.a.Platform\\t1\\tPlatform\\norg.a.Ext\\t1\\tExt\\n" ;;
                        "update --system") read -r answer; [ "$answer" = n ] || exit 2
                            printf "\\n 1.\\t   \\torg.a.App\\tx86_64\\tstable\\tu\\tflathub\\t< 1 MB\\n 2.\\t   \\torg.a.Platform\\ti386\\t2\\tu\\tflathub\\t< 1 MB\\n\\nProceed with these changes to the system installation? [Y/n]: n\\n"; exit 1 ;;
                        "update --user") # without the column of the arch, which is only there when they differ
                            printf "\\n 1.\\t   \\torg.a.Ext\\t1\\tu\\tflathub\\t< 1 MB\\n\\nProceed with these changes to the user installation? [Y/n]: n\\n"; exit 1 ;;
                    esac' > bin/flatpak
                    chmod +x bin/flatpak
                    [ "$(sh -c "$4")" = "$(printf 'App\\t2.0\\nPlatform\\t2.1\\nExt\\t')" ]

                    # An error is still reported, such as a remote that does not answer.
                    echo '#!/bin/sh
                    [ "$1" = update ] && { echo "error: offline" >&2; exit 1; } || printf "org.a.App\\tstable\\tApp\\t2.0\\n"' > bin/flatpak
                    ! error=$(sh -c "$4" 2>&1) || exit 1
                    [ "$error" = "error: offline" ]
                `, "sh", dir, command("Caelestia"), command("AUR"), command("Flatpak"));
            }

            function test_hidden_when_up_to_date(): void {
                tryVerify(() => icon().height > 10);
                for (const name of ["Pacman", "Caelestia", "Flatpak"])
                    reply(name, "");
                refresh();
                tryVerify(() => icon().height === 0);
                check(Updates.hasUpdates, false);
                newBios();
                tryVerify(() => icon().height > 10);
            }

            function test_popout(): void {
                hover();
                check(popouts.currentName, "updates");
                const counts = Updates.main.map(s => `${s.modelData.name} ${s.updates.length}`).join();
                check(counts, "Pacman 2,AUR 0,Caelestia 1,Flatpak 2");
                for (const name of ["Pacman", "AUR", "Caelestia", "Flatpak"])
                    check(shows(name), true);
                check(shows("Firmware"), false);
                check(shows("Check failed"), false);
                check(shows("Just now"), true);
            }

            function test_count(): void {
                const count = find(icon(), i => i.objectName === "count") as StyledRect;
                const text = find(count, i => i instanceof StyledText) as StyledText;
                check(count.visible, true);
                check(text.text, "5");
                check(count.color, glyph().color);
                newBios(); // it has the dot
                check(text.text, "5");
                const packages = n => Array.from({
                        length: n
                    }, (_, i) => `p${i} 1 -> 2`).join("\n");
                reply("Pacman", packages(96)); // with the 3 others
                refresh();
                check(text.text, "99");
                reply("Pacman", packages(97));
                refresh();
                check(text.text, "99+");
                for (const name of ["Pacman", "Caelestia", "Flatpak"])
                    reply(name, "");
                refresh();
                check(Updates.shown, true); // for the BIOS
                check(count.visible, false);
            }

            function test_bios(): void {
                const dot = find(icon(), i => i.objectName === "dot");
                check(dot.visible, false);
                newBios();
                check(dot.visible, true);
                check(Updates.count, 5); // not counted with the others
                hover();
                check(shows("New BIOS update"), true);
                openDetails();
                check(shows("BIOS 2.19.0 → 2.20.0"), true);
                check(shows("It may restart"), true);
                check(shows("Without BIOS"), true);
                Updates.onBattery = true;
                check(shows("Plug in the charger to install it"), true);
                mouseClick(button("Update BIOS"));
                check(popouts.detachedMode, "updates");
                Updates.onBattery = false;
                write("updated", "\n");
                mouseClick(button("Update BIOS"));
                check(popouts.detachedMode, "");
                tryVerify(() => read("updated").trim() === "firmware");
            }

            function test_only_bios(): void {
                for (const name of ["Pacman", "Caelestia", "Flatpak"])
                    reply(name, "");
                newBios();
                hover();
                check(button("Update all"), null);
                openDetails();
                check(button("Update all"), null);
                check(!!button("Update BIOS"), true);
            }

            function test_details(): void {
                openDetails();
                for (const text of ["5 updates, just now", "gdb", "18.1-2.1 →", "18.1-3", "ffmpeg"])
                    check(shows(text), true);
                mouseClick(button("Flatpak  2"));
                wait(200);
                for (const text of ["LibreOffice", "26.8.3.1", "Mesa (Extra)"])
                    check(shows(text), true);
                check(shows("gdb"), false);
                mouseClick(button("AUR  0"));
                wait(200);
                check(shows("Nothing to update"), true);
                mouseClick(button("close"));
                check(popouts.detachedMode, "");
                tryVerify(() => !button("close"));
            }

            function test_escape_closes_the_details(): void {
                openDetails();
                popouts.forceActiveFocus();
                keyClick(Qt.Key_Escape);
                check(popouts.detachedMode, "");
            }

            // Each command once, in the order of the sources, then a new check.
            function test_update_all(): void {
                newBios();
                hover();
                write("updated", "\n");
                const before = runs("Pacman");
                reply("Pacman", "");
                mouseClick(button("Update all"));
                check(shows("Updating..."), true);
                check(button("Update all").disabled, true);
                tryVerify(() => Updates.count === 3);
                check(read("updated").trim(), "system\nflatpak");
                check(runs("Pacman"), before + 1);
                // The one of Flatpak fails. The terminal stays, but doesn't cover the screen.
                check(shows("Update failed"), true);
                check(shows(`echo flatpak >> '${dir}/updated'; false`), true);
                check(toggles, 0);
                tryVerify(() => read("notified").includes("Update failed echo flatpak"));
                check(read("terminal").includes("These commands failed"), true);
                check(button("Update all").disabled, false);
                mouseClick(button("Show terminal"));
                check(toggles, 1);
                type("\n");
                tryVerify(() => !shows("Update failed"));
            }

            function test_progress(): void {
                const before = runs("Pacman");
                for (const name of ["Pacman", "Caelestia", "Flatpak"])
                    reply(name, "");
                refresh();
                tryVerify(() => icon().height === 0);
                Updates.update([`echo "it's \\\\ 100%"; sleep 2; printf '( 1/4) upgrading gdb  [####] 100%%\\n'; sleep 2; echo '/etc/a.conf installed as /etc/a.conf.pacnew'`]);
                hover(); // the icon is there during an update
                tryVerify(() => shows("it's \\ 100%"));
                const bar = find(popouts, i => i instanceof StyledProgressBar) as StyledProgressBar;
                check(bar.indeterminate, true);
                tryVerify(() => shows("1/4 gdb"));
                check(bar.indeterminate, false);
                check(bar.value, 0.25);
                tryVerify(() => !Updates.updating);
                check(toggles, 0);
                tryVerify(() => runs("Pacman") === before + 2);
                tryVerify(() => read("notified") === "-a caelestia-shell -i system-software-update Updates installed Configuration files to review:\n/etc/a.conf.pacnew\n");
                tryVerify(() => icon().height === 0);
            }

            function test_question(): void {
                hover();
                write("closed", "\n");
                Updates.update(["printf 'Remove b? [y/N] '; read -r a; echo \"got=$a\"; sleep 1"]);
                tryVerify(() => shows("Waiting for your answer"));
                check(glyph().text, "deployed_code_alert");
                tryVerify(() => read("notified").includes("The update needs your answer Remove b? [y/N]"));
                wait(1000);
                check(toggles, 0);
                openDetails();
                check(shows("Waiting for your answer"), true);
                check(button("Update Pacman").disabled, true);
                check(button("Update all").disabled, true);
                type("y\n");
                tryVerify(() => shows("Updating..."));
                tryVerify(() => !Updates.updating);
                check(read("terminal").includes("got=y"), true);
                check(glyph().text, "deployed_code_update");
                tryVerify(() => read("closed") === "closed\n");
                check(Updates.failed, false);
            }

            // Once for each question, and once more for the failure.
            function test_click_on_the_notification(): void {
                Updates.update(["printf 'a? '; read -r a; printf 'b? '; read -r a; false"]);
                tryVerify(() => read("notified").includes("answer a?"));
                write("click", "\n");
                tryVerify(() => toggles === 1);
                type("\n");
                tryVerify(() => read("notified").includes("answer b?"));
                type("\n");
                tryVerify(() => read("notified").includes("Update failed"));
                check(glyph().text, "deployed_code_alert");
                write("click", "\n");
                tryVerify(() => toggles === 2);
            }

            function test_password(): void {
                openDetails();
                // As sudo does when the first one is wrong.
                Updates.update([`"$SUDO_ASKPASS" > '${dir}/first'; "$SUDO_ASKPASS" > '${dir}/second'; true`]);
                tryVerify(() => !!dialog());
                check(popouts.detachedMode, ""); // it would keep the keyboard
                const field = () => dialog() && find(dialog(), i => i instanceof StyledTextField) as StyledTextField;
                check(field().echoMode, TextInput.Password);
                check(field().isError, false);
                check(dialogButton("Continue").disabled, true);
                field().text = "wrong";
                mouseClick(dialogButton("Continue"));
                tryVerify(() => field()?.isError ?? false);
                check(read("first"), "wrong\n");
                field().text = "it's $right\\";
                field().accepted(); // Enter
                check(dialog(), null);
                tryVerify(() => !Updates.updating);
                check(read("second"), "it's $right\\\n");
                check(toggles, 0);
                check(read("terminal").includes("right"), false);
            }

            function test_password_cancelled(): void {
                Updates.update([`"$SUDO_ASKPASS"`]);
                tryVerify(() => !!dialog());
                mouseClick(dialogButton("Cancel"));
                tryVerify(() => Updates.failed);
                check(dialog(), null);
            }

            // The shell can restart during an update, for example when caelestia itself is updated.
            function test_restart(): void {
                Updates.update(["sleep 2"]);
                tryVerify(() => !!Updates.run.pid);
                Updates.run = {};
                Updates.runText = "";
                wait(500);
                check(Updates.updating, false);
                Updates.resume();
                check(Updates.updating, true);
                tryVerify(() => Updates.run.status === "done");
            }

            // The update ends while the shell restarts.
            function test_restart_at_the_end(): void {
                Updates.update(["true"]);
                tryVerify(() => Updates.run.status === "done");
                wait(300);
                Updates.run = {};
                Updates.runText = "";
                write("notified", "\n");
                Updates.resume();
                tryVerify(() => read("notified").includes("Updates installed"));
            }

            function test_failure_with_files_to_review(): void {
                Updates.update(["echo /etc/a.conf.pacnew; false"]);
                tryVerify(() => Updates.failed);
                tryVerify(() => read("notified").includes("false\nConfiguration files to review:\n/etc/a.conf.pacnew"));
            }

            function test_killed_terminal(): void {
                Updates.update(["sleep 30"]);
                tryVerify(() => !!Updates.run.pid);
                exec("kill", "-9", `${Updates.run.pid}`);
                tryVerify(() => !Updates.updating, 10000);
                check(Toaster.toasts.some(t => t.title === "Update interrupted"), true);
            }

            function test_update_one_source(): void {
                openDetails();
                write("updated", "\n");
                check(shows("Updates Pacman first"), false);
                mouseClick(button("AUR  0"));
                wait(200);
                check(button("Update AUR"), null);
                mouseClick(button("Caelestia  1"));
                wait(200);
                check(shows("Updates Pacman first"), true);
                check(!!button("Update Caelestia"), true);
                newBios();
                check(shows("Updates Pacman first\nWithout BIOS"), true);
                mouseClick(button("Pacman  2"));
                wait(200);
                mouseClick(button("Update Pacman"));
                check(popouts.detachedMode, "");
                tryVerify(() => read("updated").trim() === "pacman");
            }

            // The update of a source with nothing to update isn't run.
            function test_update_only_what_is_needed(): void {
                for (const name of ["Caelestia", "Flatpak"])
                    reply(name, "");
                refresh();
                write("updated", "\n");
                openDetails();
                mouseClick(button("Update all"));
                check(popouts.detachedMode, "");
                tryVerify(() => read("updated").trim() === "system");
            }

            function test_error(): void {
                reply("Pacman", "", "==> ERROR: Cannot fetch updates\n", 1);
                reply("AUR", "", "error: offline\n", 1);
                refresh();
                check(Updates.count, 5); // the last known updates are kept
                hover();
                check(shows("Check failed"), true);
                openDetails();
                check(shows("Check failed: ==> ERROR: Cannot fetch updates"), true);
                check(shows("gdb"), true);
                reply("AUR", "", "", 1); // nothing to update, for paru
                refresh();
                check(Updates.sources[1].error, "");
            }

            function test_firmware_error(): void {
                reply("Firmware", "", "fwupd is not running\n", 1);
                refresh();
                hover();
                check(shows("Firmware"), true);
                check(shows("Check failed"), true);
                // What fwupdmgr prints with --json when its daemon doesn't answer.
                reply("Firmware", JSON.stringify({
                    Error: {
                        Domain: "FwupdError",
                        Code: 8,
                        Message: "Failed to connect to daemon"
                    }
                }, null, 2), "", 1);
                refresh();
                check(Updates.sources[4].error, "Failed to connect to daemon");
                reply("Firmware", "{ broken");
                refresh();
                check(Updates.sources[4].error !== "", true);
            }

            // Not a missing optional tool, but a mistake in the user's file.
            function test_missing_command(): void {
                reply("AUR", "", "sh: paruu: not found\n", 127);
                refresh();
                check(Updates.sources.length, 5);
                check(Updates.sources[1].error, "sh: paruu: not found");
            }

            function test_lines(): void {
                reply("Pacman", "a-b 1:2-3 -> 1:2-4\nheld 1 -> 2 [ignored]\n\nfix: rename a -> b in c\n");
                refresh();
                check(JSON.stringify(Updates.sources[0].updates), JSON.stringify([
                    {
                        from: "1:2-3",
                        name: "a-b",
                        to: "1:2-4"
                    },
                    {
                        from: "",
                        name: "fix: rename a -> b in c",
                        to: ""
                    }
                ]));
            }

            // A check asked during another one, such as at the end of an update, is not lost.
            function test_check_during_a_check(): void {
                const before = runs("Pacman");
                write("Pacman.delay", "0.3");
                Updates.check();
                tryVerify(() => Updates.checking);
                write("Pacman.delay", "0");
                Updates.check();
                Updates.check();
                tryVerify(() => !Updates.checking && !Updates.checkAgain);
                wait(300);
                tryVerify(() => !Updates.checking);
                check(runs("Pacman"), before + 2);
            }

            function test_refresh_button(): void {
                hover();
                const before = runs("Pacman");
                mouseClick(button("refresh"));
                tryVerify(() => runs("Pacman") === before + 1);
            }

            function test_age(): void {
                const at = mins => Updates.checkedText(new Date(Updates.lastCheck.getTime() + mins * 60000));
                check([0, 1, 59, 60, 150].map(at).join(), "Just now,1 min ago,59 min ago,1 h ago,2 h ago");
            }

            // These two run last, because they change the sources.
            function test_y_source_without_update(): void {
                configure([source("Pacman", {})]);
                check(Updates.count, 2);
                hover();
                check(button("Update all"), null);
                openDetails();
                check(button("Update all"), null);
                check(button("Update Pacman"), null);
            }

            // As when the shell starts, the sources are created with what the last check found.
            function test_y_saved(): void {
                configure([source("Pacman", {})]);
                write(`${Paths.config}/updates.json`, JSON.stringify({
                    sources: [
                        {
                            name: "Pacman",
                            check: "sleep 2; echo new"
                        }
                    ]
                }));
                Updates.check();
                tryVerify(() => Updates.config.sources[0].check.startsWith("sleep"));
                check(Updates.count, 2);
                check(icon().height > 10, true);
                tryVerify(() => Updates.count === 1);
                tryVerify(() => JSON.parse(read(`${Paths.state}/updates.json`)).sources.Pacman.updates[0].name === "new");
            }

            // A failed check still shows as failed, and a missing tool stays left out.
            function test_y_saved_error(): void {
                reply("AUR", "", "error: offline\n", 1);
                configure([source("Pacman", {}), source("AUR", {})]);
                refresh(); // saves both
                const defaults = read(`${Quickshell.shellDir}/assets/updates/sources.json`);
                Updates.load(defaults, false);
                check(Updates.sources.map(s => s.modelData.name).join(), "Pacman,AUR");
                check(Updates.sources[1].error, "error: offline");
                exec("rm", `${Paths.config}/updates.json`);
                tryVerify(() => !Updates.sources.length); // checked again, without the tools
            }

            // A wrong interval must not make the checks follow each other without a pause.
            function test_y_wrong_interval(): void {
                write(`${Paths.config}/updates.json`, JSON.stringify({
                    interval: "2h",
                    sources: [source("Pacman", {})]
                }));
                refresh();
                tryVerify(() => Updates.config.interval === "2h");
                wait(500);
                const before = runs("Pacman");
                wait(1500);
                check(runs("Pacman"), before);
            }

            // The previous sources stay, with a message.
            function test_z_broken_config(): void {
                const toasts = Toaster.toasts.length;
                write(`${Paths.config}/updates.json`, "{");
                refresh();
                tryVerify(() => Toaster.toasts.length > toasts);
                check(Updates.sources.length, 1);
            }

            when: false
            onReadyChanged: Qt.callLater(run)
        }
    }
}
