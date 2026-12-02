import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root
  moduleName: "io.github.mahdjalili.omaxrs"
  ipcTarget: "io.github.mahdjalili.omaxrs"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null

  property bool running: false
  property string activeNode: "None"
  property string activeNodeId: ""
  property int socksPort: 10808
  property int httpPort: 10809
  property bool iranRouting: true
  property bool tunEnabled: false
  property string rulesSummary: ""
  property var nodes: []
  property bool busy: false
  property string statusMsg: ""

  // CLI Integration Processes
  Process {
    id: statusProc
    command: ["xrs", "status", "--json"]
    stdout: StdioCollector {
      id: statusOut
      waitForEnd: true
    }
    onExited: function(exitCode) {
      root.busy = false
      if (exitCode === 0 && statusOut.text.trim().length > 0) {
        try {
          var data = JSON.parse(statusOut.text)
          root.running = data.running === true
          root.activeNode = data.active_node_name || "None"
          root.activeNodeId = data.active_node_id || ""
          root.socksPort = data.socks_port || 10808
          root.httpPort = data.http_port || 10809
          root.iranRouting = data.iran_routing !== false
          root.tunEnabled = data.tun_enabled === true
          root.rulesSummary = (data.active_rules || []).join(", ")
          root.nodes = data.nodes || []
        } catch (e) {
          console.log("xrs JSON parse error:", e)
        }
      }
    }
  }

  Process {
    id: actionProc
    property var callback: null
    property bool refreshingSubscriptions: false
    property bool subscriptionTimedOut: false
    stdout: StdioCollector { waitForEnd: true }
    onStarted: if (refreshingSubscriptions) subscriptionDeadline.start()
    onRunningChanged: if (!running && refreshingSubscriptions) {
      // Quickshell emits runningChanged without exited when xrs fails to start.
      refreshingSubscriptions = false
      root.busy = false
      root.statusMsg = "Could not start subscription refresh"
    }
    onExited: function(exitCode, exitStatus) {
      if (refreshingSubscriptions) {
        subscriptionDeadline.stop()
        refreshingSubscriptions = false
        if (subscriptionTimedOut) {
          root.statusMsg = "Subscription refresh timed out"
        } else if (exitCode === 0 && exitStatus === 0) {
          root.statusMsg = "Subscription refresh finished"
        } else {
          root.statusMsg = "Subscription refresh failed"
        }
      }
      root.busy = false
      if (actionProc.callback) {
        actionProc.callback()
        actionProc.callback = null
      }
      root.refresh()
    }
  }

  Timer {
    id: subscriptionDeadline
    interval: 60000
    onTriggered: {
      if (!actionProc.running) return
      actionProc.subscriptionTimedOut = true
      actionProc.signal(9) // SIGKILL the stalled xrs process.
    }
  }

  function runCmd(args, cb) {
    if (actionProc.running) return
    root.busy = true
    actionProc.callback = cb || null
    actionProc.command = ["xrs"].concat(args)
    actionProc.running = true
  }

  function refresh() {
    if (statusProc.running) return
    statusProc.command = ["xrs", "status", "--json"]
    statusProc.running = true
  }

  function toggleProxy() {
    runCmd(["toggle"])
  }

  function toggleTun() {
    runCmd(["tun", root.tunEnabled ? "off" : "on"])
  }

  function selectNode(nodeId) {
    runCmd(["node", "select", nodeId])
  }

  function pingNodes() {
    if (actionProc.running) return
    root.statusMsg = "Testing node latency..."
    runCmd(["node", "ping"], function() {
      root.statusMsg = "Latency test finished"
    })
  }

  function updateSubs() {
    if (actionProc.running) return
    root.statusMsg = "Updating subscriptions..."
    actionProc.subscriptionTimedOut = false
    actionProc.refreshingSubscriptions = true
    runCmd(["sub", "update"])
  }

  function openTui() {
    var proc = Qt.createQmlObject('import Quickshell.Io; Process { command: ["foot", "-e", "xrs"] }', root)
    proc.running = true
  }

  Timer {
    interval: 2000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  onOpenedChanged: if (opened) {
    root.statusMsg = ""
    root.refresh()
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root
    bar: root.bar
    open: root.opened
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(stickyHeader.implicitHeight + scrollCol.implicitHeight + footerCol.implicitHeight + Style.space(44), Style.space(560))

    ColumnLayout {
      id: rootCol
      anchors.fill: parent
      spacing: Style.space(10)

      // STICKY header: toggle + active node data, stays visible while scrolling
      Column {
        id: stickyHeader
        Layout.fillWidth: true
        spacing: Style.space(10)

        // 1. Header Row
        RowLayout {
          width: parent.width
          spacing: Style.space(10)

          Text {
            text: "󰖂"
            font.family: Style.font.family
            font.pixelSize: Style.font.title
            color: Commons.Color.accent
          }

          Column {
            Layout.fillWidth: true
            spacing: Style.space(2)

            Text {
              text: root.running ? "● CONNECTED" : "○ DISCONNECTED"
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
              color: root.running ? Commons.Color.accent : Qt.darker(Commons.Color.popups.text, 1.6)
            }
          }

          ToggleSwitch {
            checked: root.running
            accent: Commons.Color.accent
            onToggled: root.toggleProxy()
          }
        }

        // 2. Active Status & Iran Routing Banner
        BorderSurface {
          width: parent.width
          radius: Style.cornerRadius
          color: Style.hoverFillFor(Commons.Color.accent, Commons.Color.accent)
          borderSpec: Border.controlSpec("normal", Commons.Color.popups.border, Commons.Color.accent)
          implicitHeight: heroCol.implicitHeight + Style.space(14)

          Column {
            id: heroCol
            anchors.fill: parent
            anchors.margins: Style.space(8)
            spacing: Style.space(4)

            RowLayout {
              width: parent.width

              Text {
                text: "Active:"
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                color: Qt.darker(Commons.Color.popups.text, 1.3)
              }

              Text {
                text: root.activeNode
                textFormat: Text.PlainText
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: true
                color: Commons.Color.accent
                elide: Text.ElideRight
                Layout.fillWidth: true
              }
            }

            RowLayout {
              width: parent.width

              Text {
                text: "TUN Mode:"
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                color: Qt.darker(Commons.Color.popups.text, 1.3)
              }

              Text {
                text: root.tunEnabled ? "ENABLED" : "DISABLED"
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
                color: root.tunEnabled ? Commons.Color.accent : Qt.darker(Commons.Color.popups.text, 1.6)
              }

              Item { Layout.fillWidth: true }

              Text {
                text: root.tunEnabled ? "[Switch to System Proxy]" : "[Enable TUN Mode]"
                font.family: Style.font.family
                font.pixelSize: Style.font.caption * 0.9
                color: Commons.Color.accent
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggleTun()
              }
            }

            RowLayout {
              width: parent.width

              Text {
                text: "Rules:"
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                color: Qt.darker(Commons.Color.popups.text, 1.3)
              }

              Text {
                text: root.rulesSummary.length > 0 ? root.rulesSummary : "None"
                textFormat: Text.PlainText
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
                color: Commons.Color.accent
                elide: Text.ElideRight
                Layout.fillWidth: true
              }
            }
          }
        }

        PanelSeparator { width: parent.width }
      } // stickyHeader

      Flickable {
        id: flick
        Layout.fillWidth: true
        Layout.fillHeight: true
        contentWidth: width
        contentHeight: scrollCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height

        Column {
          id: scrollCol
          width: flick.width
          spacing: Style.space(10)

          // 3. Configs & Proxies Section
        PanelSectionHeader {
          text: "CONFIGS & PROXIES (" + root.nodes.length + ")"
        }

        Column {
          id: nodesCol
          width: parent.width
          spacing: Style.space(3)

          Repeater {
            model: root.nodes

            BorderSurface {
              required property var modelData
              required property int index

              width: nodesCol.width
              implicitHeight: Style.space(36)
              radius: Style.cornerRadius
              color: nodeMouse.containsMouse
                ? Style.hoverFillFor(Commons.Color.accent, Commons.Color.accent)
                : (modelData.is_active ? Style.selectedFillFor(Commons.Color.accent, Commons.Color.accent) : "transparent")
              borderSpec: modelData.is_active
                ? Border.controlSpec("focus", Commons.Color.accent, Commons.Color.accent)
                : Border.none()

              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                spacing: Style.space(8)

                // Radio Indicator
                Rectangle {
                  width: Style.space(12)
                  height: Style.space(12)
                  radius: Style.space(6)
                  color: modelData.is_active ? Commons.Color.accent : "transparent"
                  border.color: modelData.is_active ? Commons.Color.accent : Qt.darker(Commons.Color.popups.text, 1.6)
                  border.width: 1.5
                }

                // Protocol badge
                BorderSurface {
                  radius: Style.space(4)
                  color: Style.hoverFillFor(Commons.Color.accent, Commons.Color.accent)
                  implicitWidth: protoTxt.implicitWidth + Style.space(6)
                  implicitHeight: Style.space(16)

                  Text {
                    id: protoTxt
                    anchors.centerIn: parent
                    text: modelData.protocol || "VLESS"
                    textFormat: Text.PlainText
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption * 0.9
                    font.bold: true
                    color: Commons.Color.accent
                  }
                }

                // Node Name
                Text {
                  text: modelData.name || "Unnamed"
                  textFormat: Text.PlainText
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                  font.bold: modelData.is_active
                  color: modelData.is_active ? Commons.Color.accent : Commons.Color.popups.text
                  elide: Text.ElideRight
                  Layout.fillWidth: true
                }

                // Ping Latency
                Text {
                  text: modelData.ping_ms > 0 ? (modelData.ping_ms + "ms") : "---"
                  textFormat: Text.PlainText
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  color: modelData.ping_ms > 0 ? Commons.Color.accent : Qt.darker(Commons.Color.popups.text, 1.8)
                }
              }

              MouseArea {
                id: nodeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.selectNode(modelData.id)
                }
              }
            }
          }

          Text {
            visible: root.nodes.length === 0
            text: "No proxy nodes configured.\nRun 'xrs node add <link>' or open TUI."
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            color: Qt.darker(Commons.Color.popups.text, 1.5)
            horizontalAlignment: Text.AlignHCenter
            width: parent.width
            topPadding: Style.space(8)
            bottomPadding: Style.space(8)
          }
        }

        } // scrollCol
      } // Flickable

      // STICKY footer: quick actions pinned to panel bottom
      Column {
        id: footerCol
        Layout.fillWidth: true
        spacing: Style.space(8)

        PanelSeparator { width: parent.width }

        // 4. Quick Actions Row
        RowLayout {
          width: parent.width
          spacing: Style.space(8)

          BorderSurface {
            Layout.fillWidth: true
            implicitHeight: Style.space(30)
            radius: Style.cornerRadius
            color: pingMouse.containsMouse ? Style.hoverFillFor(Commons.Color.accent, Commons.Color.accent) : "transparent"
            borderSpec: Border.controlSpec("normal", Commons.Color.popups.border, Commons.Color.accent)

            RowLayout {
              anchors.centerIn: parent
              spacing: Style.space(4)
              Text { text: "󰓅"; font.family: Style.font.family; font.pixelSize: Style.font.caption; color: Commons.Color.accent }
              Text {
                text: "Ping"
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
                color: Commons.Color.popups.text
              }
            }

            MouseArea {
              id: pingMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.pingNodes()
            }
          }

          BorderSurface {
            Layout.fillWidth: true
            implicitHeight: Style.space(30)
            radius: Style.cornerRadius
            color: updateMouse.containsMouse ? Style.hoverFillFor(Commons.Color.accent, Commons.Color.accent) : "transparent"
            borderSpec: Border.controlSpec("normal", Commons.Color.popups.border, Commons.Color.accent)

            RowLayout {
              anchors.centerIn: parent
              spacing: Style.space(4)
              Text { text: "󰑓"; font.family: Style.font.family; font.pixelSize: Style.font.caption; color: Commons.Color.accent }
              Text {
                text: "Update"
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
                color: Commons.Color.popups.text
              }
            }

            MouseArea {
              id: updateMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.updateSubs()
            }
          }

          BorderSurface {
            Layout.fillWidth: true
            implicitHeight: Style.space(30)
            radius: Style.cornerRadius
            color: tuiMouse.containsMouse ? Style.hoverFillFor(Commons.Color.accent, Commons.Color.accent) : "transparent"
            borderSpec: Border.controlSpec("normal", Commons.Color.popups.border, Commons.Color.accent)

            RowLayout {
              anchors.centerIn: parent
              spacing: Style.space(4)
              Text { text: ""; font.family: Style.font.family; font.pixelSize: Style.font.caption; color: Commons.Color.accent }
              Text {
                text: "TUI"
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
                color: Commons.Color.popups.text
              }
            }

            MouseArea {
              id: tuiMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.openTui()
                root.close()
              }
            }
          }
        }

        // Status message toast (pinned in footer)
        Text {
          visible: root.statusMsg.length > 0
          text: root.statusMsg
          textFormat: Text.PlainText
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
          color: Commons.Color.accent
          horizontalAlignment: Text.AlignHCenter
          width: parent.width
        }
      } // footerCol
    } // rootCol
  } // panel
} // root
