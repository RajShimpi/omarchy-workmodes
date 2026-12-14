import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Work Modes: each mode is a list of apps with a workspace and a screen.
// Picking one runs scripts/workmode-run, which reuses open windows or
// launches what is missing. Modes live in ~/.config/omarchy/workmodes.json.
//
// The panel runs inside the desktop shell and never reads that file, or the
// state file, itself. scripts/workmode-run --list reads them within fixed
// limits and hands over a bounded list; apply() checks the same limits again.
Panel {
  id: root
  moduleName: "techspawn.workmodes"
  ipcTarget: "techspawn.workmodes"
  manageIpc: false

  readonly property string configPath: Quickshell.env("HOME") + "/.config/omarchy/workmodes.json"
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

  // The same limits as in scripts/workmode-run. The helper applies them before
  // anything reaches the shell; apply() applies them again to what it is given.
  // maxApps is also how many apps one run sets up.
  readonly property int maxModes: 50
  readonly property int maxApps: 12
  readonly property int maxId: 100
  // The helper never prints more than this many bytes.
  readonly property int maxOutput: 524288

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

  // One line for a card: the first maxApps apps with their workspaces, and how
  // many more the mode has. A run sets up only the first maxApps.
  function appSummary(apps, count) {
    var shown = []
    for (var i = 0; i < apps.length && i < maxApps; i++) {
      var a = apps[i]
      if (!a || typeof a !== "object") continue
      shown.push(String(a.name || "app").slice(0, 40) + (a.workspace ? " →" + String(a.workspace).slice(0, 20) : ""))
    }
    var extra = Math.floor(Number(count) || 0) - maxApps
    if (extra > 0) shown.push("+" + Math.min(extra, 999) + " not set up (" + maxApps + " apps a mode)")
    return shown.join("   ")
  }

  // Takes what "workmode-run --list" printed. Nothing is parsed past
  // maxOutput, and no more than maxModes modes are kept, whatever the text
  // holds.
  function apply(text) {
    var kept = []
    var over = false
    var last = ""
    try {
      if (text.length > maxOutput) throw new Error("the list is too large")
      var d = JSON.parse(text)
      var all = d && Array.isArray(d.modes) ? d.modes : []
      over = !!(d && d.cut)
      last = d && typeof d.current === "string" ? d.current.slice(0, maxId) : ""
      for (var i = 0; i < all.length; i++) {
        var m = all[i]
        // The id is handed to the helper as it is, so an over-long one is left
        // out rather than cut short.
        if (!m || typeof m !== "object" || m.id === undefined || m.id === null || String(m.id) === "" || String(m.id).length > maxId) continue
        if (kept.length >= maxModes) { over = true; break }
        kept.push({ id: String(m.id), name: String(m.name || m.id).slice(0, 100), icon: firstGlyphs(String(m.icon || ""), 2),
                    description: String(m.description || "").slice(0, 300),
                    summary: appSummary(Array.isArray(m.apps) ? m.apps : [], m.appCount) })
      }
      error = over ? "Only the first " + maxModes + " modes are shown" : ""
    } catch (e) {
      kept = []
      error = "The modes could not be read: " + e.message
    }
    modes = kept
    current = last
    if (cursor >= kept.length) cursor = -1
  }

  // Reads the settings and the last mode again through the helper. One read
  // at a time: a request that comes in while one is running is done right
  // after it, so the list never ends up older than the last request.
  property bool loadAgain: false
  function load() {
    if (loadProc.running) { loadAgain = true; return }
    loadAgain = false
    loadProc.command = [runScript, "--list", configPath]
    loadProc.running = true
  }

  function loaded(code, out, err) {
    if (code === 0) { apply(out); return }
    modes = []
    cursor = -1
    if (code === 3) error = "No settings yet. Press Edit modes to create " + configPath
    else if (code === 4) error = "workmodes.json is larger than 256 KiB, so it was not read."
    else if (code === 5) error = "workmodes.json can't be used: " + String(err || "").split("\n")[0].slice(0, 300)
    else error = "workmodes.json could not be read"
  }

  function run(id) {
    if (runProc.running) return
    id = String(id)
    if (id === "" || id.length > maxId) { runError = "That mode could not be set up. Check the settings."; return }
    runError = ""
    running = id
    runProc.command = [runScript, id, configPath]
    runProc.running = true
  }

  // The first time, writes a starter file; an existing file is left as it is.
  function editConfig() {
    if (!initProc.running) initProc.running = true
  }

  // Read once at start, so the bar icon and the first opening have the modes,
  // and again on every opening, which picks up what was edited in between.
  onOpenedChanged: if (opened) { if (!runProc.running) runError = ""; load() }
  Component.onCompleted: load()

  // Every call of the helper also makes the settings and state files
  // owner-only, as it does after an editor rewrote them.
  Process {
    id: loadProc
    stdout: StdioCollector { id: loadOut }
    stderr: StdioCollector { id: loadErr }
    onExited: function(code) {
      root.loaded(code, loadOut.text, loadErr.text)
      if (root.loadAgain) root.load()
    }
  }

  // A read that has not finished after eight seconds is stopped.
  Timer {
    interval: 8000
    running: loadProc.running
    onTriggered: loadProc.running = false
  }

  Process {
    id: initProc
    command: [root.runScript, "--init"]
    onExited: function(code) {
      if (code !== 0) { root.error = "Couldn't create " + root.configPath; return }
      root.load()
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

  Process {
    id: runProc
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") console.warn("workmode-run: " + text.trim().slice(0, 2000)) }
    // The helper's exit status says how the run went (see scripts/workmode-run).
    // Only a clean run closes the panel; anything else is said here as well as
    // in the helper's notification.
    onExited: function(code) {
      root.running = ""
      root.load()
      if (code === 0) root.close()
      else if (code === 3) root.runError = "The mode was set up, but some steps did not work. Check its apps in the settings."
      else if (code === 4) root.runError = "Another mode is still being set up. Wait for it to finish."
      else if (code === 124) root.runError = "Setting up that mode took too long and was stopped."
      else root.runError = "That mode could not be set up. Check the settings."
    }
  }

  // The helper puts itself under a hard time limit of 150 seconds, however it
  // is started (see scripts/workmode-run). This is a second one for runs
  // started here.
  Timer {
    interval: 180000
    running: runProc.running
    onTriggered: runProc.running = false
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
