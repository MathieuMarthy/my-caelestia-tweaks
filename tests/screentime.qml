pragma ComponentBehavior: Bound

import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.modules.nexus
import qs.modules.nexus.pages
import qs.services

// Runs in the real settings, without Hyprland, so the tests set the active window.
ShellRoot {
    FileView {
        id: file

        blockAllReads: true
        blockWrites: true
        printErrors: false
    }

    FloatingWindow {
        id: win

        implicitWidth: 1100
        implicitHeight: 900

        Loader {
            id: settings

            anchors.fill: parent
            active: false
            sourceComponent: Nexus {
                nState.screen: Quickshell.screens[0]
                nState.isWindow: true
            }
        }

        TestCase {
            id: test

            readonly property bool ready: settings.Window.window?.visible ?? false
            readonly property real minute: 60000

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

            function page(): ScreenTimePage {
                return find(settings, i => i instanceof ScreenTimePage) as ScreenTimePage;
            }

            // Clicks a page in the list on the left.
            function openPage(name: string): void {
                const label = find(settings, i => i instanceof StyledText && i.text === name);
                mouseClick(label);
            }

            function findText(text: string): Item {
                return find(page(), i => i.visible && i instanceof StyledText && i.text === text);
            }

            function button(icon: string): IconButton {
                return find(page(), i => i instanceof IconButton && i.icon === icon) as IconButton;
            }

            function check(actual: var, expected: var): void {
                if (JSON.stringify(actual) !== JSON.stringify(expected))
                    throw new Error(`got ${JSON.stringify(actual)}, expected ${JSON.stringify(expected)}`);
            }

            function checkTexts(...texts): void {
                wait(100); // the layout updates on the next frame
                for (const text of texts)
                    if (!findText(text))
                        throw new Error(`"${text}" is not shown`);
            }

            // QtTest's own runner prints nothing outside qmltestrunner, which can't load caelestia.
            function run(): void {
                let failed = 0;
                Weather.ipApiBlockedUntil = Infinity; // no request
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
                    settings.active = false;
                }
                Qt.exit(failed ? 1 : 0);
            }

            function init(): void {
                settings.anchors.fill = settings.parent;
                SessionManager.locked = false;
                ScreenTime.screenOff = false;
                ScreenTime.window = "";
                ScreenTime.monthKeys = [];
                ScreenTime.countInterval = minute;
                ScreenTime.saveInterval = 5 * minute;
                write(ScreenTime.dayKey(new Date()).slice(0, 7), "{}"); // what the previous test saved
            }

            // Opens the page on Sunday, December 20, 2026.
            function open(): void {
                settings.active = true;
                wait(100); // the layout of the list
                openPage("Screen time");
                tryVerify(() => page()?.width > 0);
                page().today = new Date(2026, 11, 20);
                wait(1000); // opening animations
            }

            function add(app: string, minutes: real, year: int, month: int, day: int): void {
                ScreenTime.add(app, minutes * minute, new Date(year, month - 1, day, 12));
            }

            function clickDay(name: string): void {
                const label = findText(name);
                mouseClick(label, label.width / 2, -20);
            }

            // Minutes counted today, as if the last window had been active for longer.
            function pass(minutes: real): void {
                ScreenTime.since -= minutes * minute;
                ScreenTime.update();
            }

            function counted(): var {
                const result = {};
                for (const [app, time] of Object.entries(ScreenTime.day(ScreenTime.dayKey(new Date()))))
                    result[app] = Math.round(time / minute * 10) / 10;
                return result;
            }

            // A second service, which loads the files as when the shell starts.
            function load(): var {
                return Qt.createComponent("services/ScreenTime.qml").createObject(test);
            }

            function read(month: string): string {
                file.path = `${ScreenTime.folder}/${month}.json`;
                file.reload();
                return file.text();
            }

            function write(month: string, text: string): void {
                file.path = `${ScreenTime.folder}/${month}.json`;
                file.setText(text);
            }

            function test_counts_the_active_window(): void {
                pass(1);
                check(counted(), {});
                ScreenTime.window = "firefox";
                pass(1);
                pass(0.5);
                ScreenTime.since -= minute;
                ScreenTime.window = "code"; // the time before the change is for the previous window
                pass(1);
                ScreenTime.window = "";
                pass(1);
                check(counted(), {
                    firefox: 2.5,
                    code: 1
                });
            }

            function test_locked_or_screen_off(): void {
                ScreenTime.window = "firefox";
                pass(1);
                SessionManager.locked = true;
                pass(1);
                SessionManager.locked = false;
                pass(1);
                ScreenTime.screenOff = true;
                pass(1);
                ScreenTime.screenOff = false;
                pass(1);
                check(counted(), {
                    firefox: 3
                });
            }

            function test_sleep_and_clock_changes(): void {
                ScreenTime.window = "firefox";
                pass(600);
                pass(-600);
                check(counted(), {});
                pass(1);
                check(counted(), {
                    firefox: 1
                });
            }

            function test_save_and_load(): void {
                add("firefox", 90, 2026, 3, 31);
                add("code", 0.5, 2026, 4, 1);
                tryVerify(() => ScreenTime.month("2026-03").ready && ScreenTime.month("2026-04").ready);
                ScreenTime.save();
                tryVerify(() => read("2026-04"));
                check(read("2026-03"), '{"2026-03-31":{"firefox":5400}}');
                check(read("2026-04"), '{"2026-04-01":{"code":30}}');

                const service = load();
                tryVerify(() => service.firstDay === "2026-03-31"); // finds the past months
                tryVerify(() => service.month("2026-04")?.ready);
                check(service.day("2026-03-31"), {
                    firefox: 90 * minute
                });
                service.destroy();
            }

            function test_saves_when_locking(): void {
                const month = ScreenTime.dayKey(new Date()).slice(0, 7);
                ScreenTime.window = "locktest";
                pass(1);
                tryVerify(() => ScreenTime.month(month).ready);
                SessionManager.locked = true;
                tryVerify(() => read(month).includes('"locktest":60'));
            }

            function test_saves_before_sleep(): void {
                const month = ScreenTime.dayKey(new Date()).slice(0, 7);
                ScreenTime.window = "sleeptest";
                pass(1);
                tryVerify(() => ScreenTime.month(month).ready);
                ScreenTime.since -= minute;
                SessionManager.aboutToSleep();
                tryVerify(() => read(month).includes('"sleeptest":120'));
            }

            // Without calling update() or save()
            function test_counts_and_saves_by_itself(): void {
                ScreenTime.countInterval = 400;
                ScreenTime.saveInterval = 1500;
                ScreenTime.window = "timertest";
                tryVerify(() => /"timertest":[1-9]/.test(read(ScreenTime.dayKey(new Date()).slice(0, 7))));
            }

            // Several years of history must not block the shell when it starts.
            function test_loads_quickly(): void {
                const data = {};
                for (let day = 1; day <= 31; day++) {
                    const apps = data[`2026-07-${String(day).padStart(2, "0")}`] = {};
                    for (let i = 0; i < 15; i++)
                        apps[`app${i}`] = 60;
                }
                write("2026-07", JSON.stringify(data));
                let changes = 0;
                ScreenTime.addMonth("2026-07");
                const month = ScreenTime.month("2026-07");
                month.daysChanged.connect(() => changes++);
                tryVerify(() => month.ready);
                check(changes, 1);
                check(Object.keys(month.days).length, 31);
            }

            // What is counted before the file is loaded is added to it.
            function test_counts_while_loading(): void {
                write("2026-05", '{"2026-05-01":{"firefox":60}}');
                add("firefox", 1, 2026, 5, 1);
                check(ScreenTime.month("2026-05").ready, false);
                tryVerify(() => ScreenTime.month("2026-05").ready);
                check(ScreenTime.day("2026-05-01"), {
                    firefox: 2 * minute
                });
                ScreenTime.save();
                tryVerify(() => read("2026-05") === '{"2026-05-01":{"firefox":120}}');
            }

            function test_unreadable_files_are_kept(): void {
                for (const text of ["{", "[]", "null", '{"2026-06-01":{"firefox":"a"}}', '{"other":{"firefox":1}}']) {
                    init();
                    write("2026-06", text);
                    add("firefox", 1, 2026, 6, 2);
                    tryVerify(() => ScreenTime.error);
                    ScreenTime.save();
                    wait(100);
                    check(read("2026-06"), text);
                }
                // Another month that is saved doesn't hide the error.
                add("firefox", 1, 2026, 8, 1);
                tryVerify(() => ScreenTime.month("2026-08").ready);
                ScreenTime.save();
                tryVerify(() => read("2026-08"));
                wait(100);
                open();
                check(ScreenTime.error.startsWith("Unable to read"), true);
                checkTexts(ScreenTime.error);
                write("2026-06", "{}");
            }

            // The names and the contents of the pages are in two lists, only linked by their order.
            function test_other_pages(): void {
                settings.active = true;
                wait(100);
                for (const [name, type] of [["Audio", AudioPage], ["Panels", PanelsPage]]) {
                    openPage(name);
                    tryVerify(() => find(settings, i => i instanceof type));
                }
                check(PageCompRegistry.pageComps.length, PageRegistry.pages.length);
            }

            // At the smallest size of the window, all the apps can be reached.
            function test_small_window(): void {
                for (let i = 1; i <= 6; i++)
                    add(`app${i}`, i * 10, 2026, 12, 20);
                settings.anchors.fill = undefined;
                settings.width = win.contentItem.Tokens.sizes.nexus.minWidth;
                settings.height = win.contentItem.Tokens.sizes.nexus.minHeight;
                open();
                const flickable = page().flickable;
                const last = findText("app1");
                check(last.mapToItem(flickable, 0, 0).y > flickable.height, true);
                flickable.contentY = flickable.contentHeight + flickable.bottomMargin - flickable.height;
                check(last.mapToItem(flickable, 0, last.height).y < flickable.height, true);
            }

            function test_empty(): void {
                open();
                checkTexts("0m", "Today so far", "This week", "No activity", "Dec 14 – Dec 20");
                check(button("chevron_left").disabled, true);
                check(button("chevron_right").disabled, true);
            }

            function test_days(): void {
                add("firefox", 60, 2026, 12, 18);
                add("code", 245, 2026, 12, 18);
                add("code", 120, 2026, 12, 17);
                add("firefox", 30, 2026, 12, 20);
                add("code", 0.5, 2026, 12, 20);
                open();
                // The average leaves out today and the days without the computer.
                checkTexts("30m", "Today so far", "Average 3h 32m a day", "Today", "<1m");
                clickDay("Fri");
                checkTexts("5h 05m", "Friday, December 18 • 1h 32m above average", "Friday", "4h 05m", "1h 00m");
                check(page().apps.map(a => a.name), ["code", "firefox"]);
                clickDay("Thu");
                checkTexts("2h 00m", "Thursday, December 17 • 1h 32m below average");
            }

            function test_future_days(): void {
                open();
                page().today = new Date(2026, 11, 16);
                wait(100);
                clickDay("Fri");
                checkTexts("Today so far");
                clickDay("Tue");
                checkTexts("Tuesday, December 15");
            }

            // The weeks on both sides of a new month and a new year, up to the first day with data.
            function test_weeks(): void {
                add("firefox", 60, 2026, 11, 30);
                add("firefox", 120, 2026, 12, 1);
                add("firefox", 30, 2026, 12, 20);
                open();
                mouseClick(button("chevron_left"));
                checkTexts("Last week", "Dec 7 – Dec 13", "Sunday, December 13", "No activity");
                mouseClick(button("chevron_left"));
                checkTexts("2 weeks ago", "Nov 30 – Dec 6", "Average 1h 30m a day");
                check(button("chevron_left").disabled, true);
                clickDay("Mon");
                checkTexts("1h 00m", "Monday, November 30 • 30m below average");
                mouseClick(button("chevron_right"));
                mouseClick(button("chevron_right"));
                checkTexts("This week", "Monday, December 14");
                check(button("chevron_right").disabled, true);
                // Not further than today
                page().today = new Date(2026, 11, 15);
                clickDay("Tue");
                page().selected = new Date(2026, 11, 10);
                mouseClick(button("chevron_right"));
                checkTexts("Today so far");
            }

            function test_other_apps(): void {
                for (let i = 1; i <= 20; i++)
                    add(`app${i}`, i * 10, 2026, 12, 20);
                open();
                checkTexts("app20", "app1");
                check(!!findText("Other"), false);
                add("app21", 210, 2026, 12, 20);
                checkTexts("app21", "app3", "Other");
                check(!!findText("app2"), false);
                check(page().apps[19].time, 30 * minute);
                check(page().format(page().selectedTime), "38h 30m");
            }

            // Steam names the window of a game after its id, and its shortcut after the game.
            function test_steam_games(): void {
                file.path = `${Quickshell.env("HOME")}/.local/share/applications/Some Game.desktop`;
                file.setText("[Desktop Entry]\nType=Application\nName=Some Game\nExec=steam steam://rungameid/42\nIcon=steam_icon_42\n");
                tryVerify(() => DesktopEntries.applications.values.some(e => e.icon === "steam_icon_42"), 10000);
                add("steam_app_42", 60, 2026, 12, 20);
                add("steam_app_7", 30, 2026, 12, 20); // without a shortcut
                open();
                checkTexts("Some Game", "steam_app_7");
            }

            function test_scale(): void {
                open();
                const scale = minutes => {
                    ScreenTime.monthKeys = [];
                    add("firefox", minutes, 2026, 12, 20);
                    return [page().steps, page().step / minute];
                };
                check([0.1, 15, 16, 60, 61, 245, 481, 1440].map(scale), [[1, 15], [1, 15], [2, 15], [4, 15], [2, 60], [3, 120], [3, 180], [4, 360]]);
            }

            function test_reopens_on_today(): void {
                add("firefox", 60, 2026, 12, 18);
                open();
                clickDay("Fri");
                checkTexts("1h 00m");
                openPage("Audio");
                tryVerify(() => !page());
                open();
                checkTexts("Today so far");
            }

            // The time since the last minute is counted when the page opens.
            function test_up_to_date_when_opened(): void {
                ScreenTime.window = "firefox";
                ScreenTime.since -= minute;
                open();
                check(counted(), {
                    firefox: 1
                });
            }

            when: false
            onReadyChanged: Qt.callLater(run)
        }
    }
}
