//
// Dashboard.qml — tabbed popup (Dashboard / Media / Performance), anchored
// off the dock. Caelestia's shell also has a Weather tab; skipped here
// since there's no weather data source wired into this config yet.
//

import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import "ClaudeUsage.js" as ClaudeUsage

PopupWindow {
    id: dash

    property color colBg
    property color colFg
    property color colBlue
    property color colGreen
    property color colRed
    property color colWarn
    property color colMuted: "#7f849c"
    property string fontFamily
    property real uiScale: 1

    property real cpuUsage: 0
    property real memUsage: 0
    property real tempC: 0
    property real gpuUsage: 0
    property real gpuTempC: 0
    property real memUsedGiB: 0
    property real memTotalGiB: 0
    property real gpuVramUsedGiB: 0
    property real gpuVramTotalGiB: 0
    property real gpuPowerW: 0
    property real diskRootFreeGiB: 0
    property real diskGamesFreeGiB: 0

    // Gauge visibility editor (gear in the tab bar; hidden by default).
    property bool gaugeConfigOpen: false
    property string sysHostname: ""
    property string sysDistro: ""
    property string sysKernel: ""

    // AI/gateway service states (systemd --user) + ollama.
    property string svcLlmRouter: "unknown"
    property string svcHermes: "unknown"
    property string svcOpenclaw: "unknown"
    property string restartingUnit: ""
    property string ollamaModel: ""
    property string ollamaSize: ""

    function svcColor(state) {
        return state === "active" ? dash.colGreen
             : state === "failed" ? dash.colRed : dash.colMuted
    }
    function svcLabel(state) {
        return state === "active" ? "active"
             : state === "failed" ? "failed" : "inactive"
    }
    function restartService(unit) {
        dash.restartingUnit = unit
        restartClear.restart()
        serviceRestartProc.command = ["systemctl", "--user", "restart", unit]
        serviceRestartProc.running = true
    }
    Timer { id: restartClear; interval: 2000; onTriggered: dash.restartingUnit = "" }

    // ---- Usage tracker ----
    // Claude values are manual/seeded and display-only; OpenCode is polled
    // from the real experimental usage endpoint and shows "not linked" until
    // the location is paired with an OpenCode Console workspace.
    property var usageState: ({})
    property int usageTick: 0
    property string ocStatus: "checking"
    property var ocMeters: null
    property string usageFilePath: Quickshell.env("HOME") + "/.local/state/quickshell/usage_tracker.json"

    function fmtReset(ms) {
        if (!ms || ms <= Date.now()) return "may have reset"
        const s = Math.floor((ms - Date.now()) / 1000)
        const d = Math.floor(s / 86400)
        const h = Math.floor((s % 86400) / 3600)
        const m = Math.floor((s % 3600) / 60)
        if (d > 0) return d + "d " + h + "h"
        if (h > 0) return h + "h " + m + "m"
        if (m > 0) return m + "m"
        return "<1m"
    }

    // Gauge subtitles are narrow; use a compact stale wording there.
    function fmtGaugeReset(ms) {
        if (!ms || ms <= Date.now()) return "may reset"
        return dash.fmtReset(ms)
    }
    function claudeEntry(key) {
        const c = dash.usageState && dash.usageState.claude
        return c ? c[key] : null
    }
    function claudePct(key) {
        const e = dash.claudeEntry(key)
        return e && e.usedPct !== undefined ? e.usedPct : 0
    }
    function usageWarn(pct) { return pct >= 70 && pct < 90 }
    function usageAlarm(pct) { return pct >= 90 }


    FileView {
        id: usageTrackerFile
        path: dash.usageFilePath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                dash.usageState = JSON.parse(text())
            } catch (e) {
                console.warn("Dashboard.qml: failed to parse usage_tracker.json:", e)
                // Keep the previous values rather than blanking the gauges.
            }
        }
    }

    Timer {
        interval: 30000
        running: dash.open
        repeat: true
        triggeredOnStart: true
        onTriggered: dash.usageTick++
    }

    Process {
        id: ocUsageProc
        command: ["opencode", "api", "experimental.usage.limits"]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = this.text.trim()
                if (raw === "") { dash.ocStatus = "error"; dash.ocMeters = null; return }
                try {
                    const obj = JSON.parse(raw)
                    if (!obj || !obj.data) {
                        dash.ocStatus = "notlinked"
                        dash.ocMeters = null
                        return
                    }
                    const go = obj.data.go
                    if (!go) {
                        dash.ocStatus = "linked"
                        dash.ocMeters = null
                        return
                    }
                    dash.ocMeters = {
                        rolling: { usedPct: go.rolling ? go.rolling.percent : 0,
                                   resetsAt: go.rolling ? go.rolling.resetsAt : 0 },
                        weekly:  { usedPct: go.weekly ? go.weekly.percent : 0,
                                   resetsAt: go.weekly ? go.weekly.resetsAt : 0 },
                        monthly: { usedPct: go.monthly ? go.monthly.percent : 0,
                                   resetsAt: go.monthly ? go.monthly.resetsAt : 0 }
                    }
                    dash.ocStatus = "linked"
                } catch (e) {
                    dash.ocStatus = "error"
                    dash.ocMeters = null
                }
            }
        }
    }
    Timer {
        interval: 60000
        running: dash.open
        repeat: true
        triggeredOnStart: true
        onTriggered: ocUsageProc.running = true
    }

    // ---- Live Claude usage (claude -p "/usage", every 10 min) ----
    // Slash commands are handled before the model, so this costs process
    // spawn time, not model usage. Failures leave the last JSON untouched.
    Process {
        id: claudeUsageProc
        command: ["timeout", "15", "claude", "-p", "/usage"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const parsed = ClaudeUsage.parseClaudeUsage(this.text, Date.now())
                if (!parsed) {
                    console.warn("Dashboard.qml: claude -p /usage parse failed; keeping last values")
                    return
                }
                const oc = dash.usageState && dash.usageState.opencode
                    ? dash.usageState.opencode : ({ linked: false })
                const payload = ({ claude: parsed, opencode: oc })
                const json = JSON.stringify(payload)
                // Atomic replace so watchChanges never reads a partial file.
                claudeUsageWriter.command = ["sh", "-c",
                    "printf '%s' '" + json + "' > '" + dash.usageFilePath + ".tmp'"
                    + " && mv '" + dash.usageFilePath + ".tmp' '" + dash.usageFilePath + "'"]
                claudeUsageWriter.running = true
            }
        }
    }
    Process { id: claudeUsageWriter }
    Timer {
        interval: 600000
        running: dash.open
        repeat: true
        triggeredOnStart: true
        onTriggered: claudeUsageProc.running = true
    }

    // Gauge visibility (Performance tab). Each gauge has its own switch and
    // all four start on; the switch stays visible when its gauge is hidden.
    property bool cpuUsageOn: true
    property bool cpuTempOn: true
    property bool gpuUsageOn: true
    property bool gpuTempOn: true

    property var anchorWindow: null
    property bool open: false

    // Shared popup coordinator (bar.activePopout) + fast swap-close.
    readonly property string popoutKey: "dashboard"
    property bool fastClose: false
    property bool grabReady: false

    // Guard against Hyprland's passive-refocus focus-grab clear (0.57.2):
    // a freshly created grab can be cleared with no user input. Retry once or
    // twice, then keep the popup usable without a grab rather than vanishing.
    property double grabActivatedAt: 0
    property int grabClearRetries: 0
    property bool grabSuppressed: false

    function handleGrabCleared() {
        const fresh = Date.now() - dash.grabActivatedAt < 600
        if (fresh && dash.grabClearRetries < 2) {
            dash.grabClearRetries++
            dash.grabReady = false
            grabRearmTimer.restart()
            return
        }
        if (fresh) {
            dash.grabSuppressed = true
            return
        }
        dash.close()
    }

    function state(): string {
        return "open=" + dash.open + " visible=" + dash.visible
            + " size=" + dash.width + "x" + dash.height
            + " grab=" + (dash.open && dash.grabReady && !dash.grabSuppressed)
            + " suppressed=" + dash.grabSuppressed
    }

    // Open/close animation. The Qt window is deleted when hidden, so it has to
    // stay visible until the fade-out finishes.
    property real animIn: 0
    property bool closing: false
    Behavior on animIn { enabled: !dash.fastClose; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }
    visible: open || closing
    property real memSweep: 1
    function playPerfSweep() {
        if (dash.tabIndex !== 2) return
        cpuLoadGauge.sweepIn(0)
        cpuTempGauge.sweepIn(55)
        gpuLoadGauge.sweepIn(110)
        gpuTempGauge.sweepIn(165)
        dash.memSweep = 0
        memSweepAnim.restart()
    }
    onTabIndexChanged: if (dash.open && dash.tabIndex === 2) dash.playPerfSweep()

    function closeFast() {
        if (!dash.open) return
        dash.fastClose = true
        dash.close()
    }

    onOpenChanged: {
        if (dash.open) {
            fastCloseAnim.stop()
            dash.fastClose = false
            dash.grabReady = false
            dash.grabClearRetries = 0
            dash.grabSuppressed = false
            grabDelay.restart()
            dash.closing = false
            dash.animIn = 1
            if (dash.anchorWindow) dash.anchorWindow.requestPopout(dash.popoutKey)
            if (dash.tabIndex === 2) dash.playPerfSweep()
        } else {
            if (dash.fastClose) {
                fastCloseAnim.stop()
                fastCloseAnim.from = dash.animIn
                fastCloseAnim.restart()
            } else {
                dash.animIn = 0
            }
            dash.grabReady = false
            dash.grabClearRetries = 0
            dash.grabSuppressed = false
            grabDelay.stop()
            dash.closing = true
            closeTimer.restart()
            if (dash.anchorWindow) dash.anchorWindow.releasePopout(dash.popoutKey)
        }
    }
    Timer { id: closeTimer; interval: 340; onTriggered: dash.closing = false }
    NumberAnimation {
        id: fastCloseAnim
        target: dash
        property: "animIn"
        to: 0
        duration: 100
        easing.type: Easing.OutCubic
        onFinished: dash.fastClose = false
    }
    Timer { id: grabDelay; interval: 160; onTriggered: dash.grabReady = true }

    Connections {
        target: dash.anchorWindow
        ignoreUnknownSignals: true
        function onActivePopoutChanged() {
            if (dash.open && dash.anchorWindow
                    && dash.anchorWindow.activePopout !== dash.popoutKey)
                dash.closeFast()
        }
    }
    HyprlandFocusGrab {
        active: dash.open && dash.grabReady && !dash.grabSuppressed
        windows: dash.anchorWindow ? [dash, dash.anchorWindow] : [dash]
        onActiveChanged: if (active) dash.grabActivatedAt = Date.now()
        onCleared: dash.handleGrabCleared()
    }
    Timer { id: grabRearmTimer; interval: 200; onTriggered: dash.grabReady = true }
    SequentialAnimation {
        id: memSweepAnim
        PauseAnimation { duration: 220 }
        NumberAnimation { target: dash; property: "memSweep"; from: 0; to: 1; duration: 420; easing.type: Easing.OutCubic }
    }

    function toggle() { dash.open = !dash.open }
    function close() { dash.open = false }

    IpcHandler {
        target: "zeru.dashboard"
        function open(): void { dash.open = true }
        function close(): void { dash.close() }
        function toggle(): void { dash.toggle() }
        function state(): string { return dash.state() }
    }

    // Anchored to the bar (the dock is inline now): open just below it,
    // right-aligned so it sits under its trigger icons.
    anchor.window: anchorWindow
    anchor.rect.x: anchorWindow ? anchorWindow.width - implicitWidth - 12 : 0
    anchor.rect.y: anchorWindow ? anchorWindow.height + 6 : 0
    anchor.adjustment: PopupAdjustment.SlideX
    implicitWidth: Math.round(340 * uiScale)
    implicitHeight: col.implicitHeight + 28
    color: "transparent"

    property int tabIndex: 0
    readonly property var tabNames: ["Dashboard", "Media", "Performance"]


    // ---- Uptime (polled only while open) ----
    property string uptimeText: ""
    Process {
        id: uptimeProc
        command: ["sh", "-c", "uptime -p"]
        stdout: StdioCollector {
            onStreamFinished: dash.uptimeText = this.text.trim().replace(/^up /, "")
        }
    }
    Timer {
        interval: 60000
        running: dash.open
        repeat: true
        triggeredOnStart: true
        onTriggered: uptimeProc.running = true
    }

    // ---- Services (systemd --user) + ollama ----
    Process {
        id: servicesProc
        command: ["sh", "-c",
            "for s in llmrouter.service hermes-gateway.service openclaw-gateway.service; do " +
            "printf '%s=' \"$s\"; systemctl --user is-active \"$s\" 2>/dev/null || true; done"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                for (const line of this.text.trim().split("\n")) {
                    const eq = line.indexOf("=")
                    if (eq < 0) continue
                    const unit = line.slice(0, eq).trim()
                    const st = line.slice(eq + 1).trim()
                    if (unit.indexOf("llmrouter") === 0) dash.svcLlmRouter = st
                    else if (unit.indexOf("hermes-gateway") === 0) dash.svcHermes = st
                    else if (unit.indexOf("openclaw-gateway") === 0) dash.svcOpenclaw = st
                }
            }
        }
    }
    Process {
        id: ollamaProc
        command: ["sh", "-c", "ollama ps 2>/dev/null | tail -n +2 | head -1"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const line = this.text.trim()
                if (!line) {
                    dash.ollamaModel = ""
                    dash.ollamaSize = ""
                    return
                }
                const parts = line.split(/\s+/)
                dash.ollamaModel = parts[0] || ""
                const m = line.match(/(\d+(?:\.\d+)?\s*(?:GB|GiB|MB|MiB))/i)
                dash.ollamaSize = m ? m[1] : ""
            }
        }
    }
    Process {
        id: serviceRestartProc
        onExited: servicesProc.running = true
    }
    Timer {
        interval: 10000
        running: dash.open
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            servicesProc.running = true
            ollamaProc.running = true
        }
    }

    // ---- Mpris: first available player ----
    readonly property var player: Mpris.players.values.length > 0 ? Mpris.players.values[0] : null

    // Position tracking: Mpris doesn't push position continuously, so we
    // interpolate locally from the last known (position, timestamp) pair.
    property real knownPosition: 0
    property double knownPositionAt: 0
    function syncKnownPosition() {
        if (dash.player) {
            dash.knownPosition = dash.player.position
            dash.knownPositionAt = Date.now()
        }
    }
    Connections {
        target: dash.player
        function onPositionChanged() { dash.syncKnownPosition() }
        function onTrackChanged() { dash.syncKnownPosition() }
        function onIsPlayingChanged() { playPauseBtn.popPill() }
    }
    onPlayerChanged: syncKnownPosition()

    property bool displayPositionTick: false
    property real displayPosition: {
        displayPositionTick // dependency only: forces re-evaluation on each tick
        if (!player) return 0
        if (!player.isPlaying) return knownPosition
        const elapsed = (Date.now() - knownPositionAt) / 1000
        return Math.min(player.length || 0, knownPosition + elapsed)
    }

    Timer {
        // Just a UI tick so displayPosition re-evaluates while playing.
        interval: 500
        running: dash.open && dash.player && dash.player.isPlaying
        repeat: true
        onTriggered: dash.displayPositionTick = !dash.displayPositionTick
    }

    function fmtTime(sec) {
        if (!sec || sec < 0 || !isFinite(sec)) return "0:00"
        const m = Math.floor(sec / 60)
        const s = Math.floor(sec % 60)
        return m + ":" + (s < 10 ? "0" : "") + s
    }

    Rectangle {
        anchors.fill: parent
        radius: 14
        color: Qt.rgba(dash.colBg.r, dash.colBg.g, dash.colBg.b, 1.0)
        border.color: Qt.rgba(dash.colBlue.r, dash.colBlue.g, dash.colBlue.b, 0.55)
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

        opacity: Math.min(1, Math.max(0, dash.animIn))
        scale: 0.88 + 0.12 * dash.animIn
        transformOrigin: Item.TopRight
        transform: Translate { y: (1 - dash.animIn) * -14 }

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            // ---- Tab bar (single highlight pill glides to the active tab) ----
            Item {
                id: tabBarHost
                Layout.fillWidth: true
                implicitHeight: 28

                readonly property var activeTabItem: (dash.tabIndex >= 0 && dash.tabIndex < tabRow.children.length)
                    ? tabRow.children[dash.tabIndex] : null

                Rectangle {
                    id: tabPill
                    y: 0
                    height: 28
                    radius: 6
                    x: tabBarHost.activeTabItem ? tabBarHost.activeTabItem.x : 0
                    width: tabBarHost.activeTabItem ? tabBarHost.activeTabItem.width : 0
                    color: Qt.rgba(dash.colBlue.r, dash.colBlue.g, dash.colBlue.b, 0.2)
                    Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
                    Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
                }

                RowLayout {
                    id: tabRow
                    anchors.fill: parent
                    spacing: 4
                    Repeater {
                        model: dash.tabNames
                        delegate: Item {
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28
                            Text {
                                anchors.centerIn: parent
                                text: parent.modelData
                                color: dash.tabIndex === parent.index ? dash.colBlue : dash.colFg
                                font.family: dash.fontFamily
                                font.pixelSize: Math.round(11 * uiScale)
                                font.bold: dash.tabIndex === parent.index
                                Behavior on color { ColorAnimation { duration: 140 } }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: dash.tabIndex = parent.index
                            }
                        }
                    }
                    Text {
                        visible: dash.tabIndex === 2
                        text: "\uF013" // gear
                        color: dash.gaugeConfigOpen ? dash.colBlue : dash.colMuted
                        font.family: dash.fontFamily
                        font.pixelSize: Math.round(12 * uiScale)
                        Layout.preferredWidth: 16
                        horizontalAlignment: Text.AlignHCenter
                        rotation: dash.gaugeConfigOpen ? 90 : 0
                        Behavior on rotation { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 140 } }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -6
                            cursorShape: Qt.PointingHandCursor
                            onClicked: dash.gaugeConfigOpen = !dash.gaugeConfigOpen
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: dash.colMuted; opacity: 0.3 }

            // ---- Tab pages (clipped, slide/scale/fade between tabs) ----
            Item {
                id: tabHost
                Layout.fillWidth: true
                clip: true

                readonly property Item activePage: dash.tabIndex === 0 ? dashPage
                    : dash.tabIndex === 1 ? mediaPage : perfPage
                property real animatedHeight: activePage ? activePage.implicitHeight : 0
                Layout.preferredHeight: animatedHeight
                Behavior on animatedHeight { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            // ---------------- Dashboard tab ----------------
            ColumnLayout {
                id: dashPage
                readonly property bool active: dash.tabIndex === 0
                width: tabHost.width
                visible: active || opacity > 0.01
                enabled: active
                opacity: active ? 1 : 0
                x: active ? 0 : (0 > dash.tabIndex ? 28 : -28)
                scale: active ? 1 : 0.93
                transformOrigin: Item.Center
                Behavior on opacity { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: "up " + (dash.uptimeText || "…")
                        color: dash.colFg
                        font.family: dash.fontFamily
                        font.pixelSize: Math.round(12 * uiScale)
                    }

                    Rectangle {
                        implicitWidth: hostLabel.implicitWidth + 12
                        implicitHeight: 18
                        radius: 9
                        color: Qt.rgba(1, 1, 1, 0.06)
                        Text {
                            id: hostLabel
                            anchors.centerIn: parent
                            text: dash.sysHostname
                            color: dash.colMuted
                            font.family: dash.fontFamily
                            font.pixelSize: Math.round(9 * uiScale)
                        }
                    }
                }

                // ---- Services ----
                Rectangle {
                    Layout.fillWidth: true
                    radius: 8
                    color: Qt.rgba(1, 1, 1, 0.05)
                    border.color: Qt.rgba(1, 1, 1, 0.06)
                    border.width: 1
                    implicitHeight: servicesCol.implicitHeight + 16

                    ColumnLayout {
                        id: servicesCol
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 4

                        Text {
                            text: "Services"
                            color: dash.colMuted
                            font.family: dash.fontFamily
                            font.pixelSize: Math.round(9 * uiScale)
                            font.bold: true
                        }

                        Repeater {
                            model: [
                                { label: "llmrouter", unit: "llmrouter.service", state: dash.svcLlmRouter },
                                { label: "hermes-gateway", unit: "hermes-gateway.service", state: dash.svcHermes },
                                { label: "openclaw-gateway", unit: "openclaw-gateway.service", state: dash.svcOpenclaw }
                            ]
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 6

                                Rectangle {
                                    id: statusDot
                                    width: 7
                                    height: 7
                                    radius: 4
                                    color: dash.restartingUnit === modelData.unit
                                        ? dash.colBlue : dash.svcColor(modelData.state)
                                    Behavior on color { ColorAnimation { duration: 200 } }
                                    Layout.alignment: Qt.AlignVCenter

                                    SequentialAnimation {
                                        running: dash.restartingUnit === modelData.unit
                                        loops: Animation.Infinite
                                        NumberAnimation { target: statusDot; property: "opacity"; from: 1.0; to: 0.35; duration: 500; easing.type: Easing.InOutSine }
                                        NumberAnimation { target: statusDot; property: "opacity"; from: 0.35; to: 1.0; duration: 500; easing.type: Easing.InOutSine }
                                        onRunningChanged: if (!running) statusDot.opacity = 1
                                    }
                                }
                                Text {
                                    text: modelData.label
                                    color: dash.colFg
                                    font.family: dash.fontFamily
                                    font.pixelSize: Math.round(10 * uiScale)
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: dash.svcLabel(modelData.state)
                                    color: dash.colMuted
                                    font.family: dash.fontFamily
                                    font.pixelSize: Math.round(9 * uiScale)
                                }
                                Text {
                                    id: refreshIcon
                                    text: "\uDB81\uDC50" // refresh
                                    color: refreshArea.containsMouse ? dash.colBlue : dash.colMuted
                                    opacity: refreshArea.containsMouse ? 1 : 0.6
                                    font.family: dash.fontFamily
                                    font.pixelSize: Math.round(11 * uiScale)
                                    property real spinAngle: 0
                                    Behavior on color { ColorAnimation { duration: 140 } }
                                    Behavior on opacity { NumberAnimation { duration: 140 } }
                                    rotation: spinAngle
                                    NumberAnimation {
                                        id: spinAnim
                                        target: refreshIcon
                                        property: "spinAngle"
                                        from: 0
                                        to: 360
                                        duration: 450
                                        easing.type: Easing.OutCubic
                                    }
                                    MouseArea {
                                        id: refreshArea
                                        anchors.fill: parent
                                        anchors.margins: -5
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            refreshIcon.spinAngle = 0
                                            spinAnim.restart()
                                            dash.restartService(modelData.unit)
                                        }
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Rectangle {
                                width: 6
                                height: 6
                                radius: 3
                                Layout.alignment: Qt.AlignVCenter
                                color: dash.ollamaModel !== "" ? dash.colGreen : dash.colMuted
                                opacity: dash.ollamaModel !== "" ? 1 : 0.5
                            }
                            Text {
                                text: dash.ollamaModel !== ""
                                    ? "ollama · " + dash.ollamaModel
                                        + (dash.ollamaSize !== "" ? " (" + dash.ollamaSize + ")" : "")
                                    : "ollama · no model loaded"
                                color: dash.colMuted
                                font.family: dash.fontFamily
                                font.pixelSize: Math.round(9 * uiScale)
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                // ---- Usage (manual Claude seed, live OpenCode poll) ----
                Rectangle {
                    Layout.fillWidth: true
                    radius: 8
                    color: Qt.rgba(1, 1, 1, 0.05)
                    border.color: Qt.rgba(1, 1, 1, 0.06)
                    border.width: 1
                    implicitHeight: usageCol.implicitHeight + 16

                    ColumnLayout {
                        id: usageCol
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 4

                        Text {
                            text: "Usage"
                            color: dash.colMuted
                            font.family: dash.fontFamily
                            font.pixelSize: Math.round(9 * uiScale)
                            font.bold: true
                        }

                        Text {
                            text: dash.claudeEntry("session") ? "Claude" : "Claude · syncing…"
                            color: dash.colFg
                            opacity: 0.75
                            font.family: dash.fontFamily
                            font.pixelSize: Math.round(9 * uiScale)
                            Layout.fillWidth: true
                        }

                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 18

                            Column {
                                spacing: 2
                                RingGauge {
                                    id: sessionGauge
                                    compact: true
                                    value: dash.claudePct("session") / 100
                                    unit: "%"
                                    subtitle: {
                                        dash.usageTick
                                        const e = dash.claudeEntry("session")
                                        return e && e.resetsAt ? dash.fmtGaugeReset(e.resetsAt) : "—"
                                    }
                                    warn: dash.usageWarn(dash.claudePct("session"))
                                    alarm: dash.usageAlarm(dash.claudePct("session"))
                                    accent: dash.colBlue
                                    warnColor: dash.colWarn
                                    alarmColor: dash.colRed
                                    trackColor: dash.colMuted
                                    textColor: dash.colFg
                                    fontFamily: dash.fontFamily
                                }
                                Text {
                                    width: sessionGauge.width
                                    text: "Session"
                                    color: dash.colMuted
                                    font.family: dash.fontFamily
                                    font.pixelSize: Math.round(9 * uiScale)
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }

                            Column {
                                spacing: 2
                                RingGauge {
                                    id: weekGauge
                                    compact: true
                                    value: dash.claudePct("week") / 100
                                    unit: "%"
                                    subtitle: {
                                        dash.usageTick
                                        const e = dash.claudeEntry("week")
                                        return e && e.resetsAt ? dash.fmtGaugeReset(e.resetsAt) : "—"
                                    }
                                    warn: dash.usageWarn(dash.claudePct("week"))
                                    alarm: dash.usageAlarm(dash.claudePct("week"))
                                    accent: dash.colBlue
                                    warnColor: dash.colWarn
                                    alarmColor: dash.colRed
                                    trackColor: dash.colMuted
                                    textColor: dash.colFg
                                    fontFamily: dash.fontFamily
                                }
                                Text {
                                    width: weekGauge.width
                                    text: "Week"
                                    color: dash.colMuted
                                    font.family: dash.fontFamily
                                    font.pixelSize: Math.round(9 * uiScale)
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }
                        }

                        Text {
                            visible: dash.ocStatus === "linked" && dash.ocMeters
                            text: "OpenCode"
                            color: dash.colFg
                            opacity: 0.75
                            font.family: dash.fontFamily
                            font.pixelSize: Math.round(9 * uiScale)
                            Layout.fillWidth: true
                        }
                        Text {
                            visible: !(dash.ocStatus === "linked" && dash.ocMeters)
                            text: "OpenCode · " + (dash.ocStatus === "checking" ? "syncing…"
                                : dash.ocStatus === "notlinked" ? "not linked" : "unavailable")
                            color: dash.colMuted
                            font.family: dash.fontFamily
                            font.pixelSize: Math.round(9 * uiScale)
                            Layout.fillWidth: true
                        }

                        RowLayout {
                            visible: dash.ocStatus === "linked" && dash.ocMeters
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 12

                            Column {
                                spacing: 2
                                RingGauge {
                                    id: rollingGauge
                                    compact: true
                                    value: dash.ocMeters && dash.ocMeters.rolling ? dash.ocMeters.rolling.usedPct / 100 : 0
                                    unit: "%"
                                    subtitle: {
                                        dash.usageTick
                                        return dash.ocMeters && dash.ocMeters.rolling
                                            ? dash.fmtGaugeReset(dash.ocMeters.rolling.resetsAt) : "—"
                                    }
                                    warn: dash.ocMeters && dash.ocMeters.rolling ? dash.usageWarn(dash.ocMeters.rolling.usedPct) : false
                                    alarm: dash.ocMeters && dash.ocMeters.rolling ? dash.usageAlarm(dash.ocMeters.rolling.usedPct) : false
                                    accent: dash.colBlue
                                    warnColor: dash.colWarn
                                    alarmColor: dash.colRed
                                    trackColor: dash.colMuted
                                    textColor: dash.colFg
                                    fontFamily: dash.fontFamily
                                }
                                Text {
                                    width: rollingGauge.width
                                    text: "Rolling"
                                    color: dash.colMuted
                                    font.family: dash.fontFamily
                                    font.pixelSize: Math.round(9 * uiScale)
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }

                            Column {
                                spacing: 2
                                RingGauge {
                                    id: weeklyGauge
                                    compact: true
                                    value: dash.ocMeters && dash.ocMeters.weekly ? dash.ocMeters.weekly.usedPct / 100 : 0
                                    unit: "%"
                                    subtitle: {
                                        dash.usageTick
                                        return dash.ocMeters && dash.ocMeters.weekly
                                            ? dash.fmtGaugeReset(dash.ocMeters.weekly.resetsAt) : "—"
                                    }
                                    warn: dash.ocMeters && dash.ocMeters.weekly ? dash.usageWarn(dash.ocMeters.weekly.usedPct) : false
                                    alarm: dash.ocMeters && dash.ocMeters.weekly ? dash.usageAlarm(dash.ocMeters.weekly.usedPct) : false
                                    accent: dash.colBlue
                                    warnColor: dash.colWarn
                                    alarmColor: dash.colRed
                                    trackColor: dash.colMuted
                                    textColor: dash.colFg
                                    fontFamily: dash.fontFamily
                                }
                                Text {
                                    width: weeklyGauge.width
                                    text: "Weekly"
                                    color: dash.colMuted
                                    font.family: dash.fontFamily
                                    font.pixelSize: Math.round(9 * uiScale)
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }

                            Column {
                                spacing: 2
                                RingGauge {
                                    id: monthlyGauge
                                    compact: true
                                    value: dash.ocMeters && dash.ocMeters.monthly ? dash.ocMeters.monthly.usedPct / 100 : 0
                                    unit: "%"
                                    subtitle: {
                                        dash.usageTick
                                        return dash.ocMeters && dash.ocMeters.monthly
                                            ? dash.fmtGaugeReset(dash.ocMeters.monthly.resetsAt) : "—"
                                    }
                                    warn: dash.ocMeters && dash.ocMeters.monthly ? dash.usageWarn(dash.ocMeters.monthly.usedPct) : false
                                    alarm: dash.ocMeters && dash.ocMeters.monthly ? dash.usageAlarm(dash.ocMeters.monthly.usedPct) : false
                                    accent: dash.colBlue
                                    warnColor: dash.colWarn
                                    alarmColor: dash.colRed
                                    trackColor: dash.colMuted
                                    textColor: dash.colFg
                                    fontFamily: dash.fontFamily
                                }
                                Text {
                                    width: monthlyGauge.width
                                    text: "Monthly"
                                    color: dash.colMuted
                                    font.family: dash.fontFamily
                                    font.pixelSize: Math.round(9 * uiScale)
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }
                        }

                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: dash.colMuted; opacity: 0.2 }

                Rectangle {
                    id: miniPlayer
                    visible: !!dash.player
                    Layout.fillWidth: true
                    implicitHeight: 42
                    radius: 8
                    color: Qt.rgba(1, 1, 1, miniHover.hovered ? 0.09 : 0.05)
                    border.color: Qt.rgba(1, 1, 1, 0.06)
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: 140 } }

                    HoverHandler { id: miniHover }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: dash.tabIndex = 1
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 8

                        Text {
                            text: "♫"
                            color: dash.colBlue
                            font.family: dash.fontFamily
                            font.pixelSize: Math.round(13 * uiScale)
                            Layout.alignment: Qt.AlignVCenter
                        }

                        Column {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                width: parent.width
                                text: dash.player ? (dash.player.trackTitle || "Unknown title") : ""
                                color: dash.colFg
                                font.family: dash.fontFamily
                                font.pixelSize: Math.round(11 * uiScale)
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                text: dash.player ? (dash.player.trackArtist || "") : ""
                                color: dash.colMuted
                                font.family: dash.fontFamily
                                font.pixelSize: Math.round(9 * uiScale)
                                elide: Text.ElideRight
                            }
                        }

                        Text {
                            text: dash.player && dash.player.isPlaying ? "\uF04C" : "\uF04B"
                            color: playHover.containsMouse ? dash.colBlue : dash.colFg
                            font.family: dash.fontFamily
                            font.pixelSize: Math.round(14 * uiScale)
                            Behavior on color { ColorAnimation { duration: 120 } }
                            MouseArea {
                                id: playHover
                                anchors.fill: parent
                                anchors.margins: -6
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (dash.player) dash.player.togglePlaying()
                                }
                            }
                        }
                    }
                }
                Text {
                    visible: !dash.player
                    text: "Nothing playing"
                    color: dash.colMuted
                    font.family: dash.fontFamily
                    font.pixelSize: Math.round(11 * uiScale)
                }
            }

            // ---------------- Media tab ----------------
            ColumnLayout {
                id: mediaPage
                readonly property bool active: dash.tabIndex === 1
                width: tabHost.width
                visible: active || opacity > 0.01
                enabled: active
                opacity: active ? 1 : 0
                x: active ? 0 : (1 > dash.tabIndex ? 28 : -28)
                scale: active ? 1 : 0.93
                transformOrigin: Item.Center
                Behavior on opacity { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                spacing: 10

                Item {
                    Layout.fillWidth: true
                    implicitHeight: mediaHeader.implicitHeight
                    visible: !!dash.player

                    Rectangle {
                        anchors.fill: mediaHeader
                        anchors.margins: -6
                        radius: 10
                        color: Qt.rgba(dash.colBlue.r, dash.colBlue.g, dash.colBlue.b, 0.10)
                        opacity: (dash.player && dash.player.isPlaying) ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
                    }

                    RowLayout {
                        id: mediaHeader
                        width: parent.width
                        spacing: 10

                        Rectangle {
                            id: albumArt
                            Layout.preferredWidth: 64
                            Layout.preferredHeight: 64
                            radius: 8
                            color: Qt.rgba(1, 1, 1, 0.08)
                            clip: true
                            scale: albumArt.pulse
                            property real pulse: 1
                            SequentialAnimation {
                                running: !!dash.player && dash.player.isPlaying
                                    && dash.open && dash.tabIndex === 1
                                loops: Animation.Infinite
                                NumberAnimation { target: albumArt; property: "pulse"; from: 1.0; to: 1.035; duration: 1350; easing.type: Easing.InOutSine }
                                NumberAnimation { target: albumArt; property: "pulse"; from: 1.035; to: 1.0; duration: 1350; easing.type: Easing.InOutSine }
                                onRunningChanged: if (!running) albumArt.pulse = 1
                            }
                            Image {
                                anchors.fill: parent
                                visible: dash.player && dash.player.trackArtUrl !== ""
                                source: dash.player ? dash.player.trackArtUrl : ""
                                fillMode: Image.PreserveAspectCrop
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: !dash.player || dash.player.trackArtUrl === ""
                                text: "♫"
                                color: dash.colMuted
                                font.family: dash.fontFamily
                                font.pixelSize: Math.round(22 * uiScale)
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: dash.player ? (dash.player.trackTitle || "Unknown title") : "Nothing playing"
                                color: dash.colFg
                                font.family: dash.fontFamily
                                font.bold: true
                                font.pixelSize: Math.round(12 * uiScale)
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: dash.player ? (dash.player.trackArtist || "") : ""
                                color: dash.colMuted
                                font.family: dash.fontFamily
                                font.pixelSize: Math.round(11 * uiScale)
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }
                }

                // Scrub bar (hover-expand, visible thumb, drag to seek)
                Item {
                    id: scrubHost
                    Layout.fillWidth: true
                    Layout.preferredHeight: 14
                    visible: !!dash.player

                    readonly property bool hovered: scrubMouse.containsMouse
                    readonly property real frac: (dash.player && dash.player.length > 0)
                        ? Math.max(0, Math.min(1, dash.displayPosition / dash.player.length)) : 0

                    Rectangle {
                        id: track
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        height: scrubHost.hovered ? 6 : 4
                        radius: height / 2
                        color: Qt.rgba(1, 1, 1, 0.12)
                        Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                        Rectangle {
                            height: parent.height
                            radius: parent.radius
                            color: dash.colBlue
                            width: parent.width * scrubHost.frac
                        }
                    }

                    Rectangle {
                        id: scrubThumb
                        width: 10
                        height: 10
                        radius: 5
                        color: dash.colBlue
                        anchors.verticalCenter: parent.verticalCenter
                        x: Math.max(0, Math.min(scrubHost.width - width,
                            scrubHost.width * scrubHost.frac - width / 2))
                        scale: (scrubHost.hovered || scrubMouse.pressed) ? 1 : 0
                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    }

                    MouseArea {
                        id: scrubMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: dash.player && dash.player.canSeek
                        function seekAt(px) {
                            if (!dash.player || !dash.player.length) return
                            const frac = Math.max(0, Math.min(1, px / width))
                            dash.player.position = frac * dash.player.length
                            dash.syncKnownPosition()
                        }
                        onPressed: (mouse) => seekAt(mouse.x)
                        onPositionChanged: (mouse) => { if (pressed) seekAt(mouse.x) }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: !!dash.player
                    Text {
                        text: dash.fmtTime(dash.displayPosition)
                        color: dash.colMuted
                        font.family: dash.fontFamily
                        font.pixelSize: Math.round(10 * uiScale)
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: dash.player ? dash.fmtTime(dash.player.length) : "0:00"
                        color: dash.colMuted
                        font.family: dash.fontFamily
                        font.pixelSize: Math.round(10 * uiScale)
                    }
                }

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 18
                    visible: !!dash.player

                    TransportBtn {
                        glyph: "\uF074" // shuffle
                        glyphSize: Math.round(14 * uiScale)
                        tint: (dash.player && dash.player.shuffleSupported && dash.player.shuffle) ? dash.colBlue : dash.colMuted
                        onActivated: if (dash.player && dash.player.shuffleSupported) dash.player.shuffle = !dash.player.shuffle
                    }
                    TransportBtn {
                        glyph: "\uF048" // step-backward
                        glyphSize: Math.round(14 * uiScale)
                        tint: dash.colFg
                        onActivated: dash.player && dash.player.previous()
                    }
                    TransportBtn {
                        id: playPauseBtn
                        glyph: (dash.player && dash.player.isPlaying) ? "\uF04C" : "\uF04B" // pause / play
                        glyphSize: Math.round(15 * uiScale)
                        tint: dash.colBlue
                        pill: true
                        onActivated: dash.player && dash.player.togglePlaying()
                    }
                    TransportBtn {
                        glyph: "\uF051" // step-forward
                        glyphSize: Math.round(14 * uiScale)
                        tint: dash.colFg
                        onActivated: dash.player && dash.player.next()
                    }
                }

                Text {
                    visible: !dash.player
                    text: "No media player is active."
                    color: dash.colMuted
                    font.family: dash.fontFamily
                    font.pixelSize: Math.round(11 * uiScale)
                    horizontalAlignment: Text.AlignHCenter
                    Layout.fillWidth: true
                    Layout.topMargin: 18
                    Layout.bottomMargin: 18
                }
            }

            // ---------------- Performance tab ----------------
            // Two subsystem cards (CPU/GPU) with LOAD + TEMP rings. The
            // gauge visibility switches are tucked behind the gear in the tab
            // bar so the rings read as telemetry rather than controls.
            ColumnLayout {
                id: perfPage
                readonly property bool active: dash.tabIndex === 2
                width: tabHost.width
                visible: active || opacity > 0.01
                enabled: active
                opacity: active ? 1 : 0
                x: active ? 0 : (2 > dash.tabIndex ? 28 : -28)
                scale: active ? 1 : 0.93
                transformOrigin: Item.Center
                Behavior on opacity { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                spacing: 8

                // ---- Gauge visibility editor ----
                Item {
                    id: cfgHost
                    Layout.fillWidth: true
                    property real cfgHeight: dash.gaugeConfigOpen ? cfgRow.implicitHeight : 0
                    Layout.preferredHeight: cfgHeight
                    Behavior on cfgHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    clip: true

                    ColumnLayout {
                        id: cfgRow
                        width: parent.width
                        spacing: 6

                        Text {
                            text: "Gauges"
                            color: dash.colMuted
                            font.family: dash.fontFamily
                            font.pixelSize: Math.round(9 * uiScale)
                        }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 6
                            rowSpacing: 6

                            Repeater {
                                model: [
                                    { label: "CPU usage", on: dash.cpuUsageOn, toggle: function() { dash.cpuUsageOn = !dash.cpuUsageOn } },
                                    { label: "CPU °C", on: dash.cpuTempOn, toggle: function() { dash.cpuTempOn = !dash.cpuTempOn } },
                                    { label: "GPU usage", on: dash.gpuUsageOn, toggle: function() { dash.gpuUsageOn = !dash.gpuUsageOn } },
                                    { label: "GPU °C", on: dash.gpuTempOn, toggle: function() { dash.gpuTempOn = !dash.gpuTempOn } }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 26
                                    radius: 6
                                    color: modelData.on
                                        ? Qt.rgba(dash.colBlue.r, dash.colBlue.g, dash.colBlue.b, 0.18)
                                        : Qt.rgba(1, 1, 1, 0.06)
                                    Behavior on color { ColorAnimation { duration: 140 } }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        spacing: 6

                                        MiniSwitch {
                                            checked: modelData.on
                                            accent: dash.colBlue
                                            onToggled: modelData.toggle()
                                        }
                                        Text {
                                            text: modelData.label
                                            color: modelData.on ? dash.colBlue : dash.colMuted
                                            font.family: dash.fontFamily
                                            font.pixelSize: Math.round(9 * uiScale)
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: modelData.toggle()
                                    }
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    // ---- CPU card ----
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        implicitHeight: cpuCard.implicitHeight + 16
                        radius: 8
                        color: Qt.rgba(1, 1, 1, 0.05)
                    border.color: Qt.rgba(1, 1, 1, 0.06)
                    border.width: 1

                        ColumnLayout {
                            id: cpuCard
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 4

                            Text {
                                text: "CPU"
                                color: dash.colMuted
                                font.family: dash.fontFamily
                                font.pixelSize: Math.round(9 * uiScale)
                                font.bold: true
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 8

                                RingGauge {
                                    id: cpuLoadGauge
                                    activeTab: dash.tabIndex === 2
                                    visible: dash.cpuUsageOn
                                    value: dash.cpuUsage / 100
                                    unit: "%"
                                    subtitle: "LOAD"
                                    accent: dash.colBlue
                                    warnColor: dash.colWarn
                                    alarmColor: dash.colRed
                                    trackColor: dash.colMuted
                                    textColor: dash.colFg
                                    fontFamily: dash.fontFamily
                                }
                                RingGauge {
                                    id: cpuTempGauge
                                    activeTab: dash.tabIndex === 2
                                    visible: dash.cpuTempOn
                                    value: dash.tempC / 100
                                    unit: "°C"
                                    subtitle: "TEMP"
                                    warn: dash.tempC >= 70 && dash.tempC < 85
                                    alarm: dash.tempC >= 85
                                    accent: dash.colBlue
                                    warnColor: dash.colWarn
                                    alarmColor: dash.colRed
                                    trackColor: dash.colMuted
                                    textColor: dash.colFg
                                    fontFamily: dash.fontFamily
                                }
                            }
                        }
                    }

                    // ---- GPU card ----
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        implicitHeight: gpuCard.implicitHeight + 16
                        radius: 8
                        color: Qt.rgba(1, 1, 1, 0.05)
                    border.color: Qt.rgba(1, 1, 1, 0.06)
                    border.width: 1

                        ColumnLayout {
                            id: gpuCard
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 3

                            Text {
                                text: "GPU"
                                color: dash.colMuted
                                font.family: dash.fontFamily
                                font.pixelSize: Math.round(9 * uiScale)
                                font.bold: true
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 8

                                RingGauge {
                                    id: gpuLoadGauge
                                    activeTab: dash.tabIndex === 2
                                    visible: dash.gpuUsageOn
                                    value: dash.gpuUsage / 100
                                    unit: "%"
                                    subtitle: "LOAD"
                                    accent: dash.colBlue
                                    warnColor: dash.colWarn
                                    alarmColor: dash.colRed
                                    trackColor: dash.colMuted
                                    textColor: dash.colFg
                                    fontFamily: dash.fontFamily
                                }
                                RingGauge {
                                    id: gpuTempGauge
                                    activeTab: dash.tabIndex === 2
                                    visible: dash.gpuTempOn
                                    value: dash.gpuTempC / 100
                                    unit: "°C"
                                    subtitle: "TEMP"
                                    warn: dash.gpuTempC >= 70 && dash.gpuTempC < 85
                                    alarm: dash.gpuTempC >= 85
                                    accent: dash.colBlue
                                    warnColor: dash.colWarn
                                    alarmColor: dash.colRed
                                    trackColor: dash.colMuted
                                    textColor: dash.colFg
                                    fontFamily: dash.fontFamily
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Text {
                                    text: "VRAM"
                                    color: dash.colMuted
                                    font.family: dash.fontFamily
                                    font.pixelSize: Math.round(9 * uiScale)
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: dash.gpuVramUsedGiB.toFixed(1) + " / " + dash.gpuVramTotalGiB.toFixed(1) + " GiB"
                                    color: dash.colFg
                                    font.family: dash.fontFamily
                                    font.pixelSize: Math.round(9 * uiScale)
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Text {
                                    text: "PWR"
                                    color: dash.colMuted
                                    font.family: dash.fontFamily
                                    font.pixelSize: Math.round(9 * uiScale)
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: Math.round(dash.gpuPowerW) + " W"
                                    color: dash.colFg
                                    font.family: dash.fontFamily
                                    font.pixelSize: Math.round(9 * uiScale)
                                }
                            }
                        }
                    }
                }

                // ---- Memory ----
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 2
                    spacing: 8
                    Text {
                        text: "Memory"
                        color: dash.colFg
                        font.family: dash.fontFamily
                        font.pixelSize: Math.round(11 * uiScale)
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: dash.memUsedGiB.toFixed(1) + " / " + dash.memTotalGiB.toFixed(1) + " GiB  ("
                            + Math.round(dash.memUsage) + "%)"
                        color: dash.colMuted
                        font.family: dash.fontFamily
                        font.pixelSize: Math.round(10 * uiScale)
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    height: 7
                    radius: 3
                    color: Qt.rgba(1, 1, 1, 0.1)
                    Rectangle {
                        height: parent.height
                        radius: 3
                        width: parent.width * Math.min(1, Math.max(0, dash.memUsage / 100)) * dash.memSweep
                        color: dash.memUsage >= 85 ? dash.colRed
                             : dash.memUsage >= 70 ? dash.colWarn : dash.colBlue
                        Behavior on color { ColorAnimation { duration: 200 } }
                        Behavior on width { enabled: dash.memSweep >= 1; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: dash.colMuted; opacity: 0.2; Layout.topMargin: 4 }

                // ---- Storage ----
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Text {
                        text: "Disk /"
                        color: dash.colMuted
                        font.family: dash.fontFamily
                        font.pixelSize: Math.round(9 * uiScale)
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: dash.diskRootFreeGiB.toFixed(0) + " GiB free"
                        color: dash.colFg
                        font.family: dash.fontFamily
                        font.pixelSize: Math.round(9 * uiScale)
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Text {
                        text: "Disk /mnt/gamedrive"
                        color: dash.colMuted
                        font.family: dash.fontFamily
                        font.pixelSize: Math.round(9 * uiScale)
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: dash.diskGamesFreeGiB.toFixed(0) + " GiB free"
                        color: dash.colFg
                        font.family: dash.fontFamily
                        font.pixelSize: Math.round(9 * uiScale)
                    }
                }

                // ---- Footer ----
                Text {
                    Layout.fillWidth: true
                    text: dash.sysHostname + " · " + dash.sysDistro + " · " + dash.sysKernel
                    color: dash.colMuted
                    font.family: dash.fontFamily
                    font.pixelSize: Math.round(9 * uiScale)
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }
            }
            }
        }
    }

    // ---- Small self-contained widgets for the Performance tab ----

    // Radial gauge: dim track + animated value arc, big bold value with a
    // small subtitle inside the ring; warn/alarm colour tiers.
    component RingGauge: Item {
        id: gauge

        property real value: 0
        property string unit: "%"
        property string subtitle: ""
        property bool warn: false
        property bool alarm: false
        property color accent: "#89b4fa"
        property color warnColor: dash.colWarn
        property color alarmColor: "#f38ba8"
        property color trackColor: "#7f849c"
        property color textColor: "#cdd6f4"
        property string fontFamily: ""
        property real animValue: value
        // Startup sweep (0..1) and thermal pulse multiplier (0.55..1).
        property real sweep: 1
        property real pulse: 1
        property bool activeTab: false
        // Compact rendering for the lightweight Usage card.
        property bool compact: false

        readonly property color valueColor: alarm ? alarmColor : (warn ? warnColor : accent)
        readonly property color numberColor: alarm ? alarmColor : (warn ? warnColor : textColor)

        implicitWidth: Math.round((compact ? 54 : 64) * uiScale)
        implicitHeight: Math.round((compact ? 54 : 64) * uiScale)

        Behavior on animValue { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

        function sweepIn(delay) {
            gauge.sweep = 0
            sweepAnim.stop()
            sweepAnim.delay = delay
            sweepAnim.restart()
        }
        SequentialAnimation {
            id: sweepAnim
            property int delay: 0
            PauseAnimation { duration: sweepAnim.delay }
            NumberAnimation { target: gauge; property: "sweep"; from: 0; to: 1; duration: 420; easing.type: Easing.OutCubic }
        }
        SequentialAnimation {
            id: pulseAnim
            running: (gauge.warn || gauge.alarm) && gauge.activeTab && gauge.visible
            loops: Animation.Infinite
            NumberAnimation { target: gauge; property: "pulse"; from: 0.55; to: 1.0; duration: 700; easing.type: Easing.InOutSine }
            NumberAnimation { target: gauge; property: "pulse"; from: 1.0; to: 0.55; duration: 700; easing.type: Easing.InOutSine }
            onRunningChanged: if (!running) gauge.pulse = 1
        }

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeColor: Qt.rgba(gauge.trackColor.r, gauge.trackColor.g, gauge.trackColor.b, 0.22)
                strokeWidth: Math.round((gauge.compact ? 4 : 5) * uiScale)
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: gauge.width / 2
                    centerY: gauge.height / 2
                    radiusX: gauge.width / 2 - (gauge.compact ? 3 : 4)
                    radiusY: gauge.height / 2 - (gauge.compact ? 3 : 4)
                    startAngle: -90
                    sweepAngle: 359.9
                }
            }
        }

        // Value arc lives in its own Shape so the thermal pulse can fade the
        // stroke without dimming the track.
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            opacity: (gauge.warn || gauge.alarm) ? gauge.pulse : 1

            ShapePath {
                strokeColor: gauge.valueColor
                strokeWidth: (gauge.warn || gauge.alarm)
                    ? (gauge.compact ? 4 : 5) + (gauge.pulse - 0.55) * (gauge.compact ? 1.0 : 1.4)
                    : (gauge.compact ? 4 : 5)
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: gauge.width / 2
                    centerY: gauge.height / 2
                    radiusX: gauge.width / 2 - (gauge.compact ? 3 : 4)
                    radiusY: gauge.height / 2 - (gauge.compact ? 3 : 4)
                    startAngle: -90
                    sweepAngle: 359.9 * Math.max(0.002, Math.min(1, gauge.animValue * gauge.sweep))
                }
            }
        }

        Column {
            anchors.centerIn: parent
            spacing: gauge.compact ? -2 : -3
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Math.round(gauge.animValue * gauge.sweep * 100) + gauge.unit
                color: gauge.numberColor
                font.family: gauge.fontFamily
                font.pixelSize: Math.round((gauge.compact ? 12 : 15) * uiScale)
                font.bold: true
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: gauge.subtitle !== ""
                text: gauge.subtitle
                color: gauge.trackColor
                font.family: gauge.fontFamily
                font.pixelSize: Math.round((gauge.compact ? 8 : 9) * uiScale)
            }
        }
    }

    // Media transport button: spring press-squish, expanding ripple, and an
    // optional accent pill that pops on state changes.
    component TransportBtn: Item {
        id: tbtn

        property string glyph: ""
        property int glyphSize: Math.round(14 * uiScale)
        property color tint: "#cdd6f4"
        property bool pill: false
        property real pillScale: 1
        signal activated()

        implicitWidth: Math.round(24 * uiScale)
        implicitHeight: Math.round(24 * uiScale)

        scale: mouse.pressed ? 0.92 : 1
        Behavior on scale { SpringAnimation { spring: 6; damping: 0.45; epsilon: 0.005 } }

        Rectangle {
            id: pillBg
            anchors.centerIn: parent
            width: 22
            height: 22
            radius: 11
            color: Qt.rgba(tbtn.tint.r, tbtn.tint.g, tbtn.tint.b, tbtn.pill ? 0.18 : 0)
            scale: tbtn.pillScale
            Behavior on color { ColorAnimation { duration: 160 } }
        }

        Rectangle {
            id: ripple
            anchors.centerIn: parent
            width: 4
            height: 4
            radius: width / 2
            opacity: 0
            color: Qt.rgba(tbtn.tint.r, tbtn.tint.g, tbtn.tint.b, 0.30)
        }

        Text {
            anchors.centerIn: parent
            text: tbtn.glyph
            color: tbtn.tint
            font.family: dash.fontFamily
            font.pixelSize: tbtn.glyphSize
        }

        function popPill() {
            pillPop.restart()
        }
        SequentialAnimation {
            id: pillPop
            NumberAnimation { target: tbtn; property: "pillScale"; to: 1.16; duration: 90; easing.type: Easing.OutCubic }
            NumberAnimation { target: tbtn; property: "pillScale"; to: 1.0; duration: 160; easing.type: Easing.OutCubic }
        }

        ParallelAnimation {
            id: rippleAnim
            NumberAnimation { target: ripple; property: "width"; from: 4; to: 34; duration: 260; easing.type: Easing.OutCubic }
            NumberAnimation { target: ripple; property: "height"; from: 4; to: 34; duration: 260; easing.type: Easing.OutCubic }
            NumberAnimation { target: ripple; property: "opacity"; from: 0.30; to: 0; duration: 300; easing.type: Easing.OutCubic }
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onPressed: {
                ripple.width = 4
                ripple.height = 4
                ripple.opacity = 0.30
                rippleAnim.restart()
            }
            onClicked: tbtn.activated()
        }
    }

    // Tiny animated switch used by each gauge header.
    component MiniSwitch: Item {
        id: sw

        property bool checked: true
        property color accent: "#89b4fa"
        property color offColor: "#7f849c"
        signal toggled()

        implicitWidth: 28
        implicitHeight: 16

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: sw.checked
                ? Qt.rgba(sw.accent.r, sw.accent.g, sw.accent.b, 0.28)
                : Qt.rgba(1, 1, 1, 0.08)
            border.width: 1
            border.color: sw.checked
                ? Qt.rgba(sw.accent.r, sw.accent.g, sw.accent.b, 0.65)
                : Qt.rgba(1, 1, 1, 0.12)
            Behavior on color { ColorAnimation { duration: 140 } }
            Behavior on border.color { ColorAnimation { duration: 140 } }

            Rectangle {
                width: 10
                height: 10
                radius: 5
                y: 3
                x: sw.checked ? parent.width - 13 : 3
                color: sw.checked ? sw.accent : sw.offColor
                Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 140 } }
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: sw.toggled()
        }
    }
}
