//
// shell.qml — Quickshell entry point
// Reproduces the Waybar bar (workspaces, window title, exchange rate,
// pulseaudio/pipewire, network, cpu, memory, temperature, printer) as a
// floating bar on DP-3, Catppuccin Mocha palette. The Caelestia-style
// overlays live in Dock.qml, BigClock.qml, Dashboard.qml,
// NotificationPanel.qml and WindowInspector.qml, instantiated at the end of
// this file.
//
// Install: ~/.config/quickshell/shell.qml
// Run:     quickshell
// Autostart from hyprland.lua: hl.exec_cmd("quickshell") inside your
//   hl.on("hyprland.start", ...) block, replacing the waybar line.
//
// NOTE: cpu/memory/network/temperature use polling Process calls (same
// mechanism Waybar used under the hood) rather than a native Quickshell
// service, since Quickshell doesn't ship one for those. Workspaces/window
// and audio use real Quickshell services (Hyprland, Pipewire) which are
// event-driven, not polled.

import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Services.Mpris
import QtQuick
import QtQuick.Layouts

Scope {
    id: root

    // ---- Theme ----
    // Fallbacks are Catppuccin Mocha. matugen rewrites
    // ~/.local/state/quickshell/colors.json per wallpaper (see colorsFile
    // below); these bindings pick the palette up live when it changes.
    property var palette: ({})
    property color colBg: palette.colBg ? palette.colBg : "#1e1e2e"      // base
    property color colFg: palette.colFg ? palette.colFg : "#cdd6f4"      // text
    property color colBlue: palette.colBlue ? palette.colBlue : "#89b4fa"    // accent / active border
    // Semantic state colors stay locked to Catppuccin Mocha; matugen only
    // drives background/foreground/accent so states remain distinguishable.
    property color colGreen: "#a6e3a1"   // ok / connected
    property color colRed: "#f38ba8"     // urgent / critical
    property color colWarn: "#fab387"    // warning tier
    readonly property color colMuted: "#7f849c" // secondary text

    // Crossfade the palette-driven tokens when matugen rewrites colors.json.
    Behavior on colBg { ColorAnimation { duration: 450; easing.type: Easing.InOutQuad } }
    Behavior on colFg { ColorAnimation { duration: 450; easing.type: Easing.InOutQuad } }
    Behavior on colBlue { ColorAnimation { duration: 450; easing.type: Easing.InOutQuad } }
    readonly property string fontFamily: "JetBrainsMono Nerd Font" 

    // ---- UI scale -------------------------------------------------------
    // The shell is pinned to DP-3, a 34" 3440x1440 panel that is physically
    // denser than the 1080p reference display, so identical pixel sizes read
    // smaller there. Quickshell's ScreenInfo exposes physicalPixelDensity
    // (device px per mm), so derive the factor from the real panels instead of
    // guessing: panel DPI / reference DPI. Set uiScaleOverride to anything
    // > 0 (e.g. 1.12 or 1.25) to pin it by hand; 0 = automatic.
    readonly property var shellScreen: Quickshell.screens.find(s => s.name === "DP-3")
    readonly property var refScreen: Quickshell.screens.find(s => s.name === "HDMI-A-1")
    readonly property real uiScaleAuto: {
        const target = shellScreen ? shellScreen.physicalPixelDensity : 0
        const ref = refScreen ? refScreen.physicalPixelDensity : (96 / 25.4)
        if (!target || !ref) return 1.0
        // Clamp: never shrink below 1, never balloon past 1.4.
        return Math.max(1.0, Math.min(1.4, target / ref))
    }
    property real uiScaleOverride: 0.0
    readonly property real uiScale: uiScaleOverride > 0
        ? uiScaleOverride
        : Math.round(uiScaleAuto * 100) / 100

    readonly property int fontSize: Math.round(13 * uiScale)
    FileView {
        id: colorsFile
        path: "/home/nykot/.local/state/quickshell/colors.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                root.palette = JSON.parse(text())
            } catch (e) {
                console.warn("shell.qml: failed to parse colors.json:", e)
            }
        }
    }
    // ---- State ----
    property string exchangeText: "…"
    readonly property var barPlayer: Mpris.players.values.length > 0 ? Mpris.players.values[0] : null
    property real cpuUsage: 0
    property real memUsage: 0
    property real tempC: 0
    property real gpuUsage: 0
    property real gpuTempC: 0
    property real memUsedGiB: 0
    property real memTotalGiB: 0
    property real gpuVramUsedGiB: 0
    property real gpuVramTotalGiB: 0
    property real gpuPowerW: 0
    property real diskRootFreeGiB: 0
    property real diskGamesFreeGiB: 0
    // hwmon indices renumber across reboots; resolved once at startup below.
    property string cpuTempPath: ""
    property string gpuTempPath: ""
    property string gpuPowerPath: ""
    property string netText: "󰤭 Disconnected"

    // ---- System identity (filled once at startup by sysInfoProc) ----
    property string sysHostname: ""
    property string sysDistro: ""
    property string sysKernel: ""

    // ---- Printbar (printer) state ----
    // Native port of the mryll/printbar Omarchy widget. Data comes from the
    // `printbar <name> --json` CLI (AUR: printbar-bin) polled every 30s.
    property string printPrinterName: "office"   // [printer.<name>] in ~/.config/printbar/config.toml
    property var printReport: null
    property string printStatus: ""
    property string printSeverity: "ok"
    property int printJobCount: 0
    property string printDisplay: ""
    property string printError: ""
    property bool printPopupOpen: false
    property string printUpdated: ""
    property real printSpinAngle: 0

    readonly property bool printUrgent: root.printSeverity === "critical"
        || root.printSeverity === "offline" || root.printSeverity === "error"
    readonly property bool printPrinting: root.printStatus === "printing"
        || root.printJobCount > 0

    function printStatusLabel() {
        const s = root.printStatus;
        return s ? s.charAt(0).toUpperCase() + s.slice(1) : "Unknown";
    }
    function printSeverityColor(sev) {
        if (sev === "critical" || sev === "error" || sev === "offline") return root.colRed;
        if (sev === "warn") return root.colWarn;
        if (sev === "unknown") return "#7f849c";        // Catppuccin overlay1
        return root.colFg;
    }
    function printSupplyLabel(s) {
        const c = s.color || "";
        if (c === "black") return "Black";
        if (c === "cyan") return "Cyan";
        if (c === "magenta") return "Magenta";
        if (c === "yellow") return "Yellow";
        if (c === "tri-color") return "Tri-color";
        if (c === "photo") return "Photo";
        if (s.kind === "drum") return "Drum";
        if (s.kind === "waste") return "Waste";
        return s.name || "?";
    }
    function printLevelText(e) {
        if (e.level_pct !== null && e.level_pct !== undefined) return e.level_pct + "%";
        if (e.level === "no-restriction") return "∞";
        if (e.level === "some-remaining") return "ok";
        return "?";
    }
    function openPrinterEws() {
        const u = root.printReport && root.printReport.ews_url
            ? String(root.printReport.ews_url) : "";
        if (/^https?:\/\//i.test(u)) Qt.openUrlExternally(u);
    }

    PanelWindow {
        id: bar
        // Pin to your ultrawide only. If you ever want it on both monitors,
        // swap this single PanelWindow for a Variants{model: Quickshell.screens}
        // loop like the Quickshell docs show, filtering modelData.name.
        screen: Quickshell.screens.find(s => s.name === "DP-3") ?? Quickshell.screens[0]

        // ---- Shim surface for borrowed Omarchy widgets (portwatch) ----
        // Widget.qml/PortsPopup.qml expect these on `bar` the way Omarchy's
        // own Bar.qml provides them; this PanelWindow doesn't have that API
        // natively, so we add the minimum needed here rather than fork the
        // widgets to accept a plain object.
        property bool vertical: false
        property int barSize: Math.round(26 * root.uiScale)
        property string position: "top"
        property color foreground: root.colFg
        property color background: root.colBg
        property color accent: root.colBlue
        property color danger: root.colRed
        property color warn: root.colWarn
        property color muted: root.colMuted
        property string fontFamily: root.fontFamily
        property var activePopout: null
        function requestPopout(key) { bar.activePopout = key }
        function releasePopout(key) { if (bar.activePopout === key) bar.activePopout = null }

        anchors {
            top: true
            left: true
            right: true
        }
        // Matches your CSS: floating bar, not edge-to-edge (2560 wide,
        // centered horizontally on the 3440px monitor, 8px top margin).
        implicitHeight: Math.round(51 * root.uiScale)
        margins {
            top: Math.round(8 * root.uiScale)
            left: 440    // (3440 - 2560) / 2 -> centers the 2560px bar
            right: 440
        }
        color: "transparent"
        exclusiveZone: implicitHeight // reserve space like Waybar did

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(root.colBg.r, root.colBg.g, root.colBg.b, 0.9) // was fixed Mocha navy
            radius: 15
            border.color: Qt.rgba(root.colBlue.r, root.colBlue.g, root.colBlue.b, 0.55)
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Math.round(10 * root.uiScale)
                anchors.rightMargin: Math.round(10 * root.uiScale)
                spacing: Math.round(10 * root.uiScale)

                // ---------------- LEFT: workspaces + window title ----------------
                Item {
                    id: wsHost
                    implicitWidth: wsRow.implicitWidth
                    implicitHeight: 26

                    readonly property var activeItem: {
                        const ws = Hyprland.focusedWorkspace
                        const list = Hyprland.workspaces.values
                        const idx = ws ? list.findIndex(w => w.id === ws.id) : -1
                        const n = wsRow.children.length
                        return (idx >= 0 && idx < n) ? wsRow.children[idx] : null
                    }

                    Rectangle {
                        id: wsPill
                        height: parent.height
                        radius: 6
                        width: parent.activeItem ? parent.activeItem.width : 0
                        x: parent.activeItem ? parent.activeItem.x : 0
                        color: Qt.rgba(root.colBlue.r, root.colBlue.g, root.colBlue.b, 0.14)
                        border.width: 1
                        border.color: Qt.rgba(root.colBlue.r, root.colBlue.g, root.colBlue.b, 0.55)
                        Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
                        Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
                    }

                    RowLayout {
                        id: wsRow
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        Repeater {
                            model: Hyprland.workspaces.values
                            delegate: Item {
                                id: wsItem
                                required property var modelData
                                readonly property bool active: Hyprland.focusedWorkspace?.id === modelData.id
                                readonly property bool occupied: modelData.toplevels
                                    ? modelData.toplevels.values.length > 0 : false
                                implicitWidth: label.implicitWidth + 14
                                implicitHeight: 26

                                Rectangle {
                                    anchors.fill: parent
                                    radius: 6
                                    color: Qt.rgba(1, 1, 1, 0.08)
                                    opacity: (wsMouse.containsMouse && !wsItem.active) ? 1 : 0
                                    Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                }

                                Text {
                                    id: label
                                    anchors.centerIn: parent
                                    text: modelData.name
                                    color: active ? root.colBlue : root.colFg
                                    font.family: root.fontFamily
                                    font.pixelSize: root.fontSize
                                    Behavior on color { ColorAnimation { duration: 140 } }
                                }

                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 1
                                    width: 3
                                    height: 3
                                    radius: 1.5
                                    visible: modelData.urgent || wsItem.occupied
                                    color: modelData.urgent ? root.colRed : root.colBlue
                                }

                                MouseArea {
                                    id: wsMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Hyprland.dispatch("hl.dsp.focus({workspace = " + modelData.id + "})")
                                }
                            }
                        }
                    }
                }

                Text {
                    text: Hyprland.activeToplevel?.title ?? ""
                    color: root.colFg
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                    elide: Text.ElideRight
                    Layout.maximumWidth: 560
                }

                Item { Layout.fillWidth: true; implicitHeight: 26 }

                // ---------------- RIGHT: exchange, audio, net, cpu, mem, temp, tray ----------------
                Text {
                    text: root.exchangeText
                    color: root.colGreen
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                }

                Item {
                    id: audioReadout
                    implicitWidth: audioText.implicitWidth + 10
                    implicitHeight: 26

                    Rectangle {
                        anchors.fill: parent
                        radius: 8
                        color: Qt.rgba(root.colFg.r, root.colFg.g, root.colFg.b, 0.10)
                        opacity: (audioHover.hovered || audioPanel.open) ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    }
                    Text {
                        id: audioText
                        anchors.centerIn: parent
                        readonly property var sink: Pipewire.defaultAudioSink
                        text: {
                            if (!sink || !sink.audio) return "";
                            const pct = Math.round(sink.audio.volume * 100) + "%";
                            return (sink.audio.muted ? "\uF026  " : "\uF028  ") + pct;
                        }
                        color: root.colFg
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 1
                        width: (audioHover.hovered || audioPanel.open) ? 12 : 0
                        height: 2
                        radius: 1
                        color: root.colBlue
                        Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    }
                    HoverHandler { id: audioHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: audioPanel.toggle()
                    }
                }

                Item {
                    implicitWidth: netLabel.width + 12
                    implicitHeight: 26

                    Rectangle {
                        anchors.fill: parent
                        radius: 8
                        color: Qt.rgba(root.colFg.r, root.colFg.g, root.colFg.b, 0.10)
                        opacity: netHover.hovered ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    }

                    Text {
                        id: netLabel
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, 120)
                        text: root.netText
                        color: root.colFg
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize
                        elide: Text.ElideRight
                        HoverHandler { id: netHover }
                    }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 1
                        width: netHover.hovered ? 12 : 0
                        height: 2
                        radius: 1
                        color: root.colBlue
                        Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: netEditorProc.running = true
                    }
                }

                // ---------------- Portwatch Widget ----------------
                // Real upstream component (Widget.qml + PortsPopup.qml from
                // ZerubbabelT/portwatch), not a reimplementation. bar: bar
                // supplies the extra properties/functions added above.
                //
                // Widget.qml has no MouseArea of its own -- it's designed to
                // be wrapped by Omarchy's WidgetButton, which supplies the
                // click handling and calls triggerPress()/toggle() for it.
                // We don't have WidgetButton, so we add the click handler
                // here instead.
                Widget {
                    id: portWidgetInstance
                    bar: bar
                    moduleName: "portwatch"
                    uiScale: root.uiScale

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: portWidgetInstance.toggle()
                    }
                }

                // ---------------- Printbar (printer) ----------------
                // Native port of the mryll/printbar Omarchy widget: polls
                // `printbar <name> --json`, shows a printer glyph (muted when
                // idle, urgent when the printer needs attention, job count
                // while printing). Left click toggles the panel, right click
                // opens the printer web panel (EWS), middle click refreshes.
                Item {
                    id: printArea
                    implicitWidth: printGlyph.implicitWidth + 10
                    implicitHeight: 26

                    Rectangle {
                        anchors.fill: parent
                        radius: 8
                        color: Qt.rgba(root.colFg.r, root.colFg.g, root.colFg.b, 0.10)
                        opacity: (printMouse.containsMouse || root.printPopupOpen) ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    }

                    Text {
                        id: printGlyph
                        anchors.centerIn: parent
                        text: (root.printPrinting && root.printJobCount > 0)
                            ? "󰐪 " + root.printJobCount : "󰐪"
                        color: root.printUrgent ? root.colRed
                             : root.printPrinting ? root.colFg : "#7f849c"
                        font.family: root.fontFamily
                        font.pixelSize: root.fontSize
                    }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 1
                        width: (printMouse.containsMouse || root.printPopupOpen) ? 12 : 0
                        height: 2
                        radius: 1
                        color: root.colBlue
                        Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    }
                    MouseArea {
                        id: printMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                        onClicked: (mouse) => {
                            if (mouse.button === Qt.RightButton) root.openPrinterEws();
                            else if (mouse.button === Qt.MiddleButton) printProc.running = true;
                            else root.printPopupOpen = !root.printPopupOpen;
                        }
                    }
                }

                // CPU/MEM/TEMP readouts moved to the Performance tab; the
                // dashboard trigger turns red on a >=85C thermal alert.

                // ---------------- Dock (inline icon cluster) ----------------
                // Previously a 48px left-edge sidebar; now embedded at the end
                // of the bar's right section, freeing the screen space.
                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredHeight: Math.round(32 * root.uiScale)
                    implicitWidth: barDock.implicitWidth + Math.round(12 * root.uiScale)
                    radius: 10
                    color: Qt.rgba(1, 1, 1, 0.04)

                    Dock {
                        id: barDock
                        anchors.centerIn: parent
                        anchorWindow: bar
                        colBg: root.colBg
                        colFg: root.colFg
                        colBlue: root.colBlue
                        colRed: root.colRed
                        fontFamily: root.fontFamily
                        uiScale: root.uiScale

                        thermalAlert: root.tempC >= 85 || root.gpuTempC >= 85
                        dashboard: dashboardPanel
                        notifications: notificationPanel
                        inspector: windowInspectorPanel
                        wallpapers: wallpaperPanel
                        launcher: launcherPanel
                    }
                }
            }

            // Centre pill: anchored to the bar itself (not to the flexible
            // spacer), so it sits at the true bar centre and never drifts when
            // the window title changes length.
            Rectangle {
                id: centerPill
                z: 2
                anchors.centerIn: parent
                height: 26
                width: Math.min(centerLabel.implicitWidth + 20, 400)
                radius: 10
                color: Qt.rgba(1, 1, 1, 0.04)

                property int tick: 0
                Timer {
                    interval: 1000
                    running: true
                    repeat: true
                    triggeredOnStart: true
                    onTriggered: centerPill.tick++
                }

                readonly property bool hasTrack: !!(root.barPlayer && root.barPlayer.isPlaying)

                Text {
                    id: centerLabel
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, 380)
                    text: {
                        centerPill.tick
                        const pl = root.barPlayer
                        if (pl && pl.isPlaying)
                            return "♫ " + (pl.trackTitle || "Unknown") + " — " + (pl.trackArtist || "")
                        return Qt.formatDateTime(new Date(), "ddd HH:mm")
                    }
                    color: root.colMuted
                    font.family: root.fontFamily
                    font.pixelSize: Math.round(11 * uiScale)
                    elide: Text.ElideRight
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: centerPill.hasTrack
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        if (!centerPill.hasTrack) return
                        dashboardPanel.tabIndex = 1
                        dashboardPanel.open = true
                    }
                }
            }
        }
    }

    // ---------------- Printbar panel ----------------
    // Popup for the printer widget: status, the printer's own front-panel
    // words, supplies with level bars, trays and job stats. Same Catppuccin
    // card as the calendar. Anchored to the printer glyph in the bar.
    PopupWindow {
        id: printPopup
        anchor.window: bar
        anchor.rect.x: printArea.mapToItem(bar.contentItem, 0, 0).x
            + printArea.width / 2 - implicitWidth / 2
        anchor.rect.y: bar.height + 6
        implicitWidth: Math.round(300 * root.uiScale)
        implicitHeight: Math.min(Math.round(440 * root.uiScale), printPopupCol.implicitHeight + 24)
        color: "transparent"

        readonly property string popoutKey: "printer"
        property bool open: root.printPopupOpen
        property real animIn: 0
        property bool closing: false
        property bool fastClose: false
        property bool grabReady: false
        property double grabActivatedAt: 0
        property int grabClearRetries: 0
        property bool grabSuppressed: false

        function handleGrabCleared() {
            const fresh = Date.now() - printPopup.grabActivatedAt < 600
            if (fresh && printPopup.grabClearRetries < 2) {
                printPopup.grabClearRetries++
                printPopup.grabReady = false
                grabRearmTimer.restart()
                return
            }
            if (fresh) {
                printPopup.grabSuppressed = true
                return
            }
            root.printPopupOpen = false
        }

        function close() { root.printPopupOpen = false }
        function closeFast() {
            if (!printPopup.open) return
            printPopup.fastClose = true
            printPopup.close()
        }

        function state(): string {
            return "open=" + printPopup.open + " visible=" + printPopup.visible
                + " size=" + printPopup.width + "x" + printPopup.height
                + " grab=" + (printPopup.open && printPopup.grabReady && !printPopup.grabSuppressed)
                + " suppressed=" + printPopup.grabSuppressed
        }

        visible: open || closing
        onOpenChanged: {
            if (printPopup.open) {
                fastCloseAnim.stop()
                printPopup.fastClose = false
                printPopup.closing = false
                printPopup.grabReady = false
                printPopup.grabClearRetries = 0
                printPopup.grabSuppressed = false
                grabDelay.restart()
                printPopup.animIn = 1
                bar.requestPopout(printPopup.popoutKey)
            } else {
                if (printPopup.fastClose) {
                    fastCloseAnim.stop()
                    fastCloseAnim.from = printPopup.animIn
                    fastCloseAnim.restart()
                } else {
                    printPopup.animIn = 0
                }
                printPopup.grabReady = false
                printPopup.grabClearRetries = 0
                printPopup.grabSuppressed = false
                grabDelay.stop()
                printPopup.closing = true
                printCloseTimer.restart()
                bar.releasePopout(printPopup.popoutKey)
            }
        }
        Behavior on animIn { enabled: !printPopup.fastClose; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.004 } }
        Timer { id: printCloseTimer; interval: 340; onTriggered: printPopup.closing = false }
        NumberAnimation {
            id: fastCloseAnim
            target: printPopup
            property: "animIn"
            to: 0
            duration: 100
            easing.type: Easing.OutCubic
            onFinished: printPopup.fastClose = false
        }
        Timer { id: grabDelay; interval: 160; onTriggered: printPopup.grabReady = true }
        Connections {
            target: bar
            ignoreUnknownSignals: true
            function onActivePopoutChanged() {
                if (printPopup.open && bar.activePopout !== printPopup.popoutKey)
                    printPopup.closeFast()
            }
        }
        HyprlandFocusGrab {
            active: printPopup.open && printPopup.grabReady && !printPopup.grabSuppressed
            windows: [printPopup, bar]
            onActiveChanged: if (active) printPopup.grabActivatedAt = Date.now()
            onCleared: printPopup.handleGrabCleared()
        }
        Timer { id: grabRearmTimer; interval: 200; onTriggered: printPopup.grabReady = true }

        IpcHandler {
            target: "zeru.printer"
            function open(): void { root.printPopupOpen = true }
            function close(): void { root.printPopupOpen = false }
            function toggle(): void { root.printPopupOpen = !root.printPopupOpen }
            function state(): string { return printPopup.state() }
        }

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(root.colBg.r, root.colBg.g, root.colBg.b, 1.0)
            radius: 14
            border.color: Qt.rgba(root.colBlue.r, root.colBlue.g, root.colBlue.b, 0.55)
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
            opacity: Math.min(1, Math.max(0, printPopup.animIn))
            scale: 0.88 + 0.12 * printPopup.animIn
            transformOrigin: Item.Top
            transform: Translate { y: (1 - printPopup.animIn) * -14 }

            Column {
                id: printPopupCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                // ---- Header: brand + status ----------------
                Row {
                    width: parent.width
                    spacing: 8
                    Text {
                        text: "󰐪"
                        color: root.printUrgent ? root.colRed
                             : root.printPrinting ? root.colBlue : root.colFg
                        font.family: root.fontFamily
                        font.pixelSize: Math.round(16 * uiScale)
                    }
                    Column {
                        spacing: 2
                        Text {
                            text: root.printReport
                                ? (root.printReport.model || root.printReport.name || "Printer")
                                : "Printer"
                            color: root.colFg
                            font.family: root.fontFamily
                            font.bold: true
                            font.pixelSize: root.fontSize
                        }
                        Text {
                            text: root.printStatusLabel()
                            color: root.printSeverityColor(root.printSeverity)
                            font.family: root.fontFamily
                            font.pixelSize: Math.round(11 * uiScale)
                        }
                    }
                }

                // ---- Front-panel words ----------------
                Text {
                    visible: root.printDisplay !== ""
                    width: parent.width
                    text: root.printDisplay
                    color: root.colFg
                    opacity: 0.8
                    wrapMode: Text.WordWrap
                    font.family: root.fontFamily
                    font.pixelSize: Math.round(11 * uiScale)
                }

                Text {
                    visible: !root.printReport && root.printError === ""
                    text: "No printer data"
                    color: "#7f849c"
                    font.family: root.fontFamily
                    font.pixelSize: Math.round(11 * uiScale)
                }

                // ---- Supplies ----------------
                Text {
                    visible: root.printReport && root.printReport.supplies
                        && root.printReport.supplies.length > 0
                    text: "SUPPLIES"
                    color: "#7f849c"
                    font.family: root.fontFamily
                    font.pixelSize: Math.round(10 * uiScale)
                    font.bold: true
                }
                Repeater {
                    visible: count > 0
                    model: root.printReport && root.printReport.supplies
                        ? root.printReport.supplies : []
                    delegate: Row {
                        required property var modelData
                        readonly property real lvl: (modelData.level_pct != null)
                            ? Math.max(0, Math.min(100, Number(modelData.level_pct))) : 100
                        width: 276
                        spacing: 8
                        Text {
                            text: root.printSupplyLabel(modelData)
                            color: root.colFg
                            font.family: root.fontFamily
                            font.pixelSize: Math.round(11 * uiScale)
                            width: 70
                            elide: Text.ElideRight
                        }
                        Rectangle {
                            width: 130
                            height: 8
                            anchors.verticalCenter: parent.verticalCenter
                            radius: 4
                            color: Qt.rgba(0.16, 0.16, 0.22, 1)
                            border.color: root.printSeverityColor(modelData.state || "ok")
                            border.width: 1
                            Rectangle {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width * (parent.parent.lvl / 100)
                                Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                                height: parent.height - 2
                                radius: 3
                                color: root.printSeverityColor(modelData.state || "ok")
                            }
                        }
                        Text {
                            text: root.printLevelText(modelData)
                            color: root.printSeverityColor(modelData.state || "ok")
                            font.family: root.fontFamily
                            font.pixelSize: Math.round(11 * uiScale)
                            width: 34
                            horizontalAlignment: Text.AlignRight
                        }
                    }
                }

                // ---- Trays ----------------
                Text {
                    visible: root.printReport && root.printReport.trays
                        && root.printReport.trays.length > 0
                    text: "TRAYS"
                    color: "#7f849c"
                    font.family: root.fontFamily
                    font.pixelSize: Math.round(10 * uiScale)
                    font.bold: true
                }
                Repeater {
                    visible: count > 0
                    model: root.printReport && root.printReport.trays
                        ? root.printReport.trays : []
                    delegate: Text {
                        required property var modelData
                        width: 276
                        text: (modelData.name || "Tray") + " · " + (modelData.media || "?")
                        color: root.colFg
                        opacity: 0.85
                        font.family: root.fontFamily
                        font.pixelSize: Math.round(11 * uiScale)
                    }
                }

                // ---- Jobs / impressions ----------------
                Row {
                    visible: root.printJobCount > 0
                        || (root.printReport && root.printReport.impressions !== null
                            && root.printReport.impressions !== undefined)
                    width: parent.width
                    spacing: 12
                    Text {
                        text: root.printJobCount > 0
                            ? root.printJobCount + " job" + (root.printJobCount === 1 ? "" : "s") + " in queue"
                            : ""
                        color: root.colFg
                        font.family: root.fontFamily
                        font.pixelSize: Math.round(11 * uiScale)
                    }
                    Text {
                        text: root.printReport && root.printReport.impressions !== null
                            && root.printReport.impressions !== undefined
                            ? root.printReport.impressions.toLocaleString() + " total impressions"
                            : ""
                        color: "#7f849c"
                        font.family: root.fontFamily
                        font.pixelSize: Math.round(11 * uiScale)
                    }
                }

                // ---- Error / last update / refresh ----------------
                Text {
                    visible: root.printError !== ""
                    width: parent.width
                    text: root.printError
                    color: root.colRed
                    wrapMode: Text.WordWrap
                    font.family: root.fontFamily
                    font.pixelSize: Math.round(10 * uiScale)
                }
                RowLayout {
                    width: parent.width
                    Text {
                        text: root.printUpdated !== "" ? "updated " + root.printUpdated : ""
                        color: "#7f849c"
                        font.family: root.fontFamily
                        font.pixelSize: Math.round(10 * uiScale)
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: "󰑐"
                        color: root.colBlue
                        font.family: root.fontFamily
                        font.pixelSize: Math.round(12 * uiScale)
                        rotation: root.printSpinAngle
                        NumberAnimation {
                            id: printSpin
                            target: root
                            property: "printSpinAngle"
                            from: 0
                            to: 360
                            duration: 450
                            easing.type: Easing.OutCubic
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.printSpinAngle = 0
                                printSpin.restart()
                                printProc.running = true
                            }
                        }
                    }
                }
            }
        }
    }

    // ---------------- Caelestia-style overlays ----------------
    // Big corner clock + the bar-anchored popups. The dock itself now lives
    // inline in the bar (see barDock above); popups anchor to the bar window.

    BigClock {
        id: bigClockPanel
        colBg: root.colBg
        colFg: root.colFg
        colBlue: root.colBlue
        fontFamily: root.fontFamily
        uiScale: root.uiScale
        anchorWindow: bar
    }

    Dashboard {
        id: dashboardPanel
        colBg: root.colBg
        colFg: root.colFg
        colBlue: root.colBlue
        colGreen: root.colGreen
        colRed: root.colRed
        colWarn: root.colWarn
        fontFamily: root.fontFamily
        uiScale: root.uiScale

        anchorWindow: bar

        cpuUsage: root.cpuUsage
        memUsage: root.memUsage
        tempC: root.tempC
        gpuUsage: root.gpuUsage
        gpuTempC: root.gpuTempC
        memUsedGiB: root.memUsedGiB
        memTotalGiB: root.memTotalGiB
        gpuVramUsedGiB: root.gpuVramUsedGiB
        gpuVramTotalGiB: root.gpuVramTotalGiB
        gpuPowerW: root.gpuPowerW
        diskRootFreeGiB: root.diskRootFreeGiB
        diskGamesFreeGiB: root.diskGamesFreeGiB
        sysHostname: root.sysHostname
        sysDistro: root.sysDistro
        sysKernel: root.sysKernel
    }

    NotificationPanel {
        id: notificationPanel
        colBg: root.colBg
        colFg: root.colFg
        colBlue: root.colBlue
        colGreen: root.colGreen
        colRed: root.colRed
        fontFamily: root.fontFamily
        uiScale: root.uiScale

        anchorWindow: bar
    }

    WindowInspector {
        id: windowInspectorPanel
        colBg: root.colBg
        colFg: root.colFg
        colBlue: root.colBlue
        colRed: root.colRed
        colGreen: root.colGreen
        fontFamily: root.fontFamily
        uiScale: root.uiScale

        anchorWindow: bar
    }

    AudioPanel {
        id: audioPanel
        colBg: root.colBg
        colFg: root.colFg
        colBlue: root.colBlue
        colGreen: root.colGreen
        colRed: root.colRed
        fontFamily: root.fontFamily
        uiScale: root.uiScale

        anchorWindow: bar
    }

    Launcher {
        id: launcherPanel
        colBg: root.colBg
        colFg: root.colFg
        colBlue: root.colBlue
        colRed: root.colRed
        colMuted: root.colMuted
        fontFamily: root.fontFamily
        uiScale: root.uiScale

        anchorWindow: bar
    }

    WallpaperPanel {
        id: wallpaperPanel
        colBg: root.colBg
        colFg: root.colFg
        colBlue: root.colBlue
        colRed: root.colRed
        fontFamily: root.fontFamily
        uiScale: root.uiScale

        anchorWindow: bar
    }

    // ---------------- Data sources ----------------

    // Pipewire needs one of its nodes tracked to stay bound/reactive.
    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource]
    }

    // Exchange rate — same script you already had, run every 10 min.
    Process {
        id: exchangeProc
        command: ["python3", Quickshell.env("HOME") + "/scripts/exchange_rate.py"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text);
                    root.exchangeText = data.text ?? this.text.trim();
                } catch (e) {
                    root.exchangeText = this.text.trim();
                }
            }
        }
    }
    Timer {
        interval: 600000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: exchangeProc.running = true
    }

    // CPU usage — reads /proc/stat twice, diffs it.
    property var _prevCpu: null
    Process {
        id: cpuProc
        command: ["sh", "-c", "grep '^cpu ' /proc/stat"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = this.text.trim().split(/\s+/).slice(1).map(Number);
                const idle = parts[3] + parts[4];
                const total = parts.reduce((a, b) => a + b, 0);
                if (root._prevCpu) {
                    const dIdle = idle - root._prevCpu.idle;
                    const dTotal = total - root._prevCpu.total;
                    root.cpuUsage = dTotal > 0 ? 100 * (1 - dIdle / dTotal) : 0;
                }
                root._prevCpu = { idle, total };
            }
        }
    }
    Timer {
        interval: 2000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: cpuProc.running = true
    }

    // Memory usage — /proc/meminfo.
    Process {
        id: memProc
        command: ["sh", "-c", "grep -E '^(MemTotal|MemAvailable):' /proc/meminfo"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = this.text.trim().split("\n");
                const vals = {};
                for (const l of lines) {
                    const [k, v] = l.split(":");
                    vals[k.trim()] = parseInt(v);
                }
                if (vals.MemTotal) {
                    root.memUsage = 100 * (1 - vals.MemAvailable / vals.MemTotal);
                    root.memTotalGiB = vals.MemTotal / 1048576;
                    root.memUsedGiB = (vals.MemTotal - vals.MemAvailable) / 1048576;
                }
            }
        }
    }
    Timer {
        interval: 5000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: memProc.running = true
    }

    // Sensors — resolved once at startup because hwmon indices renumber
    // across reboots. CPU = k10temp (Tctl). GPU = the *discrete* amdgpu at
    // PCI 03:00.0; this box also exposes the Granite Ridge iGPU (76:00.0),
    // which idles, so match on the device symlink rather than taking any
    // amdgpu chip. Paths are empty strings until discovery finishes.
    Process {
        id: sensorDiscoverProc
        running: true
        command: ["sh", "-c",
            "cpu=; gpu=; gpu_power=; " +
            "for d in /sys/class/hwmon/hwmon*; do " +
            "  n=$(cat \"$d/name\" 2>/dev/null) || continue; " +
            "  case \"$n\" in " +
            "    k10temp) [ -z \"$cpu\" ] && cpu=\"$d/temp1_input\" ;; " +
            "    amdgpu) case \"$(readlink -f \"$d/device\")\" in " +
            "      *0000:03:00.0) gpu=\"$d/temp1_input\"; " +
            "        for p in \"$d/power1_average\" \"$d/power1_input\"; do " +
            "          [ -f \"$p\" ] && gpu_power=\"$p\" && break; " +
            "        done ;; " +
            "    esac ;; " +
            "  esac; " +
            "done; " +
            "echo \"cpu=$cpu\"; echo \"gpu=$gpu\"; echo \"gpu_power=$gpu_power\""]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                for (const line of this.text.trim().split("\n")) {
                    if (line.startsWith("cpu="))
                        root.cpuTempPath = line.slice(4).trim();
                    else if (line.startsWith("gpu="))
                        root.gpuTempPath = line.slice(4).trim();
                    else if (line.startsWith("gpu_power="))
                        root.gpuPowerPath = line.slice(10).trim();
                }
                if (root.cpuTempPath) tempProc.running = true;
                if (root.gpuTempPath) gpuTempProc.running = true;
            }
        }
    }

    // CPU temperature (k10temp / Tctl).
    Process {
        id: tempProc
        command: root.cpuTempPath ? ["cat", root.cpuTempPath] : ["true"]
        stdout: StdioCollector {
            onStreamFinished: root.tempC = (parseInt(this.text.trim()) || 0) / 1000
        }
    }
    Timer {
        interval: 2000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: if (root.cpuTempPath) tempProc.running = true
    }

    // GPU usage — plain 0-100 integer, no radeontop needed. card1 is the
    // discrete RX 9070 XT (PCI 03:00.0).
    Process {
        id: gpuUsageProc
        command: ["cat", "/sys/class/drm/card1/device/gpu_busy_percent"]
        stdout: StdioCollector {
            onStreamFinished: root.gpuUsage = parseInt(this.text.trim()) || 0
        }
    }
    // GPU temperature (edge sensor of the discrete amdgpu chip).
    Process {
        id: gpuTempProc
        command: root.gpuTempPath ? ["cat", root.gpuTempPath] : ["true"]
        stdout: StdioCollector {
            onStreamFinished: root.gpuTempC = (parseInt(this.text.trim()) || 0) / 1000
        }
    }
    // GPU VRAM (bytes -> GiB).
    Process {
        id: vramProc
        command: ["sh", "-c",
            "cat /sys/class/drm/card1/device/mem_info_vram_used; " +
            "cat /sys/class/drm/card1/device/mem_info_vram_total"]
        stdout: StdioCollector {
            onStreamFinished: {
                const l = this.text.trim().split("\n");
                if (l.length >= 2) {
                    root.gpuVramUsedGiB = (parseInt(l[0]) || 0) / 1073741824;
                    root.gpuVramTotalGiB = (parseInt(l[1]) || 0) / 1073741824;
                }
            }
        }
    }
    // GPU board power (amdgpu hwmon power1_average, microwatts).
    Process {
        id: gpuPowerProc
        command: root.gpuPowerPath ? ["cat", root.gpuPowerPath] : ["true"]
        stdout: StdioCollector {
            onStreamFinished: root.gpuPowerW = (parseInt(this.text.trim()) || 0) / 1000000
        }
    }
    Timer {
        interval: 2000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            gpuUsageProc.running = true;
            vramProc.running = true;
            if (root.gpuTempPath) gpuTempProc.running = true;
            if (root.gpuPowerPath) gpuPowerProc.running = true;
        }
    }

    // Free space on / and /mnt/gamedrive (bytes -> GiB), refreshed every minute.
    Process {
        id: diskProc
        command: ["sh", "-c", "df -B1 --output=avail,target / /mnt/gamedrive 2>/dev/null | tail -n +2"]
        stdout: StdioCollector {
            onStreamFinished: {
                for (const line of this.text.trim().split("\n")) {
                    const parts = line.trim().split(/\s+/);
                    if (parts.length < 2) continue;
                    const gib = (parseInt(parts[0]) || 0) / 1073741824;
                    if (parts[1] === "/") root.diskRootFreeGiB = gib;
                    else if (parts[1] === "/mnt/gamedrive") root.diskGamesFreeGiB = gib;
                }
            }
        }
    }
    Timer {
        interval: 60000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: diskProc.running = true
    }

    // Network — quick nmcli check. Wifi gets a signal-strength icon tier,
    // same as the one NetworkManager's own applet/tray icon uses, instead
    // of a single static glyph.
    function wifiIcon(signal) {
        if (signal >= 80) return "󰤨";
        if (signal >= 60) return "󰤥";
        if (signal >= 40) return "󰤢";
        if (signal >= 20) return "󰤟";
        return "󰤯";
    }
    Process { id: netEditorProc; command: ["nm-connection-editor"] }
    Process {
        id: netProc
        command: ["sh", "-c",
            "nmcli -t -f TYPE,STATE,CONNECTION dev status | grep -m1 ':connected:'"]
        stdout: StdioCollector {
            onStreamFinished: {
                const line = this.text.trim();
                if (!line) {
                    root.netText = "󰤭 Disconnected";
                    return;
                }
                const [type, , rawConn] = line.split(":");
                const conn = (rawConn || "").replace(/ connection \d+$/, "");
                if (type === "wifi") {
                    signalProc.running = true;
                    root._pendingConn = conn; // filled in once signalProc returns
                } else {
                    root.netText = "󰈀 " + conn;
                }
            }
        }
    }
    property string _pendingConn: ""
    Process {
        id: signalProc
        command: ["sh", "-c", "nmcli -t -f IN-USE,SIGNAL dev wifi list | grep '^\\*' | cut -d: -f2"]
        stdout: StdioCollector {
            onStreamFinished: {
                const signal = parseInt(this.text.trim()) || 0;
                root.netText = root.wifiIcon(signal) + " " + root._pendingConn;
            }
        }
    }
    Timer {
        interval: 5000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: netProc.running = true
    }

    // Printbar — printer status via `printbar <name> --json` (AUR: printbar-bin).
    // Configure the printer in ~/.config/printbar/config.toml, e.g.
    //   [printer.office]  host = "192.0.2.70"   (or cups = "QueueName" for USB)
    // Polled every 30s like the upstream widget; middle-click on the glyph
    // forces an immediate refresh.
    Process {
        id: printProc
        command: ["printbar", root.printPrinterName, "--json"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim());
                    if (d && d.schema_version === 1 && !d.error) {
                        root.printReport = d;
                        root.printStatus = d.status || "";
                        root.printJobCount = d.jobs || 0;
                        root.printSeverity = d.state || "ok";
                        root.printDisplay = d.display || "";
                        root.printError = "";
                        root.printUpdated = Qt.formatTime(new Date(), "HH:mm");
                    } else if (d && d.error && d.error.message) {
                        // Keep last-good data on screen; just record the reason.
                        root.printError = d.error.message;
                    }
                } catch (e) {
                    if (root.printError === "")
                        root.printError = "printbar returned unparseable output";
                }
            }
        }
    }
    Timer {
        interval: 30000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: printProc.running = true
    }

    // System identity — one-shot at startup (Dashboard's Performance tab).
    // `hostname` isn't installed everywhere (this Arch box lacks it), so fall
    // back to /etc/hostname. Keyed lines keep the parsing order-independent.
    Process {
        id: sysInfoProc
        running: true
        command: ["sh", "-c",
            "echo host=$(hostname 2>/dev/null || cat /etc/hostname); "
            + "grep -m1 '^PRETTY_NAME=' /etc/os-release; "
            + "echo kernel=$(uname -r)"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                for (const line of this.text.trim().split("\n")) {
                    if (line.startsWith("host="))
                        root.sysHostname = line.slice(5).trim();
                    else if (line.startsWith("kernel="))
                        root.sysKernel = line.slice(7).trim();
                    else if (line.startsWith("PRETTY_NAME="))
                        root.sysDistro = line.slice(12).trim().replace(/^"|"$/g, "");
                }
            }
        }
    }

}
