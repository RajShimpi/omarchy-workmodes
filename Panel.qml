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
  // What went wrong the last time a mode was run; cleared by the next run.
  property string runError: ""
  property int cursor: -1

  // The panel lives in the long-running shell, so what a settings file can make
  // it draw is limited: this many modes, this many apps named on a card.
  readonly property int maxModes: 50
  readonly property int maxApps: 12

  readonly property var currentMode: modes.filter(function(m) { return m.id === current })[0] || null

  // The first `count` characters of `text`, never half of a glyph: the Nerd
  // Font icons lie past U+FFFF and take two UTF-16 units each.
  function firstGlyphs(text, count) {
    var out = ""
    for (var i = 0; i < text.length && count > 0; count--) {
      var unit = text.charCodeAt(i)
      var size = unit >= 0xD800 && unit <= 0xDBFF && i + 1 < text.length ? 2 : 1
      out += text.substr(i, size)
      i += size
    }
    return out
  }

  // One line for a card: the first maxApps apps with their workspaces.
  function appSummary(apps) {
    var shown = apps.slice(0, maxApps).map(function(a) {
      return String(a.name || a.exec || "app").slice(0, 40) + (a.workspace ? " →" + String(a.workspace).slice(0, 20) : "")
    })
    if (apps.length > maxApps) shown.push("+" + (apps.length - maxApps) + " more")
    return shown.join("   ")
  }

  function parse(text) {
    try {
      var d = JSON.parse(text)
      // The id is handed to the helper as it is, so an over-long one is left
      // out rather than cut short.
      var usable = (Array.isArray(d.modes) ? d.modes : []).filter(function(m) {
        return m && typeof m === "object" && m.id !== undefined && m.id !== null && String(m.id) !== "" && String(m.id).length <= 100
      })
      modes = usable.slice(0, maxModes).map(function(m) {
        var apps = (Array.isArray(m.apps) ? m.apps : []).filter(function(a) { return a && typeof a === "object" })
        return { id: String(m.id), name: String(m.name || m.id).slice(0, 100), icon: firstGlyphs(String(m.icon || ""), 2),
                 description: String(m.description || "").slice(0, 300), summary: appSummary(apps) }
      })
      cursor = -1
      error = usable.length > maxModes ? "Only the first " + maxModes + " modes are shown" : ""
    } catch (e) {
      modes = []
      error = "workmodes.json has an error: " + e.message
    }
  }

  function run(id) {
    if (runProc.running) return
    runError = ""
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

  onOpenedChanged: if (opened) { if (!runProc.running) runError = ""; configFile.reload(); stateFile.reload(); secureFiles() }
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
    // The helper's exit status says how the run went (see scripts/workmode-run).
    // Only a clean run closes the panel; anything else is said here as well as
    // in the helper's notification.
    onExited: function(code) {
      root.running = ""
      stateFile.reload()
      if (code === 0) root.close()
      else if (code === 3) root.runError = "The mode was set up, but some steps did not work. Check its apps in the settings."
      else if (code === 4) root.runError = "Another mode is still being set up. Wait for it to finish."
      else root.runError = "That mode could not be set up. Check the settings."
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
          visible: text !== ""
          width: parent.width
          wrapMode: Text.Wrap
          text: root.runError !== "" ? root.runError : root.error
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
                id: cardIcon
                textFormat: Text.PlainText
                text: card.isRunning ? "󰑓" : (card.modelData.icon || "󰕮")
                color: root.fg
                font.family: root.font
                font.pixelSize: Style.font.display
                anchors.verticalCenter: parent.verticalCenter
                // Spins while the mode is being set up, unless animations are
                // off, and is put upright again when it stops.
                RotationAnimation on rotation {
                  running: card.isRunning && Style.duration(900) > 0
                  from: 0; to: 360; duration: Style.duration(900); loops: Animation.Infinite
                  onRunningChanged: if (!running) cardIcon.rotation = 0
                }
              }

              Column {
                id: cardCol
                width: parent.width - Style.space(60)
                spacing: Style.space(3)
                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  elide: Text.ElideRight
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
                  text: card.modelData.summary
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
