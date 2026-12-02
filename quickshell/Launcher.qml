//
// Launcher.qml — keyboard-first application launcher.
// Centered popup under the bar: type to filter installed desktop entries,
// arrow keys move the selection, Enter launches, Escape closes.
// Mouse hover/click work as a secondary path.
//

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io

pragma ComponentBehavior: Bound

PanelWindow {
    id: root

    property color colBg
    property color colFg
    property color colBlue
    property color colRed
    property color colMuted: "#7f849c"
    property string fontFamily
    property real uiScale: 1

    property var anchorWindow: null
    property bool open: false

    // Shared popup coordinator (bar.activePopout) + fast swap-close.
    readonly property string popoutKey: "launcher"
    property bool fastClose: false

    function state(): string {
        return "open=" + root.open + " visible=" + root.visible
            + " size=" + card.width + "x" + card.height
            + " focus=" + searchField.activeFocus
            + " shown=" + root.visible
            + " query=\"" + root.query + "\""
            + " results=" + root.results.length
            + " selected=" + root.selected
    }

    // ---------------- open/close animation ----------------
    property real animIn: 0
    property bool closing: false
    Behavior on animIn { enabled: !root.fastClose; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }
    Timer { id: closeTimer; interval: 340; onTriggered: root.closing = false }

    function openLauncher() { root.open = true }
    function close() { root.open = false }
    function toggle() { root.open ? root.close() : root.openLauncher() }
    function closeFast() {
        if (!root.open) return
        root.fastClose = true
        root.close()
    }

    NumberAnimation {
        id: fastCloseAnim
        target: root
        property: "animIn"
        to: 0
        duration: 100
        easing.type: Easing.OutCubic
        onFinished: root.fastClose = false
    }


    // ---------------- search state ----------------
    property string query: ""
    property int selected: 0
    // Staggered entrance only on open; every keystroke re-filter must be instant.
    property bool entrancePending: false
    Timer { id: entranceTimer; interval: 320; onTriggered: root.entrancePending = false }

    // Filtered + ranked application list.
    readonly property var results: {
        const q = root.query.trim().toLowerCase()
        const apps = DesktopEntries.applications.values
        const out = []
        for (let i = 0; i < apps.length; i++) {
            const a = apps[i]
            if (!a || a.noDisplay) continue
            const name = (a.name || "").toLowerCase()
            const generic = (a.genericName || "").toLowerCase()
            const comment = (a.comment || "").toLowerCase()
            let rank = 0
            if (q !== "") {
                if (name === q) rank = 0
                else if (name.startsWith(q)) rank = 1
                else if (name.indexOf(q) >= 0) rank = 2
                else {
                    let keyHit = false
                    const keys = a.keywords || []
                    for (let k = 0; k < keys.length; k++) {
                        if (String(keys[k]).toLowerCase().indexOf(q) >= 0) { keyHit = true; break }
                    }
                    if (keyHit) rank = 3
                    else if (generic.indexOf(q) >= 0) rank = 3
                    else if (comment.indexOf(q) >= 0) rank = 4
                    else continue
                }
            }
            out.push({
                entry: a,
                name: a.name || a.id || "?",
                sub: a.genericName || a.comment || "",
                rank: rank
            })
        }
        out.sort(function (x, y) {
            if (x.rank !== y.rank) return x.rank - y.rank
            return x.name.toLowerCase().localeCompare(y.name.toLowerCase())
        })
        return out
    }

    function resetSearch() {
        root.query = ""
        root.selected = 0
        searchField.text = ""
        appList.positionViewAtBeginning()
    }

    function moveSelection(delta) {
        const n = root.results.length
        if (n === 0) return
        // Wraps at both ends.
        root.selected = ((root.selected + delta) % n + n) % n
    }

    function launchSelected() {
        if (root.results.length === 0) return
        const idx = Math.max(0, Math.min(root.selected, root.results.length - 1))
        const entry = root.results[idx].entry
        if (!entry || !entry.command || entry.command.length === 0) return
        Quickshell.execDetached(entry.command)
        root.close()
    }

    function launchEntry(entry) {
        if (!entry || !entry.command || entry.command.length === 0) return
        Quickshell.execDetached(entry.command)
        root.close()
    }

    onOpenChanged: {
        if (root.open) {
            fastCloseAnim.stop()
            root.fastClose = false
            root.closing = false
            root.animIn = 1
            root.entrancePending = true
            entranceTimer.restart()
            // Fresh start every time.
            root.resetSearch()
            openFocusTimer.restart()
            focusRetryTimer.restart()
            if (root.anchorWindow) root.anchorWindow.requestPopout(root.popoutKey)
        } else {
            if (root.fastClose) {
                fastCloseAnim.stop()
                fastCloseAnim.from = root.animIn
                fastCloseAnim.restart()
            } else {
                root.animIn = 0
            }
            root.closing = true
            closeTimer.restart()
            if (root.anchorWindow && root.anchorWindow.activePopout === root.popoutKey)
                root.anchorWindow.releasePopout(root.popoutKey)
        }
    }

    // The popup only owns the keyboard once the compositor grab is live, so
    // the search field is focused again after the grab lands (and once more
    // shortly after, in case the first try raced the surface mapping).
    Timer { id: openFocusTimer; interval: 40; onTriggered: searchField.forceActiveFocus() }
    Timer { id: focusRetryTimer; interval: 220; onTriggered: searchField.forceActiveFocus() }

    Connections {
        target: root.anchorWindow
        ignoreUnknownSignals: true
        function onActivePopoutChanged() {
            if (root.open && root.anchorWindow
                    && root.anchorWindow.activePopout !== root.popoutKey)
                root.closeFast()
        }
    }

    IpcHandler {
        target: "zeru.launcher"
        function open(): void { root.openLauncher() }
        function close(): void { root.close() }
        function toggle(): void { root.toggle() }
        function state(): string { return root.state() }
    }

    // ---------------- window ----------------
    // A launcher has to own the keyboard the instant it opens. An xdg_popup
    // cannot take keyboard focus on wlroots (keyboardFocus only exists for
    // layer surfaces), so this is an Overlay-layer PanelWindow centered under
    // the bar instead of a PopupWindow — everything else (coordinator, grab
    // guard, fastClose, state IPC) follows the popup family pattern.
    // Full-screen transparent overlay: the card is centered under the bar and a
    // click anywhere else closes the launcher (the pointer grab the other popups
    // use cannot coexist with an exclusively-focused layer surface).
    screen: root.anchorWindow ? root.anchorWindow.screen : null
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: "transparent"
    exclusiveZone: 0
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-launcher"
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    visible: root.open || root.closing

    MouseArea {
        anchors.fill: parent
        onClicked: root.close()
    }

    readonly property int rowHeight: Math.round(46 * root.uiScale)
    readonly property int iconSize: Math.round(26 * root.uiScale)
    readonly property int maxRows: 8

    // ---------------- card ----------------
    Rectangle {
        id: card
        width: Math.round(560 * root.uiScale)
        // col carries 14px margins on both sides, which its implicitHeight
        // does not include.
        height: col.implicitHeight + Math.round(28 * root.uiScale)
        anchors.horizontalCenter: parent.horizontalCenter
        y: (root.anchorWindow ? root.anchorWindow.height : 0) + Math.round(6 * root.uiScale)
        radius: 14
        color: Qt.rgba(root.colBg.r, root.colBg.g, root.colBg.b, 1.0)
        border.color: Qt.rgba(root.colBlue.r, root.colBlue.g, root.colBlue.b, 0.55)
        border.width: 1
        opacity: Math.min(1, Math.max(0, root.animIn))
        scale: 0.94 + 0.06 * root.animIn
        transformOrigin: Item.Top
        transform: Translate { y: (1 - root.animIn) * -10 }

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

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: Math.round(14 * root.uiScale)
            spacing: Math.round(10 * root.uiScale)

            // ---- search row ----
            RowLayout {
                Layout.fillWidth: true
                spacing: Math.round(10 * root.uiScale)

                Text {
                    text: "\uDB80\uDF49" // magnify (U+F0349)
                    color: searchField.activeFocus ? root.colBlue : root.colMuted
                    font.family: root.fontFamily
                    font.pixelSize: Math.round(15 * root.uiScale)
                    Behavior on color { ColorAnimation { duration: 140 } }
                }

                TextInput {
                    id: searchField
                    Layout.fillWidth: true
                    color: root.colFg
                    font.family: root.fontFamily
                    font.pixelSize: Math.round(14 * root.uiScale)
                    selectionColor: Qt.rgba(root.colBlue.r, root.colBlue.g, root.colBlue.b, 0.35)
                    selectedTextColor: root.colFg
                    focus: true
                    clip: true
                    onTextChanged: root.query = text
                    onAccepted: root.launchSelected()

                    Keys.onUpPressed: root.moveSelection(-1)
                    Keys.onDownPressed: root.moveSelection(1)
                    Keys.onEscapePressed: root.close()

                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: searchField.text === ""
                        text: "Search applications…"
                        color: root.colMuted
                        opacity: 0.7
                        font.family: root.fontFamily
                        font.pixelSize: Math.round(14 * root.uiScale)
                    }
                }

                Text {
                    visible: root.results.length > 0
                    text: root.results.length + (root.results.length === 1 ? " app" : " apps")
                    color: root.colMuted
                    opacity: 0.6
                    font.family: root.fontFamily
                    font.pixelSize: Math.round(9 * root.uiScale)
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: root.colMuted
                opacity: 0.15
            }

            // ---- results ----
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(root.maxRows, Math.max(1, root.results.length))
                    * root.rowHeight

                // Sliding selection pill behind the rows.
                Rectangle {
                    id: selPill
                    width: parent.width
                    height: root.rowHeight
                    radius: 8
                    color: Qt.rgba(root.colBlue.r, root.colBlue.g, root.colBlue.b, 0.16)
                    visible: root.results.length > 0
                    y: root.selected * root.rowHeight - appList.contentY
                    Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                }

                ListView {
                    id: appList
                    anchors.fill: parent
                    clip: true
                    model: root.results
                    boundsBehavior: Flickable.StopAtBounds
                    currentIndex: root.selected
                    boundsMovement: Flickable.StopAtBounds

                    onCountChanged: {
                        if (root.selected >= count) root.selected = Math.max(0, count - 1)
                    }

                    // Keep the keyboard-selected row on screen.
                    Connections {
                        target: root
                        function onSelectedChanged() {
                            if (root.selected < 0 || root.selected >= root.results.length) return
                            appList.positionViewAtIndex(root.selected, ListView.Contain)
                        }
                    }

                    delegate: Item {
                        id: row
                        required property int index
                        required property var modelData

                        width: appList.width
                        height: root.rowHeight
                        opacity: entranceOpacity

                        property real entranceOpacity: 1
                        property real pressScale: 1
                        scale: pressScale

                        Component.onCompleted: {
                            if (root.entrancePending) {
                                entranceOpacity = 0
                                entranceAnim.restart()
                            }
                        }

                        SequentialAnimation {
                            id: entranceAnim
                            PauseAnimation { duration: Math.min(row.index, 10) * 12 }
                            NumberAnimation {
                                target: row
                                property: "entranceOpacity"
                                to: 1
                                duration: 120
                                easing.type: Easing.OutCubic
                            }
                        }

                        Behavior on pressScale {
                            SpringAnimation { spring: 6; damping: 0.45; epsilon: 0.005 }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Math.round(8 * root.uiScale)
                            anchors.rightMargin: Math.round(10 * root.uiScale)
                            spacing: Math.round(10 * root.uiScale)

                            Image {
                                Layout.preferredWidth: root.iconSize
                                Layout.preferredHeight: root.iconSize
                                Layout.alignment: Qt.AlignVCenter
                                // Quickshell.iconPath() hands back an image:// provider
                                // URL (not a filesystem path), so use it verbatim.
                                source: {
                                    const e = row.modelData.entry
                                    if (!e || !e.icon) return ""
                                    if (!Quickshell.hasThemeIcon(e.icon)) return ""
                                    return Quickshell.iconPath(e.icon) || ""
                                }
                                // Missing icons resolve to a magenta placeholder;
                                // hide them instead of showing that.
                                visible: status === Image.Ready
                                sourceSize.width: root.iconSize * 2
                                sourceSize.height: root.iconSize * 2
                                asynchronous: true
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                Text {
                                    Layout.fillWidth: true
                                    text: row.modelData.name
                                    color: root.selected === row.index ? root.colBlue : root.colFg
                                    font.family: root.fontFamily
                                    font.pixelSize: Math.round(12 * root.uiScale)
                                    font.bold: root.selected === row.index
                                    elide: Text.ElideRight
                                    Behavior on color { ColorAnimation { duration: 120 } }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    visible: text !== ""
                                    text: row.modelData.sub
                                    color: root.colMuted
                                    opacity: 0.8
                                    font.family: root.fontFamily
                                    font.pixelSize: Math.round(9 * root.uiScale)
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.selected = row.index
                            onPressed: row.pressScale = 0.97
                            onReleased: row.pressScale = 1
                            onCanceled: row.pressScale = 1
                            onClicked: root.launchEntry(row.modelData.entry)
                        }
                    }
                }
            }

            // ---- empty state ----
            Text {
                Layout.fillWidth: true
                visible: root.results.length === 0
                text: "No applications found"
                color: root.colMuted
                font.family: root.fontFamily
                font.pixelSize: Math.round(11 * root.uiScale)
                horizontalAlignment: Text.AlignHCenter
                topPadding: Math.round(6 * root.uiScale)
                bottomPadding: Math.round(6 * root.uiScale)
            }
        }
    }
}
