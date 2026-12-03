//
// Dock.qml — inline icon cluster for the top bar.
// Caelestia-shell-inspired: launcher, dashboard/notifications/inspector
// triggers, then mic/bluetooth/power toggles after a hairline separator.
// Workspaces stay in the bar, so they aren't shown twice.
//

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import Quickshell.Io

RowLayout {
    id: dock

    property color colBg
    property color colFg
    property color colBlue
    property color colRed
    property color colMuted: "#7f849c"
    property string fontFamily
    property real uiScale: 1

    // Popups this dock can toggle — wired up from shell.qml.
    property var dashboard: null
    property var notifications: null
    property var inspector: null
    property var wallpapers: null
    property var launcher: null

    // Window the power menu anchors against (the bar).
    property var anchorWindow: null

    // Degraded-thermal safety cue: tints the dashboard trigger red.
    property bool thermalAlert: false

    readonly property int notifCount: notifications ? notifications.unreadCount : 0

    // Index of the currently hovered dock icon (for neighbour magnification).
    property int hoverIndex: -1

    // Shared hover tooltip: 350 ms delay, one popup for every icon.
    property string tipText: ""
    property var tipItem: null
    property bool tipVisible: false
    function showTooltip(item, text) {
        if (!text) return
        dock.tipItem = item
        dock.tipText = text
        dock.tipVisible = false
        tipTimer.restart()
    }
    function hideTooltip() {
        tipTimer.stop()
        dock.tipVisible = false
    }
    Timer { id: tipTimer; interval: 350; onTriggered: dock.tipVisible = true }

    spacing: Math.round(8 * uiScale)

    // ---------------- Launcher ----------------
    function launchLauncher() {
        if (dock.launcher) dock.launcher.toggle()
    }

    // ---------------- Quick capture ----------------
    Process { id: captureProc }
    function capture(mode) {
        // "output" needs the current monitor named; -m active avoids slurp.
        captureProc.command = mode === "output"
            ? ["hyprshot", "-m", "output", "-m", "active"]
            : ["hyprshot", "-m", mode]
        captureProc.running = true
    }

    // ---- App launcher ----
    DockIcon {
        idx: 0
        hoverIndex: dock.hoverIndex
        onHoverChanged: (i, hov) => {
            if (hov) dock.hoverIndex = i
            else if (dock.hoverIndex === i) dock.hoverIndex = -1
        }
        glyph: "\uF135" // rocket
        tooltip: "Launcher"
        glyphColor: dock.colFg
        glyphSize: Math.round(15 * uiScale)
        hoverColor: dock.colFg
        fontFamily: dock.fontFamily
        onActivated: dock.launchLauncher()
    }

    // ---- Dashboard trigger ----
    DockIcon {
        idx: 1
        hoverIndex: dock.hoverIndex
        onHoverChanged: (i, hov) => {
            if (hov) dock.hoverIndex = i
            else if (dock.hoverIndex === i) dock.hoverIndex = -1
        }
        active: dock.dashboard ? dock.dashboard.open : false
        glyph: "\uDB81\uDD6E" // view-dashboard (U+F056E)
        tooltip: "Dashboard"
        glyphColor: dock.thermalAlert ? dock.colRed : dock.colFg
        glyphSize: Math.round(17 * uiScale)
        hoverColor: dock.colFg
        fontFamily: dock.fontFamily
        onActivated: dock.dashboard && dock.dashboard.toggle()
    }

    // ---- Notifications trigger (with unread badge) ----
    DockIcon {
        idx: 2
        hoverIndex: dock.hoverIndex
        onHoverChanged: (i, hov) => {
            if (hov) dock.hoverIndex = i
            else if (dock.hoverIndex === i) dock.hoverIndex = -1
        }
        active: dock.notifications ? dock.notifications.panelOpen : false
        glyph: "\uDB80\uDC9A" // bell (U+F009A)
        tooltip: "Notifications"
        glyphColor: dock.colFg
        glyphSize: Math.round(14 * uiScale)
        hoverColor: dock.colFg
        fontFamily: dock.fontFamily
        onActivated: dock.notifications && dock.notifications.toggle()

        Rectangle {
            id: badge
            visible: dock.notifCount > 0
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: -2
            anchors.rightMargin: -2
            width: Math.round(15 * uiScale)
            height: 15
            radius: 8
            color: dock.colRed
            Text {
                anchors.centerIn: parent
                text: dock.notifCount > 9 ? "9+" : String(dock.notifCount)
                color: "white"
                font.family: dock.fontFamily
                font.pixelSize: Math.round(8 * uiScale)
                font.bold: true
            }
        }
        SequentialAnimation {
            id: badgePop
            NumberAnimation { target: badge; property: "scale"; to: 1.38; duration: 110; easing.type: Easing.OutBack }
            NumberAnimation { target: badge; property: "scale"; to: 1.0; duration: 160; easing.type: Easing.OutCubic }
        }
        Connections {
            target: dock
            function onNotifCountChanged() { badgePop.restart() }
        }
    }

    // ---- Window inspector trigger ----
    DockIcon {
        idx: 3
        hoverIndex: dock.hoverIndex
        onHoverChanged: (i, hov) => {
            if (hov) dock.hoverIndex = i
            else if (dock.hoverIndex === i) dock.hoverIndex = -1
        }
        active: dock.inspector ? dock.inspector.open : false
        glyph: "\uDB80\uDF49" // magnify (U+F0349)
        tooltip: "Window inspector"
        glyphColor: dock.colFg
        glyphSize: Math.round(14 * uiScale)
        hoverColor: dock.colFg
        fontFamily: dock.fontFamily
        onActivated: dock.inspector && dock.inspector.toggle()
    }

    // ---- Wallpaper picker ----
    DockIcon {
        idx: 4
        hoverIndex: dock.hoverIndex
        onHoverChanged: (i, hov) => {
            if (hov) dock.hoverIndex = i
            else if (dock.hoverIndex === i) dock.hoverIndex = -1
        }
        active: dock.wallpapers ? dock.wallpapers.open : false
        glyph: "\uF03E" // image
        tooltip: "Wallpapers"
        glyphColor: dock.colFg
        glyphSize: Math.round(14 * uiScale)
        hoverColor: dock.colFg
        fontFamily: dock.fontFamily
        onActivated: dock.wallpapers && dock.wallpapers.toggle()
    }

    // ---- Quick capture ----
    DockIcon {
        id: captureBtn
        idx: 5
        hoverIndex: dock.hoverIndex
        onHoverChanged: (i, hov) => {
            if (hov) dock.hoverIndex = i
            else if (dock.hoverIndex === i) dock.hoverIndex = -1
        }
        active: captureMenu.open
        glyph: "\uF030" // camera
        tooltip: "Capture menu"
        glyphColor: dock.colFg
        glyphSize: Math.round(14 * uiScale)
        hoverColor: dock.colFg
        fontFamily: dock.fontFamily
        onActivated: captureMenu.open = !captureMenu.open
    }

    // ---- Separator between popup triggers and system toggles ----
    Rectangle {
        Layout.alignment: Qt.AlignVCenter
        Layout.preferredWidth: 1
        Layout.preferredHeight: Math.round(18 * uiScale)
        color: dock.colMuted
        opacity: 0.35
    }

    // ---- Mic mute toggle ----
    DockIcon {
        id: micBtn
        idx: 6
        hoverIndex: dock.hoverIndex
        onHoverChanged: (i, hov) => {
            if (hov) dock.hoverIndex = i
            else if (dock.hoverIndex === i) dock.hoverIndex = -1
        }
        readonly property var src: Pipewire.defaultAudioSource
        readonly property bool muted: src && src.audio ? src.audio.muted : false
        tooltip: muted ? "Unmute microphone" : "Mute microphone"

        Connections {
            target: micBtn
            function onMutedChanged() { micNudge.restart() }
        }
        SequentialAnimation {
            id: micNudge
            NumberAnimation { target: micBtn; property: "nudgeX"; to: -3; duration: 60; easing.type: Easing.OutCubic }
            NumberAnimation { target: micBtn; property: "nudgeX"; to: 3; duration: 70; easing.type: Easing.InOutQuad }
            NumberAnimation { target: micBtn; property: "nudgeX"; to: 0; duration: 90; easing.type: Easing.OutCubic }
        }

        glyph: muted ? "\uF131" : "\uF130" // microphone-slash / microphone
        glyphColor: muted ? dock.colRed : dock.colFg
        glyphSize: Math.round(13 * uiScale)
        hoverColor: dock.colFg
        fontFamily: dock.fontFamily
        onActivated: {
            const s = Pipewire.defaultAudioSource
            if (s && s.audio) s.audio.muted = !s.audio.muted
        }
    }

    // ---- Bluetooth toggle ----
    DockIcon {
        id: btBtn
        idx: 7
        hoverIndex: dock.hoverIndex
        onHoverChanged: (i, hov) => {
            if (hov) dock.hoverIndex = i
            else if (dock.hoverIndex === i) dock.hoverIndex = -1
        }
        readonly property var adapter: Bluetooth.defaultAdapter
        readonly property bool on: adapter ? adapter.enabled : false

        // Lowest battery among *connected* devices that actually report one.
        // device.battery is 0.0..1.0 and only meaningful when batteryAvailable.
        readonly property var batteryDevice: {
            const list = adapter && adapter.devices ? adapter.devices.values : []
            let best = null
            for (let i = 0; i < list.length; i++) {
                const d = list[i]
                if (!d || !d.connected || !d.batteryAvailable) continue
                if (!isFinite(d.battery)) continue
                if (!best || d.battery < best.battery) best = d
            }
            return best
        }
        readonly property int batteryPercent: batteryDevice
            ? Math.max(0, Math.min(100, Math.round(batteryDevice.battery * 100)))
            : -1

        badgeText: batteryPercent >= 0 ? batteryPercent + "%" : ""
        badgeColor: batteryPercent >= 0 && batteryPercent < 20 ? dock.colRed : dock.colMuted
        tooltip: batteryPercent >= 0
            ? "Bluetooth · " + (batteryDevice.name || batteryDevice.deviceName || "device")
                + " " + batteryPercent + "%"
            : "Bluetooth"
        readonly property bool enabling: adapter && adapter.state === BluetoothAdapterState.Enabling

        SequentialAnimation {
            running: btBtn.enabling
            loops: Animation.Infinite
            NumberAnimation { target: btBtn; property: "glyphPulse"; from: 1.0; to: 0.35; duration: 800; easing.type: Easing.InOutSine }
            NumberAnimation { target: btBtn; property: "glyphPulse"; from: 0.35; to: 1.0; duration: 800; easing.type: Easing.InOutSine }
            onRunningChanged: if (!running) btBtn.glyphPulse = 1
        }

        glyph: "\uDB80\uDCAF" // bluetooth (U+F00AF)
        glyphColor: on ? dock.colBlue : dock.colMuted
        glyphSize: Math.round(15 * uiScale)
        hoverColor: dock.colFg
        fontFamily: dock.fontFamily
        onActivated: {
            const a = Bluetooth.defaultAdapter
            if (a) a.enabled = !a.enabled
        }
    }

    // ---- Power button -> power menu popup ----
    DockIcon {
        idx: 8
        hoverIndex: dock.hoverIndex
        onHoverChanged: (i, hov) => {
            if (hov) dock.hoverIndex = i
            else if (dock.hoverIndex === i) dock.hoverIndex = -1
        }
        id: powerBtn
        active: powerMenu.open
        glyph: "\u23FB" // power symbol
        tooltip: "Power menu"
        glyphColor: dock.colRed
        glyphSize: Math.round(17 * uiScale)
        hoverColor: dock.colFg
        fontFamily: dock.fontFamily
        onActivated: powerMenu.open = !powerMenu.open
    }

    // ---------------- Power menu ----------------
    PopupWindow {
        id: powerMenu
        property bool open: false
        readonly property string popoutKey: "dock-power"
        property bool fastClose: false
        property bool grabReady: false

        property double grabActivatedAt: 0
        property int grabClearRetries: 0
        property bool grabSuppressed: false

        function handleGrabCleared() {
            const fresh = Date.now() - powerMenu.grabActivatedAt < 600
            if (fresh && powerMenu.grabClearRetries < 2) {
                powerMenu.grabClearRetries++
                powerMenu.grabReady = false
                grabRearmTimerPower.restart()
                return
            }
            if (fresh) {
                powerMenu.grabSuppressed = true
                return
            }
            powerMenu.open = false
        }
        property string armedAction: ""

        // Anchored to the bar (dock.anchorWindow): drops from the bar's
        // bottom edge, right-aligned under the power button. The button is the
        // last item in the bar, so the bar's right edge minus the same inset
        // lines the menu up with it (fully reactive, no mapToItem()).
        anchor.window: dock.anchorWindow
        anchor.rect.x: dock.anchorWindow ? dock.anchorWindow.width - implicitWidth - 12 : 0
        anchor.rect.y: dock.anchorWindow ? dock.anchorWindow.height + 6 : 0
        anchor.adjustment: PopupAdjustment.SlideX
        implicitWidth: Math.round(190 * uiScale)
        implicitHeight: menuCol.implicitHeight + 20
        color: "transparent"

        property real animIn: 0
        property bool closing: false
        visible: open || closing
        function closeFast() {
            if (!powerMenu.open) return
            powerMenu.fastClose = true
            powerMenu.open = false
        }

        onOpenChanged: {
            if (powerMenu.open) {
                fastCloseAnim.stop()
                powerMenu.fastClose = false
                powerMenu.grabReady = false
                powerMenu.grabClearRetries = 0
                powerMenu.grabSuppressed = false
                grabDelaypowerMenu.restart()
                powerMenu.closing = false
                powerMenu.animIn = 1
                if (dock.anchorWindow) dock.anchorWindow.requestPopout(powerMenu.popoutKey)
            } else {
                if (powerMenu.fastClose) {
                    fastCloseAnim.stop()
                    fastCloseAnim.from = powerMenu.animIn
                    fastCloseAnim.restart()
                } else {
                    powerMenu.animIn = 0
                }
                powerMenu.grabReady = false
                powerMenu.grabClearRetries = 0
                powerMenu.grabSuppressed = false
                grabDelaypowerMenu.stop()
                powerMenu.closing = true
                powerCloseTimer.restart()
                if (dock.anchorWindow) dock.anchorWindow.releasePopout(powerMenu.popoutKey)
            }
        }
        Behavior on animIn { enabled: !powerMenu.fastClose; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }
        Timer { id: powerCloseTimer; interval: 340; onTriggered: powerMenu.closing = false }
        NumberAnimation {
            id: fastCloseAnim
            target: powerMenu
            property: "animIn"
            to: 0
            duration: 100
            easing.type: Easing.OutCubic
            onFinished: powerMenu.fastClose = false
        }
        Timer { id: grabDelaypowerMenu; interval: 160; onTriggered: powerMenu.grabReady = true }

        Connections {
            target: dock.anchorWindow
            ignoreUnknownSignals: true
            function onActivePopoutChanged() {
                if (powerMenu.open && dock.anchorWindow
                        && dock.anchorWindow.activePopout !== powerMenu.popoutKey)
                    powerMenu.closeFast()
            }
        }
        HyprlandFocusGrab {
            active: powerMenu.open && powerMenu.grabReady && !powerMenu.grabSuppressed
            windows: dock.anchorWindow ? [powerMenu, dock.anchorWindow] : [powerMenu]
            onActiveChanged: if (active) powerMenu.grabActivatedAt = Date.now()
            onCleared: powerMenu.handleGrabCleared()
        }
        Timer { id: grabRearmTimerPower; interval: 200; onTriggered: powerMenu.grabReady = true }

        function labelFor(action, normal) {
            return powerMenu.armedAction === action ? "Confirm?" : normal
        }

        function run(action, cmd) {
            if (powerMenu.armedAction !== action) {
                powerMenu.armedAction = action
                armTimer.restart()
                return
            }
            armTimer.stop()
            powerMenu.armedAction = ""
            powerMenu.open = false
            powerProc.command = ["sh", "-c", cmd]
            powerProc.running = true
        }

        Timer { id: armTimer; interval: 3000; onTriggered: powerMenu.armedAction = "" }

        Process { id: powerProc }

        Rectangle {
            anchors.fill: parent
            radius: 14
            color: Qt.rgba(dock.colBg.r, dock.colBg.g, dock.colBg.b, 1.0)
            border.color: Qt.rgba(dock.colBlue.r, dock.colBlue.g, dock.colBlue.b, 0.55)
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
            opacity: Math.min(1, Math.max(0, powerMenu.animIn))
            scale: 0.88 + 0.12 * powerMenu.animIn
            transformOrigin: Item.TopRight
            transform: Translate { y: (1 - powerMenu.animIn) * -14 }

            Column {
                id: menuCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 4

                Repeater {
                    model: [
                        { key: "lock", label: "Lock", glyph: "\uF023", cmd: "loginctl lock-session" },
                        { key: "logout", label: "Logout", glyph: "\uDB80\uDF43", cmd: "command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'" },
                        { key: "reboot", label: "Reboot", glyph: "\uDB81\uDF09", cmd: "systemctl reboot" },
                        { key: "shutdown", label: "Shutdown", glyph: "\u23FB", cmd: "systemctl poweroff" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        id: powerRow
                        width: menuCol.width
                        height: Math.round(32 * uiScale)
                        radius: 6
                        color: powerMenu.armedAction === modelData.key
                            ? Qt.rgba(dock.colRed.r, dock.colRed.g, dock.colRed.b, 0.2)
                            : powerMouse.containsMouse
                                ? Qt.rgba(dock.colFg.r, dock.colFg.g, dock.colFg.b, 0.08)
                                : "transparent"
                        Behavior on color { ColorAnimation { duration: 140 } }
                        scale: powerMouse.pressed ? 0.96 : 1
                        Behavior on scale { SpringAnimation { spring: 6; damping: 0.45; epsilon: 0.005 } }
                        Row {
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 10
                            Text {
                                width: 16
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData.glyph
                                color: powerMenu.armedAction === modelData.key ? dock.colRed : dock.colMuted
                                font.family: dock.fontFamily
                                font.pixelSize: Math.round(12 * uiScale)
                                Behavior on color { ColorAnimation { duration: 140 } }
                            }
                            Text {
                                text: powerMenu.labelFor(modelData.key, modelData.label)
                                color: powerMenu.armedAction === modelData.key ? dock.colRed : dock.colFg
                                font.family: dock.fontFamily
                                font.pixelSize: Math.round(12 * uiScale)
                                Behavior on color { ColorAnimation { duration: 140 } }
                            }
                        }
                        MouseArea {
                            id: powerMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: powerMenu.run(modelData.key, modelData.cmd)
                        }
                    }
                }
            }
        }
    }

    // ---------------- Capture menu ----------------
    PopupWindow {
        id: captureMenu
        property bool open: false
        readonly property string popoutKey: "dock-capture"
        property bool fastClose: false
        property bool grabReady: false

        property double grabActivatedAt: 0
        property int grabClearRetries: 0
        property bool grabSuppressed: false

        function handleGrabCleared() {
            const fresh = Date.now() - captureMenu.grabActivatedAt < 600
            if (fresh && captureMenu.grabClearRetries < 2) {
                captureMenu.grabClearRetries++
                captureMenu.grabReady = false
                grabRearmTimerCapture.restart()
                return
            }
            if (fresh) {
                captureMenu.grabSuppressed = true
                return
            }
            captureMenu.open = false
        }

        anchor.window: dock.anchorWindow
        anchor.rect.x: {
            if (!dock.anchorWindow) return 0
            const p = captureBtn.mapToItem(dock.anchorWindow.contentItem, 0, 0)
            const cx = p.x + captureBtn.width / 2
            return Math.max(8, Math.min(dock.anchorWindow.width - implicitWidth - 8,
                cx - implicitWidth / 2))
        }
        anchor.rect.y: dock.anchorWindow ? dock.anchorWindow.height + 6 : 0
        anchor.adjustment: PopupAdjustment.SlideX
        implicitWidth: Math.round(170 * uiScale)
        implicitHeight: capCol.implicitHeight + 20
        color: "transparent"

        property real animIn: 0
        property bool closing: false
        visible: open || closing
        function closeFast() {
            if (!captureMenu.open) return
            captureMenu.fastClose = true
            captureMenu.open = false
        }

        onOpenChanged: {
            if (captureMenu.open) {
                fastCloseAnim2.stop()
                captureMenu.fastClose = false
                captureMenu.grabReady = false
                captureMenu.grabClearRetries = 0
                captureMenu.grabSuppressed = false
                grabDelaycaptureMenu.restart()
                captureMenu.closing = false
                captureMenu.animIn = 1
                if (dock.anchorWindow) dock.anchorWindow.requestPopout(captureMenu.popoutKey)
            } else {
                if (captureMenu.fastClose) {
                    fastCloseAnim2.stop()
                    fastCloseAnim2.from = captureMenu.animIn
                    fastCloseAnim2.restart()
                } else {
                    captureMenu.animIn = 0
                }
                captureMenu.grabReady = false
                captureMenu.grabClearRetries = 0
                captureMenu.grabSuppressed = false
                grabDelaycaptureMenu.stop()
                captureMenu.closing = true
                captureCloseTimer.restart()
                if (dock.anchorWindow) dock.anchorWindow.releasePopout(captureMenu.popoutKey)
            }
        }
        Behavior on animIn { enabled: !captureMenu.fastClose; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }
        Timer { id: captureCloseTimer; interval: 340; onTriggered: captureMenu.closing = false }
        NumberAnimation {
            id: fastCloseAnim2
            target: captureMenu
            property: "animIn"
            to: 0
            duration: 100
            easing.type: Easing.OutCubic
            onFinished: captureMenu.fastClose = false
        }
        Timer { id: grabDelaycaptureMenu; interval: 160; onTriggered: captureMenu.grabReady = true }

        Connections {
            target: dock.anchorWindow
            ignoreUnknownSignals: true
            function onActivePopoutChanged() {
                if (captureMenu.open && dock.anchorWindow
                        && dock.anchorWindow.activePopout !== captureMenu.popoutKey)
                    captureMenu.closeFast()
            }
        }
        HyprlandFocusGrab {
            active: captureMenu.open && captureMenu.grabReady && !captureMenu.grabSuppressed
            windows: dock.anchorWindow ? [captureMenu, dock.anchorWindow] : [captureMenu]
            onActiveChanged: if (active) captureMenu.grabActivatedAt = Date.now()
            onCleared: captureMenu.handleGrabCleared()
        }
        Timer { id: grabRearmTimerCapture; interval: 200; onTriggered: captureMenu.grabReady = true }

        Rectangle {
            anchors.fill: parent
            radius: 14
            color: Qt.rgba(dock.colBg.r, dock.colBg.g, dock.colBg.b, 1.0)
            border.color: Qt.rgba(dock.colBlue.r, dock.colBlue.g, dock.colBlue.b, 0.55)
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
            opacity: Math.min(1, Math.max(0, captureMenu.animIn))
            scale: 0.88 + 0.12 * captureMenu.animIn
            transformOrigin: Item.TopRight
            transform: Translate { y: (1 - captureMenu.animIn) * -14 }

            Column {
                id: capCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 4

                Repeater {
                    model: [
                        { label: "Region", glyph: "\uDB82\uDE6D", mode: "region" },
                        { label: "Window", glyph: "\uDB81\uDDAF", mode: "window" },
                        { label: "Screen", glyph: "\uDB80\uDF79", mode: "output" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        width: capCol.width
                        height: Math.round(30 * uiScale)
                        radius: 6
                        color: capMouse.containsMouse
                            ? Qt.rgba(dock.colFg.r, dock.colFg.g, dock.colFg.b, 0.08) : "transparent"
                        Behavior on color { ColorAnimation { duration: 140 } }
                        scale: capMouse.pressed ? 0.96 : 1
                        Behavior on scale { SpringAnimation { spring: 6; damping: 0.45; epsilon: 0.005 } }

                        Row {
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 10
                            Text {
                                width: 16
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData.glyph
                                color: dock.colMuted
                                font.family: dock.fontFamily
                                font.pixelSize: Math.round(12 * uiScale)
                            }
                            Text {
                                text: modelData.label
                                color: dock.colFg
                                font.family: dock.fontFamily
                                font.pixelSize: Math.round(11 * uiScale)
                            }
                        }
                        MouseArea {
                            id: capMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                captureMenu.open = false
                                dock.capture(modelData.mode)
                            }
                        }
                    }
                }
            }
        }
    }

    function state(): string {
        return "power: open=" + powerMenu.open + " visible=" + powerMenu.visible
            + " size=" + powerMenu.width + "x" + powerMenu.height
            + " grab=" + (powerMenu.open && powerMenu.grabReady && !powerMenu.grabSuppressed)
            + " suppressed=" + powerMenu.grabSuppressed
            + " | capture: open=" + captureMenu.open + " visible=" + captureMenu.visible
            + " size=" + captureMenu.width + "x" + captureMenu.height
            + " grab=" + (captureMenu.open && captureMenu.grabReady && !captureMenu.grabSuppressed)
            + " suppressed=" + captureMenu.grabSuppressed
    }

    IpcHandler {
        target: "zeru.dock"
        function state(): string { return dock.state() }
        function openPower(): void { powerMenu.open = true }
        function closePower(): void { powerMenu.open = false }
        function openCapture(): void { captureMenu.open = true }
        function closeCapture(): void { captureMenu.open = false }
    }

    // ---------------- Hover tooltip ----------------
    PopupWindow {
        id: dockTip
        anchor.window: dock.anchorWindow
        visible: dock.tipVisible && dock.tipText !== "" && dock.anchorWindow !== null
        color: "transparent"
        implicitWidth: tipLabel.implicitWidth + 18
        implicitHeight: 24

        anchor.rect.x: {
            if (!dock.anchorWindow || !dock.tipItem) return 0
            const p = dock.tipItem.mapToItem(dock.anchorWindow.contentItem, 0, 0)
            const cx = p.x + dock.tipItem.width / 2
            return Math.max(6, Math.min(dock.anchorWindow.width - implicitWidth - 6,
                cx - implicitWidth / 2))
        }
        anchor.rect.y: dock.anchorWindow ? dock.anchorWindow.height + 4 : 0

        Rectangle {
            anchors.fill: parent
            radius: 8
            color: Qt.rgba(dock.colBg.r, dock.colBg.g, dock.colBg.b, 1.0)
            border.color: Qt.rgba(dock.colBlue.r, dock.colBlue.g, dock.colBlue.b, 0.35)
            border.width: 1
            Text {
                id: tipLabel
                anchors.centerIn: parent
                text: dock.tipText
                color: dock.colFg
                font.family: dock.fontFamily
                font.pixelSize: Math.round(10 * uiScale)
            }
        }
    }

    // ---- Self-contained icon button with hover feedback ----
    component DockIcon: Item {
        id: button

        property string glyph: ""
        property color glyphColor: "#cdd6f4"
        property int glyphSize: Math.round(15 * uiScale)
        property color hoverColor: "#cdd6f4"
        property string fontFamily: ""
        property int idx: -1
        property int hoverIndex: -1
        property bool active: false
        property string tooltip: ""
        // Optional tiny secondary label drawn right of the glyph (used for the
        // bluetooth battery percentage). Empty = no extra width at all.
        property string badgeText: ""
        property color badgeColor: "#7f849c"
        property real nudgeX: 0
        property real glyphPulse: 1
        signal activated()
        signal hoverChanged(int idx, bool hovered)

        implicitWidth: Math.max(Math.round(26 * uiScale),
            contentRow.implicitWidth + Math.round(6 * uiScale))
        implicitHeight: Math.round(26 * uiScale)

        readonly property bool hovered: mouseArea.containsMouse
        readonly property bool neighbor: idx >= 0 && hoverIndex >= 0 && Math.abs(idx - hoverIndex) === 1
        property real lift: (hovered || neighbor) ? -2 : 0
        scale: mouseArea.pressed ? 0.86 : hovered ? 1.24 : neighbor ? 1.08 : 1
        transform: Translate { x: button.nudgeX; y: button.lift }
        Behavior on scale { SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.005 } }
        Behavior on lift { SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.005 } }

        Rectangle {
            id: pill
            anchors.centerIn: parent
            width: Math.round(24 * uiScale)
            height: Math.round(24 * uiScale)
            radius: 8
            color: button.hoverColor
            opacity: button.hovered ? 0.16 : 0
            Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        }

        RowLayout {
            id: contentRow
            anchors.centerIn: parent
            spacing: Math.round(2 * uiScale)

            Text {
                Layout.alignment: Qt.AlignVCenter
                text: button.glyph
                color: button.glyphColor
                opacity: button.glyphPulse
                font.family: button.fontFamily
                font.pixelSize: button.glyphSize
                Behavior on color { ColorAnimation { duration: 160 } }
            }

            Text {
                Layout.alignment: Qt.AlignVCenter
                visible: button.badgeText !== ""
                text: button.badgeText
                color: button.badgeColor
                font.family: button.fontFamily
                font.pixelSize: Math.round(8 * uiScale)
                Behavior on color { ColorAnimation { duration: 160 } }
            }
        }

        // Active-trigger indicator: thin accent pill under the icon.
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: -4
            height: 2
            radius: 1
            color: dock.colBlue
            width: button.active ? 12 : 0
            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 1.15 } }
        }

        MouseArea {
            id: mouseArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                dock.hideTooltip()
                button.activated()
            }
            onPressed: dock.hideTooltip()
            onContainsMouseChanged: {
                button.hoverChanged(button.idx, containsMouse)
                if (containsMouse) dock.showTooltip(button, button.tooltip)
                else dock.hideTooltip()
            }
        }
    }
}
