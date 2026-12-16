pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.utils

Flickable {
    id: root

    // The service only refreshes while the computer is awake, so after a suspend its list can start with past hours.
    readonly property var hours: Weather.hourlyForecast.filter(h => date(h) > Date.now() + Weather.timeShift - 3600000).slice(0, 24)
    readonly property real maxTemp: Math.max(...hours.map(h => h.tempC))
    readonly property real tempRange: maxTemp - Math.min(...hours.map(h => h.tempC)) || 1

    readonly property real spacing: Tokens.spacing.medium
    readonly property real itemWidth: (width - spacing * 8) / 8.5 // The cut card shows that the list scrolls
    readonly property real dotSize: 8
    readonly property real plotTop: tempMetrics.height + dotSize
    readonly property real plotHeight: 36
    readonly property real chartHeight: plotTop + plotHeight + dotSize

    readonly property string curve: hours.map((h, i) => {
        const x = pointX(i);
        const y = pointY(h);
        if (i === 0)
            return `M ${x} ${y}`;
        const midX = (pointX(i - 1) + x) / 2;
        return `C ${midX} ${pointY(hours[i - 1])} ${midX} ${y} ${x} ${y}`;
    }).join(" ")

    function date(hour: var): date {
        return new Date(hour.timestamp.replace("T", " "));
    }

    function pointX(index: int): real {
        return index * (itemWidth + spacing) + itemWidth / 2;
    }

    function pointY(hour: var): real {
        return plotTop + (maxTemp - hour.tempC) / tempRange * plotHeight;
    }

    function wheelDistance(event: var): real {
        // On a touchpad, angleDelta is 12 times the distance in pixels.
        const delta = event.phase === Qt.NoScrollPhase ? event.angleDelta : event.pixelDelta;
        return Math.abs(delta.x) > Math.abs(delta.y) ? delta.x : delta.y;
    }

    implicitHeight: row.implicitHeight
    contentWidth: row.implicitWidth
    contentHeight: height
    interactive: false // Dragging past the start would change the dashboard tab, so the MouseArea below scrolls instead
    clip: true

    FontMetrics {
        id: tempMetrics

        font: Tokens.font.body.builders.small.weight(Font.DemiBold).build()
    }

    Shape {
        width: row.width
        height: root.chartHeight
        visible: root.hours.length > 1
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: -1
            fillColor: Qt.alpha(Colours.palette.m3tertiary, 0.12)

            PathSvg {
                path: `${root.curve} L ${root.pointX(root.hours.length - 1)} ${root.chartHeight} L ${root.pointX(0)} ${root.chartHeight} Z`
            }
        }

        ShapePath {
            strokeWidth: 2
            strokeColor: Colours.palette.m3tertiary
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap

            PathSvg {
                path: root.curve
            }
        }
    }

    Row {
        id: row

        spacing: root.spacing

        Repeater {
            model: root.hours

            Column {
                id: hour

                required property var modelData

                spacing: Tokens.spacing.small

                Item {
                    implicitWidth: root.itemWidth
                    implicitHeight: root.chartHeight

                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: dot.top
                        text: Weather.formatTemp(hour.modelData.tempC, true)
                        font: tempMetrics.font
                        color: Colours.palette.m3onSurface
                    }

                    StyledRect {
                        id: dot

                        anchors.horizontalCenter: parent.horizontalCenter
                        y: root.pointY(hour.modelData) - height / 2
                        implicitWidth: root.dotSize
                        implicitHeight: root.dotSize
                        radius: Tokens.rounding.full
                        color: Colours.palette.m3tertiary
                    }
                }

                StyledRect {
                    implicitWidth: root.itemWidth
                    implicitHeight: info.implicitHeight + Tokens.padding.medium * 2

                    radius: Tokens.rounding.large
                    color: Colours.tPalette.m3surfaceContainer

                    Column {
                        id: info

                        anchors.centerIn: parent
                        spacing: Tokens.spacing.small

                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Tr.formatDateTime(root.date(hour.modelData), Units.twelveHourClock ? "ha" : "hh:00")
                            font: Tokens.font.body.builders.medium.weight(Font.DemiBold).build()
                            color: Colours.palette.m3primary
                        }

                        MaterialIcon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: hour.modelData.icon
                            fontStyle: Tokens.font.icon.extraLarge
                            color: Colours.palette.m3secondary
                        }

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: Tokens.spacing.extraSmall

                            MaterialIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "water_drop"
                                fontStyle: Tokens.font.icon.small
                                color: Colours.palette.m3onSurfaceVariant
                            }

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: Strings.percent(hour.modelData.precipChance)
                                font: Tokens.font.body.small
                                color: Colours.palette.m3onSurfaceVariant
                            }
                        }
                    }
                }
            }
        }
    }

    MouseArea {
        property real pressX

        function scroll(delta: real): void {
            root.contentX = CUtils.clamp(root.contentX + delta, 0, Math.max(0, root.contentWidth - root.width));
        }

        width: Math.max(root.width, row.width)
        height: root.height
        preventStealing: true
        onPressed: event => pressX = event.x
        onPositionChanged: event => scroll(pressX - event.x)
        // Takes every wheel event, even past the ends, or the dashboard would change tab.
        onWheel: event => scroll(-root.wheelDistance(event))
    }
}
