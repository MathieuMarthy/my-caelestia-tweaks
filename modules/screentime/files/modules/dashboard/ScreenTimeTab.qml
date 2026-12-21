pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root

    property date today: addDays(Time.date, 0) // At midnight, to only change once a day
    property date selected: today
    readonly property string todayKey: ScreenTime.dayKey(today)
    readonly property string selectedKey: ScreenTime.dayKey(selected)

    readonly property date weekStart: startOfWeek(selected)
    readonly property int weeksAgo: Math.round((startOfWeek(today) - weekStart) / 604800000) // Rounded for daylight saving time
    readonly property var days: Array.from({
        length: 7
    }, (_, i) => {
        const date = addDays(weekStart, i);
        const key = ScreenTime.dayKey(date);
        return {
            date,
            key,
            time: total(ScreenTime.day(key))
        };
    })

    // Without today, which isn't over, and the days without the computer
    readonly property var fullDays: days.filter(d => d.time > 0 && d.key !== todayKey)
    readonly property real average: fullDays.reduce((sum, d) => sum + d.time, 0) / Math.max(1, fullDays.length)

    // The scale of the chart: at most 4 steps
    readonly property real longest: Math.max(...days.map(d => d.time))
    readonly property real step: [0.25, 1, 2, 3, 4, 6].map(h => h * 3600000).find(s => longest <= s * 4) ?? 21600000
    readonly property int steps: Math.max(1, Math.ceil(longest / step))

    readonly property real selectedTime: total(ScreenTime.day(selectedKey))
    readonly property int maxApps: 6
    readonly property var apps: {
        const all = Object.entries(ScreenTime.day(selectedKey)).map(([name, time]) => ({
                    name,
                    time
                })).sort((a, b) => b.time - a.time);
        if (all.length <= maxApps)
            return all;
        const others = all.splice(maxApps - 1);
        return [...all,
            {
                name: "",
                time: others.reduce((sum, a) => sum + a.time, 0)
            }
        ];
    }

    function addDays(date: date, count: int): date {
        return new Date(date.getFullYear(), date.getMonth(), date.getDate() + count);
    }

    function startOfWeek(date: date): date {
        return addDays(date, -(date.getDay() - Tr.locale.firstDayOfWeek + 7) % 7);
    }

    function total(apps: var): real {
        return Object.values(apps).reduce((sum, time) => sum + time, 0);
    }

    function format(time: real): string {
        const minutes = Math.floor(time / 60000);
        if (minutes < 60)
            return time > 0 && minutes === 0 ? Tr.trCtx("<1m", "less than a minute") : Tr.trCtx("%1m", "minutes").arg(minutes);
        return Tr.trCtx("%1h %2m", "hours and minutes").arg(Math.floor(minutes / 60)).arg(String(minutes % 60).padStart(2, "0"));
    }

    function changeWeek(count: int): void {
        const date = addDays(selected, count * 7);
        selected = date > today ? today : date;
    }

    implicitWidth: 840
    implicitHeight: 420
    Component.onCompleted: ScreenTime.update()

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.medium

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.large
            Layout.rightMargin: Tokens.padding.large
            visible: text
            text: ScreenTime.error
            color: Colours.palette.m3error
            wrapMode: Text.Wrap
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.large
            Layout.rightMargin: Tokens.padding.large
            spacing: Tokens.spacing.small

            Column {
                Layout.fillWidth: true

                StyledText {
                    text: root.format(root.selectedTime)
                    font: Tokens.font.body.builders.large.size(28).weight(Font.DemiBold).build()
                }

                StyledText {
                    text: {
                        if (root.selectedKey === root.todayKey)
                            return Tr.tr("Today so far");
                        const date = Tr.formatDateTime(root.selected, "dddd, MMMM d");
                        const difference = root.selectedTime - root.average;
                        if (root.fullDays.length < 2 || !root.selectedTime || Math.abs(difference) < 60000)
                            return date;
                        const text = difference > 0 ? Tr.tr("%1 above average") : Tr.tr("%1 below average");
                        return `${date} • ${text.arg(root.format(Math.abs(difference)))}`;
                    }
                    color: Colours.palette.m3onSurfaceVariant
                }
            }

            IconButton {
                type: IconButton.Tonal
                icon: "chevron_left"
                disabled: !ScreenTime.firstDay || ScreenTime.firstDay >= root.days[0].key
                onClicked: root.changeWeek(-1)
            }

            StyledText {
                Layout.minimumWidth: 140
                horizontalAlignment: Text.AlignHCenter
                text: `${Tr.formatDateTime(root.days[0].date, "MMM d")} – ${Tr.formatDateTime(root.days[6].date, "MMM d")}`
                font: Tokens.font.body.builders.small.weight(Font.Medium).build()
            }

            IconButton {
                type: IconButton.Tonal
                icon: "chevron_right"
                disabled: root.weeksAgo === 0
                onClicked: root.changeWeek(1)
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Tokens.spacing.medium

            Card {
                title: root.weeksAgo === 0 ? Tr.tr("This week") : root.weeksAgo === 1 ? Tr.tr("Last week") : Tr.tr("%1 weeks ago").arg(root.weeksAgo)
                subtitle: root.fullDays.length ? Tr.tr("Average %1 a day").arg(root.format(root.average)) : ""

                Item {
                    id: chart

                    property int hovered: -1
                    readonly property real plotTop: labelMetrics.height + Tokens.spacing.small
                    readonly property real plotHeight: height - plotTop - labelMetrics.height - Tokens.spacing.small
                    readonly property real axisWidth: axisMetrics.width + Tokens.spacing.small

                    function heightOf(time: real): real {
                        return time / (root.step * root.steps) * plotHeight;
                    }

                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    FontMetrics {
                        id: labelMetrics

                        font: Tokens.font.body.builders.small.weight(Font.DemiBold).build()
                    }

                    TextMetrics {
                        id: axisMetrics

                        font: Tokens.font.body.small
                        text: "00m"
                    }

                    Repeater {
                        model: root.steps + 1

                        Item {
                            id: line

                            required property int index
                            readonly property real time: index * root.step

                            y: chart.plotTop + chart.plotHeight - chart.heightOf(time)
                            width: chart.width

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: !line.index ? "0" : line.time % 3600000 ? root.format(line.time) : Tr.trCtx("%1h", "hours").arg(line.time / 3600000)
                                color: Colours.palette.m3onSurfaceVariant
                            }

                            StyledRect {
                                x: chart.axisWidth
                                width: parent.width - x
                                height: 1
                                color: Colours.palette.m3outlineVariant
                                opacity: 0.5
                            }
                        }
                    }

                    Row {
                        x: chart.axisWidth
                        width: parent.width - x
                        height: parent.height

                        Repeater {
                            model: 7

                            Item {
                                id: column

                                required property int index
                                readonly property var day: root.days[index]
                                readonly property bool isSelected: day.key === root.selectedKey

                                width: parent.width / 7
                                height: parent.height

                                StateLayer {
                                    radius: Tokens.rounding.small
                                    disabled: column.day.key > root.todayKey
                                    onClicked: root.selected = column.day.date
                                    onContainsMouseChanged: {
                                        if (containsMouse)
                                            chart.hovered = column.index;
                                        else if (chart.hovered === column.index)
                                            chart.hovered = -1;
                                    }
                                }

                                StyledRect {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: chart.plotTop + chart.plotHeight - height
                                    width: 24
                                    height: chart.heightOf(column.day.time)
                                    topLeftRadius: Math.min(height, 6)
                                    topRightRadius: topLeftRadius
                                    color: Qt.alpha(Colours.palette.m3primary, column.isSelected ? 1 : 0.45)

                                    Behavior on height {
                                        Anim {}
                                    }
                                }

                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    text: Tr.formatDateTime(column.day.date, "ddd")
                                    color: column.isSelected ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                                    font: column.isSelected ? labelMetrics.font : Tokens.font.body.small
                                }
                            }
                        }
                    }

                    Shape {
                        x: chart.axisWidth
                        y: chart.plotTop + chart.plotHeight - chart.heightOf(root.average)
                        visible: root.fullDays.length > 1

                        ShapePath {
                            strokeWidth: 1.5
                            strokeColor: Colours.palette.m3tertiary
                            strokeStyle: ShapePath.DashLine
                            dashPattern: [3, 2]

                            PathLine {
                                x: chart.width - chart.axisWidth
                                y: 0
                            }
                        }
                    }

                    // Above the average, which would cross them out
                    Repeater {
                        model: 7

                        StyledRect {
                            id: label

                            required property int index
                            readonly property var day: root.days[index]

                            x: chart.axisWidth + (index + 0.5) * (chart.width - chart.axisWidth) / 7 - width / 2
                            y: chart.plotTop + chart.plotHeight - chart.heightOf(day.time) - height - 2
                            implicitWidth: time.implicitWidth + Tokens.padding.extraSmall * 2
                            implicitHeight: time.implicitHeight
                            visible: day.time > 0 && (day.key === root.selectedKey || chart.hovered === index)
                            radius: Tokens.rounding.extraSmall
                            color: Colours.palette.m3surfaceContainer

                            StyledText {
                                id: time

                                anchors.centerIn: parent
                                text: root.format(label.day.time)
                                font: labelMetrics.font
                            }
                        }
                    }
                }
            }

            Card {
                title: Tr.tr("Apps")
                subtitle: root.selectedKey === root.todayKey ? Tr.tr("Today") : Tr.formatDateTime(root.selected, "dddd")

                // A fixed number of rows, or they would be created again each time the list changes
                Repeater {
                    model: root.maxApps

                    AppRow {}
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    visible: !root.apps.length
                    text: Tr.tr("No activity")
                    color: Colours.palette.m3outline
                }

                Item {
                    Layout.fillHeight: true
                    visible: root.apps.length > 0
                }
            }
        }
    }

    component Card: StyledRect {
        id: card

        property string title
        property string subtitle
        default property alias content: cardLayout.data

        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: 1 // Same width for both cards
        radius: Tokens.rounding.large
        color: Colours.tPalette.m3surfaceContainer

        ColumnLayout {
            id: cardLayout

            anchors.fill: parent
            anchors.margins: Tokens.padding.large
            spacing: Tokens.spacing.small

            RowLayout {
                Layout.fillWidth: true
                Layout.bottomMargin: Tokens.spacing.extraSmall

                StyledText {
                    Layout.fillWidth: true
                    text: card.title
                    font: Tokens.font.body.builders.medium.weight(Font.DemiBold).build()
                }

                StyledText {
                    text: card.subtitle
                    color: Colours.palette.m3onSurfaceVariant
                }
            }
        }
    }

    component AppRow: RowLayout {
        id: row

        required property int index
        readonly property var app: root.apps[index] ?? null
        // The list is empty until the entries are loaded, and heuristicLookup() alone doesn't update then.
        readonly property DesktopEntry entry: app?.name && DesktopEntries.applications.values.length ? DesktopEntries.heuristicLookup(app.name) : null
        readonly property string iconPath: entry ? Quickshell.iconPath(entry.icon, true) : ""

        Layout.fillWidth: true
        visible: app !== null
        spacing: Tokens.spacing.medium

        Item {
            implicitWidth: 32
            implicitHeight: 32

            IconImage {
                anchors.fill: parent
                asynchronous: true
                visible: row.iconPath
                source: row.iconPath
            }

            MaterialIcon {
                anchors.centerIn: parent
                visible: !row.iconPath
                text: row.app?.name ? "select_window" : "apps"
                color: Colours.palette.m3secondary
                fontStyle: Tokens.font.icon.large
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: row.app?.name ? row.entry?.name || row.app.name : Tr.trCtx("Other", "other apps")
                    elide: Text.ElideRight
                }

                StyledText {
                    text: root.format(row.app?.time ?? 0)
                    color: Colours.palette.m3onSurfaceVariant
                }
            }

            StyledRect {
                Layout.fillWidth: true
                implicitHeight: 5
                radius: Tokens.rounding.full
                color: Colours.palette.m3surfaceContainerHighest

                StyledRect {
                    width: parent.width * (row.app?.time ?? 0) / Math.max(1, ...root.apps.map(a => a.time))
                    height: parent.height
                    radius: parent.radius
                    color: Colours.palette.m3primary

                    Behavior on width {
                        Anim {}
                    }
                }
            }
        }
    }
}
