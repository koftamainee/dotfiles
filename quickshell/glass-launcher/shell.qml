//@ pragma IconTheme Papirus-Dark
pragma ComponentBehavior: Bound

import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "palette.js" as Theme

ShellRoot {
    id: root
    property string focusedOutput: ""
    property string mode: "open"
    readonly property bool clipboardMode: mode === "clipboard"
    readonly property bool wallpaperMode: mode === "wallpapers"
    readonly property bool notificationsMode: mode === "notifications"
    readonly property bool calculatorMode: mode === "calculator"
    readonly property bool powerMode: mode === "power"
    readonly property var powerActions: [
        { name: "Shutdown", action: "poweroff", glyph: "⏻", confirm: true },
        { name: "Reboot", action: "reboot", glyph: "↻", confirm: true },
        { name: "Sleep", action: "sleep", glyph: "☾", confirm: false },
        { name: "Lock", action: "lock", glyph: "⊙", confirm: false }
    ]
    readonly property bool wideMenu: clipboardMode || wallpaperMode
    readonly property var apps: DesktopEntries.applications.values
    property var launchCounts: ({})

    FileView {
        id: launchHistory
        path: Quickshell.statePath("app-launch-counts.json")
        blockLoading: true
        blockWrites: true
        atomicWrites: true
        printErrors: false
        onSaveFailed: error => console.warn("Could not save app launch counts:", FileViewError.toString(error))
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
        if (windowLoader.active) return;
        focusedOutput = output;
        mode = menu;
        windowLoader.active = true;
    }

    IpcHandler {
        target: "launcher"
        function open(output: string): void { root.openLauncher(output, "open"); }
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
        const mode = Quickshell.env("GLASS_LAUNCHER_OPEN");
        if (mode === "open" || mode === "clipboard" || mode === "wallpapers" || mode === "power" || mode === "notifications" || mode === "calculator")
            Qt.callLater(root.openLauncher, Quickshell.env("GLASS_LAUNCHER_OUTPUT") ?? "", mode);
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
            readonly property string powerQuery: root.powerMode ? search.text.trim().toLowerCase() : ""
            readonly property string expression: root.calculatorMode ? search.text.trim() : ""
            property string calculation: ""
            property bool calculationCopied: false
            readonly property var results: root.calculatorMode ? []
                : root.powerMode
                ? root.powerActions.filter(action => action.name.toLowerCase().includes(powerQuery))
                : root.wallpaperMode ? matchingWallpapers(search.text, wallpaperFiles.count)
                : root.notificationsMode ? matchingNotifications(search.text)
                : root.clipboardMode ? matchingClips(search.text) : matches(search.text)
            property int selected: root.powerMode ? 3 : 0
            property string pendingPowerAction: ""
            property string chosenPowerAction: ""
            onSelectedChanged: pendingPowerAction = ""

            Component.onCompleted: {
                appLaunchCounts = root.launchCounts;
                opening = true;
                Qt.callLater(() => {
                    if (closing) return;
                    search.forceActiveFocus();
                    progress = 1;
                });
            }

            screen: targetScreen
            visible: true
            mask: opening ? cardInput : emptyInput
            implicitWidth: cardWidth
            implicitHeight: cardHeight
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "glass-launcher"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: opening ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            BackgroundEffect.blurRegion: opening && progress > 0 ? glassBlur : null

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
                command: ["qalc", "-defaults", "-nocurrencies", "-m", "650", "-t", "--", "(" + request + ")"]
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
                if (root.notificationsMode || closing || index < 0 || index >= results.length) return;
                if (root.powerMode) {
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
                    Qt.callLater(() => {
                        windowLoader.active = false;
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
                            panel.selected = root.powerMode && !text.trim() ? root.powerActions.length - 1 : 0;
                            resultsView.positionViewAtBeginning();
                        }
                        Keys.onPressed: event => {
                            if (root.calculatorMode && event.key !== Qt.Key_Escape) {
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
                            case Qt.Key_Escape: panel.closeLauncher(); break;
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
                                if (!root.clipboardMode) return;
                                if (event.modifiers === Qt.ControlModifier) panel.manageClipboard(false);
                                else if (event.modifiers === Qt.AltModifier) panel.manageClipboard(true);
                                else return;
                                break;
                            case Qt.Key_Return:
                            case Qt.Key_Enter:
                                if (!root.powerMode || !event.isAutoRepeat)
                                    panel.launch(panel.selected);
                                break;
                            default: return;
                            }
                            event.accepted = true;
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: search.text.length === 0
                            text: root.calculatorMode ? "Enter an expression…"
                                  : root.powerMode ? "Search power actions…"
                                  : root.notificationsMode ? "Search notifications…"
                                  : root.wallpaperMode ? "Search wallpapers…" : root.clipboardMode ? "Search clipboard…" : "Search apps…"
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

                GridView {
                    id: resultsView
                    visible: !root.calculatorMode
                    readonly property int columns: root.wideMenu && width >= 480 ? 2 : 1
                    cellWidth: Math.floor(width / columns)
                    cellHeight: root.wallpaperMode ? 84 : root.notificationsMode ? 64 : 47
                    keyNavigationEnabled: false
                    anchors {
                        top: searchBox.bottom; left: parent.left; right: parent.right; bottom: parent.bottom
                        topMargin: 12; leftMargin: 18; rightMargin: 18; bottomMargin: 18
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
                            visible: !root.notificationsMode && !root.powerMode && !root.clipboardMode && (!root.wallpaperMode || row.modelData.url !== "")
                            source: {
                                if (root.wallpaperMode) return row.modelData.url;
                                if (root.notificationsMode || root.clipboardMode || root.powerMode) return "";
                                const icon = row.modelData.icon;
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
                                left: root.powerMode ? powerGlyph.right : appIcon.visible ? appIcon.right : parent.left
                                leftMargin: 12
                                right: parent.right
                                rightMargin: 12
                                verticalCenter: parent.verticalCenter
                            }
                            text: root.powerMode && panel.pendingPowerAction === row.modelData.action
                                ? "Confirm " + row.modelData.name.toLowerCase()
                                : root.notificationsMode ? ""
                                : root.clipboardMode ? (row.modelData.preview || "Clipboard entry") : row.modelData.name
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
                        visible: resultsView.count === 0 || panel.clipboardFailed || panel.notificationsFailed
                        text: root.powerMode ? "No matching actions"
                              : root.wallpaperMode ? (search.text.length ? "No matching wallpapers" : "No wallpapers found")
                              : root.notificationsMode ? (panel.notificationsFailed ? "Notifications unavailable"
                                  : notificationList.running ? "Loading notifications…"
                                  : search.text.trim() ? "No matching notifications" : "No notifications")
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
