pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtTest
import Quickshell
import Quickshell.Services.UPower
import Caelestia.Scheme
import qs.components
import qs.modules.bar.popouts
import qs.modules.dashboard
import qs.modules.dashboard.performance

// Runs in the real popout and Performance tab, with a fake battery because the container has none.
ShellRoot {
    QtObject {
        id: battery

        property real percentage
        property int state
        property int timeToEmpty
    }

    FloatingWindow {
        implicitWidth: 1400
        implicitHeight: 600

        Row {
            id: content

            spacing: 20

            Battery {
                id: popout
            }

            Performance {
                id: performance
            }
        }

        TestCase {
            id: test

            readonly property bool ready: content.Window.window?.visible ?? false
            property BatteryCard card
            property BatteryCard tank
            property bool noBattery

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

            function findCard(item: Item): BatteryCard {
                return find(item, i => i instanceof BatteryCard) as BatteryCard;
            }

            // The part of the card that shows the level, then the shine in it.
            function fill(item: BatteryCard): StyledRect {
                return shine(item).parent as StyledRect;
            }

            function shine(item: BatteryCard): var {
                return find(item, i => i.progress !== undefined);
            }

            function texts(item: Item): var {
                return find(item, i => i instanceof ColumnLayout);
            }

            function shows(item: BatteryCard, text: string): bool {
                return !!find(item, i => i.visible && i.opacity > 0 && i instanceof StyledText && i.text === text);
            }

            function check(actual: var, expected: var): void {
                if (actual !== expected)
                    throw new Error(`got ${actual}, expected ${expected}`);
            }

            function set(state: int, percentage: real): void {
                battery.state = state;
                battery.percentage = percentage;
                wait(1200); // the level, the colours and the text are animated
            }

            function isGreen(colour: color): bool {
                return colour.g > colour.r * 1.2 && colour.g > colour.b * 1.2;
            }

            // QtTest's own runner prints nothing outside qmltestrunner, which can't load caelestia.
            function run(): void {
                let failed = 0;
                card = findCard(popout);
                noBattery = !card.visible && !!find(popout, i => i.visible && i instanceof StyledText && i.text === "No battery detected");
                card.visible = true;
                // The tab only loads its card when there is a battery.
                const loader = find(performance, i => i instanceof Loader && i.parent instanceof RowLayout && !i.Layout.fillWidth) as Loader;
                loader.active = true;
                tank = loader.item as BatteryCard;
                card.device = battery;
                tank.device = battery;
                for (const name in test) {
                    if (!name.startsWith("test_"))
                        continue;
                    try {
                        battery.timeToEmpty = 0;
                        set(UPowerDeviceState.Discharging, 0.72);
                        test[name]();
                        console.info("PASS", name);
                    } catch (error) {
                        failed++;
                        console.error("FAIL", name, error.message, error.stack);
                    }
                }
                Qt.exit(failed ? 1 : 0);
            }

            function test_no_battery(): void {
                check(noBattery, true);
            }

            function test_level(): void {
                for (const level of [0.72, 0, 1]) {
                    set(UPowerDeviceState.Discharging, level);
                    check(Math.round(fill(card).width), Math.round(card.width * level));
                    check(fill(card).height, card.height);
                    check(fill(tank).width, tank.width);
                    check(Math.round(fill(tank).height), Math.round(tank.height * level));
                    for (const item of [card, tank])
                        check(shows(item, `${level * 100}%`), true);
                }
            }

            // The text in the level is exactly over the one behind it, or the letters on the edge are broken.
            function test_texts_aligned(): void {
                for (const item of [card, tank]) {
                    const front = texts(fill(item));
                    const back = texts(item);
                    check(front !== back, true);
                    for (const [i, child] of back.children.entries())
                        check(front.children[i].mapToItem(item, 0, 0).toString(), child.mapToItem(item, 0, 0).toString());
                }
            }

            function test_colours(): void {
                for (const mode of [ColoursImpl.Light, ColoursImpl.Dark]) {
                    Colours.setMode(mode, false); // false: only previewed, not saved
                    tryVerify(() => Colours.mode === mode);
                    for (const item of [card, tank]) {
                        set(UPowerDeviceState.Discharging, 0.5);
                        check(fill(item).color, Colours.palette.secondary);
                        check(item.color, Colours.palette.secondaryContainer);
                        check(shows(item, "bolt"), false);
                        for (const state of [UPowerDeviceState.Charging, UPowerDeviceState.PendingCharge, UPowerDeviceState.FullyCharged]) {
                            set(state, 0.5);
                            check(isGreen(fill(item).color), true);
                            check(isGreen(item.color), true);
                            check(shows(item, "bolt"), true);
                        }
                    }
                }
            }

            // The texts have their own animation, so they must not wait for the end of the background's.
            function test_text_colour_in_time(): void {
                const front = texts(fill(card));
                battery.state = UPowerDeviceState.Charging;
                const first = `${front.accentColour} ${front.textColour} ${front.subTextColour}`;
                wait(1200);
                check(first, `${card.color} ${card.color} ${card.color}`);
            }

            function test_shine_only_while_charging(): void {
                for (const item of [card, tank]) {
                    for (const state of [UPowerDeviceState.Discharging, UPowerDeviceState.PendingCharge, UPowerDeviceState.FullyCharged]) {
                        set(state, 0.8);
                        check(shine(item).visible, false);
                        const stopped = shine(item).progress;
                        wait(700);
                        check(shine(item).progress, stopped);
                    }
                    set(UPowerDeviceState.Charging, 0.8);
                    check(shine(item).visible, true);
                    const seen = new Set();
                    for (let i = 0; i < 10; i++) {
                        seen.add(shine(item).progress);
                        wait(100);
                    }
                    check(seen.size > 2, true);
                }
            }

            function test_shine_stops_when_hidden(): void {
                set(UPowerDeviceState.Charging, 0.8);
                content.visible = false;
                const stopped = shine(card).progress;
                wait(700);
                const now = shine(card).progress;
                content.visible = true;
                check(now, stopped);
            }

            function test_status(): void {
                battery.timeToEmpty = 4 * 3600 + 42 * 60;
                wait(1000);
                check(shows(tank, "4h 42m"), true);
                check(shows(card, "4h 42m"), false); // the popout already has a line for it
                set(UPowerDeviceState.Charging, 0.5);
                check(shows(tank, "Charging"), true);
                set(UPowerDeviceState.FullyCharged, 1);
                check(shows(tank, "Full"), true);
            }

            function test_popout_fits(): void {
                check(card.width, popout.width);
                check(texts(card).height >= texts(card).implicitHeight, true);
            }

            when: false
            onReadyChanged: Qt.callLater(run)
        }
    }
}
