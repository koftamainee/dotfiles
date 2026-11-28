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
        if (mode === "open" || mode === "clipboard" || mode === "wallpapers" || mode === "power")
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
            property bool refracting: false
            property real progress: 0
            readonly property real zoom: 0.96 + 0.04 * progress
            readonly property int cardWidth: Math.min(root.powerMode ? 360 : root.wideMenu ? 940 : 620, (targetScreen?.width ?? 1000) - 32)
            readonly property int cardHeight: Math.min(root.powerMode ? 290 : root.wideMenu ? 540 : 420, (targetScreen?.height ?? 600) - 32)
            property var clipboardEntries: []
            property bool clipboardFailed: false
            property var appLaunchCounts: ({})
            readonly property string powerQuery: root.powerMode ? search.text.trim().toLowerCase() : ""
            readonly property var results: root.powerMode
                ? root.powerActions.filter(action => action.name.toLowerCase().includes(powerQuery))
                : root.wallpaperMode ? matchingWallpapers(search.text, wallpaperFiles.count)
                : root.clipboardMode ? matchingClips(search.text) : matches(search.text)
            property int selected: root.powerMode ? 3 : 0
            property string pendingPowerAction: ""
            property string chosenPowerAction: ""
            onSelectedChanged: pendingPowerAction = ""

            Component.onCompleted: appLaunchCounts = root.launchCounts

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
            BackgroundEffect.blurRegion: opening && !refracting && progress > 0 ? fallbackBlur : null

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

            function reveal(useFrame: bool): void {
                if (opening) return;
                deadline.stop();
                refracting = useFrame;
                opening = true;
                Qt.callLater(() => {
                    search.forceActiveFocus();
                    progress = 1;
                });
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
                if (closing || index < 0 || index >= results.length) return;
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

            Timer { id: deadline; interval: 55; running: true; onTriggered: panel.reveal(false) }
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

            ScreencopyView {
                id: frame
                width: panel.targetScreen?.width ?? 1
                height: panel.targetScreen?.height ?? 1
                captureSource: panel.targetScreen
                paintCursor: false
                live: false
                onHasContentChanged: {
                    if (hasContent) panel.reveal(true);
                    else if (panel.opening) panel.refracting = false;
                }
                onStopped: panel.reveal(false)
            }

            ShaderEffectSource {
                id: frameTexture
                sourceItem: frame
                hideSource: true
                visible: false
                live: true
            }

            Region { id: emptyInput }
            Region { id: cardInput; width: panel.width; height: panel.height; radius: 26 }

            Region {
                id: fallbackBlur
                x: Math.round((panel.width - panel.width * panel.zoom) / 2)
                y: Math.round((panel.height - panel.height * panel.zoom) / 2)
                width: Math.round(panel.width * panel.zoom)
                height: Math.round(panel.height * panel.zoom)
                radius: 26
            }

            Item {
                anchors.fill: parent
                opacity: panel.progress
                scale: panel.zoom

                ShaderEffect {
                    anchors.fill: parent
                    visible: panel.refracting
                    property var backdrop: frameTexture
                    property vector2d panelSize: Qt.vector2d(width, height)
                    property vector2d outputSize: Qt.vector2d(frame.width, frame.height)
                    property real progress: panel.progress
                    property real zoom: panel.zoom
                    property color glassTint: Theme.glass
                    fragmentShader: "glass.frag.qsb"
                }

                Rectangle {
                    anchors.fill: parent
                    visible: !panel.refracting
                    radius: 26
                    border.color: "#55ffffff"
                    gradient: Gradient {
                        GradientStop { position: 0; color: "#96" + Theme.surface.slice(1) }
                        GradientStop { position: 1; color: "#c2" + Theme.glass.slice(1) }
                    }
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
                            text: root.powerMode ? "Search power actions…"
                                  : root.wallpaperMode ? "Search wallpapers…" : root.clipboardMode ? "Search clipboard…" : "Search apps…"
                            color: "#b8" + Theme.foreground.slice(1)
                            font.pixelSize: 17
                        }
                    }
                }

                GridView {
                    id: resultsView
                    readonly property int columns: root.wideMenu && width >= 480 ? 2 : 1
                    cellWidth: Math.floor(width / columns)
                    cellHeight: root.wallpaperMode ? 84 : 47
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
                            visible: !root.powerMode && !root.clipboardMode && (!root.wallpaperMode || row.modelData.url !== "")
                            source: {
                                if (root.wallpaperMode) return row.modelData.url;
                                if (root.clipboardMode || root.powerMode) return "";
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
                                visible: !root.powerMode && !root.wideMenu && (appIcon.status === Image.Error || appIcon.status === Image.Null)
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

                        Text {
                            anchors {
                                left: root.powerMode ? powerGlyph.right : appIcon.visible ? appIcon.right : parent.left
                                leftMargin: 12
                                right: parent.right
                                rightMargin: 12
                                verticalCenter: parent.verticalCenter
                            }
                            text: root.powerMode && panel.pendingPowerAction === row.modelData.action
                                ? "Confirm " + row.modelData.name.toLowerCase()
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
                        visible: resultsView.count === 0 || panel.clipboardFailed
                        text: root.powerMode ? "No matching actions"
                              : root.wallpaperMode ? (search.text.length ? "No matching wallpapers" : "No wallpapers found")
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
