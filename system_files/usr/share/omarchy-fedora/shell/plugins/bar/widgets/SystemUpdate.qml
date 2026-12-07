import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "omarchy.system-update"

  property bool updateAvailable: false
  // What kind of update, for the tooltip: the OS image itself can be pending
  // from the registry, or already staged and waiting on a reboot.
  property bool imageAvailable: false
  property bool imageStaged: false
  // A refresh asked for while a check is running (say, the network coming back
  // during a check that started offline) runs once that check exits.
  property bool refreshPending: false

  function refresh() {
    if (updateProc.running) refreshPending = true
    else updateProc.running = true
  }

  function clear() { updateAvailable = false }

  function runUpdate() {
    if (root.bar) root.bar.run("omarchy-launch-floating-terminal-with-presentation omarchy-update")
  }

  visible: updateAvailable
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  IpcHandler {
    target: "omarchy.system-update"

    function refresh(): void {
      root.broadcast("refresh")
    }

    function clear(): void {
      root.broadcast("clear")
    }
  }

  Process {
    id: updateProc
    command: ["omarchy-update-available"]
    onRunningChanged: {
      if (!running) return
      root.imageAvailable = false
      root.imageStaged = false
    }
    onExited: function(exitCode) {
      root.updateAvailable = exitCode === 0
      if (root.refreshPending) {
        root.refreshPending = false
        Qt.callLater(root.refresh)
      }
    }
    // omarchy-update-available names the OS-image state in its output; app
    // ids are the other lines and need no parsing.
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var out = String(text || "")
        root.imageStaged = out.indexOf("OS image staged:") !== -1
        root.imageAvailable = out.indexOf("OS image update available") !== -1
      }
    }
  }

  // Recheck as soon as NetworkManager reports full internet connectivity, so a
  // check that ran before Wi-Fi came up doesn't hide the icon for six hours.
  readonly property bool online: Networking.connectivity === NetworkConnectivity.Full
  onOnlineChanged: if (online) root.refresh()

  Timer {
    interval: 21600000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\uf021"
    slotSize: Style.bar.statusSlot
    fontSize: Style.font.caption
    tooltipText: root.imageStaged
      ? "OS image staged: reboot to apply"
      : (root.imageAvailable ? "OS image update available" : "Pending app updates")
    onPressed: root.runUpdate()
  }
}
