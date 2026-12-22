import QtQuick
import Quickshell
import Quickshell.Wayland
import "." as Layers
import ".." as Shell

// Shows the layer in the middle of the screen for a moment after a switch.
Scope {
  id: root
  required property var screen
  Connections {
    target: Layers.State
    function onSwitched(outputName) {
      if (outputName !== root.screen.name) return;
      feedback.active = true;
      dismissTimer.restart();
    }
  }
  Timer { id: dismissTimer; interval: 1000; onTriggered: feedback.active = false }
  LazyLoader {
    id: feedback
    PanelWindow {
      screen: root.screen
      color: "transparent"
      implicitWidth: 160 + 134; implicitHeight: 136 + 134
      BackgroundEffect.blurRegion: Shell.Theme.translucent ? card.blurRegion : null
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.namespace: "pond-layers"
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      WlrLayershell.exclusionMode: ExclusionMode.Ignore
      mask: Region {}
      Shell.Shadow {
        anchors.fill: card
        cornerRadius: card.radius
        shadows: Shell.PanelStyle.controlShadows
      }
      Shell.Card {
        id: card
        x: 67; y: 67; width: 160; height: 136
        classicColor: Shell.PanelStyle.surface
        Stack {
          id: stack
          anchors.horizontalCenter: parent.horizontalCenter
          y: 22
          sheetWidth: 64
          outputName: root.screen.name
        }
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          y: 102
          text: "Layer " + (stack.current + 1)
          color: Shell.Theme.colors.text
          font { family: Shell.Theme.fontFamily; pixelSize: 13; weight: Font.Medium }
        }
      }
    }
  }
}
