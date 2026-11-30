//
// Dock.qml — floating vertical icon strip on the screen's left edge.
// Caelestia-shell-inspired: dashboard/notifications/inspector triggers up
// top, mic/bluetooth/power toggles at the bottom. Workspaces stay in the
// top bar only, so they aren't shown twice.
//

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import Quickshell.Io

PanelWindow {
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

    readonly property int notifCount: notifications ? notifications.unreadCount : 0

    screen: Quickshell.screens.find(s => s.name === "DP-3") ?? Quickshell.screens[0]

    anchors {
        left: true
        top: true
        bottom: true
    }
    margins {
        left: 8
        top: 8
        bottom: 8
    }
    implicitWidth: 48
    color: "transparent"
    exclusiveZone: implicitWidth

    Rectangle {
        anchors.fill: parent
        radius: 15
        color: Qt.rgba(0.1176, 0.1176, 0.1804, 0.9)
        border.color: dock.colBlue
        border.width: 2

        ColumnLayout {
            anchors.fill: parent
            anchors.topMargin: 12
            anchors.bottomMargin: 12
            spacing: 16

            // ---- Dashboard trigger ----
            Item {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 28
                implicitHeight: 28
                Text {
                    anchors.centerIn: parent
                    text: "⊞" // ⊞
                    color: dock.colFg
                    font.family: dock.fontFamily
                    font.pixelSize: 17
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: dock.dashboard && dock.dashboard.toggle()
                }
            }

            // ---- Notifications trigger (with unread badge) ----
            Item {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 28
                implicitHeight: 28
                Text {
                    anchors.centerIn: parent
                    text: "🔔" // 🔔
                    color: dock.colFg
                    font.family: dock.fontFamily
                    font.pixelSize: 14
                }
                Rectangle {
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
                        font.pixelSize: 8
                        font.bold: true
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: dock.notifications && dock.notifications.toggle()
                }
            }

            // ---- Window inspector trigger ----
            Item {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 28
                implicitHeight: 28
                Text {
                    anchors.centerIn: parent
                    text: "🔍" // 🔍
                    color: dock.colFg
                    font.family: dock.fontFamily
                    font.pixelSize: 14
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: dock.inspector && dock.inspector.toggle()
                }
            }

            Item { Layout.fillHeight: true } // spacer

            // ---- Mic mute toggle ----
            Item {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 28
                implicitHeight: 28
                readonly property var src: Pipewire.defaultAudioSource
                readonly property bool muted: src && src.audio ? src.audio.muted : false
                Text {
                    anchors.centerIn: parent
                    text: parent.muted ? "🔇" : "🎤" // 🔇 / 🎤
                    color: parent.muted ? dock.colRed : dock.colFg
                    font.family: dock.fontFamily
                    font.pixelSize: 13
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const src = Pipewire.defaultAudioSource
                        if (src && src.audio) src.audio.muted = !src.audio.muted
                    }
                }
            }

            // ---- Bluetooth toggle ----
            Item {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 28
                implicitHeight: 28
                readonly property var adapter: Bluetooth.defaultAdapter
                readonly property bool on: adapter ? adapter.enabled : false
                Text {
                    anchors.centerIn: parent
                    text: "󰂯"
                    color: parent.on ? dock.colBlue : dock.colMuted
                    font.family: dock.fontFamily
                    font.pixelSize: 15
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const a = Bluetooth.defaultAdapter
                        if (a) a.enabled = !a.enabled
                    }
                }
            }

            // ---- Power button -> power menu popup ----
            Item {
                id: powerBtn
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 28
                implicitHeight: 28
                Text {
                    anchors.centerIn: parent
                    text: "⏻"
                    color: dock.colRed
                    font.family: dock.fontFamily
                    font.pixelSize: 17
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: powerMenu.open = !powerMenu.open
                }
            }
        }
    }

    // ---------------- Power menu ----------------
    PopupWindow {
        id: powerMenu
        property bool open: false
        property string armedAction: ""

        anchor.window: dock
        anchor.rect.x: dock.width
        anchor.rect.y: dock.height - implicitHeight - 12
        implicitWidth: 190
        implicitHeight: menuCol.implicitHeight + 20
        color: "transparent"
        visible: open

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
            color: Qt.rgba(0.1176, 0.1176, 0.1804, 0.97)
            border.color: dock.colBlue
            border.width: 2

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
}
