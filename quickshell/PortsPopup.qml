import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons as Commons

PopupWindow {
  id: root

  required property Item anchorItem
  required property QtObject bar
  property var owner: null
  property bool open: false
  property real uiScale: 1
  property var ownPorts: []
  property var appPorts: []
  property var systemPorts: []
  property bool appsExpanded: false
  property bool systemExpanded: false
  property string armedKey: ""
  property string busyKey: ""
  property string errorKey: ""
  property string errorText: ""

  signal killRequested(var p)
  signal refreshRequested()

  readonly property string coordinatorKey: "ports"
  readonly property var anchorWindow: anchorItem ? anchorItem.QsWindow.window : null
  readonly property color bg: bar ? bar.background : Commons.Color.popups.background
  readonly property color borderColor: bar && bar.accent ? bar.accent : Commons.Color.popups.border
  readonly property color accent: bar && bar.accent ? bar.accent : Commons.Color.accent
  readonly property color muted: bar && bar.muted ? bar.muted : Commons.Color.muted
  readonly property color urgent: bar && bar.danger ? bar.danger : Commons.Color.urgent

  function luminance(c) { return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b }
  readonly property color fg: luminance(bg) > 0.6 ? "#1a1a1a"
      : (bar ? bar.foreground : Commons.Color.popups.text)
  readonly property color safeMuted: luminance(bg) > 0.6 ? "#5a5a5a" : muted
  readonly property string fontFamily: bar ? bar.fontFamily : "monospace"

  readonly property int margin: 10
  readonly property int cardPadding: 12

  implicitWidth: Math.round(380 * uiScale)
  implicitHeight: Math.min(460, Math.max(120, content.implicitHeight + cardPadding * 2))

  visible: open || closing
  color: "transparent"

  // Open/close animation: same spring unfold as every other popup.
  property real animIn: 0
  property bool closing: false
  property bool fastClose: false
  property bool grabReady: false
  property double grabActivatedAt: 0
  property int grabClearRetries: 0
  property bool grabSuppressed: false

  function handleGrabCleared() {
      const fresh = Date.now() - root.grabActivatedAt < 600
      if (fresh && root.grabClearRetries < 2) {
          root.grabClearRetries++
          root.grabReady = false
          grabRearmTimer.restart()
          return
      }
      if (fresh) {
          root.grabSuppressed = true
          return
      }
      root.close()
  }

  function state(): string {
      return "open=" + root.open + " visible=" + root.visible
          + " size=" + root.width + "x" + root.height
          + " grab=" + (root.open && root.grabReady && !root.grabSuppressed)
          + " suppressed=" + root.grabSuppressed
  }
  Behavior on animIn { enabled: !root.fastClose; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }
  Timer { id: closeTimer; interval: 340; onTriggered: root.closing = false }

  function close() { root.open = false }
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

  Timer { id: grabDelay; interval: 160; onTriggered: root.grabReady = true }

  Connections {
    target: root.bar
    ignoreUnknownSignals: true
    function onActivePopoutChanged() {
      if (root.open && root.bar && root.bar.activePopout !== root.coordinatorKey)
        root.closeFast()
    }
  }

  onOpenChanged: {
    if (open) {
      fastCloseAnim.stop()
      root.fastClose = false
      root.grabReady = false
      root.grabClearRetries = 0
      root.grabSuppressed = false
      grabDelay.restart()
      root.closing = false
      root.animIn = 1
      if (bar) bar.requestPopout(coordinatorKey)
    } else {
      if (root.fastClose) {
        fastCloseAnim.stop()
        fastCloseAnim.from = root.animIn
        fastCloseAnim.restart()
      } else {
        root.animIn = 0
      }
      root.grabReady = false
      root.grabClearRetries = 0
      root.grabSuppressed = false
      grabDelay.stop()
      root.closing = true
      closeTimer.restart()
      if (bar && bar.activePopout === coordinatorKey) bar.releasePopout(coordinatorKey)
    }
  }

  HyprlandFocusGrab {
    active: root.open && root.grabReady && !root.grabSuppressed
    windows: root.anchorWindow ? [root, root.anchorWindow] : [root]
    onActiveChanged: if (active) root.grabActivatedAt = Date.now()
    onCleared: root.handleGrabCleared()
  }
  Timer { id: grabRearmTimer; interval: 200; onTriggered: root.grabReady = true }

  IpcHandler {
    target: "zeru.ports"
    function open(): void { root.open = true }
    function close(): void { root.close() }
    function state(): string { return root.state() }
  }

  anchor {
    id: popupAnchor
    window: root.anchorWindow
    adjustment: PopupAdjustment.Slide
    edges: Edges.Top | Edges.Left
    gravity: Edges.Bottom | Edges.Right
    rect.width: 1
    rect.height: 1

    onAnchoring: {
      if (!root.anchorItem || !root.bar || !root.anchorWindow) return

      var target = root.anchorItem
      var w = root.implicitWidth
      var h = root.implicitHeight
      var localX = target.width / 2 - w / 2
      var localY = target.height + root.margin

      if (root.bar.position === "bottom") {
        localY = -h - root.margin
      } else if (root.bar.position === "left") {
        localX = target.width + root.margin
        localY = target.height / 2 - h / 2
      } else if (root.bar.position === "right") {
        localX = -w - root.margin
        localY = target.height / 2 - h / 2
      }

      var point = root.anchorWindow.contentItem.mapFromItem(target, localX, localY)

      if (root.bar.position === "top") {
        point.x = Math.max(root.margin, Math.min(point.x, root.anchorWindow.width - w - root.margin))
        point.y = root.anchorWindow.height + 6
      } else if (root.bar.position === "bottom") {
        point.x = Math.max(root.margin, Math.min(point.x, root.anchorWindow.width - w - root.margin))
        point.y = -h - 6
      } else {
        point.y = Math.max(root.margin, Math.min(point.y, root.anchorWindow.height - h - root.margin))
      }

      popupAnchor.rect.x = Math.round(point.x)
      popupAnchor.rect.y = Math.round(point.y)
    }
  }

  Rectangle {
    id: card
    anchors.fill: parent
    radius: 14
    color: Qt.rgba(root.bg.r, root.bg.g, root.bg.b, 1.0)
    border.color: root.borderColor
    border.width: 2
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
    opacity: Math.min(1, Math.max(0, root.animIn))
    scale: 0.88 + 0.12 * root.animIn
    transformOrigin: Item.TopRight
    transform: Translate { y: (1 - root.animIn) * -14 }

    Column {
      id: content
      anchors.fill: parent
      anchors.margins: root.cardPadding
      spacing: 8

      Row {
        width: parent.width
        height: Math.max(titleText.implicitHeight, refreshBtn.height)

        Text {
          id: titleText
          text: "Listening Ports"
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Math.round(13 * uiScale)
          font.bold: true
          width: parent.width - refreshBtn.width
          anchors.verticalCenter: parent.verticalCenter
        }

        Item {
          id: refreshBtn
          width: 22
          height: Math.round(22 * uiScale)
          anchors.verticalCenter: parent.verticalCenter

          Text {
            anchors.centerIn: parent
            text: "\uDB81\uDC50" // refresh
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Math.round(13 * uiScale)
            opacity: refreshArea.containsMouse ? 1 : 0.6
          }

          MouseArea {
            id: refreshArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.refreshRequested()
          }
        }
      }

      Text {
        visible: root.ownPorts.length === 0
        text: "Nothing you're running right now"
        color: root.safeMuted
        font.family: root.fontFamily
        font.pixelSize: Math.round(12 * uiScale)
      }

      Item {
        id: flickHost
        width: parent.width
        height: Math.min(390, listCol.implicitHeight)

        Flickable {
          id: flick
          anchors.fill: parent
          contentWidth: width
          contentHeight: listCol.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds

        Column {
          id: listCol
          width: flick.width
          spacing: 6

          Repeater {
            model: root.ownPorts
            delegate: PortRow { width: listCol.width }
          }

          SectionToggle {
            width: listCol.width
            label: "Apps"
            count: root.appPorts.length
            expanded: root.appsExpanded
            onToggled: root.appsExpanded = !root.appsExpanded
          }

          Repeater {
            model: root.appsExpanded ? root.appPorts : []
            delegate: PortRow { width: listCol.width }
          }

          SectionToggle {
            width: listCol.width
            label: "System"
            count: root.systemPorts.length
            expanded: root.systemExpanded
            onToggled: root.systemExpanded = !root.systemExpanded
          }

          Repeater {
            model: root.systemExpanded ? root.systemPorts : []
            delegate: PortRow { width: listCol.width }
          }
        }
        }

        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: 18
          visible: listCol.implicitHeight > parent.height && !flick.atYEnd
          gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(root.bg.r, root.bg.g, root.bg.b, 1.0) }
          }
        }

        Rectangle {
          anchors.right: parent.right
          anchors.rightMargin: 2
          width: 3
          radius: 1.5
          color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.25)
          visible: listCol.implicitHeight > flick.height
          height: Math.max(24, flick.height * flick.height / Math.max(1, listCol.implicitHeight))
          y: flick.contentY / Math.max(1, listCol.implicitHeight - flick.height)
              * (flick.height - height)
        }
      }
    }
  }

  component SectionToggle: Item {
    id: toggle
    required property string label
    required property int count
    required property bool expanded
    signal toggled()

    height: toggleRow.implicitHeight + 4
    visible: count > 0

    scale: toggleArea.pressed ? 0.95 : 1
    Behavior on scale { SpringAnimation { spring: 6; damping: 0.45; epsilon: 0.005 } }

    Row {
      id: toggleRow
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      spacing: 6

      Text {
        text: toggle.expanded ? "▾" : "▸"
        color: root.safeMuted
        font.family: root.fontFamily
        font.pixelSize: Math.round(10 * uiScale)
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        text: toggle.label + " (" + toggle.count + ")"
        color: root.safeMuted
        font.family: root.fontFamily
        font.pixelSize: Math.round(11 * uiScale)
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    MouseArea {
      id: toggleArea
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: toggle.toggled()
    }
  }

  component PortRow: Rectangle {
    id: rowDelegate
    required property var modelData
    readonly property bool hasDetail: modelData.detail !== ""
    height: hasDetail ? 56 : 44
    radius: 8
    color: rowHover.hovered ? Commons.Style.hoverFillFor(root.fg, root.accent, root.urgent) : "transparent"

    readonly property string rowKey: modelData.proto + ":" + modelData.port + ":" + modelData.pid
    readonly property bool armed: root.armedKey === rowKey
    readonly property bool busy: root.busyKey === rowKey
    readonly property bool errored: root.errorKey === rowKey

    HoverHandler { id: rowHover }

    Row {
      anchors.left: parent.left
      anchors.leftMargin: 8
      anchors.right: killBtn.left
      anchors.rightMargin: 8
      anchors.top: parent.top
      anchors.topMargin: 6
      spacing: 8

      Rectangle {
        width: 6
        height: 6
        radius: 3
        anchors.top: parent.top
        anchors.topMargin: 4
        color: modelData.proto === "tcp" ? root.accent : root.safeMuted
      }

      Column {
        spacing: 1
        width: parent.width - 14

        Row {
          spacing: 6

          Text {
            text: ":" + modelData.port
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Math.round(13 * uiScale)
            font.bold: true
          }

          Rectangle {
            width: 26
            height: 13
            radius: 3
            anchors.verticalCenter: parent.verticalCenter
            color: modelData.proto === "tcp"
              ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.18)
              : Qt.rgba(root.muted.r, root.muted.g, root.muted.b, 0.16)
            Text {
              anchors.centerIn: parent
              text: modelData.proto.toUpperCase()
              color: modelData.proto === "tcp" ? root.accent : root.safeMuted
              font.family: root.fontFamily
              font.pixelSize: Math.round(8 * uiScale)
              font.bold: true
            }
          }
        }

        Text {
          text: rowDelegate.errored ? root.errorText : modelData.label
          color: rowDelegate.errored ? root.urgent : root.safeMuted
          font.family: root.fontFamily
          font.pixelSize: Math.round(10 * uiScale)
          elide: Text.ElideRight
          width: parent.width
        }

        Text {
          visible: rowDelegate.hasDetail
          text: modelData.detail
          color: root.safeMuted
          opacity: 0.7
          font.family: root.fontFamily
          font.pixelSize: Math.round(9 * uiScale)
          elide: Text.ElideMiddle
          width: parent.width
        }
      }
    }

    Rectangle {
      id: killBtn
      anchors.right: parent.right
      anchors.rightMargin: 6
      anchors.verticalCenter: parent.verticalCenter
      width: killLabel.implicitWidth + 16
      height: Math.round(24 * uiScale)
      radius: 6
      visible: modelData.pid > 0
      color: rowDelegate.armed
        ? root.urgent
        : Qt.rgba(root.urgent.r, root.urgent.g, root.urgent.b, killArea.containsMouse ? 0.25 : 0.12)
      scale: killArea.pressed ? 0.94 : 1
      Behavior on scale { SpringAnimation { spring: 6; damping: 0.45; epsilon: 0.005 } }
      Behavior on color { ColorAnimation { duration: 140 } }

      Text {
        id: killLabel
        anchors.centerIn: parent
        text: rowDelegate.busy ? "…" : (rowDelegate.armed ? "Confirm" : "Kill")
        color: rowDelegate.armed ? root.bg : root.urgent
        font.family: root.fontFamily
        font.pixelSize: Math.round(11 * uiScale)
        font.bold: true
      }

      MouseArea {
        id: killArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        enabled: !rowDelegate.busy
        onClicked: root.killRequested(rowDelegate.modelData)
      }
    }
  }
}
