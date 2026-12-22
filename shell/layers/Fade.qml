import QtQuick
import Quickshell.Wayland
import Pond.Wallpaper as Wallpaper
import "." as Layers
import ".." as Shell
import "../settings/appearance" as Appearance

// Fades from the old layer to the new one: the wallpaper comes up over the
// windows, niri moves underneath, and it goes away again. Niri's own screen
// transition always takes half a second, and fading from a picture of the
// screen crashes Quickshell when switching quickly.
Wallpaper.Window {
  id: root
  color: "transparent"
  custom: Appearance.State.wallpaperMode === "custom"
  dimmed: Shell.Theme.translucent
  imageSource: Appearance.State.wallpaperUrl
  // Out of sight under the windows until needed, so it is ready at once.
  WlrLayershell.layer: running ? WlrLayer.Overlay : WlrLayer.Background
  WlrLayershell.namespace: "pond-layer-fade"
  readonly property bool running: Layers.State.fading === screen?.name
  onRunningChanged: if (running) fade.restart()
  Component.onCompleted: contentItem.opacity = 0
  SequentialAnimation {
    id: fade
    NumberAnimation { target: root.contentItem; property: "opacity"; to: 1; duration: 60 }
    ScriptAction { script: Layers.State.commit() }
    PauseAnimation { duration: 60 }
    NumberAnimation { target: root.contentItem; property: "opacity"; to: 0; duration: 110; easing.type: Easing.OutQuad }
    ScriptAction { script: Layers.State.fading = "" }
  }
}
