//
// BigClock.qml — oversized bottom-right clock + date overlay, Caelestia-style.
// Hover (or click to pin) reveals the same calendar popup your bar used to
// show, just anchored off the big clock instead of the bar's small one.
//

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: clockWin

    property color colBg
    property color colFg
    property color colBlue
    property string fontFamily

    screen: Quickshell.screens.find(s => s.name === "DP-3") ?? Quickshell.screens[0]

    anchors {
        bottom: true
        right: true
    }
    margins {
        bottom: 24
        right: 24
    }
    implicitWidth: timeCol.implicitWidth
    implicitHeight: timeCol.implicitHeight
    color: "transparent"
    exclusiveZone: 0

    property string hhmm: ""
    property string ampm: ""
    property string monthName: ""
    property string dayNum: ""
    property string weekday: ""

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

    RowLayout {
        id: timeCol
        spacing: 14

        Row {
            Layout.alignment: Qt.AlignBottom
            spacing: 6
            Text {
                text: clockWin.hhmm
                color: clockWin.colFg
                font.family: clockWin.fontFamily
                font.pixelSize: 46
                font.bold: true
            }
            Text {
                text: clockWin.ampm
                color: clockWin.colFg
                opacity: 0.7
                font.family: clockWin.fontFamily
                font.pixelSize: 14
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 8
            }
        }

        Rectangle { Layout.fillHeight: true; Layout.topMargin: 6; Layout.bottomMargin: 6; width: 2; color: clockWin.colBlue; opacity: 0.5 }

        Column {
            Layout.alignment: Qt.AlignVCenter
            spacing: 0
            Text {
                text: clockWin.monthName
                color: clockWin.colBlue
                font.family: clockWin.fontFamily
                font.pixelSize: 13
                font.bold: true
            }
            Text {
                text: clockWin.dayNum
                color: clockWin.colFg
                font.family: clockWin.fontFamily
                font.pixelSize: 20
                font.bold: true
            }
            Text {
                text: clockWin.weekday
                color: clockWin.colFg
                opacity: 0.7
                font.family: clockWin.fontFamily
                font.pixelSize: 11
            }
        }

        MouseArea {
            Layout.fillWidth: true
            Layout.fillHeight: true
            hoverEnabled: true
            id: hover
            onHoveredChanged: {
                if (hover.containsMouse && !calPinned) {
                    viewYear = todayYear
                    viewMonth = todayMonth
                    viewState = "days"
                }
            }
            onClicked: calPinned = !calPinned
        }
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
    readonly property int calDaysInMonth: new Date(viewYear, viewMonth + 1, 0).getDate()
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
        anchor.rect.x: clockWin.width / 2 - implicitWidth / 2
        anchor.rect.y: -implicitHeight - 12
        implicitWidth: 260
        implicitHeight: 260
        color: "transparent"
        visible: calPinned || hover.containsMouse || popupHover.hovered

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0.1176, 0.1176, 0.1804, 0.97)
            radius: 12
            border.color: clockWin.colBlue
            border.width: 2

            HoverHandler { id: popupHover }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "‹"; color: clockWin.colFg; font.pixelSize: 16
                        MouseArea { anchors.fill: parent; onClicked: calNavigate(-1) }
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: calMonthNames[viewMonth]
                        color: clockWin.colBlue
                        font.family: clockWin.fontFamily
                        font.bold: true
                        font.pixelSize: 13
                        MouseArea { anchors.fill: parent; onClicked: viewState = (viewState === "months" ? "days" : "months") }
                    }
                    Text { text: " "; color: clockWin.colFg }
                    Text {
                        text: viewYear
                        color: clockWin.colBlue
                        font.family: clockWin.fontFamily
                        font.bold: true
                        font.pixelSize: 13
                        MouseArea { anchors.fill: parent; onClicked: viewState = (viewState === "years" ? "days" : "years") }
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: "›"; color: clockWin.colFg; font.pixelSize: 16
                        MouseArea { anchors.fill: parent; onClicked: calNavigate(1) }
                    }
                }

                GridLayout {
                    visible: viewState === "days"
                    columns: 7
                    rowSpacing: 4
                    columnSpacing: 4
                    Layout.fillWidth: true

                    Repeater {
                        model: ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"]
                        delegate: Text {
                            required property var modelData
                            text: modelData
                            color: clockWin.colFg
                            opacity: 0.6
                            horizontalAlignment: Text.AlignHCenter
                            Layout.preferredWidth: 28
                            font.pixelSize: 11
                        }
                    }
                    Repeater {
                        model: 42
                        delegate: Rectangle {
                            required property int index
                            readonly property int dayNum: index - calFirstWeekday + 1
                            readonly property bool valid: dayNum >= 1 && dayNum <= calDaysInMonth
                            readonly property bool isToday: valid
                                && viewYear === todayYear
                                && viewMonth === todayMonth
                                && dayNum === todayDay
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 24
                            radius: 4
                            color: isToday ? clockWin.colBlue : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: valid ? dayNum : ""
                                color: isToday ? clockWin.colBg : clockWin.colFg
                                font.pixelSize: 12
                            }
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
                            Layout.preferredHeight: 30
                            radius: 6
                            color: index === viewMonth ? clockWin.colBlue : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: parent.modelData
                                color: parent.index === viewMonth ? clockWin.colBg : clockWin.colFg
                                font.pixelSize: 12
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
                            Layout.preferredHeight: 30
                            radius: 6
                            color: yr === viewYear ? clockWin.colBlue : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: parent.yr
                                color: parent.yr === viewYear ? clockWin.colBg : clockWin.colFg
                                font.pixelSize: 12
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: { viewYear = parent.yr; viewState = "days" }
                            }
                        }
                    }
                }
            }
        }
    }
}
