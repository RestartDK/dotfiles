import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "dkumlin.named-workspaces"

  readonly property var names: ["B", "E", "S", "T"]

  readonly property var monitor: {
    var window = root.QsWindow.window
    var screen = window ? window.screen : null
    return screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor
  }

  function workspaceNamed(name) {
    var values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) {
      if (values[i].name === name) return values[i]
    }
    return null
  }

  function modeGlyph(mode) {
    if (mode === "scrolling") return "󰝥"
    if (mode === "floating") return "󰔶"
    return "󱓻"
  }

  readonly property real trailingGap: root.vertical || grid.implicitWidth === 0 ? 0 : Style.spaceReal(1.5)

  implicitWidth: grid.implicitWidth + trailingGap
  implicitHeight: grid.implicitHeight

  GridLayout {
    id: grid
    anchors.fill: parent
    anchors.rightMargin: root.trailingGap
    columns: root.vertical ? 1 : root.names.length
    columnSpacing: root.vertical ? 0 : Style.space(1)
    rowSpacing: root.vertical ? Style.space(2) : 0

    Repeater {
      model: root.names

      WidgetButton {
        required property string modelData

        readonly property var workspace: root.workspaceNamed(modelData)
        readonly property bool shown: workspace !== null && root.monitor !== null && root.monitor.activeWorkspace === workspace

        bar: root.bar
        hasVisualContent: workspace !== null && workspace.toplevels.values.length > 0
        text: shown ? root.modeGlyph(workspace.lastIpcObject.tiledLayout) : modelData
        horizontalMargin: 6
        verticalPadding: 6
        fixedWidth: root.vertical ? root.barSize : Style.space(20)
        fixedHeight: root.barSize
        onPressed: function() {
          Hyprland.dispatch("hl.dsp.focus({ workspace = \"name:" + modelData + "\" })")
        }
      }
    }
  }
}
