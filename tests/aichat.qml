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
            readonly property int geminiTab: content?.dashboardTabs.findIndex(t => t.iconName === "auto_awesome") ?? 0
            readonly property bool ready: dashboard.Window.window?.visible ?? false
            readonly property string dir: `${Paths.cache}/gemini-test`
            readonly property string key: "secret-key-123"
            readonly property string png: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="

            // Events in the format of the API, as documented. "SLEEP" pauses the fake curl for a second.
            readonly property string reply: [`data: {"candidates": [{"content": {"parts": [{"text": "Hello"}], "role": "model"}, "index": 0}], "modelVersion": "gemini-test"}`, "", `data: {"candidates": [{"content": {"parts": [{"text": " **world**", "thoughtSignature": "c2ln"}], "role": "model"}, "finishReason": "STOP", "index": 0}], "usageMetadata": {"promptTokenCount": 5, "candidatesTokenCount": 2, "totalTokenCount": 7}}`, ""].join("\n")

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

            function tab(): GeminiTab {
                return find(dashboard, i => i instanceof GeminiTab) as GeminiTab;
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
                tryVerify(() => !Gemini.busy);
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
                Gemini.curl = `${dir}/curl`;
                Gemini.wlPaste = `${dir}/wl-paste`;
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
                    Gemini.stop();
                    tryVerify(() => !Gemini.busy);
                    dashboard.active = false;
                }
                Qt.exit(failed ? 1 : 0);
            }

            function init(): void {
                Gemini.clear();
                Gemini.draft = "";
                Gemini.attachments = [];
                Gemini.model = "gemini-flash-latest";
                Gemini.level = "medium";
                setReply(reply);
                dashboard.active = true;
                dashState.dashboardTab = geminiTab;
                tryVerify(() => tab()?.width > 0);
                wait(1000); // opening animations
            }

            // Runs first, before the key exists.
            function test_no_key(): void {
                check(Gemini.hasKey, false);
                check(!!findText(tab(), "No Gemini API key"), true);
                check(input().enabled, false);
                Gemini.send("a");
                check(Gemini.messages.count, 0);
                // Read the next time the dashboard opens, without restarting the shell.
                write(Gemini.keyPath, `${key}\n`);
                dashboard.active = false;
                dashboard.active = true;
                tryVerify(() => Gemini.hasKey);
                tryVerify(() => findText(tab(), "What do you want to know?"));
                tryVerify(() => Gemini.models.length > 0);
            }

            function test_send(): void {
                ask("Hi");
                check(Gemini.messages.count, 2);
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
                check(args().includes(`key@${Gemini.keyPath}\n`), true);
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
                check(Gemini.messages.count, 0);
                check(/^a[\n\u2028]b$/.test(input().text), true);
                keyClick(Qt.Key_Return);
                tryVerify(() => !Gemini.busy);
                check(Gemini.messages.count, 2);
            }

            function test_empty_message(): void {
                mouseClick(input());
                type("  \n");
                check(Gemini.messages.count, 0);
                check(button("arrow_upward").disabled, true);
            }

            function test_stop(): void {
                setReply(["data: {\"candidates\": [{\"content\": {\"parts\": [{\"text\": \"Hel\"}]}}]}", "", "SLEEP", "SLEEP", "data: {\"candidates\": [{\"content\": {\"parts\": [{\"text\": \"lo\"}]}}]}"].join("\n"));
                mouseClick(input());
                type("Hi\n");
                tryVerify(() => Gemini.messages.count === 2 && Gemini.messages.get(1).text === "Hel");
                check(Gemini.busy, true);
                mouseClick(button("stop"));
                tryVerify(() => !Gemini.busy);
                // What came is kept, and sent with the next message.
                check(Gemini.messages.get(1).text, "Hel");
                check(Gemini.messages.get(1).done, true);
                check(Gemini.error, "");
                setReply(reply);
                ask("Go on");
                check(body().contents[1].parts[0].text, "Hel");
            }

            // Nothing came, so the message goes back to the input, to send again.
            function test_stop_before_reply(): void {
                setReply("SLEEP\nSLEEP\nSLEEP");
                mouseClick(input());
                type("Hi\n");
                tryVerify(() => Gemini.busy);
                mouseClick(button("stop"));
                tryVerify(() => !Gemini.busy);
                check(Gemini.messages.count, 0);
                check(input().text, "Hi");
                check(Gemini.error, "");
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
                Gemini.attachFile(`${dir}/image.png`);
                tryVerify(() => Gemini.attachments.length === 1);
                ask("Hi");
                check(Gemini.error, "API key not valid. Please pass a valid API key.");
                check(!!findText(tab(), Gemini.error), true);
                check(Gemini.messages.count, 0);
                check(input().text, "Hi");
                check(Gemini.attachments.length, 1);
                // The failed message is not sent twice.
                setReply(reply);
                keyClick(Qt.Key_Return);
                tryVerify(() => !Gemini.busy);
                check(body().contents.length, 1);
                check(Gemini.error, "");
            }

            function test_error_in_list(): void {
                setReply(`[{"error": {"code": 429, "message": "Quota exceeded.", "status": "RESOURCE_EXHAUSTED"}}]`, 22);
                ask("Hi");
                check(Gemini.error, "Quota exceeded.");
            }

            function test_network_error(): void {
                setReply("", 6);
                ask("Hi");
                check(Gemini.error, "curl failed with code 6");
            }

            function test_blocked(): void {
                setReply(`data: {"promptFeedback": {"blockReason": "SAFETY"}}`);
                ask("Hi");
                check(Gemini.error, "Gemini refused to answer: SAFETY");
                check(Gemini.messages.count, 0);
            }

            function test_stopped_by_gemini(): void {
                setReply(`data: {"candidates": [{"content": {"parts": [{"text": "Hel"}]}, "finishReason": "RECITATION"}]}`);
                ask("Hi");
                check(Gemini.messages.get(1).text, "Hel\n\n*Stopped by Gemini: RECITATION*");
                check(Gemini.error, "");
            }

            function test_image(): void {
                Gemini.attachFile(`${dir}/image.png`);
                tryVerify(() => Gemini.attachments.length === 1);
                check(!!find(tab(), i => i.visible && i instanceof Image && i.source.toString().startsWith("data:image/png;base64,")), true);
                ask("What is it?");
                check(Gemini.attachments.length, 0);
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
                check(Gemini.messages.get(0).images, `data:image/png;base64,${png}`);
                const list = find(tab(), i => i instanceof StyledListView);
                check(!!find(list, i => i.visible && i instanceof Image && i.width > 0), true); // shown in the chat
                // An image alone can be sent.
                Gemini.attachFile(`${dir}/image.png`);
                tryVerify(() => Gemini.attachments.length === 1);
                mouseClick(button("arrow_upward"));
                tryVerify(() => !Gemini.busy);
                check(JSON.stringify(body().contents[2].parts.map(p => Object.keys(p))), JSON.stringify([["inline_data"]]));
            }

            function test_paste_image(): void {
                write("types", "text/html\nimage/png\n");
                mouseClick(input());
                keyClick(Qt.Key_V, Qt.ControlModifier);
                tryVerify(() => Gemini.attachments.length === 1);
                check(Gemini.attachments[0].mime, "image/png");
                check(Gemini.attachments[0].data, png);
                // Without an image, nothing is attached.
                Gemini.attachments = [];
                write("types", "text/plain\n");
                keyClick(Qt.Key_V, Qt.ControlModifier);
                wait(500);
                check(Gemini.attachments.length, 0);
                check(Gemini.error, "");
            }

            function test_remove_image(): void {
                Gemini.attachFile(`${dir}/image.png`);
                tryVerify(() => Gemini.attachments.length === 1);
                wait(100);
                mouseClick(button("close"));
                check(Gemini.attachments.length, 0);
            }

            function test_not_an_image(): void {
                Gemini.attachFile(`${dir}/notes.txt`);
                tryVerify(() => Gemini.error);
                check(Gemini.error, "Unsupported image type: text/plain");
                check(Gemini.attachments.length, 0);
            }

            function test_large_image(): void {
                Gemini.attach("image/png", "A".repeat(19e6));
                check(Gemini.error, "This image is too large, the limit is 13 MB.");
                check(Gemini.attachments.length, 0);
                // Each one fits, but not the whole chat, which is sent each time.
                Gemini.attach("image/png", "A".repeat(10e6));
                ask("Hi");
                check(body().contents[0].parts[0].inline_data.data.length, 10e6); // all of it went through stdin
                Gemini.attach("image/png", "A".repeat(10e6));
                mouseClick(input());
                keyClick(Qt.Key_Return);
                check(Gemini.error, "Too many images in this chat for Gemini. Start a new chat.");
                check(Gemini.messages.count, 2);
                check(Gemini.attachments.length, 1);
            }

            // Without the models for images or embeddings, nor those that can't think.
            function test_models(): void {
                check(JSON.stringify(Gemini.models.map(m => m.id)), JSON.stringify(["gemini-flash-latest", "gemini-9-pro"]));
                choose("Gemini Flash Latest", "Gemini 9 Pro");
                check(Gemini.model, "gemini-9-pro");
                check(!!findText(tab(), "Gemini 9 Pro"), true);
                ask("Hi");
                check(args().includes("/models/gemini-9-pro:streamGenerateContent"), true);
            }

            // A long list scrolls instead of going past the top of the tab.
            function test_long_model_list(): void {
                const models = Gemini.models;
                Gemini.models = Array.from({
                    length: 30
                }, (_, i) => ({
                            id: `gemini-${i}`,
                            name: `Model ${i}`
                        }));
                Gemini.model = "gemini-0";
                try {
                    mouseClick(findText(tab(), "Model 0"));
                    tryVerify(() => choices().visible);
                    wait(100);
                    check(choices().mapToItem(tab(), 0, 0).y >= 0, true);
                    mouseClick(findText(choices(), "Model 1"));
                    check(Gemini.model, "gemini-1");
                    mouseClick(findText(tab(), "Model 1"));
                    tryVerify(() => choices().visible);
                    const view = find(choices(), i => i instanceof StyledFlickable) as StyledFlickable;
                    view.contentY = view.contentHeight - view.height;
                    wait(100);
                    mouseClick(findText(choices(), "Model 29"));
                    check(Gemini.model, "gemini-29");
                } finally {
                    Gemini.models = models;
                }
            }

            // A model that the API doesn't list stays in the list.
            function test_unlisted_model(): void {
                Gemini.model = "gemini-custom";
                choose("gemini-custom", "Gemini Flash Latest");
                check(Gemini.model, "gemini-flash-latest");
            }

            // The list closes when clicking elsewhere, without changing the model.
            function test_close_list(): void {
                mouseClick(findText(tab(), "Gemini Flash Latest"));
                tryVerify(() => choices().visible);
                mouseClick(input());
                check(choices().visible, false);
                check(Gemini.model, "gemini-flash-latest");
                // The input works again.
                ask("Hi");
                check(Gemini.messages.count, 2);
            }

            // Kept when the shell restarts.
            function test_saved_choices(): void {
                choose("Thinking: Medium", "High");
                choose("Gemini Flash Latest", "Gemini 9 Pro");
                tryVerify(() => {
                    const saved = JSON.parse(read(`${Paths.state}/gemini.json`) || "{}");
                    return saved.model === "gemini-9-pro" && saved.level === "high";
                });
                // A second service, which loads the file as when the shell starts.
                const service = Qt.createComponent("services/Gemini.qml").createObject(test, {
                    curl: Gemini.curl
                });
                tryVerify(() => service.model === "gemini-9-pro");
                check(service.level, "high");
                service.destroy();
            }

            function test_thinking_level(): void {
                choose("Thinking: Medium", "High");
                check(Gemini.level, "high");
                ask("Hi");
                check(body().generationConfig.thinkingConfig.thinkingLevel, "HIGH");
                check(!!findText(tab(), "Thinking: High"), true);
            }

            function test_new_chat(): void {
                ask("Hi");
                mouseClick(button("edit_square"));
                check(Gemini.messages.count, 0);
                tryVerify(() => findText(tab(), "What do you want to know?"));
                check(input().activeFocus, true);
                ask("Hello");
                check(body().contents.length, 1);
            }

            // Rich text would load the images of a reply, and so send data to any address. The last two
            // look like code to a simple parser, but not to Markdown.
            function test_no_images_in_reply(): void {
                const text = "<img src=\"https://example.com/a\"> ![a](https://example.com/b) `Vec<i32>` \\`![c](https://example.com/c)`\n````\n```\n![d](https://example.com/d)\n````";
                setReply(`data: ${JSON.stringify({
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
                })}`);
                ask("Hi");
                const shown = (find(tab(), i => i.visible && i instanceof StyledText && i.textFormat === Text.MarkdownText) as StyledText).text;
                check(/!\[|<[a-z/!?]/i.test(shown), false);
                check(shown.replace(/\u200b/g, ""), text); // otherwise the same
                check(Gemini.messages.get(1).text, text); // copied as it is
            }

            function test_copy(): void {
                ask("Hi");
                mouseClick(button("content_copy"));
                check(Quickshell.clipboardText, "Hello **world**");
            }

            // While this is true, the dashboard has the keyboard.
            function test_editing(): void {
                check(Gemini.editing, false);
                mouseClick(input());
                check(Gemini.editing, true);
                keyClick(Qt.Key_Escape);
                check(Gemini.editing, false);
                mouseClick(input());
                dashState.dashboardTab = 0;
                tryVerify(() => !Gemini.editing);
            }

            // The tab is unloaded when the dashboard closes, but the reply and the draft go on.
            function test_closed_dashboard(): void {
                setReply(["SLEEP", reply].join("\n"));
                mouseClick(input());
                type("Hi\n");
                dashboard.active = false;
                tryVerify(() => !Gemini.busy, 5000);
                check(Gemini.messages.get(1).text, "Hello **world**");
                Gemini.draft = "draft";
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
