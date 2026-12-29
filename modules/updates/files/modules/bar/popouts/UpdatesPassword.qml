import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

// The content of UpdatesPasswordWindow.
StyledRect {
    implicitWidth: 420
    implicitHeight: layout.implicitHeight + Tokens.padding.extraLarge * 2
    color: Colours.palette.surfaceContainerHigh
    radius: Tokens.rounding.extraLarge

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.extraLarge
        spacing: Tokens.spacing.medium

        StyledText {
            Layout.fillWidth: true
            text: Tr.tr("Password needed")
            font: Tokens.font.title.large
            wrapMode: Text.WordWrap
        }

        StyledText {
            Layout.fillWidth: true
            text: Updates.run.command ?? ""
            textFormat: Text.PlainText
            color: Colours.palette.onSurfaceVariant
            font: Tokens.font.mono.small
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
        }

        StyledTextField {
            id: field

            Layout.fillWidth: true
            focus: true
            echoMode: TextInput.Password
            inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
            placeholderText: Tr.tr("Password")
            errorText: Tr.tr("Wrong password, try again")
            Component.onCompleted: {
                isError = Updates.ask.endsWith("retry");
                forceActiveFocus();
            }
            onAccepted: {
                if (text)
                    Updates.answer(text);
            }
            Keys.onEscapePressed: Updates.answer("")
        }

        RowLayout {
            Layout.alignment: Qt.AlignRight
            spacing: Tokens.spacing.small

            TextButton {
                type: TextButton.Text
                text: Tr.trCtx("Cancel", "button")
                onClicked: Updates.answer("")
            }

            TextButton {
                text: Tr.tr("Continue")
                disabled: !field.text
                onClicked: Updates.answer(field.text)
            }
        }
    }
}
