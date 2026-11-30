//
// NotificationPanel.qml — real desktop notifications (replacing having no
// notification UI at all): a slide-out panel with the tracked history plus
// quick toggles (wifi/DND/clear-all — mic+bluetooth already live in Dock),
// and a separate top-right toast stack for new notifications as they land.
//

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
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

    property var anchorWindow: null
    property bool panelOpen: false
    property int unreadCount: 0
    property bool dnd: false

    function open() { root.panelOpen = true; root.unreadCount = 0 }
    function close() { root.panelOpen = false }
    function toggle() { root.panelOpen ? root.close() : root.open() }

    IpcHandler {
        target: "zeru.notifications"
        function open(): void { root.open() }
        function close(): void { root.close() }
        function toggle(): void { root.toggle() }
    }

    NotificationServer {
        id: server
        keepOnReload: true
        onNotification: function(notification) {
            notification.tracked = true
            root.unreadCount += 1
            if (!root.dnd) {
                const entry = { tid: notification.id + ":" + Date.now(), n: notification }
                root.toasts = root.toasts.concat([entry])
                const life = notification.expireTimeout > 0 ? notification.expireTimeout : 6000
                toastTimer.schedule(entry.tid, life)
            }
        }
    }

    property var toasts: []
    function dropToast(tid) {
        root.toasts = root.toasts.filter(function(t) { return t.tid !== tid })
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

    // ---------------- Panel ----------------
    PopupWindow {
        id: panel
        anchor.window: root.anchorWindow
        anchor.rect.x: root.anchorWindow ? root.anchorWindow.width + 12 : 0
        anchor.rect.y: 12
        implicitWidth: 320
        implicitHeight: Math.min(480, content.implicitHeight + 24)
        color: "transparent"
        visible: root.panelOpen

        Rectangle {
            anchors.fill: parent
            radius: 14
            color: Qt.rgba(0.1176, 0.1176, 0.1804, 0.97)
            border.color: root.colBlue
            border.width: 2

            ColumnLayout {
                id: content
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "Notifications"
                        color: root.colFg
                        font.family: root.fontFamily
                        font.bold: true
                        font.pixelSize: 13
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: "Clear all"
                        color: root.colMuted
                        font.family: root.fontFamily
                        font.pixelSize: 10
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.clearAll() }
                    }
                }

                // ---- Quick toggles ----
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        radius: 6
                        color: root.wifiOn ? Qt.rgba(root.colBlue.r, root.colBlue.g, root.colBlue.b, 0.18) : Qt.rgba(1, 1, 1, 0.06)
                        Text {
                            anchors.centerIn: parent
                            text: "WiFi " + (root.wifiOn ? "on" : "off")
                            color: root.wifiOn ? root.colBlue : root.colMuted
                            font.family: root.fontFamily
                            font.pixelSize: 11
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleWifi() }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        radius: 6
                        color: root.dnd ? Qt.rgba(root.colRed.r, root.colRed.g, root.colRed.b, 0.18) : Qt.rgba(1, 1, 1, 0.06)
                        Text {
                            anchors.centerIn: parent
                            text: "DND " + (root.dnd ? "on" : "off")
                            color: root.dnd ? root.colRed : root.colMuted
                            font.family: root.fontFamily
                            font.pixelSize: 11
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.dnd = !root.dnd }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: root.colMuted; opacity: 0.2 }

                Text {
                    visible: server.trackedNotifications.values.length === 0
                    text: "No notifications"
                    color: root.colMuted
                    font.family: root.fontFamily
                    font.pixelSize: 11
                }

                ListView {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(360, contentHeight)
                    clip: true
                    spacing: 6
                    model: server.trackedNotifications.values

                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width
                        implicitHeight: rowCol.implicitHeight + 16
                        radius: 8
                        color: Qt.rgba(1, 1, 1, 0.05)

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
                                    font.pixelSize: 10
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: "✕"
                                    color: root.colMuted
                                    font.pixelSize: 11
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
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                            Text {
                                visible: !!parent.parent.modelData.body
                                text: parent.parent.modelData.body || ""
                                color: root.colMuted
                                font.family: root.fontFamily
                                font.pixelSize: 10
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                        }
                    }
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
        implicitWidth: 300
        implicitHeight: toastCol.implicitHeight
        color: "transparent"
        exclusiveZone: 0
        mask: Region {}

        ColumnLayout {
            id: toastCol
            width: parent.width
            spacing: 8

            Repeater {
                model: root.toasts
                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: toastInner.implicitHeight + 16
                    radius: 10
                    color: Qt.rgba(0.1176, 0.1176, 0.1804, 0.95)
                    border.color: root.colBlue
                    border.width: 1

                    ColumnLayout {
                        id: toastInner
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 2
                        Text {
                            text: parent.parent.modelData.n.appName || "Notification"
                            color: root.colBlue
                            font.family: root.fontFamily
                            font.bold: true
                            font.pixelSize: 10
                        }
                        Text {
                            text: parent.parent.modelData.n.summary || ""
                            color: root.colFg
                            font.family: root.fontFamily
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.dropToast(parent.modelData.tid)
                    }
                }
            }
        }
    }
}
