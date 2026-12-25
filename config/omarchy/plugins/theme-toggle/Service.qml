import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons

// One service for the whole session, not a switch per bar or monitor.
Item {
  id: root

  readonly property string home: Quickshell.env("HOME")
  readonly property var settings: JSON.parse(configFile.text || "{}")
  readonly property bool syncGtk: {
    if (!settings.gtkPath || !gtkSettings.text) return false
    try { return JSON.parse(gtkSettings.text).frameworks?.gtk === true }
    catch (error) { console.warn("Invalid Hyprchroma settings:", error); return false }
  }
  property string pending: ""
  property string activeTheme: ""
  property bool capturing: false
  property bool covered: false
  property real coverOpacity: 1

  WatchedFile {
    id: configFile
    path: (Quickshell.env("XDG_CONFIG_HOME") || root.home + "/.config") + "/omarchy/theme-toggle.json"
  }
  WatchedFile {
    id: gtkSettings
    path: (Quickshell.env("XDG_STATE_HOME") || root.home + "/.local/state") + "/hyprchroma/settings.json"
  }
  WatchedFile {
    id: current
    path: root.home + "/.local/state/omarchy/current/theme.name"
  }

  ShellIpc {
    target: "dkumlin.theme-toggle"
    function toggle(): void {
      Quickshell.execDetached([root.settings.darkman, "toggle"])
    }
    function apply(mode: string): void {
      initialMode.superseded = true
      root.request(mode)
    }
  }

  // Darkman may have announced its mode before the shell loaded this plugin.
  Process {
    id: initialMode
    property bool superseded: false
    command: [root.settings.darkman, "get"]
    running: !!root.settings.darkman
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (!initialMode.superseded) root.request(text.trim())
    }
  }

  function request(mode) {
    if (mode !== "light" && mode !== "dark") return
    if (!settings[mode]) return
    pending = settings[mode]
    if (!activeTheme) startNext()
  }

  function startNext() {
    // Keep only the latest request during a switch. Reapplying the current
    // theme would cycle its wallpaper instead of changing the mode.
    activeTheme = pending
    pending = ""
    if (!activeTheme || activeTheme === current.text.trim()) {
      activeTheme = ""
      return
    }
    if (IpcRegistry.call("lock", "isLocked", []).output !== "false" || Style.duration(260) === 0) {
      applyTheme()
      return
    }
    coverOpacity = 1
    capturing = true
    covered = true
  }

  function applyTheme() {
    capturing = false
    const env = { OMARCHY_THEME_SYNC_FROM: "local", OMARCHY_THEME_WAIT: "1" }
    if (syncGtk) env.PATH = settings.gtkPath + ":" + Quickshell.env("PATH")
    change.environment = env
    change.exec(["omarchy", "theme", "set", activeTheme])
  }

  Process {
    id: change
    onExited: function(code) {
      if (code !== 0) console.warn("Could not apply theme", root.activeTheme, code)
      if (root.covered) fade.start()
      else root.startNext()
    }
  }

  Variants {
    id: covers
    model: root.covered ? Quickshell.screens : []

    PanelWindow {
      required property var modelData
      readonly property bool ready: still.hasContent
      screen: modelData
      color: "transparent"
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      mask: Region {}
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      // Use Omarchy's no-animation layer rule; only the still should fade.
      WlrLayershell.namespace: "omarchy-restart-cover"

      ScreencopyView {
        id: still
        anchors.fill: parent
        captureSource: modelData
        paintCursor: false
        opacity: root.coverOpacity
      }
    }
  }

  readonly property bool ready: covers.instances.length > 0 && covers.instances.every(panel => panel.ready)
  onReadyChanged: if (ready && capturing) applyTheme()

  // A sleeping output must not delay the switch or capture a late frame.
  Timer {
    running: root.capturing
    interval: 600
    onTriggered: {
      root.covered = false
      root.applyTheme()
    }
  }

  // Release the desktop even if an external application hook hangs.
  Timer {
    running: root.covered
    interval: 4000
    onTriggered: root.covered = false
  }

  NumberAnimation {
    id: fade
    target: root
    property: "coverOpacity"
    to: 0
    duration: Style.duration(260)
    easing.type: Easing.OutCubic
    onFinished: {
      root.covered = false
      Qt.callLater(root.startNext)
    }
  }
}
