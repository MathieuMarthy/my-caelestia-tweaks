import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

// The update in progress, or the one that failed.
StyledRect {
    id: root

    readonly property var run: Updates.run
    readonly property color onColour: Updates.failed ? Colours.palette.onErrorContainer : Colours.palette.onSecondaryContainer

    visible: Updates.updating || Updates.failed
    implicitHeight: layout.implicitHeight + Tokens.padding.medium * 2
    color: Updates.failed ? Colours.palette.errorContainer : Colours.palette.secondaryContainer
    radius: Tokens.rounding.large

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.medium
        spacing: Tokens.spacing.small

        StyledText {
            Layout.fillWidth: true
            text: Updates.failed ? Tr.tr("Update failed") : root.run.waiting ? Tr.tr("Waiting for your answer") : root.run.ask ? Tr.tr("Waiting for your password") : Tr.tr("Updating...")
            color: root.onColour
            font: Tokens.font.body.builders.small.weight(Font.Medium).build()
        }

        StyledText {
            Layout.fillWidth: true
            visible: !!text
            text: Updates.failed ? root.run.failed?.join("\n") ?? "" : root.run.label ?? ""
            textFormat: Text.PlainText
            color: root.onColour
            elide: Text.ElideRight
        }

        StyledProgressBar {
            Layout.fillWidth: true
            visible: Updates.updating
            indeterminate: typeof root.run.progress !== "number"
            value: root.run.progress ?? 0
            bgColour: Qt.alpha(root.onColour, 0.2)
        }

        TextButton {
            Layout.fillWidth: true
            text: Updates.terminalShown ? Tr.tr("Hide terminal") : Tr.tr("Show terminal")
            inactiveColour: Qt.alpha(root.onColour, 0.1)
            inactiveOnColour: root.onColour
            onClicked: Updates.toggleTerminal()
        }
    }
}
