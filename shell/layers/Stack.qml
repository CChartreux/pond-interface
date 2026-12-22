import QtQuick
import QtQuick.Shapes
import "." as Layers
import ".." as Shell

// The layers of a display as sheets lying on top of each other, front one first.
Item {
  id: root
  property string outputName: ""
  property real sheetWidth: 24
  readonly property real sheetHeight: sheetWidth * 0.5
  readonly property real pitch: sheetWidth * 0.27
  readonly property int current: Layers.State.currentOn(outputName)
  width: sheetWidth
  height: sheetHeight + (Layers.State.count - 1) * pitch
  Repeater {
    model: Layers.State.count
    delegate: Shape {
      id: sheet
      required property int index
      readonly property int depth: Layers.State.count - 1 - index // Draw the deepest first.
      readonly property bool shown: depth === root.current
      readonly property bool filled: (Layers.State.filled[root.outputName] ?? []).includes(depth)
      y: depth * root.pitch
      width: root.sheetWidth; height: root.sheetHeight
      preferredRendererType: Shape.CurveRenderer
      opacity: shown ? 1 : filled ? 0.55 : 0.25
      Behavior on opacity { Shell.HoverAnimation {} }
      ShapePath {
        strokeColor: Shell.Theme.sidebarForeground
        strokeWidth: Math.max(1, root.sheetWidth / 20)
        joinStyle: ShapePath.RoundJoin
        fillColor: sheet.shown ? Shell.Theme.sidebarForeground : "transparent"
        startX: sheet.width / 2; startY: 0
        PathLine { x: sheet.width; y: sheet.height / 2 }
        PathLine { x: sheet.width / 2; y: sheet.height }
        PathLine { x: 0; y: sheet.height / 2 }
        PathLine { x: sheet.width / 2; y: 0 }
      }
    }
  }
}
