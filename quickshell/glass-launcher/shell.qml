//@ pragma IconTheme Papirus-Dark
pragma ComponentBehavior: Bound

import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "palette.js" as Theme
import "timer-input.js" as TimerInput
import "open-files.js" as OpenFiles
import "keyboard-layout.js" as Layout

ShellRoot {
    id: root
    property string focusedOutput: ""
    property string mode: "open"
    property string initialQuery: ""
    readonly property bool clipboardMode: mode === "clipboard"
    readonly property bool wallpaperMode: mode === "wallpapers"
    readonly property bool notificationsMode: mode === "notifications"
    readonly property bool fileMode: mode === "files"
    readonly property bool timerMode: mode === "timer"
    readonly property bool calculatorMode: mode === "calculator"
    readonly property bool pickMode: mode === "pick"
    readonly property bool powerMode: mode === "power"
    property string micLabel: "Mic"
    readonly property var powerActions: [
        { name: "Shutdown", action: "poweroff", glyph: "⏻", confirm: true },
        { name: "Reboot", action: "reboot", glyph: "↻", confirm: true },
        { name: "Sleep", action: "sleep", glyph: "☾", confirm: false },
        { name: "Lock", action: "lock", glyph: "⊙", confirm: false }
    ]
    readonly property var systemCommands: [
        { name: "Calculator", mode: "calculator", icon: "accessories-calculator", aliases: "calc калькулятор" },
        { name: "Timer", mode: "timer", icon: "chronometer", aliases: "таймер" },
        { name: "Open File", mode: "files", icon: "document-open", aliases: "открыть файл" },
        { name: "Port", mode: "port", icon: "network-wired", aliases: "localhost listener socket порт" },
        { name: "Keep Awake", mode: "keepawake", icon: "preferences-system-power", aliases: "keepawake idle sleep сон" },
        { name: "Screensaver", mode: "saver", icon: "preferences-desktop-screensaver", aliases: "saver liquid fluid скринсейвер заставка" },
        { name: "Pick Color", mode: "pick", icon: "color-select", aliases: "eyedropper hex rgb цвет пипетка" },
        { name: micLabel, mode: "mic", icon: "audio-input-microphone", aliases: "microphone mute микрофон" }
    ]
    readonly property bool wideMenu: clipboardMode || wallpaperMode
    readonly property var apps: DesktopEntries.applications.values
    property var launchCounts: ({})
    property var pickedColors: []
    property int lastPort: 8080
    property double awakeUntil: 0
    property bool awakeInhibited: false

    function notifyKeepAwake(message: string): void {
        Quickshell.execDetached(["notify-send", "--app-name=Glass Launcher", "--", message]);
    }

    function setKeepAwake(seconds: double): void {
        awakeUntil = seconds ? Date.now() + seconds * 1000 : 0;
        if (!seconds) notifyKeepAwake("Automatic idle actions restored");
        else if (awakeInhibited) notifyKeepAwake("Keeping system awake for " + TimerInput.durationText(seconds));
    }

    Timer {
        running: root.awakeUntil > 0
        interval: 1000
        repeat: true
        onTriggered: {
            if (Date.now() >= root.awakeUntil) root.awakeUntil = 0;
        }
    }

    PanelWindow {
        id: awakeSurface
        visible: root.awakeUntil > 0
        implicitWidth: 1
        implicitHeight: 1
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}
        WlrLayershell.namespace: "glass-keepawake"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        IdleInhibitor {
            window: awakeSurface
            enabled: awakeSurface.visible
        }
    }

    Process {
        running: root.awakeUntil > 0
        stdinEnabled: root.awakeUntil > 0
        command: ["systemd-inhibit", "--no-ask-password", "--what=idle", "--who=Glass Launcher",
            "--why=Keep Awake", "sh", "-c", "echo ready; exec cat"]
        stdout: SplitParser {
            onRead: line => {
                if (line !== "ready" || !root.awakeUntil) return;
                root.awakeInhibited = true;
                const remaining = Math.max(1, Math.ceil((root.awakeUntil - Date.now()) / 1000));
                root.notifyKeepAwake("Keeping system awake for " + TimerInput.durationText(remaining));
            }
        }
        onExited: (code, _) => {
            root.awakeInhibited = false;
            if (root.awakeUntil && code !== 0) {
                root.awakeUntil = 0;
                root.notifyKeepAwake("Could not inhibit automatic idle actions");
            }
        }
    }

    FileView {
        id: launchHistory
        path: Quickshell.statePath("app-launch-counts.json")
        blockLoading: true
        blockWrites: true
        atomicWrites: true
        printErrors: false
        onSaveFailed: error => console.warn("Could not save app launch counts:", FileViewError.toString(error))
    }

    FileView {
        id: portHistory
        // Preserve the port saved by the former :host command.
        path: Quickshell.statePath("last-host-port")
        blockLoading: true
        blockWrites: true
        atomicWrites: true
        printErrors: false
        onSaveFailed: error => console.warn("Could not save localhost port:", FileViewError.toString(error))
    }

    FileView {
        id: colorHistory
        path: Quickshell.statePath("picked-colors.json")
        blockLoading: true
        blockWrites: true
        atomicWrites: true
        printErrors: false
        onSaveFailed: error => console.warn("Could not save color history:", FileViewError.toString(error))
    }

    function rememberColor(hex: string): void {
        pickedColors = [hex, ...pickedColors.filter(color => color !== hex)].slice(0, 8);
        colorHistory.setText(JSON.stringify(pickedColors));
    }

    function parsePort(value: string): int {
        if (!/^[0-9]+$/.test(value)) return 0;
        const port = Number(value);
        return port >= 1 && port <= 65535 ? port : 0;
    }

    function openPort(port: int): void {
        if (port !== lastPort) {
            lastPort = port;
            portHistory.setText(String(port));
        }
        Quickshell.execDetached(["xdg-open", "http://localhost:" + port]);
    }

    function launchCount(counts: var, appId: string): int {
        const count = counts[appId];
        return Number.isInteger(count) && count > 0 ? count : 0;
    }

    function recordLaunch(appId: string): void {
        const counts = Object.assign(Object.create(null), launchCounts);
        counts[appId] = launchCount(counts, appId) + 1;
        launchCounts = counts;
        launchHistory.setText(JSON.stringify(launchCounts));
    }

    function openLauncher(output: string, menu: string): void {
        if (windowLoader.active || saverLoader.active) return;
        focusedOutput = output;
        initialQuery = menu === "commands" ? ":" : "";
        mode = menu === "commands" ? "open" : menu;
        windowLoader.active = true;
    }

    IpcHandler {
        target: "launcher"
        function open(output: string): void { root.openLauncher(output, "open"); }
        function commands(output: string): void { root.openLauncher(output, "commands"); }
        function clipboard(output: string): void { root.openLauncher(output, "clipboard"); }
        function wallpapers(output: string): void { root.openLauncher(output, "wallpapers"); }
        function notifications(output: string): void { root.openLauncher(output, "notifications"); }
        function calculator(output: string): void { root.openLauncher(output, "calculator"); }
        function power(output: string): void { root.openLauncher(output, "power"); }
    }

    Component.onCompleted: {
        try {
            const saved = JSON.parse(launchHistory.text() || "{}");
            if (saved && typeof saved === "object" && !Array.isArray(saved))
                launchCounts = saved;
        } catch (error) {
            console.warn("Could not read app launch counts:", error);
        }
        try {
            const saved = JSON.parse(colorHistory.text() || "[]");
            if (Array.isArray(saved))
                pickedColors = [...new Set(saved.filter(color => typeof color === "string"
                    && /^#[0-9a-f]{6}$/.test(color)))].slice(0, 8);
        } catch (error) {
            console.warn("Could not read color history:", error);
        }
        const savedPort = parsePort((portHistory.text() || "").trim());
        if (savedPort) lastPort = savedPort;

        const mode = Quickshell.env("GLASS_LAUNCHER_OPEN");
        if (mode === "open" || mode === "commands" || mode === "clipboard" || mode === "wallpapers" || mode === "power" || mode === "notifications" || mode === "calculator")
            Qt.callLater(root.openLauncher, Quickshell.env("GLASS_LAUNCHER_OUTPUT") ?? "", mode);
    }

    LazyLoader {
        id: saverLoader
        active: false

        DesktopSaver {
            screen: Quickshell.screens.find(output => output.name === root.focusedOutput)
                ?? Quickshell.screens[0] ?? null
            onExitRequested: Qt.callLater(() => saverLoader.active = false)
            onCaptureFailed: {
                Quickshell.execDetached(["notify-send", "--app-name=Glass Launcher", "--",
                    "Could not capture the desktop for the screensaver"]);
                Qt.callLater(() => saverLoader.active = false);
            }
        }
    }

    // Give each opening its own Wayland surface and capture context.
    LazyLoader {
        id: windowLoader
        active: false

        PanelWindow {
            id: panel
            readonly property ShellScreen targetScreen: Quickshell.screens.find(
                output => output.name === root.focusedOutput
            ) ?? Quickshell.screens[0] ?? null
            property bool opening: false
            property bool closing: false
            property real progress: 0
            readonly property real zoom: 0.96 + 0.04 * progress
            readonly property int cardWidth: Math.min(root.calculatorMode ? 480 : root.powerMode ? 360 : root.wideMenu ? 940 : 620, (targetScreen?.width ?? 1000) - 32)
            readonly property int cardHeight: Math.min(root.calculatorMode ? 152 : root.powerMode ? 290 : root.wideMenu ? 540 : root.notificationsMode ? 470 : 420, (targetScreen?.height ?? 600) - 32)
            property var clipboardEntries: []
            property bool clipboardFailed: false
            property var notifications: []
            property bool notificationsFailed: false
            property var appLaunchCounts: ({})
            property bool openedFromCommands: false
            property string commandSearch: ""
            property bool pickingColor: false
            property string pickStatus: ""
            readonly property bool commandSearchActive: root.mode === "open" && search.text.trim().startsWith(":")
            readonly property var portRequest: commandSearchActive
                ? Layout.asEnglish(search.text.trim()).match(/^:port(?:\s+(.+))?$/i) : null
            readonly property int inspectedPort: !portRequest ? 0
                : portRequest[1] ? root.parsePort(portRequest[1]) : root.lastPort
            property string portDetails: ""
            onInspectedPortChanged: {
                portDetails = "";
                portDelay.restart();
            }
            readonly property var awakeRequest: commandSearchActive
                ? Layout.asEnglish(search.text.trim()).match(/^:keepawake(?:\s+(.+))?$/i) : null
            readonly property string awakeArgument: awakeRequest?.[1]?.toLowerCase() ?? ""
            readonly property var awakeDuration: awakeArgument ? TimerInput.parse(":timer " + awakeArgument) : null
            readonly property var timerRequest: commandSearchActive ? TimerInput.parse(search.text) : null
            property var currentFolder: null
            property string fileError: ""
            property var timerEntries: []
            property bool timersLoaded: false
            property bool timerListFailed: false
            property string timerError: ""
            readonly property string powerQuery: root.powerMode ? search.text.trim().toLowerCase() : ""
            readonly property string expression: root.calculatorMode ? search.text.trim() : ""
            property string calculation: ""
            property bool calculationCopied: false
            readonly property var results: root.calculatorMode || portRequest || awakeRequest || timerRequest ? []
                : Layout.search(commandSearchActive ? search.text.trim().slice(1) : search.text,
                                query => panel.resultsForQuery(query), result => result.id ?? result.path ?? result)
            property int selected: root.powerMode ? 3 : 0
            property string pendingPowerAction: ""
            property string chosenPowerAction: ""
            property bool startScreensaver: false
            onSelectedChanged: pendingPowerAction = ""

            Component.onCompleted: {
                appLaunchCounts = root.launchCounts;
                search.text = root.initialQuery;
                search.cursorPosition = search.text.length;
                opening = true;
                Qt.callLater(() => {
                    if (closing) return;
                    search.forceActiveFocus();
                    progress = 1;
                });
            }

            screen: targetScreen
            visible: !pickingColor
            mask: opening ? cardInput : emptyInput
            implicitWidth: cardWidth
            implicitHeight: cardHeight
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "glass-launcher"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: opening && !pickingColor ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            BackgroundEffect.blurRegion: opening && progress > 0 ? glassBlur : null

            function resultsForQuery(query: string): var {
                if (root.pickMode) {
                    const colors = root.pickedColors.map(hex => {
                        const rgb = hex.slice(1).match(/../g).map(channel => parseInt(channel, 16));
                        return { id: hex, hex, rgb: "rgb(" + rgb.join(", ") + ")" };
                    }).filter(color => (color.hex + " " + color.rgb).includes(query.trim().toLowerCase()));
                    return [...colors, { id: "pick", name: "Pick from screen", icon: "color-select" }];
                }
                if (root.powerMode)
                    return root.powerActions.filter(action => action.name.toLowerCase().includes(query.trim().toLowerCase()));
                if (root.wallpaperMode) return matchingWallpapers(query, wallpaperFiles.count);
                if (root.notificationsMode) return matchingNotifications(query);
                if (root.clipboardMode) return matchingClips(query);
                if (root.fileMode) return currentFolder ? OpenFiles.matches(currentFolder, query) : [];
                if (root.timerMode)
                    return timerEntries.filter(timer => timer.name.toLowerCase().includes(query.trim().toLowerCase()));
                return commandSearchActive ? matchingCommands(query) : matches(query);
            }

            function matchingCommands(query: string): var {
                const words = query.toLowerCase().trim().split(/\s+/).filter(Boolean);
                return root.systemCommands.filter(command => {
                    const searchable = (command.name + " " + command.aliases).toLowerCase();
                    return words.every(word => searchable.includes(word));
                });
            }

            Timer {
                id: portDelay
                interval: 150
                onTriggered: {
                    if (!panel.inspectedPort || portLookup.running) return;
                    portLookup.request = panel.inspectedPort;
                    portLookup.running = true;
                }
            }

            Process {
                id: portLookup
                property int request: 0
                command: ["env", "LC_ALL=C", "ss", "-H", "-ltnup", "sport = :" + request]
                onExited: (code, _) => {
                    if (request !== panel.inspectedPort) portDelay.restart();
                    else if (code !== 0) panel.portDetails = "Could not inspect port";
                }
                stdout: StdioCollector {
                    onStreamFinished: {
                        if (portLookup.request !== panel.inspectedPort) return;
                        const rows = text.trim().split("\n").filter(Boolean);
                        const listeners = rows.slice(0, 6).map(row => {
                            const columns = row.trim().split(/\s+/);
                            const processes = [...row.matchAll(/\("([^"]+)",pid=(\d+)/g)]
                                .map(match => match[1] + " (PID " + match[2] + ")");
                            return columns[0].toUpperCase() + "  " + columns[4] + " · "
                                + ([...new Set(processes)].join(", ") || "Process unavailable");
                        });
                        if (rows.length > 6) listeners.push("+" + (rows.length - 6) + " more");
                        panel.portDetails = listeners.join("\n") || "No listeners on port " + portLookup.request;
                    }
                }
            }

            Timer {
                interval: 1000
                repeat: true
                triggeredOnStart: true
                running: panel.commandSearchActive && !panel.closing
                onTriggered: {
                    if (!micStatus.running) micStatus.running = true;
                }
            }

            Process {
                id: micStatus
                command: ["env", "LC_ALL=C", "wpctl", "get-volume", "@DEFAULT_AUDIO_SOURCE@"]
                stdout: StdioCollector {
                    onStreamFinished: {
                        const volume = text.trim();
                        root.micLabel = !volume.startsWith("Volume:") ? "Mic"
                            : volume.includes("[MUTED]") ? "Mic Off" : "Mic On";
                    }
                }
            }

            function startColorPick(): void {
                if (pickingColor || colorCopy.running) return;
                pickStatus = "";
                pickingColor = true;
                colorPickDelay.start();
            }

            Timer {
                id: colorPickDelay
                // Let Niri unmap the launcher before starting its screen picker.
                interval: 125
                onTriggered: colorPicker.running = true
            }

            Process {
                id: colorPicker
                command: ["/usr/bin/env", "niri", "msg", "--json", "pick-color"]
                stdout: StdioCollector { id: pickedColorOutput }
                onExited: (code, _) => panel.finishColorPick(code === 0 ? pickedColorOutput.text : "")
            }

            function finishColorPick(output: string): void {
                try {
                    const color = JSON.parse(output);
                    if (color !== null) {
                        const channels = color.rgb;
                        if (!Array.isArray(channels) || channels.length !== 3 || !channels.every(Number.isFinite))
                            throw new Error("Invalid RGB values");
                        const hex = "#" + channels.map(channel =>
                            Math.round(Math.max(0, Math.min(1, channel)) * 255).toString(16).padStart(2, "0")).join("");
                        root.rememberColor(hex);
                        search.clear();
                        selected = 0;
                        resultsView.positionViewAtBeginning();
                    }
                } catch (error) {
                    pickStatus = "Could not pick a color";
                }
                pickingColor = false;
                Qt.callLater(() => search.forceActiveFocus());
            }

            Process {
                id: colorCopy
                property string value: ""
                command: ["/usr/bin/env", "wl-copy", "--", value]
                onExited: (code, _) => {
                    if (code === 0) panel.closeLauncher();
                    else panel.pickStatus = "Could not copy color";
                }
            }

            function activateColor(index: int, useRgb: bool): void {
                const color = results[index];
                if (!color || colorCopy.running) return;
                if (!color.hex) {
                    startColorPick();
                    return;
                }
                colorCopy.value = useRgb ? color.rgb : color.hex;
                colorCopy.running = true;
            }

            function cancel(): void {
                if (timerAction.running) return;
                if (!openedFromCommands) {
                    closeLauncher();
                    return;
                }
                openedFromCommands = false;
                root.mode = "open";
                search.text = commandSearch;
                search.cursorPosition = search.text.length;
            }

            function loadFolder(path: string): void {
                if (fileListing.running) return;
                fileError = "";
                const command = ["python3", Quickshell.shellDir + "/open-files.py"];
                if (path) command.push(path);
                fileListing.command = command;
                fileListing.running = true;
            }

            Process {
                id: fileListing
                onExited: (code, _) => {
                    if (code !== 0 && root.fileMode && !panel.fileError)
                        panel.fileError = "Could not list files";
                }
                stdout: StdioCollector {
                    onStreamFinished: {
                        if (!root.fileMode || !text.trim()) return;
                        try {
                            panel.currentFolder = JSON.parse(text);
                            search.clear();
                            panel.selected = 0;
                            resultsView.positionViewAtBeginning();
                        } catch (error) {
                            panel.fileError = "Could not read file list";
                        }
                    }
                }
                stderr: StdioCollector {
                    onStreamFinished: {
                        if (root.fileMode && text.trim()) panel.fileError = text.trim();
                    }
                }
            }

            function updateTimers(entries: var): void {
                const selectedUnit = results[selected]?.unit;
                timerEntries = entries;
                const previous = results.findIndex(timer => timer.unit === selectedUnit);
                selected = previous >= 0 ? previous : Math.max(0, Math.min(selected, results.length - 1));
                if (results.length) resultsView.positionViewAtIndex(selected, GridView.Contain);
            }

            function cancelTimer(): void {
                const timer = results[selected];
                if (timer) runTimerAction("cancel", [timer.unit]);
            }

            function runTimerAction(action: string, args: var): void {
                if (timerAction.running || closing) return;
                timerError = "";
                timerAction.action = action;
                timerAction.command = ["python3", Quickshell.shellDir + "/timers.py", action, ...args];
                timerAction.running = true;
            }

            Timer {
                interval: 1000
                repeat: true
                running: root.timerMode && !panel.closing
                triggeredOnStart: true
                onTriggered: {
                    if (!timerList.running && !timerAction.running) timerList.running = true;
                }
            }

            Process {
                id: timerList
                command: ["python3", Quickshell.shellDir + "/timers.py", "list"]
                onExited: (code, _) => {
                    if (code !== 0) panel.timerListFailed = true;
                }
                stdout: StdioCollector {
                    onStreamFinished: {
                        if (!text.trim() || !root.timerMode) return;
                        try {
                            panel.updateTimers(JSON.parse(text));
                            panel.timersLoaded = true;
                            panel.timerListFailed = false;
                        } catch (error) {
                            panel.timerListFailed = true;
                            console.warn("Could not read timer list:", error);
                        }
                    }
                }
                stderr: StdioCollector {
                    onStreamFinished: {
                        if (text.trim()) console.warn("Could not list timers:", text.trim());
                    }
                }
            }

            Process {
                id: timerAction
                property string action: ""
                property var request: null
                onExited: (code, _) => {
                    if (code !== 0) {
                        panel.timerError = action === "start" ? "Could not start timer" : "Could not cancel timer";
                        return;
                    }
                    if (action === "start") {
                        const duration = TimerInput.durationText(request.seconds);
                        const message = request.label ? duration + " · " + request.label : duration;
                        Quickshell.execDetached(["notify-send", "--app-name=Glass Timer", "--", "Timer started", message]);
                        panel.closeLauncher();
                    } else if (!timerList.running) {
                        timerList.running = true;
                    }
                }
                stderr: StdioCollector {
                    onStreamFinished: {
                        if (text.trim()) console.warn("Timer command failed:", text.trim());
                    }
                }
            }

            function matches(query: string): var {
                const words = query.toLocaleLowerCase().trim().split(/\s+/).filter(Boolean);
                return root.apps.map(app => {
                    const name = app.name.toLocaleLowerCase();
                    const details = (app.id + " " + app.genericName + " " + app.keywords.join(" ")).toLocaleLowerCase();
                    let rank = 0;
                    for (const word of words) {
                        if (name.startsWith(word)) rank += 0;
                        else if (name.includes(word)) rank += 10;
                        else if (details.includes(word)) rank += 20;
                        else return null;
                    }
                    return { app, rank, launches: root.launchCount(appLaunchCounts, app.id) };
                }).filter(Boolean).sort((a, b) => a.rank - b.rank || b.launches - a.launches
                    || a.app.name.localeCompare(b.app.name))
                  .map(result => result.app);
            }

            onExpressionChanged: {
                calculation = "";
                calculationCopied = false;
                if (expression) calculatorDelay.restart();
                else calculatorDelay.stop();
            }

            Timer {
                id: calculatorDelay
                interval: 120
                onTriggered: {
                    if (!panel.expression || calculator.running) return;
                    calculator.request = panel.expression;
                    calculator.running = true;
                }
            }

            Process {
                id: calculator
                property string request: ""
                command: ["sh", "-c", `
                    if ! result=$(qalc -defaults -nocurrencies -m 650 -t -- "($1)"); then
                        [ "$1" != "$2" ] || exit 1
                        result=$(qalc -defaults -nocurrencies -m 650 -t -- "($2)") || exit 1
                    fi
                    printf '%s\\n' "$result"
                `, "glass-calculator", request, Layout.asEnglish(request)]
                environment: ({ LC_ALL: "C" })
                onExited: (code, _) => {
                    if (request !== panel.expression && panel.expression)
                        calculatorDelay.restart();
                    else if (code !== 0)
                        panel.calculation = "";
                }
                stdout: StdioCollector {
                    onStreamFinished: {
                        if (calculator.request === panel.expression)
                            panel.calculation = text.trim();
                    }
                }
            }

            function copyCalculation(): void {
                if (!calculation || calculationCopied) return;
                Quickshell.execDetached(["wl-copy", "--", calculation]);
                calculationCopied = true;
            }

            function matchingNotifications(query: string): var {
                const words = query.toLocaleLowerCase().trim().split(/\s+/).filter(Boolean);
                return notifications.filter(entry => {
                    const text = [entry.app, entry.summary, entry.body].join(" ").toLocaleLowerCase();
                    return words.every(word => text.includes(word));
                });
            }

            Process {
                id: notificationList
                running: root.notificationsMode
                command: ["sh", "-c", "active=$(makoctl list -j) && history=$(makoctl history -j) && printf '%s\\n' \"$active\" \"$history\" | jq -s 'add | unique_by(.id) | reverse'"]
                onExited: (code, _) => {
                    if (code !== 0) panel.notificationsFailed = true;
                }
                stdout: StdioCollector {
                    onStreamFinished: {
                        if (!text.trim()) return;
                        try {
                            panel.notifications = JSON.parse(text).map(entry => ({
                                app: entry["app-name"] || entry.app_name || "",
                                summary: entry.summary || "",
                                body: (entry.body || "").replace(/<\/?(?:b|i|u|a)(?:\s[^>]*)?>/gi, "").replace(/\s+/g, " ").trim()
                            }));
                            panel.selected = Math.min(panel.selected, Math.max(0, panel.results.length - 1));
                        } catch (_) {
                            panel.notificationsFailed = true;
                        }
                    }
                }
            }

            function matchingClips(query: string): var {
                const words = query.toLocaleLowerCase().trim().split(/\s+/).filter(Boolean);
                return clipboardEntries.filter(entry => {
                    const preview = entry.preview.toLocaleLowerCase();
                    return words.every(word => preview.includes(word));
                });
            }

            function matchingWallpapers(query: string, count: int): var {
                const words = query.toLocaleLowerCase().trim().split(/\s+/).filter(Boolean);
                const entries = [];
                if (count && words.every(word => "random wallpaper".includes(word)))
                    entries.push({ name: "Random wallpaper", path: "--random", url: "" });
                for (let i = 0; i < count; i++) {
                    const name = wallpaperFiles.get(i, "fileName");
                    if (!words.every(word => name.toLocaleLowerCase().includes(word))) continue;
                    entries.push({
                        name,
                        path: wallpaperFiles.get(i, "filePath"),
                        url: wallpaperFiles.get(i, "fileUrl")
                    });
                }
                return entries;
            }

            FolderListModel {
                id: wallpaperFiles
                folder: root.wallpaperMode ? "file://" + Quickshell.env("HOME") + "/Pictures/wallpapers" : ""
                nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.gif", "*.webp"]
                showDirs: false
                sortField: FolderListModel.Name
                sortCaseSensitive: false
            }

            function manageClipboard(wipe: bool): void {
                if (!root.clipboardMode || clipboardEdit.running) return;
                if (wipe) {
                    clipboardEdit.command = ["cliphist", "wipe"];
                } else {
                    const entry = results[selected];
                    if (!entry) return;
                    clipboardEdit.command = ["sh", "-c", "printf '%s\\n' \"$1\" | cliphist delete", "cliphist-delete", entry.raw];
                }
                clipboardEdit.running = true;
            }

            Process {
                id: clipboardList
                command: ["cliphist", "list"]
                running: root.clipboardMode
                onExited: (code, _) => {
                    panel.clipboardFailed = code !== 0 && !clipboardError.text.includes("please store something first");
                }
                stderr: StdioCollector { id: clipboardError }
                stdout: StdioCollector {
                    onStreamFinished: {
                        const entries = [];
                        for (const line of text.split("\n")) {
                            const tab = line.indexOf("\t");
                            if (tab < 1) continue;
                            const preview = line.slice(tab + 1);
                            entries.push({ raw: line, preview });
                        }
                        panel.clipboardEntries = entries;
                        panel.selected = Math.min(panel.selected, Math.max(0, panel.results.length - 1));
                    }
                }
            }

            Process {
                id: clipboardEdit
                onExited: (code, _) => {
                    if (code === 0) clipboardList.running = true;
                    else panel.clipboardFailed = true;
                }
            }

            function closeLauncher(): void {
                if (closing) return;
                closing = true;
                progress = 0;
                closeTimer.start();
            }

            function moveSelection(step: int): void {
                if (!results.length) return;
                selected = (selected + step % results.length + results.length) % results.length;
                resultsView.positionViewAtIndex(selected, GridView.Contain);
            }

            function launch(index: int): void {
                if (closing || root.timerMode || root.notificationsMode) return;
                if (portRequest) {
                    if (inspectedPort) {
                        root.openPort(inspectedPort);
                        closeLauncher();
                    }
                    return;
                }
                if (awakeRequest) {
                    if (awakeArgument === "off" || (awakeDuration?.seconds && !awakeDuration.label)) {
                        root.setKeepAwake(awakeArgument === "off" ? 0 : awakeDuration.seconds);
                        closeLauncher();
                    }
                    return;
                }
                if (timerRequest) {
                    if (!timerRequest.error && !timerAction.running) {
                        timerAction.request = timerRequest;
                        runTimerAction("start", [String(timerRequest.seconds), timerRequest.label]);
                    }
                    return;
                }
                if (index < 0 || index >= results.length) return;
                if (root.pickMode) {
                    activateColor(index, false);
                    return;
                }
                if (root.fileMode) {
                    if (fileListing.running) return;
                    const entry = results[index];
                    if (entry.directory) {
                        loadFolder(entry.path);
                        return;
                    }
                    Quickshell.execDetached(["xdg-open", entry.path]);
                } else if (root.powerMode) {
                    const action = results[index];
                    const uniqueSearchMatch = powerQuery.length > 0 && results.length === 1;
                    if (action.confirm && !uniqueSearchMatch && pendingPowerAction !== action.action) {
                        selected = index;
                        pendingPowerAction = action.action;
                        return;
                    }
                    chosenPowerAction = action.action;
                } else if (root.wallpaperMode) {
                    Quickshell.execDetached([Quickshell.env("HOME") + "/.config/niri/scripts/WallpaperSelect.sh",
                                             results[index].path]);
                } else if (root.clipboardMode) {
                    Quickshell.execDetached(["sh", "-c", "printf '%s\\n' \"$1\" | cliphist decode | wl-copy",
                                             "cliphist-copy", results[index].raw]);
                } else if (commandSearchActive) {
                    const command = results[index];
                    if (command.mode === "port" || command.mode === "keepawake") {
                        search.text = ":" + command.mode + " ";
                        search.cursorPosition = search.text.length;
                        return;
                    }
                    if (command.mode === "mic") {
                        Quickshell.execDetached(["sh", "-c", [
                            'source="@DEFAULT_AUDIO_SOURCE@"',
                            'if wpctl set-mute "$source" toggle && state=$(LC_ALL=C wpctl get-volume "$source"); then',
                            '    case "$state" in',
                            '        *"[MUTED]"*) message="Microphone muted" ;;',
                            '        *) message="Microphone unmuted" ;;',
                            '    esac',
                            'else',
                            '    message="Could not toggle microphone"',
                            'fi',
                            'notify-send --app-name="Glass Launcher" --icon=audio-input-microphone -- "$message"'
                        ].join("\n")]);
                        closeLauncher();
                        return;
                    }
                    if (command.mode === "saver") {
                        startScreensaver = true;
                        closeLauncher();
                        return;
                    }
                    if (command.mode === "files" && fileListing.running) return;
                    commandSearch = search.text;
                    openedFromCommands = true;
                    if (command.mode === "timer") {
                        timersLoaded = false;
                        timerListFailed = false;
                        timerEntries = [];
                    }
                    root.mode = command.mode;
                    search.clear();
                    selected = root.powerMode ? root.powerActions.length - 1 : 0;
                    if (root.pickMode) startColorPick();
                    if (root.fileMode) {
                        currentFolder = null;
                        loadFolder("");
                    }
                    return;
                } else {
                    const app = results[index];
                    app.execute();
                    root.recordLaunch(app.id);
                }
                closeLauncher();
            }

            Behavior on progress {
                NumberAnimation { duration: panel.closing ? 110 : 175; easing.type: Easing.OutCubic }
            }

            Timer {
                id: closeTimer
                interval: 125
                onTriggered: {
                    const action = panel.chosenPowerAction;
                    const startSaver = panel.startScreensaver;
                    Qt.callLater(() => {
                        windowLoader.active = false;
                        if (startSaver) saverLoader.active = true;
                        if (action)
                            Quickshell.execDetached([Quickshell.env("HOME") + "/.config/niri/scripts/PowerAction.sh", action]);
                    });
                }
            }

            Region { id: emptyInput }
            Region { id: cardInput; width: panel.width; height: panel.height; radius: 26 }

            Region {
                id: glassBlur
                x: Math.round((panel.width - panel.width * panel.zoom) / 2)
                y: Math.round((panel.height - panel.height * panel.zoom) / 2)
                width: Math.round(panel.width * panel.zoom)
                height: Math.round(panel.height * panel.zoom)
                radius: 26 * panel.zoom
            }

            Item {
                anchors.fill: parent
                opacity: panel.progress
                scale: panel.zoom

                ShaderEffect {
                    anchors.fill: parent
                    property vector2d panelSize: Qt.vector2d(width, height)
                    property color glassTint: Theme.glass
                    fragmentShader: "glass.frag.qsb"
                }

                Rectangle {
                    id: searchBox
                    anchors { top: parent.top; left: parent.left; right: parent.right; margins: 18 }
                    height: 48
                    radius: 14
                    color: "#50" + Theme.background.slice(1)
                    border.color: "#42ffffff"

                    TextInput {
                        id: search
                        anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        color: Theme.foreground
                        selectionColor: Theme.accent
                        font.pixelSize: 17
                        selectByMouse: true

                        onTextChanged: {
                            panel.pendingPowerAction = "";
                            panel.timerError = "";
                            panel.selected = root.powerMode && !text.trim() ? root.powerActions.length - 1 : 0;
                            resultsView.positionViewAtBeginning();
                        }
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Escape) {
                                panel.cancel();
                                event.accepted = true;
                                return;
                            }
                            if (!root.calculatorMode && event.modifiers === Qt.ControlModifier) {
                                if (event.key === Qt.Key_N || event.key === Qt.Key_P) {
                                    panel.moveSelection(event.key === Qt.Key_N ? 1 : -1);
                                    event.accepted = true;
                                    return;
                                }
                            }
                            if (root.pickMode && event.modifiers === Qt.ControlModifier && event.key === Qt.Key_R) {
                                if (!event.isAutoRepeat) panel.startColorPick();
                                event.accepted = true;
                                return;
                            }
                            if (root.calculatorMode) {
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    if (panel.calculation) {
                                        panel.copyCalculation();
                                        panel.closeLauncher();
                                    }
                                    event.accepted = true;
                                }
                                return;
                            }
                            switch (event.key) {
                            case Qt.Key_Backspace:
                                if (!root.fileMode || search.text.length || event.modifiers !== Qt.NoModifier) return;
                                if (!event.isAutoRepeat && panel.currentFolder?.parent)
                                    panel.loadFolder(panel.currentFolder.parent);
                                break;
                            case Qt.Key_Down: panel.moveSelection(resultsView.columns); break;
                            case Qt.Key_Up: panel.moveSelection(-resultsView.columns); break;
                            case Qt.Key_Right:
                                if (!root.wideMenu || (search.text.length && event.modifiers !== Qt.ControlModifier)) return;
                                panel.moveSelection(1);
                                break;
                            case Qt.Key_Left:
                                if (!root.wideMenu || (search.text.length && event.modifiers !== Qt.ControlModifier)) return;
                                panel.moveSelection(-1);
                                break;
                            case Qt.Key_Delete:
                                if (root.timerMode && event.modifiers === Qt.ControlModifier) {
                                    if (!event.isAutoRepeat) panel.cancelTimer();
                                    break;
                                }
                                if (!root.clipboardMode) return;
                                if (event.modifiers === Qt.ControlModifier) panel.manageClipboard(false);
                                else if (event.modifiers === Qt.AltModifier) panel.manageClipboard(true);
                                else return;
                                break;
                            case Qt.Key_Return:
                            case Qt.Key_Enter:
                                if (!event.isAutoRepeat) {
                                    if (root.pickMode)
                                        panel.activateColor(panel.selected, (event.modifiers & Qt.ShiftModifier) !== 0);
                                    else
                                        panel.launch(panel.selected);
                                }
                                break;
                            default: return;
                            }
                            event.accepted = true;
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: search.text.length === 0
                            text: root.calculatorMode ? "Enter an expression…"
                                  : root.pickMode ? "Filter recent colors…"
                                  : root.fileMode ? "Find files… · Backspace to go up"
                                  : root.timerMode ? "Filter timers… · Ctrl+Delete to cancel"
                                  : root.powerMode ? "Search power actions…"
                                  : root.notificationsMode ? "Search notifications…"
                                  : root.wallpaperMode ? "Search wallpapers…" : root.clipboardMode ? "Search clipboard…" : "Search apps or type : for commands…"
                            color: "#b8" + Theme.foreground.slice(1)
                            font.pixelSize: 17
                        }
                    }
                }

                Rectangle {
                    visible: root.calculatorMode
                    anchors {
                        top: searchBox.bottom; left: parent.left; right: parent.right; bottom: parent.bottom
                        topMargin: 10; leftMargin: 18; rightMargin: 18; bottomMargin: 18
                    }
                    radius: 14
                    color: "#70" + Theme.background.slice(1)
                    border.color: "#45" + Theme.rim.slice(1)

                    Text {
                        id: equalsSign
                        anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
                        text: "="
                        color: Theme.silver
                        font.pixelSize: 20
                    }

                    Text {
                        anchors {
                            left: equalsSign.right; right: copyHint.left; verticalCenter: parent.verticalCenter
                            leftMargin: 12; rightMargin: 10
                        }
                        text: panel.calculation || (panel.expression && !calculator.running && !calculatorDelay.running
                            ? "No result" : "—")
                        color: panel.calculation ? Theme.foreground : Theme.silver
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.family: "monospace"
                        font.pixelSize: 22
                    }

                    Text {
                        id: copyHint
                        anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                        visible: panel.calculation.length > 0
                        text: panel.calculationCopied ? "Copied" : "Enter to copy"
                        color: Theme.silver
                        font.pixelSize: 12
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: panel.calculation.length > 0
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: panel.copyCalculation()
                    }
                }

                Text {
                    id: panelStatus
                    anchors { bottom: parent.bottom; left: parent.left; right: parent.right; margins: 18 }
                    visible: text.length > 0
                    text: root.pickMode ? (panel.pickStatus || "Enter · Copy HEX    Shift+Enter · Copy RGB    Ctrl+R · Pick")
                        : root.fileMode && panel.currentFolder
                        ? panel.fileError || panel.currentFolder.path : panel.timerError
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    elide: Qt.ElideLeft
                    color: Theme.foreground
                    font.pixelSize: 14
                }

                GridView {
                    id: resultsView
                    visible: !root.calculatorMode
                    readonly property int columns: root.wideMenu && width >= 480 ? 2 : 1
                    cellWidth: Math.floor(width / columns)
                    cellHeight: root.wallpaperMode ? 84 : root.notificationsMode ? 64 : 47
                    keyNavigationEnabled: false
                    anchors {
                        top: searchBox.bottom; left: parent.left; right: parent.right; bottom: parent.bottom
                        topMargin: 12; leftMargin: 18; rightMargin: 18
                        bottomMargin: panelStatus.visible ? 42 : 18
                    }
                    clip: true
                    model: panel.results
                    boundsBehavior: Flickable.StopAtBounds

                    delegate: Rectangle {
                        id: row
                        required property int index
                        required property var modelData
                        width: resultsView.cellWidth - (resultsView.columns === 2 ? 6 : 0)
                        height: resultsView.cellHeight - 4
                        radius: 10
                        color: panel.selected === index ? "#83" + Theme.selection.slice(1) : "transparent"
                        border.color: panel.selected === index ? "#83" + Theme.rim.slice(1) : "transparent"

                        Image {
                            id: appIcon
                            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                            width: root.wallpaperMode ? 108 : 24
                            height: root.wallpaperMode ? 66 : 24
                            visible: !swatch.visible && !root.notificationsMode && !root.powerMode && !root.clipboardMode && (!root.wallpaperMode || row.modelData.url !== "")
                            source: {
                                if (root.pickMode && row.modelData.hex) return "";
                                if (root.wallpaperMode) return row.modelData.url;
                                if (root.notificationsMode || root.clipboardMode || root.powerMode) return "";
                                const icon = root.fileMode ? (row.modelData.directory ? "folder" : "text-x-generic")
                                    : root.timerMode ? "chronometer" : row.modelData.icon;
                                if (icon.startsWith("/")) return "file://" + encodeURI(icon).replace(/#/g, "%23").replace(/\?/g, "%3F");
                                return Quickshell.iconPath(icon, true)
                                    || Quickshell.iconPath("application-x-executable", true);
                            }
                            sourceSize: root.wallpaperMode ? Qt.size(216, 132) : Qt.size(64, 64)
                            asynchronous: root.wallpaperMode
                            fillMode: Image.PreserveAspectFit

                            Text {
                                anchors.centerIn: parent
                                visible: !root.notificationsMode && !root.powerMode && !root.wideMenu && (appIcon.status === Image.Error || appIcon.status === Image.Null)
                                text: "▦"
                                color: Theme.silver
                                font.pixelSize: 21
                            }
                        }

                        Rectangle {
                            id: swatch
                            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                            width: 24
                            height: 24
                            radius: 5
                            visible: root.pickMode && !!row.modelData.hex
                            color: visible ? row.modelData.hex : "transparent"
                            border.color: "#75ffffff"
                        }

                        Text {
                            id: powerGlyph
                            visible: root.powerMode
                            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                            width: 24
                            horizontalAlignment: Text.AlignHCenter
                            text: root.powerMode ? row.modelData.glyph : ""
                            color: Theme.foreground
                            font.pixelSize: 20
                        }

                        Column {
                            visible: root.notificationsMode
                            anchors { left: parent.left; right: parent.right; margins: 12; verticalCenter: parent.verticalCenter }
                            spacing: 3

                            Text {
                                width: parent.width
                                text: root.notificationsMode
                                    ? [row.modelData.app, row.modelData.summary].filter(Boolean).join(" · ") || "Notification"
                                    : ""
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: Theme.foreground
                                font.pixelSize: 15
                                font.weight: Font.Medium
                            }

                            Text {
                                width: parent.width
                                text: root.notificationsMode ? row.modelData.body : ""
                                visible: text.length > 0
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: Theme.silver
                                font.pixelSize: 13
                            }
                        }

                        Text {
                            visible: !root.notificationsMode
                            anchors {
                                left: root.powerMode ? powerGlyph.right : swatch.visible ? swatch.right : appIcon.visible ? appIcon.right : parent.left
                                leftMargin: 12
                                right: parent.right
                                rightMargin: 12
                                verticalCenter: parent.verticalCenter
                            }
                            text: root.powerMode && panel.pendingPowerAction === row.modelData.action
                                ? "Confirm " + row.modelData.name.toLowerCase()
                                : root.notificationsMode ? ""
                                : root.clipboardMode ? (row.modelData.preview || "Clipboard entry")
                                : root.timerMode ? row.modelData.name + " · " + TimerInput.durationText(row.modelData.seconds)
                                : swatch.visible ? row.modelData.hex + "    " + row.modelData.rgb
                                : row.modelData.name
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: Theme.foreground
                            font.pixelSize: 15
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onEntered: panel.selected = row.index
                            onClicked: panel.launch(row.index)
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        width: Math.max(0, parent.width - 24)
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                        textFormat: Text.PlainText
                        visible: resultsView.count === 0 || panel.clipboardFailed || panel.notificationsFailed
                        text: panel.portRequest
                              ? (panel.inspectedPort
                                  ? (panel.portDetails || "Checking port…") + "\n\nOpen http://localhost:" + panel.inspectedPort + "  ↵"
                                  : "Enter a port between 1 and 65535")
                              : panel.awakeRequest
                              ? (panel.awakeArgument === "off" ? "Restore automatic idle actions  ↵"
                                  : panel.awakeDuration?.seconds && !panel.awakeDuration.label
                                  ? "Keep awake for " + TimerInput.durationText(panel.awakeDuration.seconds) + "  ↵"
                                  : (root.awakeUntil ? "Keep Awake is active\n" : "") + "Enter a duration such as 30m, or type off")
                              : panel.timerRequest
                              ? (timerAction.running ? "Starting timer…"
                                  : panel.timerRequest.error || ("Start timer for " + TimerInput.durationText(panel.timerRequest.seconds)
                                      + (panel.timerRequest.label ? " · " + panel.timerRequest.label : "") + "  ↵"))
                              : root.fileMode ? (panel.fileError && !panel.currentFolder ? panel.fileError
                                  : fileListing.running ? "Loading files…"
                                  : search.text.trim() ? "No matching files" : "Folder is empty")
                              : root.timerMode ? (panel.timerListFailed ? "Timers unavailable"
                                  : !panel.timersLoaded ? "Loading timers…"
                                  : search.text.trim() ? "No matching timers" : "No active timers")
                              : root.powerMode ? "No matching actions"
                              : root.wallpaperMode ? (search.text.length ? "No matching wallpapers" : "No wallpapers found")
                              : root.notificationsMode ? (panel.notificationsFailed ? "Notifications unavailable"
                                  : notificationList.running ? "Loading notifications…"
                                  : search.text.trim() ? "No matching notifications" : "No notifications")
                              : panel.commandSearchActive ? "No matching commands"
                              : !root.clipboardMode ? "No apps found"
                              : panel.clipboardFailed ? "Clipboard history unavailable"
                              : clipboardList.running ? "Loading history…"
                              : search.text.length ? "No matching entries" : "Clipboard history is empty"
                        color: Theme.silver
                        font.pixelSize: 15
                    }
                }
            }
        }
    }
}
