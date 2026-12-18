import Quickshell
import Quickshell.Wayland
import qs.components.containers
import qs.services

// Asks for the password of sudo, in the middle of the focused screen.
StyledWindow {
    name: "updates-password"
    screen: Quickshell.screens.find(s => Hypr.monitorFor(s) === Hypr.focusedMonitor) ?? Quickshell.screens[0]
    implicitWidth: content.implicitWidth
    implicitHeight: content.implicitHeight

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.exclusionMode: ExclusionMode.Ignore

    UpdatesPassword {
        id: content

        anchors.fill: parent
    }
}
