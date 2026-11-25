import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Work Modes: each mode is a list of apps with a workspace and a screen.
// Picking one runs scripts/workmode-run, which reuses open windows or
// launches what is missing. Modes live in ~/.config/omarchy/workmodes.json.
Panel {
  id: root
  moduleName: "techspawn.workmodes"
  ipcTarget: "techspawn.workmodes"
  manageIpc: false

  readonly property string configPath: Quickshell.env("HOME") + "/.config/omarchy/workmodes.json"
  readonly property string statePath: Quickshell.env("HOME") + "/.local/state/omarchy/workmode-current"
  readonly property string runScript: decodeURIComponent(Qt.resolvedUrl("scripts/workmode-run").toString().replace(/^file:\/\//, ""))
  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property string font: root.bar ? root.bar.fontFamily : Style.font.family

  property var modes: []
  property string current: ""
  property string running: ""
  property string error: ""
  property int cursor: -1

  readonly property var currentMode: modes.filter(function(m) { return m.id === current })[0] || null

  function parse(text) {
    try {
      var d = JSON.parse(text)
      modes = (Array.isArray(d.modes) ? d.modes : []).filter(function(m) { return m && m.id }).map(function(m) {
        var apps = (Array.isArray(m.apps) ? m.apps : []).filter(function(a) { return !!a })
        return { id: String(m.id), name: String(m.name || m.id), icon: String(m.icon || ""),
                 description: String(m.description || ""), apps: apps }
      })
      cursor = -1
      error = ""
    } catch (e) {
      modes = []
      error = "workmodes.json has an error: " + e.message
    }
  }

  function run(id) {
    if (runProc.running) return
    running = id
    runProc.command = [runScript, id, configPath]
    runProc.running = true
  }

  // The first time, writes a starter file; an existing file is left as it is.
  function editConfig() {
    if (!initProc.running) initProc.running = true
  }

  // Owner-only settings and state files, also after an editor rewrote them.
  function secureFiles() {
    if (!secureProc.running) secureProc.running = true
  }

  onOpenedChanged: if (opened) { configFile.reload(); stateFile.reload(); secureFiles() }
  Component.onCompleted: secureFiles()

  Process {
    id: secureProc
    command: [root.runScript, "--secure"]
  }

  Process {
    id: initProc
    command: [root.runScript, "--init"]
    onExited: function(code) {
      if (code !== 0) { root.error = "Couldn't create " + root.configPath; return }
      configFile.reload()
      Quickshell.execDetached(["omarchy-launch-editor", root.configPath])
      root.close()
    }
  }

  IpcHandler {
    target: "techspawn.workmodes"
    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    function run(id: string): void { root.run(id) }
  }

  FileView {
    id: configFile
    path: root.configPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { root.parse(text()); root.secureFiles() }
    onLoadFailed: { root.modes = []; root.error = "No settings yet. Press Edit modes to create " + root.configPath }
  }

  FileView {
    id: stateFile
    path: root.statePath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.current = text().trim()
  }

  Process {
    id: runProc
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") console.warn("workmode-run: " + text.trim()) }
    onExited: function(code) {
      root.running = ""
      stateFile.reload()
      if (code === 0) root.close()
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.currentMode && root.currentMode.icon ? root.currentMode.icon : "󰕮"
    tooltipText: root.currentMode ? "Work mode: " + root.currentMode.name : "Work modes"
    onPressed: function(b) { root.toggle() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(400))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        var n = root.modes.length
        if (n === 0) return
        root.cursor = root.cursor < 0 ? 0 : (root.cursor + (dy || dx) + n) % n
      }
      onActivateRequested: if (root.cursor >= 0 && root.cursor < root.modes.length) root.run(root.modes[root.cursor].id)

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(12)

        Row {
          width: parent.width
          spacing: Style.space(14)
          Text {
            textFormat: Text.PlainText
            text: "󰕮"
            color: root.fg
            font.family: root.font
            font.pixelSize: Style.font.display
            anchors.verticalCenter: parent.verticalCenter
          }
          Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)
            Text {
              textFormat: Text.PlainText
              text: "Work Modes"
              color: root.fg
              font.family: root.font
              font.pixelSize: Style.font.title
              font.bold: true
            }
            Text {
              textFormat: Text.PlainText
              text: (root.running !== "" ? "SETTING UP…" : root.currentMode ? "LAST: " + root.currentMode.name.toUpperCase() : "PICK A MODE")
              color: Qt.darker(root.fg, 1.4)
              font.family: root.font
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
            }
          }
        }

        Text {
          textFormat: Text.PlainText
          visible: root.error !== ""
          width: parent.width
          wrapMode: Text.Wrap
          text: root.error
          color: Commons.Color.accent
          font.family: root.font
          font.pixelSize: Style.font.bodySmall
        }

        Repeater {
          model: root.modes

          delegate: Rectangle {
            id: card
            required property var modelData
            required property int index
            readonly property bool hot: area.containsMouse || root.cursor === index
            readonly property bool isRunning: root.running === modelData.id
            width: column.width
            implicitHeight: cardCol.implicitHeight + Style.space(20)
            radius: Style.cornerRadius
            color: hot ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16) : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.05)
            border.width: 1
            border.color: hot || root.current === modelData.id ? Commons.Color.accent : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.14)

            Row {
              anchors.fill: parent
              anchors.margins: Style.space(10)
              spacing: Style.space(12)

              Text {
                textFormat: Text.PlainText
                text: card.isRunning ? "󰑓" : (card.modelData.icon || "󰕮")
                color: root.fg
                font.family: root.font
                font.pixelSize: Style.font.display
                anchors.verticalCenter: parent.verticalCenter
                RotationAnimation on rotation { running: card.isRunning; from: 0; to: 360; duration: 900; loops: Animation.Infinite }
              }

              Column {
                id: cardCol
                width: parent.width - Style.space(60)
                spacing: Style.space(3)
                Text {
                  textFormat: Text.PlainText
                  text: card.modelData.name
                  color: root.fg
                  font.family: root.font
                  font.pixelSize: Style.font.body
                  font.bold: true
                }
                Text {
                  textFormat: Text.PlainText
                  visible: !!card.modelData.description
                  width: parent.width
                  wrapMode: Text.Wrap
                  text: card.modelData.description || ""
                  color: Qt.darker(root.fg, 1.4)
                  font.family: root.font
                  font.pixelSize: Style.font.caption
                }
                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  wrapMode: Text.Wrap
                  text: (card.modelData.apps || []).map(function(a) {
                    return String(a.name || a.exec || "app") + (a.workspace ? " →" + a.workspace : "")
                  }).join("   ")
                  color: Qt.darker(root.fg, 1.8)
                  font.family: root.font
                  font.pixelSize: Style.font.caption
                }
              }
            }

            MouseArea {
              id: area
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: root.cursor = card.index
              onClicked: root.run(card.modelData.id)
            }
          }
        }

        Button {
          width: parent.width
          text: "Edit modes"
          iconText: "󰏫"
          fontSize: Style.font.bodySmall
          foreground: root.fg
          fontFamily: root.font
          bordered: true
          tooltipText: root.configPath
          onClicked: root.editConfig()
        }
      }
    }
  }
}
