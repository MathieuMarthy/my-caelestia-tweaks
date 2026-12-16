pragma ComponentBehavior: Bound

import QtQuick
import QtTest
import Quickshell
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.modules.dashboard
import qs.services

// Runs in the real dashboard, with fixed weather data.
ShellRoot {
    ScreenState {
        id: dashState

        modelData: Quickshell.screens[0]
        dashboard: true
    }

    FileDialog {
        id: dialog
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

        TestCase {
            id: test

            readonly property int weatherTab: 3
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

            function weather(): WeatherTab {
                return find(dashboard, i => i instanceof WeatherTab) as WeatherTab;
            }

            function strip(): HourlyForecast {
                return find(dashboard, i => i instanceof HourlyForecast) as HourlyForecast;
            }

            function clickToggle(): void {
                mouseClick(find(weather(), i => i instanceof IconTextButton));
                wait(500); // the layout updates on the next frame
            }

            function setHours(first: int, temps: list<int>): void {
                Weather.hourlyForecast = temps.map((tempC, i) => ({
                            timestamp: Qt.formatDateTime(new Date(Date.now() + (first + i) * 3600000), "yyyy-MM-ddTHH:00"),
                            tempC,
                            precipChance: 10,
                            icon: "cloud"
                        }));
            }

            function check(actual: var, expected: var): void {
                if (actual !== expected)
                    throw new Error(`got ${actual}, expected ${expected}`);
            }

            // QtTest's own runner prints nothing outside qmltestrunner, which can't load caelestia.
            function run(): void {
                let failed = 0;
                setForecast();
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

            function setForecast(): void {
                Weather.ipApiBlockedUntil = Infinity; // no request, or the real weather would replace this one
                Weather.forecast = Array.from({
                    length: 7
                }, (_, i) => ({
                            date: `2026/01/0${i + 1}`,
                            minTempC: 1,
                            maxTempC: 9,
                            icon: "cloud"
                        }));
            }

            function init(): void {
                setHours(0, Array.from({
                    length: 48
                }, (_, i) => i % 12));
                dashState.dashboardTab = weatherTab;
                dashboard.active = true;
                tryVerify(() => weather()?.width > 0);
                wait(1000); // opening animations
            }

            function test_toggle(): void {
                check(strip().visible, false);
                clickToggle();
                check(strip().visible, true);
                clickToggle();
                check(strip().visible, false);
            }

            function test_opens_on_days(): void {
                clickToggle();
                dashState.dashboardTab = 0;
                tryVerify(() => !weather());
                dashState.dashboardTab = weatherTab;
                tryVerify(() => weather());
                check(strip().visible, false);
            }

            function test_hours(): void {
                setHours(-5, Array(48).fill(0));
                check(strip().hours.length, 24);
                check(strip().date(strip().hours[0]).getHours(), new Date().getHours());
                setHours(0, [4, 5, 6]);
                check(strip().hours.length, 3);
            }

            function test_curve(): void {
                setHours(0, [4, 10, 7]);
                const [low, high, middle] = strip().hours.map(h => strip().pointY(h));
                check(high < middle && middle < low, true);
                check(low - high, strip().plotHeight);
                setHours(0, [4, 4, 4]);
                check(/NaN|Infinity/.test(strip().curve), false);
            }

            function test_scroll_keeps_tab(): void {
                clickToggle();
                const end = strip().contentWidth - strip().width;
                const scrolls = [];
                scrolls.push([0, () => mouseDrag(strip(), 100, 150, 400, 0)]);
                scrolls.push([end, () => mouseDrag(strip(), 600, 150, -400, 0)]);
                scrolls.push([0, () => mouseWheel(strip(), 100, 150, 240, 0)]);
                scrolls.push([end, () => mouseWheel(strip(), 100, 150, -240, 0)]);
                for (const [x, scroll] of scrolls) {
                    strip().contentX = x;
                    scroll();
                    wait(500);
                    check(dashState.dashboardTab, weatherTab);
                    check(strip().contentX, x);
                }
            }

            function test_scroll_distance(): void {
                clickToggle();
                mouseWheel(strip(), 100, 150, 0, -120);
                check(strip().contentX, 120);
                mouseDrag(strip(), 400, 150, -200, 0);
                check(strip().contentX, 320);
            }

            // QtTest can't simulate a touchpad. These values were recorded on Wayland.
            function test_touchpad_distance(): void {
                check(strip().wheelDistance({
                    phase: Qt.ScrollUpdate,
                    angleDelta: Qt.point(-120, 0),
                    pixelDelta: Qt.point(-10, 0)
                }), -10);
            }

            when: false
            onReadyChanged: Qt.callLater(run)
        }
    }
}
