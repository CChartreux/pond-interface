import QtQuick
import "." as Layers
import ".." as Shell

// Shows which layer the display is on while layers are in use. Click for the
// next one, or scroll.
Shell.Card {
  id: root
  property string outputName: ""
  property bool compact: true
  visible: Layers.State.usedOn(outputName)
  width: compact ? 48 : Shell.Theme.sidebarCardExpandedWidth
  height: 48
  Accessible.role: Accessible.Button
  Accessible.name: "Layer " + (stack.current + 1) + " of " + Layers.State.count
  Accessible.onPressAction: next()
  function next() { Layers.State.go((Layers.State.currentOn(Shell.NiriMsg.focusedOutputName) + 1) % Layers.State.count, false); }
  Stack {
    id: stack
    x: root.compact ? (root.width - width) / 2 : 16
    anchors.verticalCenter: parent.verticalCenter
    outputName: root.outputName
  }
  Text {
    visible: !root.compact
    x: 52
    anchors.verticalCenter: parent.verticalCenter
    text: "Layer " + (stack.current + 1)
    color: Shell.Theme.sidebarForeground
    font { family: Shell.Theme.fontFamily; pixelSize: 13; weight: Font.Medium }
  }
  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: root.next()
    onWheel: event => { if (event.angleDelta.y) Layers.State.step(event.angleDelta.y > 0 ? 1 : -1, false); }
  }
}
