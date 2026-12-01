//
// BigClock.qml — oversized bottom-right clock + date overlay, Caelestia-style.
// Hover (or click to pin) reveals the same calendar popup your bar used to
// show, just anchored off the big clock instead of the bar's small one.
//

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

PanelWindow {
    id: clockWin

    property color colBg
    property color colFg
    property color colBlue
    property string fontFamily
    property real uiScale: 1
    property var anchorWindow: null

    screen: Quickshell.screens.find(s => s.name === "DP-3") ?? Quickshell.screens[0]

    anchors {
        bottom: true
        right: true
    }
    margins {
        bottom: Math.round(24 * uiScale)
        right: Math.round(24 * uiScale)
    }
    implicitWidth: clockArea.implicitWidth + Math.round(24 * uiScale)
    implicitHeight: clockArea.implicitHeight + Math.round(24 * uiScale)
    color: "transparent"
    exclusiveZone: 0

    // Readable floating card over windows instead of stamping raw text.
    Rectangle {
        anchors.fill: parent
        radius: 14
        color: Qt.rgba(clockWin.colBg.r, clockWin.colBg.g, clockWin.colBg.b, 0.80)
        border.color: Qt.rgba(clockWin.colBlue.r, clockWin.colBlue.g, clockWin.colBlue.b, 0.35)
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
    }

    property string hhmm: ""
    property real tickOpacity: 1
    property real tickY: 0
    property string ampm: ""
    property string monthName: ""
    property string dayNum: ""
    property string weekday: ""

    // Pure visual hover state (does not alter the hover/click or calendar logic).
    readonly property bool hoverActive: hover.containsMouse || calPinned

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            const d = new Date()
            clockWin.hhmm = Qt.formatDateTime(d, "hh:mm")
            clockWin.ampm = Qt.formatDateTime(d, "AP")
            clockWin.monthName = Qt.formatDateTime(d, "MMMM").toUpperCase()
            clockWin.dayNum = Qt.formatDateTime(d, "dd")
            clockWin.weekday = Qt.formatDateTime(d, "dddd")
        }
    }

    // Minute rollover cue: a brief, quiet dip + nudge when hh:mm changes.
    Connections {
        target: clockWin
        function onHhmmChanged() { minuteTick.restart() }
    }
    ParallelAnimation {
        id: minuteTick
        NumberAnimation { target: clockWin; property: "tickY"; from: -4; to: 0; duration: 180; easing.type: Easing.OutCubic }
        SequentialAnimation {
            NumberAnimation { target: clockWin; property: "tickOpacity"; from: 1; to: 0.6; duration: 70; easing.type: Easing.OutCubic }
            NumberAnimation { target: clockWin; property: "tickOpacity"; from: 0.6; to: 1; duration: 110; easing.type: Easing.OutCubic }
        }
    }

    Item {
        id: clockArea
        anchors.centerIn: parent
        implicitWidth: timeCol.implicitWidth
        implicitHeight: timeCol.implicitHeight

        RowLayout {
            id: timeCol
            anchors.fill: parent
            spacing: Math.round(14 * uiScale)

            RowLayout {
                id: timeGroup
                Layout.alignment: Qt.AlignBottom
                spacing: 6
                scale: clockWin.hoverActive ? 1.03 : 1.0
                transformOrigin: Item.Left
                Behavior on scale { SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }
                Text {
                    id: timeText
                    text: clockWin.hhmm
                    color: clockWin.colFg
                    font.family: clockWin.fontFamily
                    font.pixelSize: Math.round(46 * uiScale)
                    font.bold: true
                    opacity: clockWin.tickOpacity
                    transform: Translate { y: clockWin.tickY }
                }
                Text {
                    text: clockWin.ampm
                    color: clockWin.colFg
                    opacity: 0.7
                    font.family: clockWin.fontFamily
                    font.pixelSize: Math.round(14 * uiScale)
                    // Deterministic bottom alignment inside the layout; the
                    // old anchors.bottom inside a Row was undefined behaviour.
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: 8
                }
            }

            Rectangle {
                Layout.fillHeight: true
                Layout.topMargin: 6
                Layout.bottomMargin: 6
                width: 2
                color: clockWin.colBlue
                opacity: clockWin.hoverActive ? 0.95 : 0.5
                Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            }

            Column {
                id: dateGroup
                Layout.alignment: Qt.AlignVCenter
                spacing: 0
                scale: clockWin.hoverActive ? 1.03 : 1.0
                transformOrigin: Item.Right
                Behavior on scale { SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }
                Text {
                    text: clockWin.monthName
                    color: clockWin.colBlue
                    font.family: clockWin.fontFamily
                    font.pixelSize: Math.round(13 * uiScale)
                    font.bold: true
                }
                Text {
                    text: clockWin.dayNum
                    color: clockWin.colFg
                    font.family: clockWin.fontFamily
                    font.pixelSize: Math.round(20 * uiScale)
                    font.bold: true
                }
                Text {
                    text: clockWin.weekday
                    color: clockWin.colFg
                    opacity: 0.7
                    font.family: clockWin.fontFamily
                    font.pixelSize: Math.round(11 * uiScale)
                }
            }
        }
    }

    // Whole-window hover/click target. The old MouseArea lived inside the
    // RowLayout with Layout.fillWidth, which gets zero width when the layout
    // has no spare space, so hovering the clock never worked.
    MouseArea {
        id: hover
        anchors.fill: parent
        hoverEnabled: true
        onHoveredChanged: {
            if (hover.containsMouse && !calPinned) {
                viewYear = todayYear
                viewMonth = todayMonth
                viewState = "days"
            }
        }
        onClicked: calPinned = !calPinned
    }

    // ---------------- Calendar state ----------------
    readonly property var calMonthNames: ["January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December"]
    readonly property var calMonthNamesShort: ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    property int viewYear: (new Date()).getFullYear()
    property int viewMonth: (new Date()).getMonth()
    property string viewState: "days"
    property bool calPinned: false
    property bool calendarGrabReady: false
    property double calendarGrabAt: 0
    property int calendarGrabRetries: 0
    property bool calendarGrabSuppressed: false

    function handleCalendarGrabCleared() {
        const fresh = Date.now() - clockWin.calendarGrabAt < 600
        if (fresh && clockWin.calendarGrabRetries < 2) {
            clockWin.calendarGrabRetries++
            clockWin.calendarGrabReady = false
            calendarRearmTimer.restart()
            return
        }
        if (fresh) {
            clockWin.calendarGrabSuppressed = true
            return
        }
        clockWin.calPinned = false
    }

    onCalPinnedChanged: {
        if (calPinned) {
            calendarGrabReady = false
            calendarGrabRetries = 0
            calendarGrabSuppressed = false
            calendarGrabDelay.restart()
            if (clockWin.anchorWindow) clockWin.anchorWindow.requestPopout("calendar")
        } else {
            calendarGrabReady = false
            calendarGrabDelay.stop()
            if (clockWin.anchorWindow && clockWin.anchorWindow.activePopout === "calendar")
                clockWin.anchorWindow.releasePopout("calendar")
        }
    }
    Timer { id: calendarGrabDelay; interval: 160; onTriggered: clockWin.calendarGrabReady = true }
    Timer { id: calendarRearmTimer; interval: 200; onTriggered: clockWin.calendarGrabReady = true }

    Connections {
        target: clockWin.anchorWindow
        ignoreUnknownSignals: true
        function onActivePopoutChanged() {
            if (clockWin.calPinned && clockWin.anchorWindow
                    && clockWin.anchorWindow.activePopout !== "calendar")
                clockWin.calPinned = false
        }
    }

    HyprlandFocusGrab {
        active: clockWin.calPinned && clockWin.calendarGrabReady && !clockWin.calendarGrabSuppressed
        windows: clockWin.anchorWindow
            ? [calendarPopup, clockWin, clockWin.anchorWindow]
            : [calendarPopup, clockWin]
        onActiveChanged: if (active) clockWin.calendarGrabAt = Date.now()
        onCleared: clockWin.handleCalendarGrabCleared()
    }
    readonly property int calDaysInMonth: new Date(viewYear, viewMonth + 1, 0).getDate()
    readonly property int calPrevMonthDays: new Date(viewYear, viewMonth, 0).getDate()
    readonly property int calFirstWeekday: new Date(viewYear, viewMonth, 1).getDay()
    readonly property int calYearRangeStart: Math.floor(viewYear / 12) * 12
    readonly property int todayYear: (new Date()).getFullYear()
    readonly property int todayMonth: (new Date()).getMonth()
    readonly property int todayDay: (new Date()).getDate()

    function calNavigate(delta) {
        if (viewState === "years") { viewYear += delta * 12; return }
        if (viewState === "months") { viewYear += delta; return }
        let m = viewMonth + delta
        let y = viewYear
        if (m < 0) { m = 11; y -= 1 }
        if (m > 11) { m = 0; y += 1 }
        viewMonth = m
        viewYear = y
    }

    PopupWindow {
        id: calendarPopup
        anchor.window: clockWin
        // Attach to the top edge of the clock window and grow upward, with no
        // horizontal edge so Quickshell centers it on the anchor rect. The
        // previous `anchor.rect.y: -implicitHeight - 12` moved the popup above
        // the window in window-local coordinates, which the xdg/layer-shell
        // positioner clamps or places off-screen. The 12px gap below the card
        // is transparent padding instead of a negative offset.
        anchor.rect.x: 0
        anchor.rect.y: 0
        anchor.rect.width: clockWin.width
        anchor.rect.height: 1
        anchor.edges: Edges.Top
        anchor.gravity: Edges.Top
        anchor.adjustment: PopupAdjustment.SlideX | PopupAdjustment.FlipY
        implicitWidth: Math.round(260 * uiScale)
        implicitHeight: Math.round(280 * uiScale) + 12
        color: "transparent"

        property real animIn: 0
        property bool closing: false
        readonly property bool shown: calPinned || hover.containsMouse || popupHover.hovered
        visible: shown || closing
        onShownChanged: {
            if (calendarPopup.shown) {
                calendarPopup.closing = false
                calendarPopup.animIn = 1
            } else {
                calendarPopup.animIn = 0
                calendarPopup.closing = true
                closeTimer.restart()
            }
        }
        Behavior on animIn { SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }
        Timer { id: closeTimer; interval: 340; onTriggered: calendarPopup.closing = false }

        // Hover target spans the whole popup surface, including the 12px
        // transparent gap above the clock, so the popup doesn't flicker shut
        // while the pointer crosses from the clock into the card.
        Rectangle {
            anchors.fill: parent
            color: "transparent"
            opacity: Math.min(1, Math.max(0, calendarPopup.animIn))
            scale: 0.88 + 0.12 * calendarPopup.animIn
            transformOrigin: Item.Bottom
            transform: Translate { y: (1 - calendarPopup.animIn) * 14 }
            HoverHandler { id: popupHover }

            // Card background, leaving a 12px transparent gap above the clock.
            Rectangle {
                anchors.fill: parent
                anchors.bottomMargin: 12
                color: Qt.rgba(clockWin.colBg.r, clockWin.colBg.g, clockWin.colBg.b, 1.0)
                radius: 14
                border.color: Qt.rgba(clockWin.colBlue.r, clockWin.colBlue.g, clockWin.colBlue.b, 0.55)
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
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.topMargin: 12
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                anchors.bottomMargin: 24
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    // ---- Previous ----
                    Rectangle {
                        id: prevBtn
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 24
                        radius: 8
                        color: prevHover.hovered
                            ? Qt.rgba(clockWin.colFg.r, clockWin.colFg.g, clockWin.colFg.b, 0.08)
                            : "transparent"
                        Behavior on color { ColorAnimation { duration: 120 } }

                        Text {
                            anchors.centerIn: parent
                            text: "‹"
                            color: clockWin.colFg
                            font.family: clockWin.fontFamily
                            font.pixelSize: Math.round(16 * uiScale)
                        }
                        HoverHandler { id: prevHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: calNavigate(-1)
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // ---- Centre: month + year, or the picker caption ----
                    Row {
                        spacing: 2
                        visible: viewState === "days"

                        Rectangle {
                            implicitWidth: monthLabel.implicitWidth + 12
                            implicitHeight: 24
                            radius: 8
                            color: monthHover.hovered
                                ? Qt.rgba(clockWin.colFg.r, clockWin.colFg.g, clockWin.colFg.b, 0.08)
                                : "transparent"
                            Behavior on color { ColorAnimation { duration: 120 } }

                            Text {
                                id: monthLabel
                                anchors.centerIn: parent
                                text: calMonthNames[viewMonth]
                                color: clockWin.colBlue
                                font.family: clockWin.fontFamily
                                font.bold: true
                                font.pixelSize: Math.round(13 * uiScale)
                            }
                            HoverHandler { id: monthHover }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: viewState = (viewState === "months" ? "days" : "months")
                            }
                        }

                        Rectangle {
                            implicitWidth: yearLabel.implicitWidth + 12
                            implicitHeight: 24
                            radius: 8
                            color: yearHover.hovered
                                ? Qt.rgba(clockWin.colFg.r, clockWin.colFg.g, clockWin.colFg.b, 0.08)
                                : "transparent"
                            Behavior on color { ColorAnimation { duration: 120 } }

                            Text {
                                id: yearLabel
                                anchors.centerIn: parent
                                text: viewYear
                                color: clockWin.colBlue
                                font.family: clockWin.fontFamily
                                font.bold: true
                                font.pixelSize: Math.round(13 * uiScale)
                            }
                            HoverHandler { id: yearHover }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: viewState = (viewState === "years" ? "days" : "years")
                            }
                        }
                    }

                    Rectangle {
                        visible: viewState !== "days"
                        implicitWidth: modeLabel.implicitWidth + 16
                        implicitHeight: 24
                        radius: 8
                        color: modeHover.hovered
                            ? Qt.rgba(clockWin.colFg.r, clockWin.colFg.g, clockWin.colFg.b, 0.08)
                            : "transparent"
                        Behavior on color { ColorAnimation { duration: 120 } }

                        Text {
                            id: modeLabel
                            anchors.centerIn: parent
                            text: viewState === "months" ? "Select month" : "Select year"
                            color: clockWin.colFg
                            opacity: 0.75
                            font.family: clockWin.fontFamily
                            font.pixelSize: Math.round(11 * uiScale)
                        }
                        HoverHandler { id: modeHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: viewState = "days"
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // ---- Next ----
                    Rectangle {
                        id: nextBtn
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 24
                        radius: 8
                        color: nextHover.hovered
                            ? Qt.rgba(clockWin.colFg.r, clockWin.colFg.g, clockWin.colFg.b, 0.08)
                            : "transparent"
                        Behavior on color { ColorAnimation { duration: 120 } }

                        Text {
                            anchors.centerIn: parent
                            text: "›"
                            color: clockWin.colFg
                            font.family: clockWin.fontFamily
                            font.pixelSize: Math.round(16 * uiScale)
                        }
                        HoverHandler { id: nextHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: calNavigate(1)
                        }
                    }
                }

                GridLayout {
                    id: dayGrid
                    visible: viewState === "days"
                    columns: 7
                    rowSpacing: 4
                    columnSpacing: 4
                    Layout.fillWidth: true

                    Repeater {
                        model: ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"]
                        delegate: Text {
                            required property var modelData
                            required property int index
                            readonly property bool weekend: index === 0 || index === 6
                            text: modelData
                            color: clockWin.colFg
                            opacity: weekend ? 0.4 : 0.6
                            horizontalAlignment: Text.AlignHCenter
                            Layout.fillWidth: true
                            font.pixelSize: Math.round(11 * uiScale)
                        }
                    }
                    Repeater {
                        model: 42
                        delegate: Rectangle {
                            required property int index
                            readonly property int dayNum: index - calFirstWeekday + 1
                            readonly property bool valid: dayNum >= 1 && dayNum <= calDaysInMonth
                            readonly property int weekCol: index % 7
                            readonly property bool weekend: weekCol === 0 || weekCol === 6
                            readonly property bool isToday: valid
                                && viewYear === todayYear
                                && viewMonth === todayMonth
                                && dayNum === todayDay
                            // Adjacent-month filler instead of an empty cell.
                            readonly property int fillerDay: dayNum <= 0
                                ? calPrevMonthDays + dayNum
                                : dayNum - calDaysInMonth
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.round(24 * uiScale)
                            radius: 6
                            color: isToday
                                ? clockWin.colBlue
                                : (valid && dayHover.hovered)
                                    ? Qt.rgba(clockWin.colFg.r, clockWin.colFg.g, clockWin.colFg.b, 0.10)
                                    : "transparent"
                            Behavior on color { ColorAnimation { duration: 110 } }

                            Text {
                                anchors.centerIn: parent
                                text: valid ? dayNum : fillerDay
                                color: isToday ? clockWin.colBg : clockWin.colFg
                                opacity: isToday ? 1 : valid ? (weekend ? 0.55 : 1) : 0.3
                                font.family: clockWin.fontFamily
                                font.pixelSize: Math.round(12 * uiScale)
                            }
                            // Hover feedback only for real days; the filler is inert.
                            HoverHandler { id: dayHover; enabled: valid }
                        }
                    }
                }

                GridLayout {
                    visible: viewState === "months"
                    columns: 3
                    rowSpacing: 6
                    columnSpacing: 6
                    Layout.fillWidth: true

                    Repeater {
                        model: calMonthNamesShort
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.round(30 * uiScale)
                            radius: 6
                            color: index === viewMonth ? clockWin.colBlue : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: parent.modelData
                                color: parent.index === viewMonth ? clockWin.colBg : clockWin.colFg
                                font.family: clockWin.fontFamily
                                font.pixelSize: Math.round(12 * uiScale)
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: { viewMonth = parent.index; viewState = "days" }
                            }
                        }
                    }
                }

                GridLayout {
                    visible: viewState === "years"
                    columns: 4
                    rowSpacing: 6
                    columnSpacing: 6
                    Layout.fillWidth: true

                    Repeater {
                        model: 12
                        delegate: Rectangle {
                            required property int index
                            readonly property int yr: calYearRangeStart + index
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.round(30 * uiScale)
                            radius: 6
                            color: yr === viewYear ? clockWin.colBlue : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: parent.yr
                                color: parent.yr === viewYear ? clockWin.colBg : clockWin.colFg
                                font.family: clockWin.fontFamily
                                font.pixelSize: Math.round(12 * uiScale)
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: { viewYear = parent.yr; viewState = "days" }
                            }
                        }
                    }
                }

                // ---- Back to today (only when browsing another month) ----
                Rectangle {
                    id: todayBtn
                    readonly property bool offMonth: viewYear !== todayYear || viewMonth !== todayMonth
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredHeight: 16
                    implicitWidth: todayLabel.implicitWidth + 18
                    radius: 8
                    opacity: offMonth ? 1 : 0
                    visible: opacity > 0.01
                    color: todayHover.hovered
                        ? Qt.rgba(clockWin.colBlue.r, clockWin.colBlue.g, clockWin.colBlue.b, 0.22)
                        : Qt.rgba(1, 1, 1, 0.05)
                    Behavior on opacity { NumberAnimation { duration: 140 } }
                    Behavior on color { ColorAnimation { duration: 120 } }

                    Text {
                        id: todayLabel
                        anchors.centerIn: parent
                        text: "Today"
                        color: clockWin.colBlue
                        font.family: clockWin.fontFamily
                        font.pixelSize: Math.round(9 * uiScale)
                    }
                    HoverHandler { id: todayHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            viewYear = todayYear
                            viewMonth = todayMonth
                            viewState = "days"
                        }
                    }
                }
            }
        }
    }
}
