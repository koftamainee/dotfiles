import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: saver
    signal exitRequested()
    signal captureFailed()
    readonly property bool playing: desktop.hasContent && !finished
    property bool finished: false
    property bool rewinding: false
    property real playhead: 0
    property real driftPhase: 0
    readonly property real easedPlayhead: Math.sin(Math.PI * playhead / 2)
    readonly property real phaseAtFullDissolve: 1.3
    readonly property real driftFraction: 0.25

    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "glass-screensaver"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: playing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: playing ? fullInput : emptyInput
    Region { id: emptyInput }
    Region { id: fullInput; width: saver.width; height: saver.height }

    function finish(failed: bool): void {
        if (finished) return;
        finished = true;
        if (failed) captureFailed();
        else exitRequested();
    }

    function rewind(): void {
        if (!playing || rewinding) return;
        rewinding = true;
        forward.stop();
        drift.stop();
        if (playhead <= 0) {
            finish(false);
            return;
        }

        backward.from = playhead;
        backward.start();
    }

    onPlayingChanged: {
        if (!playing) return;
        controls.forceActiveFocus();
        forward.start();
    }

    NumberAnimation {
        id: forward
        target: saver
        property: "playhead"
        from: 0
        to: 1
        duration: 6500
        onFinished: drift.start()
    }

    NumberAnimation {
        id: drift
        target: saver
        property: "driftPhase"
        from: 0
        to: 2 * Math.PI
        duration: Math.round(forward.duration * to / (saver.phaseAtFullDissolve * saver.driftFraction))
        loops: Animation.Infinite
    }

    NumberAnimation {
        id: backward
        target: saver
        property: "playhead"
        to: 0
        duration: 500
        easing.type: Easing.InSine
        onFinished: saver.finish(false)
    }

    // Wait for the command palette's surface to disappear before capturing.
    Timer {
        interval: 150
        running: true
        onTriggered: desktop.captureFrame()
    }

    Timer {
        interval: 3000
        running: !desktop.hasContent && !saver.finished
        onTriggered: saver.finish(true)
    }

    ScreencopyView {
        id: desktop
        anchors.fill: parent
        captureSource: saver.screen
        live: false
        paintCursor: false
    }

    ShaderEffectSource {
        id: desktopTexture
        sourceItem: desktop
        hideSource: true
        visible: false
    }

    ShaderEffect {
        anchors.fill: parent
        visible: saver.playing
        property var desktopImage: desktopTexture
        // The linear part of the opening phase carries its speed into the idle loop.
        property real phase: saver.driftPhase + saver.phaseAtFullDissolve
            * ((1 - saver.driftFraction) * saver.easedPlayhead + saver.driftFraction * saver.playhead)
        property real dissolve: 0.5 - 0.5 * Math.cos(Math.PI * saver.easedPlayhead)
        property real aspect: width / Math.max(1, height)
        fragmentShader: "desktop-saver.frag.qsb"
    }

    Item {
        id: controls
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Escape) return;
            event.accepted = true;
            if (!event.isAutoRepeat) saver.rewind();
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            cursorShape: Qt.BlankCursor
        }
    }

    IdleInhibitor {
        window: saver
        enabled: saver.playing
    }

    Process {
        running: saver.playing
        stdinEnabled: saver.playing
        command: ["systemd-inhibit", "--no-ask-password", "--what=idle",
            "--who=Glass Launcher", "--why=Screensaver", "cat"]
        onExited: (code, _) => {
            if (saver.playing && code !== 0)
                console.warn("Could not acquire system idle inhibitor for the screensaver");
        }
    }
}
