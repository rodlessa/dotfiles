//
// WindowInspector.qml — info card for the currently focused window, in the
// style of Caelestia's click-to-inspect overlay. Quickshell can't grab
// arbitrary desktop clicks without stealing input from every other window,
// so this inspects Hyprland.activeToplevel instead of an arbitrary pick —
// toggle it (dock icon or a keybind) while the window you care about is
// focused.
//

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io

PopupWindow {
    id: inspector

    property color colBg
    property color colFg
    property color colBlue
    property color colRed
    property color colMuted: "#7f849c"
    property string fontFamily

    property var anchorWindow: null
    property bool open: false
    visible: open

    anchor.window: anchorWindow
    anchor.rect.x: anchorWindow ? anchorWindow.width + 12 : 0
    anchor.rect.y: 12
    implicitWidth: 300
    implicitHeight: col.implicitHeight + 24
    color: "transparent"

    function toggle() { inspector.open = !inspector.open }
    function close() { inspector.open = false }

    IpcHandler {
        target: "zeru.inspector"
        function open(): void { inspector.open = true }
        function close(): void { inspector.close() }
        function toggle(): void { inspector.toggle() }
    }

    readonly property var tl: Hyprland.activeToplevel
    readonly property var info: tl ? (tl.lastIpcObject || ({})) : ({})
    readonly property var pos: info.at || [0, 0]
    readonly property var size: info.size || [0, 0]

    property string armedAction: ""
    Timer { id: armTimer; interval: 3000; onTriggered: inspector.armedAction = "" }

    Process { id: killProc }

    function runArmed(key, fn) {
        if (inspector.armedAction !== key) {
            inspector.armedAction = key
            armTimer.restart()
            return
        }
        armTimer.stop()
        inspector.armedAction = ""
        fn()
    }

    Rectangle {
        anchors.fill: parent
        radius: 12
        color: Qt.rgba(0.1176, 0.1176, 0.1804, 0.97)
        border.color: inspector.colBlue
        border.width: 2

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: 14
            spacing: 8

            Text {
                text: inspector.tl ? (inspector.tl.title || "(untitled)") : "No focused window"
                color: inspector.colFg
                font.family: inspector.fontFamily
                font.bold: true
                font.pixelSize: 13
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            GridLayout {
                visible: !!inspector.tl
                columns: 1
                columnSpacing: 10
                rowSpacing: 3
                Layout.fillWidth: true

                Repeater {
                    model: inspector.tl ? [
                        ["Address", inspector.tl.address || ""],
                        ["Class", inspector.info.class || ""],
                        ["Position", inspector.pos[0] + ", " + inspector.pos[1]],
                        ["Size", inspector.size[0] + " x " + inspector.size[1]],
                        ["Workspace", inspector.tl.workspace ? (inspector.tl.workspace.name || "") : ""],
                        ["Monitor", inspector.tl.monitor ? (inspector.tl.monitor.name || "") : ""],
                        ["Process id", String(inspector.info.pid || "")],
                        ["Floating", inspector.info.floating ? "yes" : "no"],
                        ["Xwayland", inspector.info.xwayland ? "yes" : "no"],
                        ["Pinned", inspector.info.pinned ? "yes" : "no"]
                    ] : []
                    delegate: Row {
                        required property var modelData
                        Text {
                            text: modelData[0]
                            color: inspector.colMuted
                            font.family: inspector.fontFamily
                            font.pixelSize: 11
                            width: 76
                        }
                        Text {
                            text: modelData[1]
                            color: inspector.colFg
                            font.family: inspector.fontFamily
                            font.pixelSize: 11
                            elide: Text.ElideRight
                            width: 110
                        }
                    }
                }
            }

            RowLayout {
                visible: !!inspector.tl
                Layout.topMargin: 6
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    radius: 6
                    color: Qt.rgba(inspector.colBlue.r, inspector.colBlue.g, inspector.colBlue.b, 0.15)
                    Text {
                        anchors.centerIn: parent
                        text: inspector.info.floating ? "Tile" : "Float"
                        color: inspector.colBlue
                        font.family: inspector.fontFamily
                        font.pixelSize: 11
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Hyprland.dispatch("hl.dsp.window.float({ action = \"toggle\" })")
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    radius: 6
                    color: inspector.armedAction === "kill"
                        ? Qt.rgba(inspector.colRed.r, inspector.colRed.g, inspector.colRed.b, 0.3)
                        : Qt.rgba(inspector.colRed.r, inspector.colRed.g, inspector.colRed.b, 0.15)
                    Text {
                        anchors.centerIn: parent
                        text: inspector.armedAction === "kill" ? "Confirm?" : "Kill"
                        color: inspector.colRed
                        font.family: inspector.fontFamily
                        font.pixelSize: 11
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: inspector.runArmed("kill", function() {
                            if (inspector.info.pid) {
                                killProc.command = ["kill", "-9", String(inspector.info.pid)]
                                killProc.running = true
                            }
                        })
                    }
                }
            }

            RowLayout {
                visible: !!inspector.tl
                spacing: 4
                Text {
                    text: "Move to:"
                    color: inspector.colMuted
                    font.family: inspector.fontFamily
                    font.pixelSize: 10
                }
                Repeater {
                    model: 9
                    delegate: Rectangle {
                        required property int index
                        Layout.preferredWidth: 20
                        Layout.preferredHeight: 20
                        radius: 4
                        color: "transparent"
                        border.color: inspector.colMuted
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: index + 1
                            color: inspector.colFg
                            font.pixelSize: 10
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + (index + 1) + "\" })")
                        }
                    }
                }
            }
        }
    }
}
