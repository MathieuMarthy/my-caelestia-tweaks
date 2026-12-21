pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.utils

Item {
    id: root

    property string picking // the list of choices being shown: "model", "level" or none
    readonly property var levels: ({
            low: Tr.tr("Low"),
            medium: Tr.tr("Medium"),
            high: Tr.tr("High")
        })

    // Markdown is shown as rich text, which would load the images of a reply, and so could send data to any address.
    // A zero-width space breaks every "![" and "<", even in code, as telling code apart like Markdown does is error-prone.
    function safeMarkdown(text: string): string {
        return text.replace(/!\[/g, "!\u200b[").replace(/</g, "<\u200b");
    }

    // Splits a reply into prose and fenced code: [{code, text}]. A fence still open, as while the reply comes, runs to the end.
    function blocks(text: string): var {
        const blocks = [
            {
                code: false,
                lines: []
            }
        ];
        let fence = "";
        let indent = 0; // of the last fence, as in a list
        for (const line of text.split("\n")) {
            const opening = fence ? null : /^((?: *(?:[-*+]|\d+[.)]) )? *)(`{3,}|~{3,})[^`]*$/.exec(line);
            const closing = fence && line.search(/\S/) < indent + 4 && line.trim().startsWith(fence) && /^(`+|~+)$/.test(line.trim());
            if (opening) {
                if (opening[1].trim()) // the fence is on the line of the bullet or number
                    blocks[blocks.length - 1].lines.push(opening[1]);
                indent = opening[1].length;
            }
            if (opening || closing) {
                fence = opening ? opening[2] : "";
                blocks.push({
                    code: !!opening,
                    lines: []
                });
                continue;
            }
            if (!fence && line.trim() && line.search(/\S/) < indent) { // the end of the list item, maybe inside another one
                indent = line.search(/\S/);
                blocks[blocks.length - 1].lines.push(""); // or a "2." would continue the paragraph above
            }
            // The prose after the code of a list item too: without its list, Markdown would show it as code.
            blocks[blocks.length - 1].lines.push(line.replace(new RegExp(`^ {0,${indent}}`), ""));
        }
        return blocks.map(b => ({
                    code: b.code,
                    text: b.lines.join("\n")
                })).filter(b => b.text.trim());
    }

    function send(): void {
        AiChat.send(input.text);
        list.stick = true;
    }

    implicitWidth: 840
    implicitHeight: 400

    Component.onCompleted: {
        if (!AiChat.hasKey)
            AiChat.reloadKey();
        else if (!AiChat.models.length) // offline when the shell started
            AiChat.refreshModels();
    }
    Component.onDestruction: AiChat.editing = false

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.medium

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            StyledListView {
                id: list

                property bool stick: true // follows the reply as it comes, unless scrolled up

                anchors.fill: parent
                clip: true
                spacing: Tokens.spacing.large
                model: AiChat.messages

                ScrollBar.vertical: StyledScrollBar {
                    flickable: list
                }

                delegate: Message {}

                onMovementEnded: stick = atYEnd
                onContentHeightChanged: {
                    if (stick)
                        positionViewAtEnd();
                }
            }

            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width * 0.8
                visible: list.count === 0
                spacing: Tokens.spacing.small

                MaterialIcon {
                    Layout.alignment: Qt.AlignHCenter
                    text: "auto_awesome"
                    color: Colours.palette.m3primary
                    fontStyle: Tokens.font.icon.extraLarge
                    fill: 1
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: AiChat.hasKey ? Tr.tr("What do you want to know?") : Tr.tr("No Gemini API key")
                    color: Colours.palette.m3primary
                    font: Tokens.font.headline.builders.small.build()
                }

                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    // TRANSLATORS: %1 = a file path
                    text: AiChat.hasKey ? Tr.tr("Paste an image with Ctrl+V to ask about it") : Tr.tr("Create a key on aistudio.google.com/apikey, then save it alone in %1").arg(Paths.shortenHome(AiChat.keyPath))
                    color: Colours.palette.m3onSurfaceVariant
                    wrapMode: Text.Wrap
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.large
            Layout.rightMargin: Tokens.padding.large
            visible: text
            text: AiChat.error
            color: Colours.palette.m3error
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
        }

        StyledRect {
            Layout.fillWidth: true
            implicitHeight: composer.implicitHeight + Tokens.padding.medium * 2
            radius: Tokens.rounding.large
            color: Colours.tPalette.m3surfaceContainer

            ColumnLayout {
                id: composer

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                anchors.leftMargin: Tokens.padding.large
                spacing: Tokens.spacing.small

                RowLayout {
                    visible: AiChat.attachments.length > 0
                    spacing: Tokens.spacing.small

                    Repeater {
                        model: AiChat.attachments

                        Thumbnail {
                            id: thumbnail

                            required property int index
                            required property var modelData

                            source: `data:${modelData.mime};base64,${modelData.data}`

                            IconButton {
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.margins: Tokens.padding.extraSmall
                                type: IconButton.Filled
                                padding: 0
                                font: Tokens.font.icon.small
                                icon: "close"
                                onClicked: AiChat.detach(thumbnail.index)
                            }
                        }
                    }
                }

                StyledFlickable {
                    id: inputView

                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(input.implicitHeight, 120)
                    clip: true
                    flickableDirection: Flickable.VerticalFlick

                    TextArea.flickable: TextArea {
                        id: input

                        enabled: AiChat.hasKey
                        topPadding: Tokens.padding.small
                        bottomPadding: Tokens.padding.small
                        text: AiChat.draft
                        implicitHeight: contentHeight + topPadding + bottomPadding // not set by the template
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.Wrap
                        color: Colours.palette.m3onSurface
                        selectionColor: Qt.alpha(Colours.palette.m3primary, 0.4)
                        selectedTextColor: color
                        font: Tokens.font.body.medium
                        renderType: TextEdit.NativeRendering

                        Keys.onEscapePressed: focus = false
                        // Pastes an image, if any, and lets the text be pasted as usual.
                        Keys.onPressed: event => {
                            if (event.matches(StandardKey.Paste))
                                AiChat.paste();
                            else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
                                root.send();
                                event.accepted = true;
                            }
                        }
                        // Give the keyboard back when the launcher or the session menu takes over.
                        onActiveFocusChanged: {
                            if (!activeFocus && Window.active)
                                focus = false;
                        }
                        onFocusChanged: AiChat.editing = focus
                        onTextChanged: {
                            if (text !== AiChat.draft)
                                AiChat.draft = text;
                        }

                        StyledText {
                            y: input.topPadding
                            visible: !input.text && !input.preeditText
                            text: Tr.tr("Ask anything")
                            color: Colours.palette.m3onSurfaceVariant
                            font: input.font
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    IconButton {
                        type: IconButton.Text
                        disabled: !AiChat.hasKey
                        icon: "attach_file"
                        onClicked: AiChat.imagePicker.open()
                    }

                    Choice {
                        id: modelChoice

                        text: AiChat.models.find(m => m.id === AiChat.model)?.name ?? AiChat.model
                        onClicked: root.picking = "model"
                    }

                    Choice {
                        id: levelChoice

                        // TRANSLATORS: %1 = how much the model thinks: low, medium or high
                        text: Tr.tr("Thinking: %1").arg(root.levels[AiChat.level])
                        onClicked: root.picking = "level"
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    IconButton {
                        visible: list.count > 0
                        type: IconButton.Text
                        icon: "edit_square"
                        onClicked: {
                            AiChat.clear();
                            input.forceActiveFocus();
                        }
                    }

                    IconButton {
                        disabled: !AiChat.busy && (!AiChat.hasKey || (!input.text.trim() && !AiChat.attachments.length))
                        icon: AiChat.busy ? "stop" : "arrow_upward"
                        onClicked: AiChat.busy ? AiChat.stop() : root.send()
                    }
                }
            }
        }
    }

    // Closes the picker when clicking elsewhere.
    MouseArea {
        anchors.fill: parent
        visible: root.picking
        onClicked: root.picking = ""
    }

    // A list of choices above its button. Not caelestia's Menu, which once closed still covers the input with a strip.
    StyledRect {
        readonly property Item button: root.picking === "level" ? levelChoice : modelChoice
        readonly property point buttonPosition: root.picking ? button.mapToItem(root, 0, 0) : Qt.point(0, 0)

        objectName: "choices" // for the tests

        x: buttonPosition.x
        y: buttonPosition.y - height - Tokens.spacing.small
        visible: root.picking
        implicitWidth: Math.max(200, options.implicitWidth + Tokens.padding.extraSmall * 2)
        // Scrolls when the list is higher than the space above the button.
        implicitHeight: Math.min(options.implicitHeight + Tokens.padding.extraSmall * 2, buttonPosition.y - Tokens.spacing.small)
        radius: Tokens.rounding.large
        color: Colours.palette.m3surfaceContainerHigh

        StyledFlickable {
            id: optionsView

            anchors.fill: parent
            anchors.margins: Tokens.padding.extraSmall
            clip: true
            contentHeight: options.implicitHeight
            flickableDirection: Flickable.VerticalFlick

            ScrollBar.vertical: StyledScrollBar {
                flickable: optionsView
            }

            ColumnLayout {
                id: options

                width: optionsView.width
                spacing: 0

                Repeater {
                    model: {
                        if (root.picking === "level")
                            return Object.keys(root.levels).map(id => ({
                                        id,
                                        name: root.levels[id]
                                    }));
                        // The current model stays in the list, even if the API doesn't give it.
                        return AiChat.models.some(m => m.id === AiChat.model) ? AiChat.models : [
                            {
                                id: AiChat.model,
                                name: AiChat.model
                            },
                            ...AiChat.models];
                    }

                    StyledRect {
                        id: option

                        required property var modelData
                        readonly property bool current: modelData.id === (root.picking === "level" ? AiChat.level : AiChat.model)

                        Layout.fillWidth: true
                        implicitWidth: optionText.implicitWidth + Tokens.padding.medium * 2
                        implicitHeight: optionText.implicitHeight + Tokens.padding.medium * 2
                        radius: Tokens.rounding.medium
                        color: current ? Colours.palette.m3secondaryContainer : "transparent"

                        StateLayer {
                            color: Colours.palette.m3onSurface
                            onClicked: {
                                if (root.picking === "level")
                                    AiChat.level = option.modelData.id;
                                else
                                    AiChat.model = option.modelData.id;
                                root.picking = "";
                            }
                        }

                        StyledText {
                            id: optionText

                            anchors.verticalCenter: parent.verticalCenter
                            x: Tokens.padding.medium
                            text: option.modelData.name
                            color: option.current ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                        }
                    }
                }
            }
        }
    }

    component Message: Item {
        id: message

        required property int index
        required property string role
        required property string text
        required property string images
        required property bool done
        readonly property bool user: role === "user"
        readonly property var blocks: user ? [] : root.blocks(text)

        width: ListView.view.width
        implicitHeight: user ? userColumn.implicitHeight : modelRow.implicitHeight

        // Not a layout: one sized by its contents and limiting their width was 0 wide, so the questions didn't show.
        Column {
            id: userColumn

            anchors.right: parent.right
            visible: message.user
            spacing: Tokens.spacing.small

            Row {
                anchors.right: parent.right
                visible: message.images
                spacing: Tokens.spacing.small

                Repeater {
                    model: message.images ? message.images.split("\n") : []

                    Thumbnail {
                        required property string modelData

                        source: modelData
                    }
                }
            }

            StyledRect {
                anchors.right: parent.right
                visible: message.text
                width: Math.min(userText.implicitWidth, message.width * 0.75) + Tokens.padding.large * 2 // wraps past 3/4
                height: userText.height + Tokens.padding.small * 2
                radius: Tokens.rounding.large
                bottomRightRadius: Tokens.rounding.extraSmall
                color: Colours.palette.m3primaryContainer

                StyledText {
                    id: userText

                    x: Tokens.padding.large
                    y: Tokens.padding.small
                    width: parent.width - Tokens.padding.large * 2
                    text: message.text
                    color: Colours.palette.m3onPrimaryContainer
                    wrapMode: Text.Wrap
                }
            }
        }

        RowLayout {
            id: modelRow

            width: parent.width * 0.9
            visible: !message.user
            spacing: Tokens.spacing.medium

            MaterialIcon {
                Layout.alignment: Qt.AlignTop
                text: "auto_awesome"
                color: Colours.palette.m3primary
                fill: 1
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.extraSmall

                StyledText {
                    Layout.fillWidth: true
                    visible: !message.text
                    text: Tr.tr("Thinking...")
                    color: Colours.palette.m3onSurfaceVariant

                    SequentialAnimation on opacity {
                        running: !message.text
                        loops: Animation.Infinite

                        Anim {
                            to: 0.4
                            duration: 600
                        }
                        Anim {
                            to: 1
                            duration: 600
                        }
                    }
                }

                Repeater {
                    model: message.blocks.length // not the blocks, which would all be created again with each piece of the reply

                    StyledRect {
                        id: block

                        required property int index
                        readonly property bool code: message.blocks[index]?.code ?? false
                        readonly property string text: message.blocks[index]?.text ?? ""

                        objectName: code ? "code" : "prose" // for the tests

                        Layout.fillWidth: true
                        implicitHeight: blockRow.implicitHeight + blockRow.anchors.margins * 2
                        radius: Tokens.rounding.medium
                        color: code ? Colours.tPalette.m3surfaceContainer : "transparent"

                        RowLayout {
                            id: blockRow

                            anchors.fill: parent
                            anchors.margins: block.code ? Tokens.padding.medium : 0
                            spacing: Tokens.spacing.small

                            StyledText {
                                Layout.fillWidth: true
                                // Code too, as a block can turn into prose while the reply comes.
                                text: root.safeMarkdown(block.code ? block.text.replace(/\t/g, "    ") : block.text)
                                textFormat: block.code ? Text.PlainText : Text.MarkdownText
                                font: block.code ? Tokens.font.mono.small : Tokens.font.body.small
                                color: Colours.palette.m3onSurface
                                wrapMode: Text.Wrap
                                onLinkActivated: link => {
                                    if (/^https?:\/\//.test(link))
                                        Qt.openUrlExternally(link);
                                }
                            }

                            IconButton {
                                Layout.alignment: Qt.AlignTop
                                visible: block.code
                                disabled: !message.done
                                type: IconButton.Text
                                font: Tokens.font.icon.small
                                icon: "content_copy"
                                onClicked: Quickshell.clipboardText = block.text
                            }
                        }
                    }
                }

                IconButton {
                    visible: message.done
                    type: IconButton.Text
                    font: Tokens.font.icon.small
                    icon: "content_copy"
                    onClicked: Quickshell.clipboardText = message.text
                }
            }
        }
    }

    component Thumbnail: ClipRect {
        property alias source: image.source

        implicitWidth: 64
        implicitHeight: 48
        radius: Tokens.rounding.small
        color: Colours.tPalette.m3surfaceContainerHigh

        Image {
            id: image

            anchors.fill: parent
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 128
        }
    }

    component Choice: StyledRect {
        id: choice

        property alias text: label.text

        signal clicked

        // A long model name is cut, so the buttons always fit.
        implicitWidth: Math.min(choiceRow.implicitWidth, 240) + Tokens.padding.medium * 2
        implicitHeight: choiceRow.implicitHeight + Tokens.padding.small * 2
        radius: Tokens.rounding.full
        color: Colours.palette.m3secondaryContainer

        StateLayer {
            color: Colours.palette.m3onSecondaryContainer
            onClicked: choice.clicked()
        }

        RowLayout {
            id: choiceRow

            anchors.fill: parent
            anchors.leftMargin: Tokens.padding.medium
            anchors.rightMargin: Tokens.padding.medium
            spacing: Tokens.spacing.extraSmall

            StyledText {
                id: label

                Layout.fillWidth: true
                color: Colours.palette.m3onSecondaryContainer
                font: Tokens.font.label.small
                elide: Text.ElideRight
            }

            MaterialIcon {
                text: "expand_more"
                color: Colours.palette.m3onSecondaryContainer
            }
        }
    }
}
