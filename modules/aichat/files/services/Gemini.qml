pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n
import qs.components.filedialog
import qs.utils

// Shared by all screens, and outlives the tab, which is unloaded as soon as the dashboard closes.
// The conversation is only kept in memory.
Singleton {
    id: root

    readonly property string api: "https://generativelanguage.googleapis.com/v1beta"
    readonly property string keyPath: `${Paths.config}/gemini-api-key`
    property bool hasKey

    // Saved, so they are kept when the shell restarts.
    property alias model: settings.model
    property alias level: settings.level
    property var models: [] // [{id, name}], text models that can think, from the API

    readonly property alias messages: messages // {role: "user" or "model", text, images: data URLs, one per line, done}
    property var attachments: [] // [{mime, data}], sent with the next message
    property string draft
    property bool editing // the tab's input has the focus, so the dashboard needs the keyboard
    property bool busy // from sending to the end of the reply
    property string error

    // Replaced by the tests.
    property string curl: "curl"
    property string wlPaste: "wl-paste"

    readonly property FileDialog imagePicker: FileDialog {
        title: Tr.tr("Select an image")
        filterLabel: Tr.tr("Image files")
        filters: ["png", "jpg", "jpeg", "webp", "heic", "heif"]
        onAccepted: path => root.attachFile(path)
    }

    // What the API was sent, and the parts of each reply exactly as received, which may carry thought signatures.
    property var history: []

    function curlCommand(url: string): list<string> {
        // The key is read by curl from its file, so it doesn't show in the list of processes.
        return [curl, "--silent", "--show-error", "--no-buffer", "--fail-with-body", "--variable", `key@${keyPath}`, "--expand-header", "x-goog-api-key: {{key:trim}}", url];
    }

    function send(text: string): void {
        text = text.trim();
        if (busy || !hasKey || (!text && !attachments.length))
            return;
        // The whole chat is sent each time, images included, in at most 20 MB.
        let size = attachments.reduce((sum, a) => sum + a.data.length, 0);
        for (const content of history)
            for (const part of content.parts)
                size += part.inline_data?.data.length ?? 0;
        if (size > 18e6) {
            error = Tr.tr("Too many images in this chat for Gemini. Start a new chat.");
            return;
        }
        const parts = attachments.map(a => ({
                    inline_data: {
                        mime_type: a.mime,
                        data: a.data
                    }
                }));
        if (text)
            parts.push({
                text
            });
        history.push({
            role: "user",
            parts
        });
        messages.append({
            role: "user",
            text,
            images: attachments.map(a => `data:${a.mime};base64,${a.data}`).join("\n"),
            done: true
        });
        messages.append({
            role: "model",
            text: "",
            images: "",
            done: false
        });
        draft = "";
        attachments = [];
        error = "";
        chat.parts = [];
        chat.finishReason = "";
        chat.blockReason = "";
        chat.stopped = false;
        chat.output = "";
        busy = true;
        chat.command = [...curlCommand(`${api}/models/${model}:streamGenerateContent?alt=sse`), "-H", "Content-Type: application/json", "--data-binary", "@-"];
        chat.running = true;
    }

    function stop(): void {
        chat.stopped = true;
        chat.running = false;
    }

    function clear(): void {
        stop();
        messages.clear();
        history = [];
        error = "";
    }

    function attachFile(path: string): void {
        read(["file", "-b", "--mime-type", "--", path], ["base64", "-w0", "--", path]);
    }

    // Attaches the image of the clipboard, if any.
    function paste(): void {
        read(["sh", "-c", "types=$(\"$1\" --list-types) && t=$(echo \"$types\" | grep -m1 '^image/') && echo \"$t\" && \"$1\" --type \"$t\" | base64 -w0", "sh", wlPaste]);
    }

    // Runs the commands, which print the MIME type and the base64 data of an image, and attaches it.
    function read(...commands): void {
        if (reader.running) // still reading the previous image
            return;
        reader.command = ["sh", "-c", commands.map(c => c.map(a => `'${a.replace(/'/g, "'\\''")}'`).join(" ")).join(" && ")];
        reader.running = true;
    }

    function attach(mime: string, data: string): void {
        if (!["image/png", "image/jpeg", "image/webp", "image/heic", "image/heif"].includes(mime))
            error = Tr.tr("Unsupported image type: %1").arg(mime);
        else if (data.length > 18e6) // in base64, a third larger, in a request limited to 20 MB
            error = Tr.tr("This image is too large, the limit is 13 MB.");
        else {
            attachments = [...attachments,
                {
                    mime,
                    data
                }
            ];
            error = "";
        }
    }

    function detach(index: int): void {
        attachments = attachments.filter((_, i) => i !== index);
    }

    // A key saved while the file didn't exist isn't seen by FileView, so the tab reloads it when it opens.
    function reloadKey(): void {
        key.reload();
    }

    function refreshModels(): void {
        if (hasKey && !modelList.running)
            modelList.running = true;
    }

    function handleChunk(chunk: var): void {
        if (chunk.promptFeedback?.blockReason)
            chat.blockReason = chunk.promptFeedback.blockReason;
        const candidate = chunk.candidates?.[0];
        if (candidate?.finishReason)
            chat.finishReason = candidate.finishReason;
        const parts = candidate?.content?.parts ?? [];
        chat.parts.push(...parts);
        const text = parts.filter(p => !p.thought && p.text).map(p => p.text).join("");
        if (text)
            messages.setProperty(messages.count - 1, "text", messages.get(messages.count - 1).text + text);
    }

    function finish(code: int): void {
        busy = false;
        if (!messages.count) // cleared while running
            return;
        const last = messages.count - 1;
        const text = messages.get(last).text;
        if (text && (code === 0 || chat.stopped)) {
            history.push({
                role: "model",
                parts: chat.parts
            });
            if (chat.finishReason && !["STOP", "MAX_TOKENS"].includes(chat.finishReason))
                messages.setProperty(last, "text", `${text}\n\n*${Tr.tr("Stopped by Gemini: %1").arg(chat.finishReason)}*`);
            messages.setProperty(last, "done", true);
            return;
        }

        // Nothing to keep: the message goes back to the input, to send again.
        if (!chat.stopped)
            error = chat.blockReason ? Tr.tr("Gemini refused to answer: %1").arg(chat.blockReason) : code === 0 ? Tr.tr("Gemini sent an empty reply.") : errorMessage(code);
        const sent = messages.get(last - 1);
        draft = sent.text;
        attachments = history.pop().parts.filter(p => p.inline_data).map(p => ({
                    mime: p.inline_data.mime_type,
                    data: p.inline_data.data
                }));
        messages.remove(last - 1, 2);
    }

    function errorMessage(code: int): string {
        // An HTTP error comes as JSON, sometimes in a list, instead of events.
        try {
            const reply = JSON.parse(chat.output);
            const message = (Array.isArray(reply) ? reply[0] : reply).error.message;
            if (message)
                return message;
        } catch (e) {}
        return chat.output.trim() || errors.text.trim() || Tr.tr("curl failed with code %1").arg(code);
    }

    onHasKeyChanged: refreshModels()

    ListModel {
        id: messages
    }

    Process {
        id: chat

        property var parts: []
        property string finishReason
        property string blockReason
        property bool stopped
        property string output // what isn't an event, such as an error

        stdinEnabled: true
        onStarted: {
            write(JSON.stringify({
                contents: root.history,
                generationConfig: {
                    thinkingConfig: {
                        thinkingLevel: root.level.toUpperCase()
                    }
                }
            }));
            stdinEnabled = false; // closes it, so curl sends the request
        }
        onExited: code => {
            stdinEnabled = true;
            root.finish(code);
        }

        stdout: SplitParser {
            // Events are separated by an empty line, which SplitParser joins to the next one.
            onRead: data => {
                for (const line of data.split("\n")) {
                    if (!line.startsWith("data: ")) {
                        if (line)
                            chat.output += `${line}\n`;
                        continue;
                    }
                    try {
                        root.handleChunk(JSON.parse(line.slice(6)));
                    } catch (e) {
                        console.warn(`Gemini: unreadable event: ${e}`);
                    }
                }
            }
        }
        stderr: StdioCollector {
            id: errors
        }
    }

    Process {
        id: modelList

        command: root.curlCommand(`${root.api}/models?pageSize=1000`)
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    // Leaves out the models for images, speech or embeddings, and the old ones, which take no thinking level.
                    root.models = JSON.parse(text).models.filter(m => m.supportedGenerationMethods?.includes("generateContent") && m.thinking === true && /^models\/gemini-/.test(m.name) && !/image|tts|audio|live|embedding|robotics|computer|gemini-[12]\./.test(m.name)).map(m => ({
                                id: m.name.slice(7),
                                name: m.displayName || m.name.slice(7)
                            }));
                } catch (e) {
                    console.warn(`Gemini: unable to list the models: ${e}`);
                }
            }
        }
    }

    Process {
        id: reader

        stdout: StdioCollector {
            onStreamFinished: {
                const [mime, data] = text.split("\n");
                if (mime && data)
                    root.attach(mime.trim(), data.trim());
            }
        }
    }

    FileView {
        path: `${Paths.state}/gemini.json`
        printErrors: false
        onAdapterUpdated: writeAdapter()

        JsonAdapter {
            id: settings

            property string model: "gemini-flash-latest"
            property string level: "medium" // thinking level: low, medium or high, which most models accept
        }
    }

    FileView {
        id: key

        path: root.keyPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.hasKey = text().trim() !== ""
        onLoadFailed: root.hasKey = false
    }
}
