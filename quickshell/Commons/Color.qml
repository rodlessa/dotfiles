pragma Singleton
import QtQuick

// Minimal stand-in for Omarchy's qs.Commons.Color, mapped onto the same
// Catppuccin Mocha values already used throughout shell.qml, so
// PortsPopup.qml (which expects this module) resolves without pulling in
// the rest of Omarchy's shell.
QtObject {
    readonly property color accent: "#89b4fa"   // matches root.colBlue
    readonly property color muted: "#7f849c"    // Catppuccin overlay1
    readonly property color urgent: "#f38ba8"   // matches root.colRed

    readonly property QtObject popups: QtObject {
        readonly property color background: Qt.rgba(0.1176, 0.1176, 0.1804, 0.97) // matches root.colBg
        readonly property color border: "#89b4fa"
        readonly property color text: "#cdd6f4" // matches root.colFg
    }
}
