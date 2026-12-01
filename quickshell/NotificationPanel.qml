//
// NotificationPanel.qml — real desktop notifications (replacing having no
// notification UI at all): a slide-out panel with the tracked history plus
// quick toggles (wifi/DND/clear-all — mic+bluetooth already live in Dock),
// and a separate top-right toast stack for new notifications as they land.
//

import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Notifications

Item {
    id: root

    property color colBg
    property color colFg
    property color colBlue
    property color colRed
    property color colGreen
    property color colMuted: "#7f849c"
    property string fontFamily
    property real uiScale: 1

    property var anchorWindow: null
    property bool panelOpen: false

    // Shared popup coordinator (bar.activePopout) + fast swap-close.
    readonly property string popoutKey: "notifications"
    property bool fastClose: false
    property bool grabReady: false
    property double grabActivatedAt: 0
    property int grabClearRetries: 0
    property bool grabSuppressed: false

    function handleGrabCleared() {
        const fresh = Date.now() - root.grabActivatedAt < 600
        if (fresh && root.grabClearRetries < 2) {
            root.grabClearRetries++
            root.grabReady = false
            grabRearmTimer.restart()
            return
        }
        if (fresh) {
            root.grabSuppressed = true
            return
        }
        root.close()
    }

    function state(): string {
        return "open=" + root.panelOpen + " visible=" + panel.visible
            + " size=" + panel.width + "x" + panel.height
            + " grab=" + (root.panelOpen && root.grabReady && !root.grabSuppressed)
            + " suppressed=" + root.grabSuppressed
    }
    property int unreadCount: 0
    property bool dnd: false
    // Arrival clock time per notification id (Quickshell exposes no timestamp).
    property var arrival: ({})
    function stampArrival(n) {
        const copy = Object.assign({}, root.arrival)
        copy[String(n.id)] = Qt.formatDateTime(new Date(), "HH:mm")
        root.arrival = copy
    }
    function arrivalOf(n) { return root.arrival[String(n.id)] || "" }

    // Quick toggles: hyprsunset (manual IPC override), hypridle pause and the
    // LACT GPU power preset. hyprsunset has no getter dispatcher, so the
    // actual state is read back from the daemon's own journal entries
    // ("Setting the temperature to X" vs "Resetting the matrix").
    property bool nightLightOn: false
    property bool caffeineOn: false
    property int lactCap: 0
    property int lactMin: 0
    property int lactMax: 0
    readonly property bool lactReady: lactMax > 0
    readonly property var lactPresets: [
        { name: "Quiet", watts: lactMin },
        { name: "Default", watts: Math.min(lactMax, Math.max(lactMin, 317)) },
        { name: "Performance", watts: lactMax }
    ]

    function setNightLight(on) {
        root.nightLightOn = on
        ctlProc.command = on
            ? ["hyprctl", "hyprsunset", "temperature", "4500"]
            : ["hyprctl", "hyprsunset", "identity"]
        ctlProc.running = true
    }
    Process {
        id: sunsetQuery
        command: ["sh", "-c",
            "journalctl --user -t hyprsunset -n 80 --no-pager 2>/dev/null " +
            "| grep -E 'Setting the temperature|Resetting the matrix' | tail -1"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const t = this.text.trim()
                if (t !== "") root.nightLightOn = t.indexOf("Setting the temperature") >= 0
            }
        }
    }
    function setCaffeine(on) {
        root.caffeineOn = on
        ctlProc.command = ["systemctl", "--user", on ? "stop" : "start", "hypridle.service"]
        ctlProc.running = true
        quickStatusTimer.restart()
    }
    function setLactWatts(watts) {
        if (!root.lactReady) return
        root.lactCap = watts
        ctlProc.command = ["lact", "cli", "-g", "1", "power-limit", "set", String(watts)]
        ctlProc.running = true
        quickStatusTimer.restart()
    }

    // Panel open/close animation; the popup window must stay mapped while the
    // fade-out runs (Quickshell deletes popup windows when they go invisible).
    property real panelAnim: 0
    property bool panelClosing: false
    Behavior on panelAnim { enabled: !root.fastClose; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }
    function closeFast() {
        if (!root.panelOpen) return
        root.fastClose = true
        root.close()
    }

    onPanelOpenChanged: {
        if (root.panelOpen) {
            fastCloseAnim.stop()
            root.fastClose = false
            root.grabReady = false
            root.grabClearRetries = 0
            root.grabSuppressed = false
            grabDelay.restart()
            root.panelClosing = false
            root.panelAnim = 1
            sunsetQuery.running = true
            wifiQuery.running = true
            quickStatusProc.running = true
            if (root.anchorWindow) root.anchorWindow.requestPopout(root.popoutKey)
        } else {
            if (root.fastClose) {
                fastCloseAnim.stop()
                fastCloseAnim.from = root.panelAnim
                fastCloseAnim.restart()
            } else {
                root.panelAnim = 0
            }
            root.grabReady = false
            root.grabClearRetries = 0
            root.grabSuppressed = false
            grabDelay.stop()
            root.panelClosing = true
            panelCloseTimer.restart()
            if (root.anchorWindow) root.anchorWindow.releasePopout(root.popoutKey)
        }
    }
    Timer { id: panelCloseTimer; interval: 340; onTriggered: root.panelClosing = false }
    NumberAnimation {
        id: fastCloseAnim
        target: root
        property: "panelAnim"
        to: 0
        duration: 100
        easing.type: Easing.OutCubic
        onFinished: root.fastClose = false
    }
    Timer { id: grabDelay; interval: 160; onTriggered: root.grabReady = true }

    Connections {
        target: root.anchorWindow
        ignoreUnknownSignals: true
        function onActivePopoutChanged() {
            if (root.panelOpen && root.anchorWindow
                    && root.anchorWindow.activePopout !== root.popoutKey)
                root.closeFast()
        }
    }
    HyprlandFocusGrab {
        active: root.panelOpen && root.grabReady && !root.grabSuppressed
        windows: root.anchorWindow ? [panel, root.anchorWindow] : [panel]
        onActiveChanged: if (active) root.grabActivatedAt = Date.now()
        onCleared: root.handleGrabCleared()
    }
    Timer { id: grabRearmTimer; interval: 200; onTriggered: root.grabReady = true }

    function open() { root.panelOpen = true; root.unreadCount = 0 }
    function close() { root.panelOpen = false }
    function toggle() { root.panelOpen ? root.close() : root.open() }

    IpcHandler {
        target: "zeru.notifications"
        function open(): void { root.open() }
        function close(): void { root.close() }
        function toggle(): void { root.toggle() }
        function state(): string { return root.state() }
    }

    NotificationServer {
        id: server
        keepOnReload: true
        onNotification: function(notification) {
            notification.tracked = true
            root.unreadCount += 1
            root.stampArrival(notification)
            if (!root.dnd) {
                const life = notification.expireTimeout > 0 ? notification.expireTimeout : 6000
                const entry = {
                    tid: notification.id + ":" + Date.now(),
                    app: notification.appName || "Notification",
                    summary: notification.summary || "",
                    life: life
                }
                toastsModel.append(entry)
                toastTimer.schedule(entry.tid, life)
            }
        }
    }

    ListModel { id: toastsModel }
    function dropToast(tid) {
        for (let i = 0; i < toastsModel.count; i++) {
            if (toastsModel.get(i).tid === tid) {
                toastsModel.remove(i)
                return
            }
        }
    }

    // One shared dispatcher: each scheduled removal carries its own delay.
    QtObject {
        id: toastTimer
        function schedule(tid, delay) {
            const t = Qt.createQmlObject(
                'import QtQml; Timer { interval: ' + delay + '; running: true; repeat: false }',
                toastTimer, "toastTimerDyn")
            t.triggered.connect(function() { root.dropToast(tid); t.destroy() })
        }
    }

    function clearAll() {
        const list = server.trackedNotifications.values
        for (let i = 0; i < list.length; i++) list[i].dismiss()
    }

    // ---- WiFi radio state (nmcli; no native Quickshell network service) ----
    property bool wifiOn: true
    Process {
        id: wifiQuery
        command: ["nmcli", "radio", "wifi"]
        stdout: StdioCollector {
            onStreamFinished: root.wifiOn = this.text.trim() === "enabled"
        }
    }
    Process { id: wifiSet }
    function toggleWifi() {
        const cmd = root.wifiOn ? "off" : "on"
        wifiSet.command = ["nmcli", "radio", "wifi", cmd]
        wifiSet.running = true
        root.wifiOn = !root.wifiOn
    }
    Timer {
        interval: 10000
        running: root.panelOpen
        repeat: true
        triggeredOnStart: true
        onTriggered: wifiQuery.running = true
    }

    // ---- hypridle / LACT status ----
    Process { id: ctlProc }
    Process {
        id: quickStatusProc
        command: ["sh", "-c",
            "systemctl --user is-active hypridle.service 2>/dev/null || true; " +
            "lact cli -g 1 power-limit get 2>/dev/null | head -1"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const lines = this.text.trim().split("\n")
                if (lines.length >= 1)
                    root.caffeineOn = lines[0].trim() !== "active"
                if (lines.length >= 2) {
                    const m = lines[1].match(/Current power limit:\s*(\d+)W.*?(\d+)W\s*to\s*(\d+)W/)
                    if (m) {
                        root.lactCap = parseInt(m[1])
                        root.lactMin = parseInt(m[2])
                        root.lactMax = parseInt(m[3])
                    }
                }
            }
        }
    }
    Timer { id: quickStatusTimer; interval: 1500; onTriggered: quickStatusProc.running = true }
    Timer {
        interval: 15000
        running: root.panelOpen
        repeat: true
        triggeredOnStart: true
        onTriggered: quickStatusProc.running = true
    }

    // Reusable quick-toggle tile: press-squish + expanding ripple.
    component ToggleTile: Rectangle {
        id: tile

        property string label: ""
        property string glyph: ""
        property bool checked: false
        property color accent: root.colBlue
        property int fontSize: Math.round(11 * uiScale)
        signal activated()

        radius: 6
        color: tile.checked
            ? Qt.rgba(tile.accent.r, tile.accent.g, tile.accent.b, 0.18)
            : Qt.rgba(1, 1, 1, 0.06)
        Behavior on color { ColorAnimation { duration: 140 } }

        scale: tileMouse.pressed ? 0.94 : 1
        Behavior on scale { SpringAnimation { spring: 6; damping: 0.45; epsilon: 0.005 } }

        clip: true

        Rectangle {
            id: tileRipple
            anchors.centerIn: parent
            width: 4
            height: 4
            radius: width / 2
            opacity: 0
            color: Qt.rgba(tile.accent.r, tile.accent.g, tile.accent.b, 0.30)
        }

        Row {
            anchors.centerIn: parent
            spacing: 6
            Text {
                visible: tile.glyph !== ""
                text: tile.glyph
                color: tile.checked ? tile.accent : root.colMuted
                font.family: root.fontFamily
                font.pixelSize: tile.fontSize + 2
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: tile.label
                color: tile.checked ? tile.accent : root.colMuted
                font.family: root.fontFamily
                font.pixelSize: tile.fontSize
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        ParallelAnimation {
            id: tileRippleAnim
            NumberAnimation { target: tileRipple; property: "width"; from: 4; to: tile.width * 1.25; duration: 300; easing.type: Easing.OutCubic }
            NumberAnimation { target: tileRipple; property: "height"; from: 4; to: tile.width * 1.25; duration: 300; easing.type: Easing.OutCubic }
            NumberAnimation { target: tileRipple; property: "opacity"; from: 0.30; to: 0; duration: 320; easing.type: Easing.OutCubic }
        }

        MouseArea {
            id: tileMouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onPressed: {
                tileRipple.width = 4
                tileRipple.height = 4
                tileRipple.opacity = 0.30
                tileRippleAnim.restart()
            }
            onClicked: tile.activated()
        }
    }

    // ---------------- Panel ----------------
    PopupWindow {
        id: panel
        // Anchored to the bar: below it, right-aligned with the bar.
        anchor.window: root.anchorWindow
        anchor.rect.x: root.anchorWindow ? root.anchorWindow.width - implicitWidth - 12 : 0
        anchor.rect.y: root.anchorWindow ? root.anchorWindow.height + 6 : 0
        anchor.adjustment: PopupAdjustment.SlideX
        implicitWidth: Math.round(320 * uiScale)
        implicitHeight: Math.min(620, content.implicitHeight + 28)
        color: "transparent"
        visible: root.panelOpen || root.panelClosing

        Rectangle {
            anchors.fill: parent
            radius: 14
            color: Qt.rgba(root.colBg.r, root.colBg.g, root.colBg.b, 1.0)
            border.color: Qt.rgba(root.colBlue.r, root.colBlue.g, root.colBlue.b, 0.55)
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
            opacity: Math.min(1, Math.max(0, root.panelAnim))
            scale: 0.88 + 0.12 * root.panelAnim
            transformOrigin: Item.TopRight
            transform: Translate { y: (1 - root.panelAnim) * -14 }

            ColumnLayout {
                id: content
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                // ---- Quick settings ----
                Text {
                    text: "Quick settings"
                    color: root.colMuted
                    opacity: 0.85
                    font.family: root.fontFamily
                    font.bold: true
                    font.pixelSize: Math.round(9 * uiScale)
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 8
                    rowSpacing: 6

                    ToggleTile {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.round(30 * uiScale)
                        label: "WiFi " + (root.wifiOn ? "on" : "off")
                        glyph: "\uDB82\uDD28"
                        checked: root.wifiOn
                        accent: root.colBlue
                        onActivated: root.toggleWifi()
                    }

                    ToggleTile {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.round(30 * uiScale)
                        label: "DND " + (root.dnd ? "on" : "off")
                        glyph: "\uDB80\uDC9B"
                        checked: root.dnd
                        accent: root.colRed
                        onActivated: root.dnd = !root.dnd
                    }

                    ToggleTile {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.round(30 * uiScale)
                        label: "Night " + (root.nightLightOn ? "on" : "off")
                        glyph: "\uDB81\uDD94"
                        checked: root.nightLightOn
                        accent: root.colGreen
                        onActivated: root.setNightLight(!root.nightLightOn)
                    }

                    ToggleTile {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.round(30 * uiScale)
                        label: "Caffeine " + (root.caffeineOn ? "on" : "off")
                        glyph: "\uDB80\uDD76"
                        checked: root.caffeineOn
                        accent: root.colBlue
                        onActivated: root.setCaffeine(!root.caffeineOn)
                    }
                }

                // ---- GPU power presets (LACT) ----
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Text {
                        text: "GPU"
                        color: root.colMuted
                        font.family: root.fontFamily
                        font.pixelSize: Math.round(9 * uiScale)
                    }
                    Repeater {
                        model: root.lactPresets
                        delegate: ToggleTile {
                            required property var modelData
                            readonly property bool active: root.lactReady && root.lactCap === modelData.watts
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.round(24 * uiScale)
                            label: modelData.name
                            checked: active
                            accent: root.colBlue
                            fontSize: Math.round(9 * uiScale)
                            onActivated: root.setLactWatts(modelData.watts)
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: root.colMuted; opacity: 0.2 }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Text {
                        text: "Notifications"
                        color: root.colFg
                        font.family: root.fontFamily
                        font.bold: true
                        font.pixelSize: Math.round(13 * uiScale)
                    }
                    Rectangle {
                        visible: server.trackedNotifications.values.length > 0
                        implicitWidth: badgeLabel.implicitWidth + 10
                        implicitHeight: 15
                        radius: 8
                        color: Qt.rgba(root.colBlue.r, root.colBlue.g, root.colBlue.b, 0.20)
                        Text {
                            id: badgeLabel
                            anchors.centerIn: parent
                            text: String(server.trackedNotifications.values.length)
                            color: root.colBlue
                            font.family: root.fontFamily
                            font.bold: true
                            font.pixelSize: Math.round(9 * uiScale)
                        }
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: "Clear all"
                        color: root.colMuted
                        opacity: server.trackedNotifications.values.length === 0 ? 0.35 : 1
                        font.family: root.fontFamily
                        font.pixelSize: Math.round(10 * uiScale)
                        Behavior on opacity { NumberAnimation { duration: 140 } }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -4
                            enabled: server.trackedNotifications.values.length > 0
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.clearAll()
                        }
                    }
                }

                Text {
                    visible: server.trackedNotifications.values.length === 0
                    text: "No notifications"
                    color: root.colMuted
                    font.family: root.fontFamily
                    font.pixelSize: Math.round(11 * uiScale)
                }

                ListView {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(400, contentHeight)
                    clip: true
                    spacing: 6
                    id: notifList
                    model: server.trackedNotifications.values

                    add: Transition {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 200; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "x"; from: -16; to: 0; duration: 220; easing.type: Easing.OutCubic }
                        }
                    }
                    remove: Transition {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; to: 0; duration: 170; easing.type: Easing.InCubic }
                            NumberAnimation { property: "x"; to: 140; duration: 200; easing.type: Easing.InCubic }
                        }
                    }
                    displaced: Transition {
                        NumberAnimation { property: "y"; duration: 160; easing.type: Easing.OutCubic }
                    }

                    delegate: Rectangle {
                        id: notifCard
                        required property var modelData
                        width: ListView.view.width
                        implicitHeight: rowCol.implicitHeight + 20
                        radius: 8
                        color: Qt.rgba(1, 1, 1, 0.05)
                        border.color: Qt.rgba(1, 1, 1, 0.06)
                        border.width: 1

                        ColumnLayout {
                            id: rowCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 2

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: parent.parent.parent.modelData.appName || "Notification"
                                    color: root.colBlue
                                    font.family: root.fontFamily
                                    font.bold: true
                                    font.pixelSize: Math.round(10 * uiScale)
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }
                                Text {
                                    visible: text !== ""
                                    text: root.arrivalOf(notifCard.modelData)
                                    color: root.colMuted
                                    opacity: 0.7
                                    font.family: root.fontFamily
                                    font.pixelSize: Math.round(9 * uiScale)
                                }
                                Text {
                                    text: "✕"
                                    color: root.colMuted
                                    font.family: root.fontFamily
                                    font.pixelSize: Math.round(11 * uiScale)
                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -4
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: parent.parent.parent.parent.modelData.dismiss()
                                    }
                                }
                            }
                            Text {
                                text: parent.parent.modelData.summary || ""
                                color: root.colFg
                                font.family: root.fontFamily
                                font.pixelSize: Math.round(11 * uiScale)
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                            Text {
                                visible: !!parent.parent.modelData.body
                                text: parent.parent.modelData.body || ""
                                color: root.colMuted
                                font.family: root.fontFamily
                                font.pixelSize: Math.round(10 * uiScale)
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                        }
                    }
                }

                // Bottom fade so a partially visible card reads as "more below".
                Rectangle {
                    visible: notifList.contentHeight > notifList.height && !notifList.atYEnd
                    x: content.x + notifList.x
                    width: notifList.width
                    height: 18
                    y: content.y + notifList.y + notifList.height - height
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 1.0; color: Qt.rgba(root.colBg.r, root.colBg.g, root.colBg.b, 1.0) }
                    }
                }

                // Slim scroll indicator for the notification list.
                Rectangle {
                    visible: notifList.contentHeight > notifList.height
                    x: content.x + notifList.x + notifList.width + 5
                    width: 3
                    height: Math.max(24, notifList.height * notifList.height
                        / Math.max(1, notifList.contentHeight))
                    y: content.y + notifList.y
                        + (notifList.contentY / Math.max(1, notifList.contentHeight - notifList.height))
                        * (notifList.height - height)
                    radius: 1.5
                    color: Qt.rgba(root.colFg.r, root.colFg.g, root.colFg.b, 0.30)
                }
            }
        }
    }

    // ---------------- Toast stack ----------------
    PanelWindow {
        id: toastWin
        screen: Quickshell.screens.find(s => s.name === "DP-3") ?? Quickshell.screens[0]
        anchors { top: true; right: true }
        margins { top: 70; right: 24 }
        implicitWidth: Math.round(300 * uiScale)
        implicitHeight: toastCol.implicitHeight
        color: "transparent"
        exclusiveZone: 0
        mask: Region {}

        ColumnLayout {
            id: toastCol
            width: parent.width
            spacing: 8

            ListView {
                id: toastList
                Layout.fillWidth: true
                Layout.preferredHeight: contentHeight
                interactive: false
                spacing: 8
                model: toastsModel

                add: Transition {
                    ParallelAnimation {
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 220; easing.type: Easing.OutCubic }
                        NumberAnimation { property: "x"; from: 48; to: 0; duration: 300; easing.type: Easing.OutBack }
                        NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: 260; easing.type: Easing.OutBack }
                    }
                }
                remove: Transition {
                    ParallelAnimation {
                        NumberAnimation { property: "opacity"; to: 0; duration: 160; easing.type: Easing.InCubic }
                        NumberAnimation { property: "x"; to: 48; duration: 180; easing.type: Easing.InCubic }
                        NumberAnimation { property: "scale"; to: 0.94; duration: 180; easing.type: Easing.InCubic }
                    }
                }
                displaced: Transition {
                    NumberAnimation { property: "y"; duration: 160; easing.type: Easing.OutCubic }
                }

                delegate: Rectangle {
                    id: toastCard
                    required property string tid
                    required property string app
                    required property string summary
                    required property int life

                    property real progress: 1
                    // Perimeter of the inset border path, in units of stroke
                    // width (2), so the dash fully covers the card at progress 1.
                    readonly property real borderPerimeter:
                        2 * ((width - 2) + (height - 2)) - 8 * 9 + 2 * Math.PI * 9
                    readonly property real borderDashLen: borderPerimeter / 2

                    width: toastList.width
                    implicitHeight: toastInner.implicitHeight + 20
                    radius: 10
                    color: Qt.rgba(root.colBg.r, root.colBg.g, root.colBg.b, 1.0)
                    border.color: Qt.rgba(root.colBlue.r, root.colBlue.g, root.colBlue.b, 0.22)
                    border.width: 1

                    NumberAnimation {
                        id: lifeAnim
                        target: toastCard
                        property: "progress"
                        from: 1
                        to: 0
                        duration: toastCard.life > 0 ? toastCard.life : 6000
                    }
                    Component.onCompleted: lifeAnim.restart()

                    // Lifetime countdown: a full-perimeter dash that recedes.
                    Shape {
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: Qt.rgba(root.colBlue.r, root.colBlue.g, root.colBlue.b, 0.90)
                            strokeWidth: 2
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            strokeStyle: ShapePath.DashLine
                            dashPattern: [toastCard.borderDashLen, toastCard.borderDashLen]
                            dashOffset: (1 - toastCard.progress) * toastCard.borderDashLen
                            PathRectangle {
                                x: 1
                                y: 1
                                width: toastCard.width - 2
                                height: toastCard.height - 2
                                radius: 9
                            }
                        }
                    }

                    ColumnLayout {
                        id: toastInner
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 2
                        Text {
                            text: app
                            color: root.colBlue
                            font.family: root.fontFamily
                            font.bold: true
                            font.pixelSize: Math.round(10 * uiScale)
                        }
                        Text {
                            text: summary
                            color: root.colFg
                            font.family: root.fontFamily
                            font.pixelSize: Math.round(11 * uiScale)
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.dropToast(tid)
                    }
                }
            }
        }
    }
}
