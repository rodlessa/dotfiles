//
// AudioPanel.qml — output device switcher, per-app stream volumes and
// EasyEffects bypass/preset control. Anchored to the bar like the other
// shell popups. Uses Quickshell's native Pipewire API (no wpctl parsing).
//

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Pipewire

PopupWindow {
    id: audio

    property color colBg
    property color colFg
    property color colBlue
    property color colGreen
    property color colRed
    property color colMuted: "#7f849c"
    property string fontFamily
    property real uiScale: 1

    property var anchorWindow: null
    property bool open: false

    readonly property string popoutKey: "audio"
    property bool fastClose: false
    property bool grabReady: false
    property double grabActivatedAt: 0
    property int grabClearRetries: 0
    property bool grabSuppressed: false

    function handleGrabCleared() {
        const fresh = Date.now() - audio.grabActivatedAt < 600
        if (fresh && audio.grabClearRetries < 2) {
            audio.grabClearRetries++
            audio.grabReady = false
            grabRearmTimer.restart()
            return
        }
        if (fresh) {
            audio.grabSuppressed = true
            return
        }
        audio.close()
    }

    function state(): string {
        return "open=" + audio.open + " visible=" + audio.visible
            + " size=" + audio.width + "x" + audio.height
            + " grab=" + (audio.open && audio.grabReady && !audio.grabSuppressed)
            + " suppressed=" + audio.grabSuppressed
    }

    // Open/close animation (keep the window mapped during fade-out).
    property real animIn: 0
    property bool closing: false
    Behavior on animIn { enabled: !audio.fastClose; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }
    visible: open || closing
    function closeFast() {
        if (!audio.open) return
        audio.fastClose = true
        audio.close()
    }

    onOpenChanged: {
        if (audio.open) {
            fastCloseAnim.stop()
            audio.fastClose = false
            audio.grabReady = false
            audio.grabClearRetries = 0
            audio.grabSuppressed = false
            grabDelay.restart()
            audio.closing = false
            audio.animIn = 1
            if (audio.anchorWindow) audio.anchorWindow.requestPopout(audio.popoutKey)
            audio.refresh()
        } else {
            if (audio.fastClose) {
                fastCloseAnim.stop()
                fastCloseAnim.from = audio.animIn
                fastCloseAnim.restart()
            } else {
                audio.animIn = 0
            }
            audio.grabReady = false
            audio.grabClearRetries = 0
            audio.grabSuppressed = false
            grabDelay.stop()
            audio.closing = true
            closeTimer.restart()
            if (audio.anchorWindow) audio.anchorWindow.releasePopout(audio.popoutKey)
        }
    }
    Timer { id: closeTimer; interval: 340; onTriggered: audio.closing = false }
    NumberAnimation {
        id: fastCloseAnim
        target: audio
        property: "animIn"
        to: 0
        duration: 100
        easing.type: Easing.OutCubic
        onFinished: audio.fastClose = false
    }
    Timer { id: grabDelay; interval: 160; onTriggered: audio.grabReady = true }

    Connections {
        target: audio.anchorWindow
        ignoreUnknownSignals: true
        function onActivePopoutChanged() {
            if (audio.open && audio.anchorWindow
                    && audio.anchorWindow.activePopout !== audio.popoutKey)
                audio.closeFast()
        }
    }
    HyprlandFocusGrab {
        active: audio.open && audio.grabReady && !audio.grabSuppressed
        windows: audio.anchorWindow ? [audio, audio.anchorWindow] : [audio]
        onActiveChanged: if (active) audio.grabActivatedAt = Date.now()
        onCleared: audio.handleGrabCleared()
    }
    Timer { id: grabRearmTimer; interval: 200; onTriggered: audio.grabReady = true }

    function toggle() { audio.open = !audio.open }
    function close() { audio.open = false }

    IpcHandler {
        target: "zeru.audio"
        function open(): void { audio.open = true }
        function close(): void { audio.close() }
        function toggle(): void { audio.toggle() }
        function state(): string { return audio.state() }
    }

    anchor.window: anchorWindow
    anchor.rect.x: anchorWindow ? anchorWindow.width - implicitWidth - 12 : 0
    anchor.rect.y: anchorWindow ? anchorWindow.height + 6 : 0
    anchor.adjustment: PopupAdjustment.SlideX
    implicitWidth: Math.round(320 * uiScale)
    implicitHeight: col.implicitHeight + 28
    color: "transparent"

    // Keeps all node audio properties (volumes) bound and updating.
    PwObjectTracker { objects: Pipewire.nodes.values }

    // Also populate EasyEffects status/presets if the panel starts open.
    Component.onCompleted: if (audio.open) audio.refresh()

    readonly property var sinks: Pipewire.nodes.values.filter(function(n) {
        // Hide EasyEffects' virtual sink: this list is physical outputs.
        return n.isSink && !n.isStream && n.audio
            && !/easy[ -]?effects/i.test((n.name || "") + " " + (n.description || ""))
    })
    readonly property var streams: Pipewire.nodes.values.filter(function(n) {
        return n.isStream && n.audio
            && (n.properties["media.class"] || "") === "Stream/Output/Audio"
    })
    function sinkLabel(n) { return n.description || n.nickname || n.name }
    function streamLabel(n) {
        return (n.properties && n.properties["application.name"]) || n.name
    }
    function streamDetail(n) {
        const m = n.properties ? (n.properties["media.name"] || "") : ""
        return (m && m !== "playback") ? m : ""
    }

    readonly property var masterSink: Pipewire.defaultAudioSink
    readonly property bool masterMuted: masterSink && masterSink.audio ? masterSink.audio.muted : false
    readonly property real masterVolume: masterSink && masterSink.audio ? masterSink.audio.volume : 0
    function setMasterVolume(v) {
        if (masterSink && masterSink.audio) masterSink.audio.volume = v
    }
    function toggleMasterMute() {
        if (masterSink && masterSink.audio) masterSink.audio.muted = !masterSink.audio.muted
    }

    // ---- EasyEffects state ----
    property bool eeRunning: false
    property bool eeBypass: false
    property string eePreset: ""
    property var eePresets: []

    function refresh() {
        eeStatusProc.running = true
        eePresetProc.running = true
    }

    Process {
        id: eeStatusProc
        command: ["sh", "-c",
            "if pgrep -x easyeffects >/dev/null; then " +
            "echo running=1; " +
            "echo bypass=$(easyeffects -b 3 2>/dev/null | tail -1); " +
            "easyeffects -s 2>/dev/null | sed -n 's/^output: //p' | head -1; " +
            "else echo running=0; fi"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                audio.eeRunning = false
                audio.eeBypass = false
                audio.eePreset = ""
                for (const line of this.text.trim().split("\n")) {
                    if (line === "running=1") audio.eeRunning = true
                    else if (line.indexOf("bypass=") === 0)
                        audio.eeBypass = line.slice(7).trim() === "1"
                    else if (line.trim() !== "" && line.indexOf("=") < 0)
                        audio.eePreset = line.trim()
                }
            }
        }
    }
    Process {
        id: eePresetProc
        command: ["sh", "-c",
            "ls -1 \"$HOME/.local/share/easyeffects/output\" 2>/dev/null | sed 's/[.]json$//'"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const t = this.text.trim()
                audio.eePresets = t === "" ? [] : t.split("\n")
            }
        }
    }
    Process { id: eeActionProc }

    function eeStart() {
        eeActionProc.command = ["sh", "-c",
            "pgrep -x easyeffects >/dev/null || (setsid easyeffects --service-mode --hide-window >/dev/null 2>&1 &)"]
        eeActionProc.running = true
        eePollTimer.restart()
    }
    function eeToggleBypass() {
        if (!audio.eeRunning) { audio.eeStart(); return }
        eeActionProc.command = ["easyeffects", "--bypass-toggle"]
        eeActionProc.running = true
        eePollTimer.restart()
    }
    function eeLoadPreset(name) {
        eeActionProc.command = ["sh", "-c",
            "pgrep -x easyeffects >/dev/null || { setsid easyeffects --service-mode --hide-window >/dev/null 2>&1 & sleep 2; }; " +
            "easyeffects -l \"$0\"", name]
        eeActionProc.running = true
        eePollTimer.restart()
    }

    Timer { id: eePollTimer; interval: 1800; onTriggered: eeStatusProc.running = true }
    Timer {
        interval: 5000
        running: audio.open
        repeat: true
        triggeredOnStart: true
        onTriggered: eeStatusProc.running = true
    }

    Rectangle {
        anchors.fill: parent
        radius: 14
        color: Qt.rgba(audio.colBg.r, audio.colBg.g, audio.colBg.b, 1.0)
        border.color: Qt.rgba(audio.colBlue.r, audio.colBlue.g, audio.colBlue.b, 0.55)
        border.width: 1

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 3
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            height: 1
            radius: 0.5
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.12) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
        opacity: Math.min(1, Math.max(0, audio.animIn))
        scale: 0.88 + 0.12 * audio.animIn
        transformOrigin: Item.TopRight
        transform: Translate { y: (1 - audio.animIn) * -14 }

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: 14
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Audio"
                    color: audio.colFg
                    font.family: audio.fontFamily
                    font.bold: true
                    font.pixelSize: Math.round(13 * uiScale)
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: "output"
                    color: audio.colMuted
                    font.family: audio.fontFamily
                    font.pixelSize: Math.round(9 * uiScale)
                }
            }

            // ---- Master volume (default sink) ----
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: audio.masterMuted ? "\uF026" : "\uF028"
                    color: audio.masterMuted ? audio.colRed : audio.colFg
                    font.family: audio.fontFamily
                    font.pixelSize: Math.round(13 * uiScale)
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -6
                        cursorShape: Qt.PointingHandCursor
                        onClicked: audio.toggleMasterMute()
                    }
                }

                VolSlider {
                    Layout.fillWidth: true
                    value: audio.masterVolume
                    accent: audio.colBlue
                    trackColor: audio.colMuted
                    onMoved: (v) => audio.setMasterVolume(v)
                }

                Text {
                    Layout.preferredWidth: 34
                    horizontalAlignment: Text.AlignRight
                    text: Math.round(audio.masterVolume * 100) + "%"
                    color: audio.masterMuted ? audio.colMuted : audio.colFg
                    font.family: audio.fontFamily
                    font.pixelSize: Math.round(10 * uiScale)
                }
            }

            // ---- Output devices ----
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                Repeater {
                    model: audio.sinks
                    delegate: Rectangle {
                        id: sinkRow
                        required property var modelData
                        readonly property bool current: modelData === Pipewire.defaultAudioSink
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.round(28 * uiScale)
                        radius: 6
                        color: current ? Qt.rgba(audio.colBlue.r, audio.colBlue.g, audio.colBlue.b, 0.16) : "transparent"
                        Behavior on color { ColorAnimation { duration: 140 } }
                        clip: true
                        scale: sinkMouse.pressed ? 0.96 : 1
                        Behavior on scale { SpringAnimation { spring: 6; damping: 0.45; epsilon: 0.005 } }

                        Rectangle {
                            id: sinkRipple
                            anchors.centerIn: parent
                            width: 4
                            height: 4
                            radius: width / 2
                            opacity: 0
                            color: Qt.rgba(audio.colBlue.r, audio.colBlue.g, audio.colBlue.b, 0.30)
                        }
                        ParallelAnimation {
                            id: sinkRippleAnim
                            NumberAnimation { target: sinkRipple; property: "width"; from: 4; to: sinkRow.width * 1.2; duration: 300; easing.type: Easing.OutCubic }
                            NumberAnimation { target: sinkRipple; property: "height"; from: 4; to: sinkRow.width * 1.2; duration: 300; easing.type: Easing.OutCubic }
                            NumberAnimation { target: sinkRipple; property: "opacity"; from: 0.30; to: 0; duration: 320; easing.type: Easing.OutCubic }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 6

                            Rectangle {
                                width: 7
                                height: 7
                                radius: 4
                                color: parent.parent.current ? audio.colBlue : audio.colMuted
                                Layout.alignment: Qt.AlignVCenter
                            }
                            Text {
                                text: audio.sinkLabel(modelData)
                                color: parent.parent.current ? audio.colBlue : audio.colFg
                                font.family: audio.fontFamily
                                font.pixelSize: Math.round(11 * uiScale)
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                visible: modelData.audio && modelData.audio.muted
                                text: "muted"
                                color: audio.colMuted
                                font.family: audio.fontFamily
                                font.pixelSize: Math.round(9 * uiScale)
                            }
                        }
                        MouseArea {
                            id: sinkMouse
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onPressed: {
                                sinkRipple.width = 4
                                sinkRipple.height = 4
                                sinkRipple.opacity = 0.30
                                sinkRippleAnim.restart()
                            }
                            onClicked: Pipewire.preferredDefaultAudioSink = modelData
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: audio.colMuted; opacity: 0.2 }

            // ---- Per-application streams ----
            Text {
                text: "Applications"
                color: audio.colMuted
                font.family: audio.fontFamily
                font.pixelSize: Math.round(9 * uiScale)
                font.bold: true
            }
            Text {
                visible: audio.streams.length === 0
                text: "No active playback streams"
                color: audio.colMuted
                font.family: audio.fontFamily
                font.pixelSize: Math.round(10 * uiScale)
            }
            Repeater {
                model: audio.streams
                delegate: ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 2

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text {
                            text: audio.streamLabel(modelData)
                            color: audio.colFg
                            font.family: audio.fontFamily
                            font.pixelSize: Math.round(11 * uiScale)
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        Text {
                            text: modelData.audio && modelData.audio.muted ? "\uF026" : "\uF028"
                            color: modelData.audio && modelData.audio.muted ? audio.colRed : audio.colMuted
                            font.family: audio.fontFamily
                            font.pixelSize: Math.round(11 * uiScale)
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -5
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (modelData.audio)
                                        modelData.audio.muted = !modelData.audio.muted
                                }
                            }
                        }
                        Text {
                            text: Math.round((modelData.audio ? modelData.audio.volume : 0) * 100) + "%"
                            color: audio.colMuted
                            font.family: audio.fontFamily
                            font.pixelSize: Math.round(10 * uiScale)
                        }
                    }
                    Text {
                        visible: text !== ""
                        text: audio.streamDetail(modelData)
                        color: audio.colMuted
                        opacity: 0.75
                        font.family: audio.fontFamily
                        font.pixelSize: Math.round(9 * uiScale)
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    VolSlider {
                        Layout.fillWidth: true
                        value: modelData.audio ? modelData.audio.volume : 0
                        accent: audio.colBlue
                        trackColor: audio.colMuted
                        onMoved: (v) => { if (modelData.audio) modelData.audio.volume = v }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: audio.colMuted; opacity: 0.2 }

            // ---- EasyEffects ----
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    width: 7
                    height: 7
                    radius: 4
                    color: audio.eeRunning ? audio.colGreen : audio.colMuted
                    Layout.alignment: Qt.AlignVCenter
                }
                Text {
                    text: "EasyEffects"
                    color: audio.colFg
                    font.family: audio.fontFamily
                    font.pixelSize: Math.round(11 * uiScale)
                    Layout.fillWidth: true
                }
                Rectangle {
                    Layout.preferredWidth: 62
                    Layout.preferredHeight: Math.round(24 * uiScale)
                    radius: 6
                    color: !audio.eeRunning
                        ? Qt.rgba(audio.colBlue.r, audio.colBlue.g, audio.colBlue.b, 0.16)
                        : audio.eeBypass
                            ? Qt.rgba(audio.colGreen.r, audio.colGreen.g, audio.colGreen.b, 0.20)
                            : Qt.rgba(1, 1, 1, 0.06)
                    Behavior on color { ColorAnimation { duration: 140 } }
                    Text {
                        anchors.centerIn: parent
                        text: !audio.eeRunning ? "Start"
                            : audio.eeBypass ? "Bypass on" : "Bypass off"
                        color: !audio.eeRunning ? audio.colBlue
                            : audio.eeBypass ? audio.colGreen : audio.colMuted
                        font.family: audio.fontFamily
                        font.pixelSize: Math.round(9 * uiScale)
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: audio.eeToggleBypass()
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                Repeater {
                    model: audio.eePresets
                    delegate: Rectangle {
                        id: presetRow
                        required property var modelData
                        readonly property bool active: audio.eePreset === modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.round(24 * uiScale)
                        radius: 6
                        color: active
                            ? Qt.rgba(audio.colBlue.r, audio.colBlue.g, audio.colBlue.b, 0.18)
                            : Qt.rgba(1, 1, 1, 0.06)
                        Behavior on color { ColorAnimation { duration: 140 } }
                        clip: true
                        scale: presetMouse.pressed ? 0.94 : 1
                        Behavior on scale { SpringAnimation { spring: 6; damping: 0.45; epsilon: 0.005 } }

                        Rectangle {
                            id: presetRipple
                            anchors.centerIn: parent
                            width: 4
                            height: 4
                            radius: width / 2
                            opacity: 0
                            color: Qt.rgba(audio.colBlue.r, audio.colBlue.g, audio.colBlue.b, 0.30)
                        }
                        ParallelAnimation {
                            id: presetRippleAnim
                            NumberAnimation { target: presetRipple; property: "width"; from: 4; to: presetRow.width * 1.3; duration: 300; easing.type: Easing.OutCubic }
                            NumberAnimation { target: presetRipple; property: "height"; from: 4; to: presetRow.width * 1.3; duration: 300; easing.type: Easing.OutCubic }
                            NumberAnimation { target: presetRipple; property: "opacity"; from: 0.30; to: 0; duration: 320; easing.type: Easing.OutCubic }
                        }

                        Text {
                            anchors.centerIn: parent
                            text: modelData
                            color: parent.active ? audio.colBlue : audio.colMuted
                            font.family: audio.fontFamily
                            font.pixelSize: Math.round(9 * uiScale)
                        }
                        MouseArea {
                            id: presetMouse
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onPressed: {
                                presetRipple.width = 4
                                presetRipple.height = 4
                                presetRipple.opacity = 0.30
                                presetRippleAnim.restart()
                            }
                            onClicked: audio.eeLoadPreset(modelData)
                        }
                    }
                }
            }
        }
    }

    // ---- Small slider ----
    component VolSlider: Item {
        id: slider

        property real value: 0
        property color accent: "#89b4fa"
        property color trackColor: "#7f849c"
        signal moved(real v)

        implicitHeight: 14

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: 4
            radius: 2
            color: Qt.rgba(1, 1, 1, 0.12)

            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, slider.value))
                height: parent.height
                radius: 2
                color: slider.accent
            }
        }
        Rectangle {
            width: 10
            height: 10
            radius: 5
            x: Math.max(0, Math.min(slider.width - width, slider.width * Math.max(0, Math.min(1, slider.value)) - width / 2))
            anchors.verticalCenter: parent.verticalCenter
            color: slider.accent
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onPressed: (mouse) => slider.moved(Math.max(0, Math.min(1, mouse.x / width)))
            onPositionChanged: (mouse) => {
                if (pressed) slider.moved(Math.max(0, Math.min(1, mouse.x / width)))
            }
        }
    }
}
