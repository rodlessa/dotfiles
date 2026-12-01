pragma Singleton
import QtQuick

// Minimal stand-in for Omarchy's qs.Commons.Style. Only hoverFillFor is
// used by PortsPopup.qml (for the row-hover highlight) -- add more here
// only if other borrowed widgets need them.
QtObject {
    function hoverFillFor(fg, accent, urgent) {
        return Qt.rgba(accent.r, accent.g, accent.b, 0.10)
    }
}
