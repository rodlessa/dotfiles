//
// Dashboard.qml — tabbed popup (Dashboard / Media / Performance), anchored
// off the dock. Caelestia's shell also has a Weather tab; skipped here
// since there's no weather data source wired into this config yet.
//

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Services.Mpris

PopupWindow {
    id: dash

    property color colBg
    property color colFg
    property color colBlue
    property color colGreen
    property color colRed
    property color colMuted: "#7f849c"
    property string fontFamily

    property real cpuUsage: 0
    property real memUsage: 0
    property real tempC: 0
    property string sysHostname: ""
    property string sysDistro: ""
    property string sysKernel: ""

    property var anchorWindow: null
    property bool open: false
    visible: open

    function toggle() { dash.open = !dash.open }
    function close() { dash.open = false }

    IpcHandler {
        target: "zeru.dashboard"
        function open(): void { dash.open = true }
        function close(): void { dash.close() }
        function toggle(): void { dash.toggle() }
    }

    anchor.window: anchorWindow
    anchor.rect.x: anchorWindow ? anchorWindow.width + 12 : 0
    anchor.rect.y: 12
    implicitWidth: 340
    implicitHeight: col.implicitHeight + 24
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
        color: Qt.rgba(0.1176, 0.1176, 0.1804, 0.97)
        border.color: dash.colBlue
        border.width: 2

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            // ---- Tab bar ----
            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                Repeater {
                    model: dash.tabNames
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: 6
                        color: dash.tabIndex === index
                            ? Qt.rgba(dash.colBlue.r, dash.colBlue.g, dash.colBlue.b, 0.2) : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: parent.modelData
                            color: dash.tabIndex === parent.index ? dash.colBlue : dash.colFg
                            font.family: dash.fontFamily
                            font.pixelSize: 11
                            font.bold: dash.tabIndex === parent.index
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: dash.tabIndex = parent.index
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: dash.colMuted; opacity: 0.3 }

            // ---------------- Dashboard tab ----------------
            ColumnLayout {
                visible: dash.tabIndex === 0
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: "Uptime: " + (dash.uptimeText || "…")
                    color: dash.colFg
                    font.family: dash.fontFamily
                    font.pixelSize: 12
                }
                Text {
                    text: dash.sysHostname
                    color: dash.colMuted
                    font.family: dash.fontFamily
                    font.pixelSize: 11
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: dash.colMuted; opacity: 0.2 }

                Text {
                    visible: !!dash.player
                    text: dash.player ? ("♫ " + (dash.player.trackTitle || "Unknown") + " — " + (dash.player.trackArtist || "")) : ""
                    color: dash.colGreen
                    font.family: dash.fontFamily
                    font.pixelSize: 11
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                Text {
                    visible: !dash.player
                    text: "Nothing playing"
                    color: dash.colMuted
                    font.family: dash.fontFamily
                    font.pixelSize: 11
                }
            }

            // ---------------- Media tab ----------------
            ColumnLayout {
                visible: dash.tabIndex === 1
                Layout.fillWidth: true
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        Layout.preferredWidth: 64
                        Layout.preferredHeight: 64
                        radius: 8
                        color: Qt.rgba(1, 1, 1, 0.08)
                        clip: true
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
                            font.pixelSize: 22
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
                            font.pixelSize: 12
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        Text {
                            text: dash.player ? (dash.player.trackArtist || "") : ""
                            color: dash.colMuted
                            font.family: dash.fontFamily
                            font.pixelSize: 11
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                }

                // Scrub bar
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 10
                    visible: !!dash.player

                    Rectangle {
                        id: track
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        height: 4
                        radius: 2
                        color: Qt.rgba(1, 1, 1, 0.12)

                        Rectangle {
                            height: parent.height
                            radius: 2
                            color: dash.colBlue
                            width: (dash.player && dash.player.length > 0)
                                ? parent.width * Math.min(1, dash.displayPosition / dash.player.length) : 0
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: dash.player && dash.player.canSeek
                        onClicked: function(mouse) {
                            if (!dash.player || !dash.player.length) return
                            const frac = Math.max(0, Math.min(1, mouse.x / width))
                            dash.player.position = frac * dash.player.length
                            dash.syncKnownPosition()
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: !!dash.player
                    Text {
                        text: dash.fmtTime(dash.displayPosition)
                        color: dash.colMuted
                        font.pixelSize: 10
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: dash.player ? dash.fmtTime(dash.player.length) : "0:00"
                        color: dash.colMuted
                        font.pixelSize: 10
                    }
                }

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 18
                    visible: !!dash.player

                    Text {
                        text: "🔀" // 🔀 shuffle
                        color: (dash.player && dash.player.shuffleSupported && dash.player.shuffle) ? dash.colBlue : dash.colMuted
                        font.pixelSize: 14
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -6
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (dash.player && dash.player.shuffleSupported) dash.player.shuffle = !dash.player.shuffle
                        }
                    }
                    Text {
                        text: "⏮" // ⏮ previous
                        color: dash.colFg
                        font.pixelSize: 17
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -6
                            cursorShape: Qt.PointingHandCursor
                            onClicked: dash.player && dash.player.previous()
                        }
                    }
                    Text {
                        text: (dash.player && dash.player.isPlaying) ? "⏸" : "▶" // ⏸ / ▶
                        color: dash.colBlue
                        font.pixelSize: 18
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -6
                            cursorShape: Qt.PointingHandCursor
                            onClicked: dash.player && dash.player.togglePlaying()
                        }
                    }
                    Text {
                        text: "⏭" // ⏭ next
                        color: dash.colFg
                        font.pixelSize: 17
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -6
                            cursorShape: Qt.PointingHandCursor
                            onClicked: dash.player && dash.player.next()
                        }
                    }
                }

                Text {
                    visible: !dash.player
                    text: "No media player is active."
                    color: dash.colMuted
                    font.family: dash.fontFamily
                    font.pixelSize: 11
                }
            }

            // ---------------- Performance tab ----------------
            ColumnLayout {
                visible: dash.tabIndex === 2
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: [
                        ["CPU", dash.cpuUsage.toFixed(0) + "%", dash.cpuUsage / 100],
                        ["Memory", dash.memUsage.toFixed(0) + "%", dash.memUsage / 100],
                        ["Temperature", dash.tempC.toFixed(0) + "°C", Math.min(1, dash.tempC / 100)]
                    ]
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 2
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: parent.parent.modelData[0]; color: dash.colFg; font.family: dash.fontFamily; font.pixelSize: 11 }
                            Item { Layout.fillWidth: true }
                            Text { text: parent.parent.modelData[1]; color: dash.colMuted; font.family: dash.fontFamily; font.pixelSize: 11 }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            height: 5
                            radius: 2
                            color: Qt.rgba(1, 1, 1, 0.1)
                            Rectangle {
                                height: parent.height
                                radius: 2
                                width: parent.width * parent.parent.modelData[2]
                                color: dash.colBlue
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: dash.colMuted; opacity: 0.2; Layout.topMargin: 4 }

                Text { text: "Host: " + dash.sysHostname; color: dash.colMuted; font.family: dash.fontFamily; font.pixelSize: 10 }
                Text { text: "Distro: " + dash.sysDistro; color: dash.colMuted; font.family: dash.fontFamily; font.pixelSize: 10 }
                Text { text: "Kernel: " + dash.sysKernel; color: dash.colMuted; font.family: dash.fontFamily; font.pixelSize: 10 }
            }
        }
    }
}
