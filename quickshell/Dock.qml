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

    // Popups this dock can toggle — wired up from shell.qml.
    property var dashboard: null
    property var notifications: null
    property var inspector: null
    property var wallpapers: null

    // Window the power menu anchors against (the bar).
    property var anchorWindow: null

    // Degraded-thermal safety cue: tints the dashboard trigger red.
    property bool thermalAlert: false

    readonly property int notifCount: notifications ? notifications.unreadCount : 0

    // Index of the currently hovered dock icon (for neighbour magnification).
    property int hoverIndex: -1

    spacing: 8

    // ---------------- Launcher ----------------
    Process { id: launcherProc }
    function launchLauncher() {
        launcherProc.command = ["rofi", "-show", "drun"]
        launcherProc.running = true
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
        glyphColor: dock.colFg
        glyphSize: 15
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
        glyph: "\uDB81\uDD6E" // view-dashboard (U+F056E)
        glyphColor: dock.thermalAlert ? dock.colRed : dock.colFg
        glyphSize: 17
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
        glyph: "\uDB80\uDC9A" // bell (U+F009A)
        glyphColor: dock.colFg
        glyphSize: 14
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
            width: 15
            height: 15
            radius: 8
            color: dock.colRed
            Text {
                anchors.centerIn: parent
                text: dock.notifCount > 9 ? "9+" : String(dock.notifCount)
                color: "white"
                font.family: dock.fontFamily
                font.pixelSize: 8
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
        glyph: "\uDB80\uDF49" // magnify (U+F0349)
        glyphColor: dock.colFg
        glyphSize: 14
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
        glyph: "\uF03E" // image
        glyphColor: dock.colFg
        glyphSize: 14
        hoverColor: dock.colFg
        fontFamily: dock.fontFamily
        onActivated: dock.wallpapers && dock.wallpapers.toggle()
    }

    // ---- Quick capture ----
    DockIcon {
        idx: 5
        hoverIndex: dock.hoverIndex
        onHoverChanged: (i, hov) => {
            if (hov) dock.hoverIndex = i
            else if (dock.hoverIndex === i) dock.hoverIndex = -1
        }
        glyph: "\uF030" // camera
        glyphColor: dock.colFg
        glyphSize: 14
        hoverColor: dock.colFg
        fontFamily: dock.fontFamily
        onActivated: captureMenu.open = !captureMenu.open
    }

    // ---- Separator between popup triggers and system toggles ----
    Rectangle {
        Layout.alignment: Qt.AlignVCenter
        Layout.preferredWidth: 1
        Layout.preferredHeight: 18
        color: dock.colMuted
        opacity: 0.35
    }

    // ---- Mic mute toggle ----
    DockIcon {
        idx: 6
        hoverIndex: dock.hoverIndex
        onHoverChanged: (i, hov) => {
            if (hov) dock.hoverIndex = i
            else if (dock.hoverIndex === i) dock.hoverIndex = -1
        }
        readonly property var src: Pipewire.defaultAudioSource
        readonly property bool muted: src && src.audio ? src.audio.muted : false

        glyph: muted ? "\uF131" : "\uF130" // microphone-slash / microphone
        glyphColor: muted ? dock.colRed : dock.colFg
        glyphSize: 13
        hoverColor: dock.colFg
        fontFamily: dock.fontFamily
        onActivated: {
            const s = Pipewire.defaultAudioSource
            if (s && s.audio) s.audio.muted = !s.audio.muted
        }
    }

    // ---- Bluetooth toggle ----
    DockIcon {
        idx: 7
        hoverIndex: dock.hoverIndex
        onHoverChanged: (i, hov) => {
            if (hov) dock.hoverIndex = i
            else if (dock.hoverIndex === i) dock.hoverIndex = -1
        }
        readonly property var adapter: Bluetooth.defaultAdapter
        readonly property bool on: adapter ? adapter.enabled : false

        glyph: "\uDB80\uDCAF" // bluetooth (U+F00AF)
        glyphColor: on ? dock.colBlue : dock.colMuted
        glyphSize: 15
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
        glyph: "\u23FB" // power symbol
        glyphColor: dock.colRed
        glyphSize: 17
        hoverColor: dock.colFg
        fontFamily: dock.fontFamily
        onActivated: powerMenu.open = !powerMenu.open
    }

    // ---------------- Power menu ----------------
    PopupWindow {
        id: powerMenu
        property bool open: false
        property string armedAction: ""

        // Anchored to the bar (dock.anchorWindow): drops from the bar's
        // bottom edge, right-aligned under the power button. The button is the
        // last item in the bar, so the bar's right edge minus the same inset
        // lines the menu up with it (fully reactive, no mapToItem()).
        anchor.window: dock.anchorWindow
        anchor.rect.x: dock.anchorWindow ? dock.anchorWindow.width - implicitWidth - 12 : 0
        anchor.rect.y: dock.anchorWindow ? dock.anchorWindow.height : 0
        anchor.adjustment: PopupAdjustment.SlideX
        implicitWidth: 190
        implicitHeight: menuCol.implicitHeight + 20
        color: "transparent"

        property real animIn: 0
        property bool closing: false
        visible: open || closing
        onOpenChanged: {
            if (powerMenu.open) {
                powerMenu.closing = false
                powerMenu.animIn = 1
            } else {
                powerMenu.animIn = 0
                powerMenu.closing = true
                powerCloseTimer.restart()
            }
        }
        Behavior on animIn { SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }
        Timer { id: powerCloseTimer; interval: 340; onTriggered: powerMenu.closing = false }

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
            radius: 12
            color: Qt.rgba(dock.colBg.r, dock.colBg.g, dock.colBg.b, 0.97)
            border.color: dock.colBlue
            border.width: 2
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
                        { key: "lock", label: "Lock", cmd: "loginctl lock-session" },
                        { key: "logout", label: "Logout", cmd: "command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'" },
                        { key: "reboot", label: "Reboot", cmd: "systemctl reboot" },
                        { key: "shutdown", label: "Shutdown", cmd: "systemctl poweroff" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        width: menuCol.width
                        height: 32
                        radius: 6
                        color: powerMenu.armedAction === modelData.key
                            ? Qt.rgba(dock.colRed.r, dock.colRed.g, dock.colRed.b, 0.2) : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: powerMenu.labelFor(modelData.key, modelData.label)
                            color: powerMenu.armedAction === modelData.key ? dock.colRed : dock.colFg
                            font.family: dock.fontFamily
                            font.pixelSize: 12
                        }
                        MouseArea {
                            anchors.fill: parent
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

        anchor.window: dock.anchorWindow
        anchor.rect.x: dock.anchorWindow ? dock.anchorWindow.width - implicitWidth - 12 : 0
        anchor.rect.y: dock.anchorWindow ? dock.anchorWindow.height : 0
        anchor.adjustment: PopupAdjustment.SlideX
        implicitWidth: 170
        implicitHeight: capCol.implicitHeight + 20
        color: "transparent"

        property real animIn: 0
        property bool closing: false
        visible: open || closing
        onOpenChanged: {
            if (captureMenu.open) {
                captureMenu.closing = false
                captureMenu.animIn = 1
            } else {
                captureMenu.animIn = 0
                captureMenu.closing = true
                captureCloseTimer.restart()
            }
        }
        Behavior on animIn { SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }
        Timer { id: captureCloseTimer; interval: 340; onTriggered: captureMenu.closing = false }

        Rectangle {
            anchors.fill: parent
            radius: 12
            color: Qt.rgba(dock.colBg.r, dock.colBg.g, dock.colBg.b, 0.97)
            border.color: dock.colBlue
            border.width: 2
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
                        { label: "Region", mode: "region" },
                        { label: "Window", mode: "window" },
                        { label: "Screen", mode: "output" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        width: capCol.width
                        height: 30
                        radius: 6
                        color: capMouse.containsMouse
                            ? Qt.rgba(dock.colFg.r, dock.colFg.g, dock.colFg.b, 0.08) : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: modelData.label
                            color: dock.colFg
                            font.family: dock.fontFamily
                            font.pixelSize: 11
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

    // ---- Self-contained icon button with hover feedback ----
    component DockIcon: Item {
        id: button

        property string glyph: ""
        property color glyphColor: "#cdd6f4"
        property int glyphSize: 15
        property color hoverColor: "#cdd6f4"
        property string fontFamily: ""
        property int idx: -1
        property int hoverIndex: -1
        signal activated()
        signal hoverChanged(int idx, bool hovered)

        implicitWidth: 26
        implicitHeight: 26

        readonly property bool hovered: mouseArea.containsMouse
        readonly property bool neighbor: idx >= 0 && hoverIndex >= 0 && Math.abs(idx - hoverIndex) === 1
        property real lift: (hovered || neighbor) ? -2 : 0
        scale: mouseArea.pressed ? 0.86 : hovered ? 1.24 : neighbor ? 1.08 : 1
        transform: Translate { y: button.lift }
        Behavior on scale { SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.005 } }
        Behavior on lift { SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.005 } }

        Rectangle {
            id: pill
            anchors.centerIn: parent
            width: 24
            height: 24
            radius: 8
            color: button.hoverColor
            opacity: button.hovered ? 0.16 : 0
            Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        }

        Text {
            anchors.centerIn: parent
            text: button.glyph
            color: button.glyphColor
            font.family: button.fontFamily
            font.pixelSize: button.glyphSize
        }

        MouseArea {
            id: mouseArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.activated()
            onContainsMouseChanged: button.hoverChanged(button.idx, containsMouse)
        }
    }
}
