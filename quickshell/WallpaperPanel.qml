//
// WallpaperPanel.qml — wallpaper/theme picker. Lists waywallen's library from
// its sqlite DB, shows each item's stored preview thumbnail, and switches the
// active wallpaper through waywallen's D-Bus ApplyById (which in turn drives
// the existing theme-watch → matugen pipeline).
//

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io

PopupWindow {
    id: wallpapers

    property color colBg
    property color colFg
    property color colBlue
    property color colRed
    property color colMuted: "#7f849c"
    property string fontFamily
    property real uiScale: 1

    property var anchorWindow: null
    property bool open: false

    readonly property string popoutKey: "wallpapers"
    property bool fastClose: false
    property bool grabReady: false
    property double grabActivatedAt: 0
    property int grabClearRetries: 0
    property bool grabSuppressed: false

    function handleGrabCleared() {
        const fresh = Date.now() - wallpapers.grabActivatedAt < 600
        if (fresh && wallpapers.grabClearRetries < 2) {
            wallpapers.grabClearRetries++
            wallpapers.grabReady = false
            grabRearmTimer.restart()
            return
        }
        if (fresh) {
            wallpapers.grabSuppressed = true
            return
        }
        wallpapers.close()
    }

    function state(): string {
        return "open=" + wallpapers.open + " visible=" + wallpapers.visible
            + " size=" + wallpapers.width + "x" + wallpapers.height
            + " grab=" + (wallpapers.open && wallpapers.grabReady && !wallpapers.grabSuppressed)
            + " suppressed=" + wallpapers.grabSuppressed
    }

    property real animIn: 0
    property bool closing: false
    Behavior on animIn { enabled: !wallpapers.fastClose; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }
    visible: open || closing
    function closeFast() {
        if (!wallpapers.open) return
        wallpapers.fastClose = true
        wallpapers.close()
    }

    onOpenChanged: {
        if (wallpapers.open) {
            fastCloseAnim.stop()
            wallpapers.fastClose = false
            wallpapers.grabReady = false
            wallpapers.grabClearRetries = 0
            wallpapers.grabSuppressed = false
            grabDelay.restart()
            wallpapers.closing = false
            wallpapers.animIn = 1
            if (wallpapers.anchorWindow) wallpapers.anchorWindow.requestPopout(wallpapers.popoutKey)
            wallpapers.refresh()
        } else {
            if (wallpapers.fastClose) {
                fastCloseAnim.stop()
                fastCloseAnim.from = wallpapers.animIn
                fastCloseAnim.restart()
            } else {
                wallpapers.animIn = 0
            }
            wallpapers.grabReady = false
            wallpapers.grabClearRetries = 0
            wallpapers.grabSuppressed = false
            grabDelay.stop()
            wallpapers.closing = true
            closeTimer.restart()
            if (wallpapers.anchorWindow) wallpapers.anchorWindow.releasePopout(wallpapers.popoutKey)
        }
    }
    Timer { id: closeTimer; interval: 340; onTriggered: wallpapers.closing = false }
    NumberAnimation {
        id: fastCloseAnim
        target: wallpapers
        property: "animIn"
        to: 0
        duration: 100
        easing.type: Easing.OutCubic
        onFinished: wallpapers.fastClose = false
    }
    Timer { id: grabDelay; interval: 160; onTriggered: wallpapers.grabReady = true }

    Connections {
        target: wallpapers.anchorWindow
        ignoreUnknownSignals: true
        function onActivePopoutChanged() {
            if (wallpapers.open && wallpapers.anchorWindow
                    && wallpapers.anchorWindow.activePopout !== wallpapers.popoutKey)
                wallpapers.closeFast()
        }
    }
    HyprlandFocusGrab {
        active: wallpapers.open && wallpapers.grabReady && !wallpapers.grabSuppressed
        windows: wallpapers.anchorWindow ? [wallpapers, wallpapers.anchorWindow] : [wallpapers]
        onActiveChanged: if (active) wallpapers.grabActivatedAt = Date.now()
        onCleared: wallpapers.handleGrabCleared()
    }
    Timer { id: grabRearmTimer; interval: 200; onTriggered: wallpapers.grabReady = true }

    function toggle() { wallpapers.open = !wallpapers.open }
    function close() { wallpapers.open = false }

    IpcHandler {
        target: "zeru.wallpaper"
        function open(): void { wallpapers.open = true }
        function close(): void { wallpapers.close() }
        function toggle(): void { wallpapers.toggle() }
        function state(): string { return wallpapers.state() }
    }

    anchor.window: anchorWindow
    anchor.rect.x: anchorWindow ? anchorWindow.width - implicitWidth - 12 : 0
    anchor.rect.y: anchorWindow ? anchorWindow.height + 6 : 0
    anchor.adjustment: PopupAdjustment.SlideX
    implicitWidth: Math.round(520 * uiScale)
    implicitHeight: col.implicitHeight + 28
    color: "transparent"

    property var items: []
    property string currentId: ""
    property string filter: "all"
    readonly property var shownItems: {
        if (filter === "all") return items
        return items.filter(function(it) { return (it.type || "") === filter })
    }

    function refresh() {
        listProc.running = true
        currentProc.running = true
    }

    function applyWallpaper(id) {
        wallpapers.currentId = id
        applyProc.command = ["busctl", "--user", "call",
            "org.waywallen.waywallen.Daemon", "/org/waywallen/waywallen/Daemon",
            "org.waywallen.waywallen.Daemon1", "ApplyById", "s", id]
        applyProc.running = true
    }

    Process {
        id: listProc
        command: ["sqlite3", "-readonly", "-separator", "\t",
            Quickshell.env("HOME") + "/.local/share/waywallen/waywallen-v2.db",
            "SELECT item.id, item.display_name, item.type, library.path || '/' || item.preview_path " +
            "FROM item JOIN library ON item.library_id = library.id " +
            "WHERE item.preview_path IS NOT NULL AND item.preview_path != '' " +
            "ORDER BY item.display_name COLLATE NOCASE;"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const out = []
                for (const line of this.text.trim().split("\n")) {
                    const p = line.split("\t")
                    if (p.length < 4) continue
                    out.push({ id: p[0], name: p[1], type: p[2], thumb: p[3] })
                }
                wallpapers.items = out
            }
        }
    }
    Process {
        id: currentProc
        command: ["busctl", "--user", "get-property",
            "org.waywallen.waywallen.Daemon", "/org/waywallen/waywallen/Daemon",
            "org.waywallen.waywallen.Daemon1", "CurrentWallpaperId"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const m = this.text.match(/"(\d+)"/)
                wallpapers.currentId = m ? m[1] : ""
            }
        }
    }
    Process { id: applyProc }

    Component.onCompleted: if (wallpapers.open) wallpapers.refresh()

    Rectangle {
        anchors.fill: parent
        radius: 14
        color: Qt.rgba(wallpapers.colBg.r, wallpapers.colBg.g, wallpapers.colBg.b, 1.0)
        border.color: Qt.rgba(wallpapers.colBlue.r, wallpapers.colBlue.g, wallpapers.colBlue.b, 0.55)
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
        opacity: Math.min(1, Math.max(0, wallpapers.animIn))
        scale: 0.88 + 0.12 * wallpapers.animIn
        transformOrigin: Item.TopRight
        transform: Translate { y: (1 - wallpapers.animIn) * -14 }

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: 14
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Wallpapers"
                    color: wallpapers.colFg
                    font.family: wallpapers.fontFamily
                    font.bold: true
                    font.pixelSize: Math.round(13 * uiScale)
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: wallpapers.shownItems.length + " items"
                    color: wallpapers.colMuted
                    font.family: wallpapers.fontFamily
                    font.pixelSize: Math.round(9 * uiScale)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: [
                        { key: "all", label: "All" },
                        { key: "static", label: "Static" },
                        { key: "video", label: "Video" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool active: wallpapers.filter === modelData.key
                        implicitWidth: filterLabel.implicitWidth + 16
                        implicitHeight: 22
                        radius: 6
                        color: active
                            ? Qt.rgba(wallpapers.colBlue.r, wallpapers.colBlue.g, wallpapers.colBlue.b, 0.18)
                            : Qt.rgba(1, 1, 1, 0.06)
                        Behavior on color { ColorAnimation { duration: 140 } }
                        Text {
                            id: filterLabel
                            anchors.centerIn: parent
                            text: modelData.label
                            color: parent.active ? wallpapers.colBlue : wallpapers.colMuted
                            font.family: wallpapers.fontFamily
                            font.pixelSize: Math.round(9 * uiScale)
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: wallpapers.filter = modelData.key
                        }
                    }
                }
                Item { Layout.fillWidth: true }
            }

            GridView {
                id: grid
                Layout.fillWidth: true
                Layout.preferredHeight: Math.round(328 * uiScale)
                cellWidth: width / 4
                cellHeight: Math.round(82 * uiScale)
                clip: true
                model: wallpapers.shownItems

                delegate: Item {
                    id: cell
                    required property var modelData
                    width: grid.cellWidth
                    height: grid.cellHeight

                    property real entranceOpacity: 0
                    property real entranceScale: 0.86
                    property real popScale: 1

                    // Staggered entrance (16 ms per cell, capped at 16 cells).
                    SequentialAnimation {
                        id: enterAnim
                        PropertyAction { target: cell; property: "entranceOpacity"; value: 0 }
                        PropertyAction { target: cell; property: "entranceScale"; value: 0.86 }
                        PauseAnimation { duration: Math.min(cell.index, 15) * 16 }
                        ParallelAnimation {
                            NumberAnimation { target: cell; property: "entranceOpacity"; from: 0; to: 1; duration: 200; easing.type: Easing.OutCubic }
                            NumberAnimation { target: cell; property: "entranceScale"; from: 0.86; to: 1.0; duration: 260; easing.type: Easing.OutBack; easing.overshoot: 1.3 }
                        }
                    }
                    // Brief pop when the wallpaper is applied.
                    SequentialAnimation {
                        id: popAnim
                        NumberAnimation { target: cell; property: "popScale"; to: 1.05; duration: 90; easing.type: Easing.OutCubic }
                        NumberAnimation { target: cell; property: "popScale"; to: 1.0; duration: 180; easing.type: Easing.OutCubic }
                    }
                    Component.onCompleted: enterAnim.restart()
                    Connections {
                        target: wallpapers
                        function onOpenChanged() { if (wallpapers.open) enterAnim.restart() }
                    }

                    Rectangle {
                        id: card
                        anchors.fill: parent
                        anchors.margins: 3
                        radius: 6
                        color: Qt.rgba(1, 1, 1, 0.06)
                        clip: true
                        opacity: cell.entranceOpacity
                        scale: cell.entranceScale * cell.popScale

                        Image {
                            id: thumb
                            anchors.fill: parent
                            source: "file://" + modelData.thumb
                            sourceSize.width: 240
                            asynchronous: true
                            cache: true
                            fillMode: Image.PreserveAspectCrop
                            scale: cellMouse.containsMouse ? 1.07 : 1
                            Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        }

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: Math.round(15 * uiScale)
                            color: Qt.rgba(0.05, 0.05, 0.08, 0.82)
                        }
                        Text {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: 4
                            anchors.rightMargin: 4
                            text: modelData.name
                            color: "#e6e2ea"
                            font.family: wallpapers.fontFamily
                            font.pixelSize: Math.round(8 * uiScale)
                            elide: Text.ElideRight
                            height: Math.round(15 * uiScale)
                            verticalAlignment: Text.AlignVCenter
                        }

                        Rectangle {
                            visible: (modelData.type || "") === "video"
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.margins: 4
                            implicitWidth: videoLabel.implicitWidth + 8
                            implicitHeight: 14
                            radius: 4
                            color: Qt.rgba(0.05, 0.05, 0.08, 0.72)
                            Text {
                                id: videoLabel
                                anchors.centerIn: parent
                                text: "VIDEO"
                                color: "#e6e2ea"
                                font.family: wallpapers.fontFamily
                                font.pixelSize: Math.round(7 * uiScale)
                                font.bold: true
                            }
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: 6
                            color: "transparent"
                            border.width: 2
                            border.color: wallpapers.colBlue
                            visible: modelData.id === wallpapers.currentId
                        }
                    }

                    MouseArea {
                        id: cellMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            popAnim.restart()
                            wallpapers.applyWallpaper(modelData.id)
                        }
                    }
                }
            }
        }

        // Slim scrollbar for the wallpaper grid.
        Rectangle {
            visible: grid.contentHeight > grid.height
            x: col.x + grid.x + grid.width - 4
            width: 3
            height: Math.max(20, grid.height * grid.height / Math.max(1, grid.contentHeight))
            y: col.y + grid.y
                + (grid.contentY / Math.max(1, grid.contentHeight - grid.height))
                * (grid.height - height)
            radius: 1.5
            color: Qt.rgba(wallpapers.colFg.r, wallpapers.colFg.g, wallpapers.colFg.b, 0.22)
        }
    }
}
