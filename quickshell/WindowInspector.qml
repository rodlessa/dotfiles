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
    property color colGreen
    property color colMuted: "#7f849c"
    property string fontFamily
    property real uiScale: 1

    property var anchorWindow: null
    property bool open: false

    // Shared popup coordinator (bar.activePopout) + fast swap-close.
    readonly property string popoutKey: "inspector"
    property bool fastClose: false
    property bool grabReady: false
    property double grabActivatedAt: 0
    property int grabClearRetries: 0
    property bool grabSuppressed: false

    function handleGrabCleared() {
        const fresh = Date.now() - inspector.grabActivatedAt < 600
        if (fresh && inspector.grabClearRetries < 2) {
            inspector.grabClearRetries++
            inspector.grabReady = false
            grabRearmTimer.restart()
            return
        }
        if (fresh) {
            inspector.grabSuppressed = true
            return
        }
        inspector.close()
    }

    function state(): string {
        return "open=" + inspector.open + " visible=" + inspector.visible
            + " size=" + inspector.width + "x" + inspector.height
            + " grab=" + (inspector.open && inspector.grabReady && !inspector.grabSuppressed)
            + " suppressed=" + inspector.grabSuppressed
    }

    // Open/close animation; keep the window alive during fade-out.
    property real animIn: 0
    property bool closing: false
    Behavior on animIn { enabled: !inspector.fastClose; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }
    visible: open || closing
    function closeFast() {
        if (!inspector.open) return
        inspector.fastClose = true
        inspector.close()
    }

    onOpenChanged: {
        if (inspector.open) {
            fastCloseAnim.stop()
            inspector.fastClose = false
            inspector.grabReady = false
            inspector.grabClearRetries = 0
            inspector.grabSuppressed = false
            grabDelay.restart()
            inspector.closing = false
            inspector.animIn = 1
            if (inspector.anchorWindow) inspector.anchorWindow.requestPopout(inspector.popoutKey)
        } else {
            if (inspector.fastClose) {
                fastCloseAnim.stop()
                fastCloseAnim.from = inspector.animIn
                fastCloseAnim.restart()
            } else {
                inspector.animIn = 0
            }
            inspector.grabReady = false
            inspector.grabClearRetries = 0
            inspector.grabSuppressed = false
            grabDelay.stop()
            inspector.closing = true
            closeTimer.restart()
            if (inspector.anchorWindow) inspector.anchorWindow.releasePopout(inspector.popoutKey)
        }
    }
    Timer { id: closeTimer; interval: 340; onTriggered: inspector.closing = false }
    NumberAnimation {
        id: fastCloseAnim
        target: inspector
        property: "animIn"
        to: 0
        duration: 100
        easing.type: Easing.OutCubic
        onFinished: inspector.fastClose = false
    }
    Timer { id: grabDelay; interval: 160; onTriggered: inspector.grabReady = true }

    Connections {
        target: inspector.anchorWindow
        ignoreUnknownSignals: true
        function onActivePopoutChanged() {
            if (inspector.open && inspector.anchorWindow
                    && inspector.anchorWindow.activePopout !== inspector.popoutKey)
                inspector.closeFast()
        }
    }
    HyprlandFocusGrab {
        active: inspector.open && inspector.grabReady && !inspector.grabSuppressed
        windows: inspector.anchorWindow ? [inspector, inspector.anchorWindow] : [inspector]
        onActiveChanged: if (active) inspector.grabActivatedAt = Date.now()
        onCleared: inspector.handleGrabCleared()
    }
    Timer { id: grabRearmTimer; interval: 200; onTriggered: inspector.grabReady = true }

    // Anchored to the bar: below it, right-aligned with the bar.
    anchor.window: anchorWindow
    anchor.rect.x: anchorWindow ? anchorWindow.width - implicitWidth - 12 : 0
    anchor.rect.y: anchorWindow ? anchorWindow.height + 6 : 0
    anchor.adjustment: PopupAdjustment.SlideX
    implicitWidth: Math.round(300 * uiScale)
    implicitHeight: col.implicitHeight + 28
    color: "transparent"

    function toggle() { inspector.open = !inspector.open }
    function close() { inspector.open = false }

    IpcHandler {
        target: "zeru.inspector"
        function open(): void { inspector.open = true }
        function close(): void { inspector.close() }
        function toggle(): void { inspector.toggle() }
        function state(): string { return inspector.state() }
    }

    readonly property var tl: Hyprland.activeToplevel
    readonly property var info: tl ? (tl.lastIpcObject || ({})) : ({})
    readonly property var pos: info.at || [0, 0]
    readonly property var size: info.size || [0, 0]

    property string armedAction: ""
    Timer { id: armTimer; interval: 3000; onTriggered: inspector.armedAction = "" }

    Process { id: killProc }

    // Click-to-copy feedback (Address / Class / Process id).
    property string copiedKey: ""
    Timer { id: copiedTimer; interval: 1200; onTriggered: inspector.copiedKey = "" }
    Process {
        id: clipboardProc
        property string text: ""
        command: ["sh", "-c", "printf '%s' \"$1\" | wl-copy", "sh", text]
    }
    function copyRow(label, value) {
        if (!value) return
        inspector.copiedKey = label
        clipboardProc.text = value
        clipboardProc.running = true
        copiedTimer.restart()
    }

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
        radius: 14
        color: Qt.rgba(inspector.colBg.r, inspector.colBg.g, inspector.colBg.b, 1.0)
        border.color: Qt.rgba(inspector.colBlue.r, inspector.colBlue.g, inspector.colBlue.b, 0.55)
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
        opacity: Math.min(1, Math.max(0, inspector.animIn))
        scale: 0.88 + 0.12 * inspector.animIn
        transformOrigin: Item.TopRight
        transform: Translate { y: (1 - inspector.animIn) * -14 }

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
                font.pixelSize: Math.round(13 * uiScale)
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
                        ["Address", inspector.tl.address || "", "copy"],
                        ["Class", inspector.info.class || "", "copy"],
                        ["Position", inspector.pos[0] + ", " + inspector.pos[1], ""],
                        ["Size", inspector.size[0] + " x " + inspector.size[1], ""],
                        ["Workspace", inspector.tl.workspace ? (inspector.tl.workspace.name || "") : "", ""],
                        ["Monitor", inspector.tl.monitor ? (inspector.tl.monitor.name || "") : "", ""],
                        ["Process id", String(inspector.info.pid || ""), "copy"],
                        ["Floating", inspector.info.floating ? "yes" : "no", "pill"],
                        ["Xwayland", inspector.info.xwayland ? "yes" : "no", "pill"],
                        ["Pinned", inspector.info.pinned ? "yes" : "no", "pill"]
                    ] : []
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 10

                        Text {
                            text: modelData[0]
                            color: inspector.colMuted
                            font.family: inspector.fontFamily
                            font.pixelSize: Math.round(11 * uiScale)
                            Layout.preferredWidth: Math.round(76 * uiScale)
                        }

                        Text {
                            visible: modelData[2] !== "pill"
                            opacity: modelData[2] === "copy" ? (rowHover.hovered ? 1 : 0.92) : 1
                            Layout.fillWidth: true
                            text: inspector.copiedKey === modelData[0] ? "Copied" : modelData[1]
                            color: inspector.copiedKey === modelData[0] ? inspector.colGreen : inspector.colFg
                            font.family: inspector.fontFamily
                            font.pixelSize: Math.round(11 * uiScale)
                            elide: Text.ElideRight
                            Behavior on color { ColorAnimation { duration: 140 } }

                            HoverHandler { id: rowHover; enabled: modelData[2] === "copy" }
                            MouseArea {
                                anchors.fill: parent
                                anchors.rightMargin: -4
                                enabled: modelData[2] === "copy"
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: inspector.copyRow(modelData[0], modelData[1])
                            }
                        }

                        Rectangle {
                            visible: modelData[2] === "pill"
                            implicitWidth: pillText.implicitWidth + 12
                            implicitHeight: 15
                            radius: 7.5
                            Layout.alignment: Qt.AlignLeft
                            color: modelData[1] === "yes"
                                ? Qt.rgba(inspector.colBlue.r, inspector.colBlue.g, inspector.colBlue.b, 0.18)
                                : Qt.rgba(1, 1, 1, 0.06)
                            Text {
                                id: pillText
                                anchors.centerIn: parent
                                text: modelData[1]
                                color: modelData[1] === "yes" ? inspector.colBlue : inspector.colMuted
                                font.family: inspector.fontFamily
                                font.pixelSize: Math.round(9 * uiScale)
                            }
                        }

                    }
                }
            }

            RowLayout {
                visible: !!inspector.tl
                Layout.topMargin: 6
                spacing: 8

                Rectangle {
                    id: floatBtn
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.round(28 * uiScale)
                    radius: 6
                    color: Qt.rgba(inspector.colBlue.r, inspector.colBlue.g, inspector.colBlue.b, 0.15)
                    clip: true
                    scale: floatArea.pressed ? 0.94 : 1
                    Behavior on scale { SpringAnimation { spring: 6; damping: 0.45; epsilon: 0.005 } }

                    Rectangle {
                        id: floatRipple
                        anchors.centerIn: parent
                        width: 4
                        height: 4
                        radius: width / 2
                        opacity: 0
                        color: Qt.rgba(inspector.colBlue.r, inspector.colBlue.g, inspector.colBlue.b, 0.30)
                    }
                    ParallelAnimation {
                        id: floatRippleAnim
                        NumberAnimation { target: floatRipple; property: "width"; from: 4; to: floatBtn.width * 1.1; duration: 280; easing.type: Easing.OutCubic }
                        NumberAnimation { target: floatRipple; property: "height"; from: 4; to: floatBtn.width * 1.1; duration: 280; easing.type: Easing.OutCubic }
                        NumberAnimation { target: floatRipple; property: "opacity"; from: 0.30; to: 0; duration: 300; easing.type: Easing.OutCubic }
                    }

                    Text {
                        anchors.centerIn: parent
                        text: inspector.info.floating ? "Tile" : "Float"
                        color: inspector.colBlue
                        font.family: inspector.fontFamily
                        font.pixelSize: Math.round(11 * uiScale)
                    }
                    MouseArea {
                        id: floatArea
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onPressed: {
                            floatRipple.width = 4
                            floatRipple.height = 4
                            floatRipple.opacity = 0.30
                            floatRippleAnim.restart()
                        }
                        onClicked: Hyprland.dispatch("hl.dsp.window.float({ action = \"toggle\" })")
                    }
                }

                Rectangle {
                    id: killBtn
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.round(28 * uiScale)
                    radius: 6
                    color: inspector.armedAction === "kill"
                        ? Qt.rgba(inspector.colRed.r, inspector.colRed.g, inspector.colRed.b, 0.3)
                        : Qt.rgba(inspector.colRed.r, inspector.colRed.g, inspector.colRed.b, 0.15)
                    Behavior on color { ColorAnimation { duration: 140 } }
                    clip: true
                    scale: killArea.pressed ? 0.94 : 1
                    Behavior on scale { SpringAnimation { spring: 6; damping: 0.45; epsilon: 0.005 } }

                    property real wiggle: 0
                    transform: Translate { x: killBtn.wiggle }
                    SequentialAnimation {
                        id: wiggleAnim
                        NumberAnimation { target: killBtn; property: "wiggle"; to: -3; duration: 60; easing.type: Easing.OutCubic }
                        NumberAnimation { target: killBtn; property: "wiggle"; to: 3; duration: 60; easing.type: Easing.InOutQuad }
                        NumberAnimation { target: killBtn; property: "wiggle"; to: 0; duration: 80; easing.type: Easing.OutCubic }
                    }
                    Connections {
                        target: inspector
                        function onArmedActionChanged() {
                            if (inspector.armedAction === "kill") wiggleAnim.restart()
                        }
                    }

                    Rectangle {
                        id: killRipple
                        anchors.centerIn: parent
                        width: 4
                        height: 4
                        radius: width / 2
                        opacity: 0
                        color: Qt.rgba(inspector.colRed.r, inspector.colRed.g, inspector.colRed.b, 0.30)
                    }
                    ParallelAnimation {
                        id: killRippleAnim
                        NumberAnimation { target: killRipple; property: "width"; from: 4; to: killBtn.width * 1.1; duration: 280; easing.type: Easing.OutCubic }
                        NumberAnimation { target: killRipple; property: "height"; from: 4; to: killBtn.width * 1.1; duration: 280; easing.type: Easing.OutCubic }
                        NumberAnimation { target: killRipple; property: "opacity"; from: 0.30; to: 0; duration: 300; easing.type: Easing.OutCubic }
                    }

                    Text {
                        anchors.centerIn: parent
                        text: inspector.armedAction === "kill" ? "Confirm?" : "Kill"
                        color: inspector.colRed
                        font.family: inspector.fontFamily
                        font.pixelSize: Math.round(11 * uiScale)
                    }
                    MouseArea {
                        id: killArea
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onPressed: {
                            killRipple.width = 4
                            killRipple.height = 4
                            killRipple.opacity = 0.30
                            killRippleAnim.restart()
                        }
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
                    font.pixelSize: Math.round(10 * uiScale)
                }
                Repeater {
                    model: 9
                    delegate: Rectangle {
                        id: chip
                        required property int index
                        readonly property bool current: inspector.tl && inspector.tl.workspace
                            && inspector.tl.workspace.id === (index + 1)
                        Layout.preferredWidth: Math.round(20 * uiScale)
                        Layout.preferredHeight: Math.round(20 * uiScale)
                        radius: 4
                        color: chip.current
                            ? Qt.rgba(inspector.colBlue.r, inspector.colBlue.g, inspector.colBlue.b, 0.22)
                            : chipMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
                        border.color: chip.current ? inspector.colBlue : Qt.rgba(1, 1, 1, 0.06)
                        border.width: 1
                        scale: chipMouse.containsMouse ? 1.12 : 1
                        Behavior on scale { SpringAnimation { spring: 6; damping: 0.45; epsilon: 0.005 } }
                        Behavior on color { ColorAnimation { duration: 140 } }
                        Behavior on border.color { ColorAnimation { duration: 140 } }
                        Text {
                            anchors.centerIn: parent
                            text: index + 1
                            color: chip.current ? inspector.colBlue : inspector.colFg
                            font.family: inspector.fontFamily
                            font.pixelSize: Math.round(10 * uiScale)
                            Behavior on color { ColorAnimation { duration: 140 } }
                        }
                        MouseArea {
                            id: chipMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + (index + 1) + "\" })")
                        }
                    }
                }
            }
        }
    }
}
