pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates
import QtTest
import Quickshell
import Quickshell.Io
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.filedialog
import qs.modules.dashboard
import qs.services
import qs.utils

// Runs in the real dashboard, with a fake curl that replies with fixed events and records the request.
// check.sh gives it an empty home folder, so there is no API key at first.
ShellRoot {
    ScreenState {
        id: dashState

        modelData: Quickshell.screens[0]
        dashboard: true
    }

    FileDialog {
        id: dialog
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

            readonly property Content content: dashboard.item as Content
            readonly property int aiChatTab: content?.dashboardTabs.findIndex(t => t.iconName === "auto_awesome") ?? 0
            readonly property bool ready: dashboard.Window.window?.visible ?? false
            readonly property string dir: `${Paths.cache}/aichat-test`
            readonly property string key: "secret-key-123"
            readonly property string png: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="

            // Events in the format of the API, as documented. "SLEEP" pauses the fake curl for a second.
            readonly property string reply: [`data: {"candidates": [{"content": {"parts": [{"text": "Hello"}], "role": "model"}, "index": 0}], "modelVersion": "aichat-test"}`, "", `data: {"candidates": [{"content": {"parts": [{"text": " **world**", "thoughtSignature": "c2ln"}], "role": "model"}, "finishReason": "STOP", "index": 0}], "usageMetadata": {"promptTokenCount": 5, "candidatesTokenCount": 2, "totalTokenCount": 7}}`, ""].join("\n")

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

            function tab(): AiChatTab {
                return find(dashboard, i => i instanceof AiChatTab) as AiChatTab;
            }

            function input(): TextArea {
                return find(tab(), i => i instanceof TextArea) as TextArea;
            }

            function findText(item: Item, text: string): Item {
                return find(item, i => i.visible && i instanceof StyledText && i.text === text);
            }

            function button(icon: string): IconButton {
                return find(tab(), i => i.visible && i instanceof IconButton && i.icon === icon) as IconButton;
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
                });
                process.running = true;
                tryVerify(() => !process.running);
                process.destroy();
            }

            function type(text: string): void {
                for (const c of text)
                    c === "\n" ? keyClick(Qt.Key_Return) : keyClick(c);
            }

            // Types a message, sends it and waits for the end of the reply.
            function ask(text: string): void {
                mouseClick(input());
                type(`${text}\n`);
                tryVerify(() => !AiChat.busy);
            }

            function body(): var {
                return JSON.parse(read("body"));
            }

            function args(): string {
                return read("args");
            }

            function choices(): Item {
                return find(tab(), i => i.objectName === "choices");
            }

            // Clicks the button of a list of choices, then one of them.
            function choose(current: string, item: string): void {
                mouseClick(findText(tab(), current));
                tryVerify(() => choices().visible);
                wait(100); // the list is laid out on the next frame
                mouseClick(findText(choices(), item));
                tryVerify(() => !choices().visible);
            }

            // An event of the API with a piece of the reply.
            function event(text: string): string {
                return `data: ${JSON.stringify({
                    candidates: [
                        {
                            content: {
                                parts: [
                                    {
                                        text
                                    }
                                ]
                            }
                        }
                    ]
                })}`;
            }

            // The blocks of the reply shown, from top to bottom: "code" or "prose".
            function shownBlocks(name: string): list<Item> {
                const found = [];
                find(tab(), i => {
                    if (i.visible && i.objectName === name)
                        found.push(i);
                    return false;
                });
                return found;
            }

            function blockText(block: Item): StyledText {
                return find(block, i => i instanceof StyledText) as StyledText;
            }

            function blockButton(block: Item): IconButton {
                return find(block, i => i instanceof IconButton) as IconButton;
            }

            function setReply(text: string, code: int): void {
                write("reply", text);
                write("code", `${code ?? 0}`);
            }

            function check(actual: var, expected: var): void {
                if (actual !== expected)
                    throw new Error(`got ${JSON.stringify(actual)}, expected ${JSON.stringify(expected)}`);
            }

            // QtTest's own runner prints nothing outside qmltestrunner, which can't load caelestia.
            function run(): void {
                let failed = 0;
                Weather.ipApiBlockedUntil = Infinity; // no request
                dashboard.Window.window.requestActivate();
                tryVerify(() => dashboard.Window.active);
                write("curl", `#!/bin/sh
d='${dir}'
printf '%s\\n' "$@" > "$d/args"
case "$*" in
*streamGenerateContent*) cat > "$d/body"; f=reply ;;
*) f=models ;;
esac
while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in SLEEP) sleep 1 ;; *) printf '%s\\n' "$line" ;; esac
done < "$d/$f"
exit "$(cat "$d/code")"
`);
                // The clipboard has the types listed in the file "types", and the image.
                write("wl-paste", `#!/bin/sh
case "$1" in
--list-types) cat '${dir}/types' ;;
--type) cat '${dir}/image.png' ;;
esac
`);
                exec("chmod", "+x", `${dir}/curl`, `${dir}/wl-paste`);
                AiChat.curl = `${dir}/curl`;
                AiChat.wlPaste = `${dir}/wl-paste`;
                write("models", JSON.stringify({
                    models: [
                        {
                            name: "models/gemini-flash-latest",
                            displayName: "Gemini Flash Latest",
                            supportedGenerationMethods: ["generateContent"],
                            thinking: true
                        },
                        {
                            name: "models/gemini-9-pro",
                            displayName: "Gemini 9 Pro",
                            supportedGenerationMethods: ["generateContent", "countTokens"],
                            thinking: true
                        },
                        {
                            name: "models/gemini-9-flash-image",
                            displayName: "Gemini 9 Flash Image",
                            supportedGenerationMethods: ["generateContent"],
                            thinking: true
                        },
                        {
                            name: "models/gemini-old",
                            displayName: "Gemini Old",
                            supportedGenerationMethods: ["generateContent"]
                        },
                        {
                            name: "models/gemini-2.5-flash",
                            displayName: "Gemini 2.5 Flash",
                            supportedGenerationMethods: ["generateContent"],
                            thinking: true
                        },
                        {
                            name: "models/gemini-embedding-9",
                            displayName: "Gemini Embedding",
                            supportedGenerationMethods: ["embedContent"]
                        }
                    ]
                }));
                exec("sh", "-c", `echo ${png} | base64 -d > '${dir}/image.png' && echo text > '${dir}/notes.txt'`);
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
                    AiChat.stop();
                    tryVerify(() => !AiChat.busy);
                    dashboard.active = false;
                }
                Qt.exit(failed ? 1 : 0);
            }

            function init(): void {
                AiChat.clear();
                AiChat.draft = "";
                AiChat.attachments = [];
                AiChat.model = "gemini-flash-latest";
                AiChat.level = "medium";
                setReply(reply);
                dashboard.active = true;
                dashState.dashboardTab = aiChatTab;
                tryVerify(() => tab()?.width > 0);
                wait(1000); // opening animations
            }

            // Runs first, before the key exists.
            function test_no_key(): void {
                check(AiChat.hasKey, false);
                check(!!findText(tab(), "No Gemini API key"), true);
                check(input().enabled, false);
                AiChat.send("a");
                check(AiChat.messages.count, 0);
                // Read the next time the dashboard opens, without restarting the shell.
                write(AiChat.keyPath, `${key}\n`);
                dashboard.active = false;
                dashboard.active = true;
                tryVerify(() => AiChat.hasKey);
                tryVerify(() => findText(tab(), "What do you want to know?"));
                tryVerify(() => AiChat.models.length > 0);
            }

            function test_send(): void {
                ask("Hi");
                check(AiChat.messages.count, 2);
                const question = findText(tab(), "Hi");
                check(question.width > 0 && question.height > 0, true); // was 0 wide
                check(question.mapToItem(tab(), question.width, 0).x > tab().width * 0.9, true); // on the right
                tryVerify(() => find(tab(), i => i.visible && i instanceof StyledText && i.textFormat === Text.MarkdownText && i.text === "Hello **world**"));
                check(input().text, "");
                check(JSON.stringify(body()), JSON.stringify({
                    contents: [
                        {
                            role: "user",
                            parts: [
                                {
                                    text: "Hi"
                                }
                            ]
                        }
                    ],
                    generationConfig: {
                        thinkingConfig: {
                            thinkingLevel: "MEDIUM"
                        }
                    }
                }));
                check(args().includes("/models/gemini-flash-latest:streamGenerateContent?alt=sse\n"), true);
            }

            // The key is read by curl from its file, never put in its arguments, which any user can see.
            function test_key_not_in_arguments(): void {
                ask("Hi");
                check(args().includes(key), false);
                check(args().includes(`key@${AiChat.keyPath}\n`), true);
                check(args().includes("x-goog-api-key: {{key:trim}}\n"), true);
            }

            // The parts of each reply are sent back as received, with their thought signatures.
            function test_conversation(): void {
                ask("Hi");
                ask("And then?");
                const contents = body().contents;
                check(contents.map(c => c.role).join(), "user,model,user");
                check(JSON.stringify(contents[1].parts), JSON.stringify([
                    {
                        text: "Hello"
                    },
                    {
                        text: " **world**",
                        thoughtSignature: "c2ln"
                    }
                ]));
                check(contents[2].parts[0].text, "And then?");
            }

            // A long question wraps at three quarters of the width.
            function test_long_question(): void {
                const text = "word ".repeat(100).trim();
                ask(text);
                const question = findText(tab(), text);
                check(question.width > tab().width / 2 && question.width <= tab().width * 0.75, true);
                check(question.height > question.font.pixelSize * 2, true);
            }

            function test_new_line(): void {
                mouseClick(input());
                type("a");
                keyClick(Qt.Key_Return, Qt.ShiftModifier);
                type("b");
                check(AiChat.messages.count, 0);
                check(/^a[\n\u2028]b$/.test(input().text), true);
                keyClick(Qt.Key_Return);
                tryVerify(() => !AiChat.busy);
                check(AiChat.messages.count, 2);
            }

            function test_empty_message(): void {
                mouseClick(input());
                type("  \n");
                check(AiChat.messages.count, 0);
                check(button("arrow_upward").disabled, true);
            }

            function test_stop(): void {
                setReply(["data: {\"candidates\": [{\"content\": {\"parts\": [{\"text\": \"Hel\"}]}}]}", "", "SLEEP", "SLEEP", "data: {\"candidates\": [{\"content\": {\"parts\": [{\"text\": \"lo\"}]}}]}"].join("\n"));
                mouseClick(input());
                type("Hi\n");
                tryVerify(() => AiChat.messages.count === 2 && AiChat.messages.get(1).text === "Hel");
                check(AiChat.busy, true);
                mouseClick(button("stop"));
                tryVerify(() => !AiChat.busy);
                // What came is kept, and sent with the next message.
                check(AiChat.messages.get(1).text, "Hel");
                check(AiChat.messages.get(1).done, true);
                check(AiChat.error, "");
                setReply(reply);
                ask("Go on");
                check(body().contents[1].parts[0].text, "Hel");
            }

            // Nothing came, so the message goes back to the input, to send again.
            function test_stop_before_reply(): void {
                setReply("SLEEP\nSLEEP\nSLEEP");
                mouseClick(input());
                type("Hi\n");
                tryVerify(() => AiChat.busy);
                mouseClick(button("stop"));
                tryVerify(() => !AiChat.busy);
                check(AiChat.messages.count, 0);
                check(input().text, "Hi");
                check(AiChat.error, "");
            }

            // Recorded from the API with an invalid key.
            function test_api_error(): void {
                setReply(`{
  "error": {
    "code": 400,
    "message": "API key not valid. Please pass a valid API key.",
    "status": "INVALID_ARGUMENT",
    "details": [
      {
        "@type": "type.googleapis.com/google.rpc.ErrorInfo",
        "reason": "API_KEY_INVALID",
        "domain": "googleapis.com",
        "metadata": {
          "service": "generativelanguage.googleapis.com"
        }
      },
      {
        "@type": "type.googleapis.com/google.rpc.LocalizedMessage",
        "locale": "en-US",
        "message": "API key not valid. Please pass a valid API key."
      }
    ]
  }
}`, 22);
                AiChat.attachFile(`${dir}/image.png`);
                tryVerify(() => AiChat.attachments.length === 1);
                ask("Hi");
                check(AiChat.error, "API key not valid. Please pass a valid API key.");
                check(!!findText(tab(), AiChat.error), true);
                check(AiChat.messages.count, 0);
                check(input().text, "Hi");
                check(AiChat.attachments.length, 1);
                // The failed message is not sent twice.
                setReply(reply);
                keyClick(Qt.Key_Return);
                tryVerify(() => !AiChat.busy);
                check(body().contents.length, 1);
                check(AiChat.error, "");
            }

            function test_error_in_list(): void {
                setReply(`[{"error": {"code": 429, "message": "Quota exceeded.", "status": "RESOURCE_EXHAUSTED"}}]`, 22);
                ask("Hi");
                check(AiChat.error, "Quota exceeded.");
            }

            function test_network_error(): void {
                setReply("", 6);
                ask("Hi");
                check(AiChat.error, "curl failed with code 6");
            }

            function test_blocked(): void {
                setReply(`data: {"promptFeedback": {"blockReason": "SAFETY"}}`);
                ask("Hi");
                check(AiChat.error, "The model refused to answer: SAFETY");
                check(AiChat.messages.count, 0);
            }

            // The reason stays out of the reply, or it would be copied with the code.
            function test_stopped_by_model(): void {
                setReply(`data: {"candidates": [{"content": {"parts": [{"text": "\`\`\`\\nls"}]}, "finishReason": "RECITATION"}]}`);
                ask("Hi");
                check(AiChat.messages.get(1).text, "```\nls");
                check(AiChat.error, "Stopped by the model: RECITATION");
            }

            function test_image(): void {
                AiChat.attachFile(`${dir}/image.png`);
                tryVerify(() => AiChat.attachments.length === 1);
                check(!!find(tab(), i => i.visible && i instanceof Image && i.source.toString().startsWith("data:image/png;base64,")), true);
                ask("What is it?");
                check(AiChat.attachments.length, 0);
                check(JSON.stringify(body().contents[0].parts), JSON.stringify([
                    {
                        inline_data: {
                            mime_type: "image/png",
                            data: png
                        }
                    },
                    {
                        text: "What is it?"
                    }
                ]));
                check(AiChat.messages.get(0).images, `data:image/png;base64,${png}`);
                const list = find(tab(), i => i instanceof StyledListView);
                check(!!find(list, i => i.visible && i instanceof Image && i.width > 0), true); // shown in the chat
                // An image alone can be sent.
                AiChat.attachFile(`${dir}/image.png`);
                tryVerify(() => AiChat.attachments.length === 1);
                mouseClick(button("arrow_upward"));
                tryVerify(() => !AiChat.busy);
                check(JSON.stringify(body().contents[2].parts.map(p => Object.keys(p))), JSON.stringify([["inline_data"]]));
            }

            function test_paste_image(): void {
                write("types", "text/html\nimage/png\n");
                mouseClick(input());
                keyClick(Qt.Key_V, Qt.ControlModifier);
                tryVerify(() => AiChat.attachments.length === 1);
                check(AiChat.attachments[0].mime, "image/png");
                check(AiChat.attachments[0].data, png);
                // Without an image, nothing is attached.
                AiChat.attachments = [];
                write("types", "text/plain\n");
                keyClick(Qt.Key_V, Qt.ControlModifier);
                wait(500);
                check(AiChat.attachments.length, 0);
                check(AiChat.error, "");
            }

            function test_remove_image(): void {
                AiChat.attachFile(`${dir}/image.png`);
                tryVerify(() => AiChat.attachments.length === 1);
                wait(100);
                mouseClick(button("close"));
                check(AiChat.attachments.length, 0);
            }

            function test_not_an_image(): void {
                AiChat.attachFile(`${dir}/notes.txt`);
                tryVerify(() => AiChat.error);
                check(AiChat.error, "Unsupported image type: text/plain");
                check(AiChat.attachments.length, 0);
            }

            function test_large_image(): void {
                AiChat.attach("image/png", "A".repeat(19e6));
                check(AiChat.error, "This image is too large, the limit is 13 MB.");
                check(AiChat.attachments.length, 0);
                // Each one fits, but not the whole chat, which is sent each time.
                AiChat.attach("image/png", "A".repeat(10e6));
                ask("Hi");
                check(body().contents[0].parts[0].inline_data.data.length, 10e6); // all of it went through stdin
                AiChat.attach("image/png", "A".repeat(10e6));
                mouseClick(input());
                keyClick(Qt.Key_Return);
                check(AiChat.error, "Too many images in this chat. Start a new chat.");
                check(AiChat.messages.count, 2);
                check(AiChat.attachments.length, 1);
            }

            // Without the models for images or embeddings, nor those that can't think.
            function test_models(): void {
                check(JSON.stringify(AiChat.models.map(m => m.id)), JSON.stringify(["gemini-flash-latest", "gemini-9-pro"]));
                choose("Gemini Flash Latest", "Gemini 9 Pro");
                check(AiChat.model, "gemini-9-pro");
                check(!!findText(tab(), "Gemini 9 Pro"), true);
                ask("Hi");
                check(args().includes("/models/gemini-9-pro:streamGenerateContent"), true);
            }

            // A long list scrolls instead of going past the top of the tab.
            function test_long_model_list(): void {
                const models = AiChat.models;
                AiChat.models = Array.from({
                    length: 30
                }, (_, i) => ({
                            id: `gemini-${i}`,
                            name: `Model ${i}`
                        }));
                AiChat.model = "gemini-0";
                try {
                    mouseClick(findText(tab(), "Model 0"));
                    tryVerify(() => choices().visible);
                    wait(100);
                    check(choices().mapToItem(tab(), 0, 0).y >= 0, true);
                    mouseClick(findText(choices(), "Model 1"));
                    check(AiChat.model, "gemini-1");
                    mouseClick(findText(tab(), "Model 1"));
                    tryVerify(() => choices().visible);
                    const view = find(choices(), i => i instanceof StyledFlickable) as StyledFlickable;
                    view.contentY = view.contentHeight - view.height;
                    wait(100);
                    mouseClick(findText(choices(), "Model 29"));
                    check(AiChat.model, "gemini-29");
                } finally {
                    AiChat.models = models;
                }
            }

            // A model that the API doesn't list stays in the list.
            function test_unlisted_model(): void {
                AiChat.model = "gemini-custom";
                choose("gemini-custom", "Gemini Flash Latest");
                check(AiChat.model, "gemini-flash-latest");
            }

            // The list closes when clicking elsewhere, without changing the model.
            function test_close_list(): void {
                mouseClick(findText(tab(), "Gemini Flash Latest"));
                tryVerify(() => choices().visible);
                mouseClick(input());
                check(choices().visible, false);
                check(AiChat.model, "gemini-flash-latest");
                // The input works again.
                ask("Hi");
                check(AiChat.messages.count, 2);
            }

            // Kept when the shell restarts.
            function test_saved_choices(): void {
                choose("Thinking: Medium", "High");
                choose("Gemini Flash Latest", "Gemini 9 Pro");
                tryVerify(() => {
                    const saved = JSON.parse(read(`${Paths.state}/aichat.json`) || "{}");
                    return saved.model === "gemini-9-pro" && saved.level === "high";
                });
                // A second service, which loads the file as when the shell starts.
                const service = Qt.createComponent("services/AiChat.qml").createObject(test, {
                    curl: AiChat.curl
                });
                tryVerify(() => service.model === "gemini-9-pro");
                check(service.level, "high");
                service.destroy();
            }

            function test_thinking_level(): void {
                choose("Thinking: Medium", "High");
                check(AiChat.level, "high");
                ask("Hi");
                check(body().generationConfig.thinkingConfig.thinkingLevel, "HIGH");
                check(!!findText(tab(), "Thinking: High"), true);
            }

            function test_new_chat(): void {
                ask("Hi");
                mouseClick(button("edit_square"));
                check(AiChat.messages.count, 0);
                tryVerify(() => findText(tab(), "What do you want to know?"));
                check(input().activeFocus, true);
                ask("Hello");
                check(body().contents.length, 1);
            }

            // Rich text would load the images of a reply, and so send data to any address. The last two
            // look like code to a simple parser, but not to Markdown.
            function test_no_images_in_reply(): void {
                const text = "<img src=\"https://example.com/a\"> ![a](https://example.com/b) `Vec<i32>` \\`![c](https://example.com/c)`\n````\n```\n![d](https://example.com/d)\n````";
                setReply(event(text));
                ask("Hi");
                const [prose, end] = shownBlocks("prose");
                check(end, undefined);
                check(blockText(prose).textFormat, Text.MarkdownText);
                const shown = blockText(prose).text;
                check(/!\[|<[a-z/!?]/i.test(shown), false);
                check(shown.replace(/\u200b/g, ""), text.split("\n````")[0]); // otherwise the same
                const [code] = shownBlocks("code");
                check(blockText(code).textFormat, Text.PlainText);
                check(blockText(code).text, "```\n!\u200b[d](https://example.com/d)");
                check(AiChat.messages.get(1).text, text); // copied as it is
            }

            function test_copy(): void {
                ask("Hi");
                mouseClick(button("content_copy"));
                check(Quickshell.clipboardText, "Hello **world**");
            }

            // Each block of code has its own button, which copies it alone, exactly and without a final new line.
            function test_copy_code(): void {
                const code = "if a <b> && ![c]:\n\tprint('d')\n\n    # **e**";
                setReply(event(`Save **this**:\n\n\`\`\`python\n${code}\n\`\`\`\nThen run:\n~~~\npython a.py\n~~~\nDone`));
                ask("Hi");
                const blocks = shownBlocks("code");
                check(blocks.length, 2);
                check(blockText(blocks[0]).textFormat, Text.PlainText);
                check(blockText(blocks[0]).text.replace(/\u200b/g, ""), code.replace("\t", "    "));
                check(shownBlocks("prose").map(b => blockText(b).text).join("|"), "Save **this**:\n|Then run:|Done");
                wait(100); // laid out on the next frame
                check(blocks[1].y >= blocks[0].y + blocks[0].height, true);
                check(blocks[0].height >= blockText(blocks[0]).contentHeight, true);
                mouseClick(blockButton(blocks[0]));
                check(Quickshell.clipboardText, code);
                mouseClick(blockButton(blocks[1]));
                check(Quickshell.clipboardText, "python a.py");
            }

            // A long line wraps, and leaves room for the button.
            function test_long_code(): void {
                setReply(event(`\`\`\`\n${"a".repeat(500)}\n\`\`\``));
                ask("Hi");
                wait(100);
                const [block] = shownBlocks("code");
                const text = blockText(block);
                check(text.lineCount > 1, true);
                check(text.contentWidth <= text.width, true);
                check(blockButton(block).x >= text.x + text.width, true);
                check(blockButton(block).mapToItem(block, blockButton(block).width, 0).x <= block.width, true);
            }

            // While the reply comes, the code already shows, but can't be copied before it is complete.
            function test_code_while_replying(): void {
                setReply([event("Run:\n```sh\nls"), "", "SLEEP", "SLEEP", event(" -l\n```\n")].join("\n"));
                mouseClick(input());
                type("Hi\n");
                tryVerify(() => shownBlocks("code").length === 1);
                const [block] = shownBlocks("code");
                check(blockText(block).text, "ls");
                check(blockButton(block).disabled, true);
                tryVerify(() => !AiChat.busy);
                check(shownBlocks("code")[0], block); // not created again
                check(blockText(block).text, "ls -l");
                check(blockButton(block).disabled, false);
            }

            function test_blocks(): void {
                const cases = [
                    // No code, or only inline.
                    ["", []], ["a\n\nb", ["a\n\nb"]], ["Use `ls`", ["Use `ls`"]], ["```ls``` lists", ["```ls``` lists"]],
                    // A fence ends with one at least as long, of the same kind.
                    ["````md\n```sh\nls\n```\n~~~~\n`````\nb", [["```sh\nls\n```\n~~~~"], "b"]],
                    // In a list, the code and what follows lose the indentation of the fence, and only it.
                    ["1. Run:\n\n    ```sh\n    if a\n      b\n    ```\n\n    Then:\n2. c\n    - d", ["1. Run:\n", ["if a\n  b"], "\nThen:\n\n2. c\n    - d"]],
                    // Back to a list inside another one.
                    ["1.  a\n    *   b\n        ```\n        ls\n        ```\n    *   c\n    *   d", ["1.  a\n    *   b", ["ls"], "\n*   c\n*   d"]],
                    // A fence indented by 4 spaces or more belongs to the code.
                    ["```py\na\n    ```\n    b\n    ```\nc\n```\nd", [["a\n    ```\n    b\n    ```\nc"], "d"]],
                    // On the line of the bullet.
                    ["- ```sh\n  ls\n  ```\n- b", ["- ", ["ls"], "\n- b"]],
                    // Empty.
                    ["a\n```\n```\nb", ["a", "b"]]];
                for (const [text, expected] of cases)
                    check(JSON.stringify(tab().blocks(text).map(b => b.code ? [b.text] : b.text)), JSON.stringify(expected));
            }

            // While this is true, the dashboard has the keyboard.
            function test_editing(): void {
                check(AiChat.editing, false);
                mouseClick(input());
                check(AiChat.editing, true);
                keyClick(Qt.Key_Escape);
                check(AiChat.editing, false);
                mouseClick(input());
                dashState.dashboardTab = 0;
                tryVerify(() => !AiChat.editing);
            }

            // The tab is unloaded when the dashboard closes, but the reply and the draft go on.
            function test_closed_dashboard(): void {
                setReply(["SLEEP", reply].join("\n"));
                mouseClick(input());
                type("Hi\n");
                dashboard.active = false;
                tryVerify(() => !AiChat.busy, 5000);
                check(AiChat.messages.get(1).text, "Hello **world**");
                AiChat.draft = "draft";
                dashboard.active = true;
                tryVerify(() => tab()?.width > 0);
                tryVerify(() => findText(tab(), "Hi"));
                check(input().text, "draft");
            }

            when: false
            onReadyChanged: Qt.callLater(run)
        }
    }
}
