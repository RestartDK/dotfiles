import QtQuick
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "dkumlin.theme-toggle"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property bool dark: Commons.Color.background.hslLightness < 0.5

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  BarIconButton {
    id: button
    bar: root.bar
    slotSize: Commons.Style.bar.statusSlot
    text: root.dark ? "\uf186" : "\uf185"
    tooltipText: strings.t(root.dark ? "switchToDay" : "switchToNight")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) Commons.IpcRegistry.call(root.moduleName, "toggle", [])
    }
  }
}
