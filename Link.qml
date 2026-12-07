import QtQuick
import Quickshell
import Quickshell.Io

// Swiftpoint mouse control through the X1 Control Panel's own API: a local
// socket (/tmp/swiftpoint.x1.v2.command) that takes one text command per line
// and answers with a line ("OK", "ERROR: ...", a value) or, for "profile list",
// one line per profile followed by an empty line. The Control Panel has to be
// running with Settings > X1 API turned on.
//
// The Control Panel answers only its most recent client, so only one Link is
// active in the shell at a time: the one in the leading bar widget (Shared.js).
Item {
  id: root

  property bool active: false
  signal changed()

  readonly property string socketPath: "/tmp/swiftpoint.x1.v2.command"
  readonly property var oledModes: ["profile", "dpi", "battery", "force", "angles", "cube", "blank"]

  property int pollSeconds: 5
  property var profiles: []
  property string activeProfile: ""
  property int currentDpi: 0          // the API can't read DPI back; 0 = unknown
  property string oledMode: ""
  property int vibrationStrength: 60
  property int vibrationDuration: 250
  property string lastError: ""
  property bool launching: false
  property bool appMissing: false     // Start was pressed but no Control Panel could be found
  property string knownPath: ""       // the running Control Panel's executable, once seen
  property bool deviceAsleep: false   // the Control Panel is up but the mouse sleeps or is off

  readonly property bool online: link.connected

  // ---- Command queue -------------------------------------------------------
  // One command in flight at a time, so each reply line belongs to it. Jobs
  // carry an action name and a value, not callbacks: functions don't survive
  // being stored in a QML var property.
  property var _queue: []
  property var _pending: null
  property var _listBuffer: []
  property int _misses: 0
  property string _errorAction: ""   // which action set lastError

  function send(command, action, value) {
    if (!online) return
    const clean = String(command).replace(/[\r\n]+/g, " ").trim()
    if (clean.length === 0 || _queue.length > 32) return
    const q = _queue.slice()
    q.push({ command: clean, action: action || "", value: value === undefined ? "" : value })
    _queue = q
    _pump()
  }

  function _pump() {
    if (_pending || _queue.length === 0 || !online) return
    const q = _queue.slice()
    _pending = q.shift()
    _queue = q
    _listBuffer = []
    replyTimeout.restart()
    link.write(_pending.command + "\n")
    link.flush()
  }

  function _finish(result) {
    const job = _pending
    _pending = null
    replyTimeout.stop()
    listQuiet.stop()
    if (job) {
      if (result === null || result === undefined) {
        root.lastError = "no reply"
        root._errorAction = job.action
      } else if (typeof result === "string" && result.indexOf("ERROR: No active device") === 0) {
        root.deviceAsleep = true
        root.lastError = ""
      } else if (typeof result === "string" && result.indexOf("ERROR:") === 0) {
        root.deviceAsleep = false
        root.lastError = result.substring(6).trim().substring(0, 120)
        root._errorAction = job.action
      } else {
        root.deviceAsleep = false
        // A background profile poll mustn't wipe the error from a click.
        if (job.action !== "get" || root._errorAction === "get") root.lastError = ""
        _apply(job.action, job.value, result)
      }
    }
    _pump()
  }

  function _apply(action, value, result) {
    switch (action) {
    case "list":
      root.profiles = result
      break
    case "get":
      if (result !== root.activeProfile) root.currentDpi = 0
      root.activeProfile = String(result).substring(0, 64)
      if (root.profiles.length === 0) root.send("profile list", "list")
      break
    case "set":
      // The Control Panel says OK even for a profile it can't find, so ask
      // the mouse which profile it is really on.
      root.currentDpi = 0
      root.send("profile get", "get")
      break
    case "dpi":
      root.currentDpi = Number(value)
      break
    case "oled":
      root.oledMode = String(value)
      break
    case "message":
      root.oledMode = ""
      break
    }
  }

  function _onLine(raw) {
    // The empty line that ends a list arrives glued to the next reply.
    const line = String(raw).replace(/^[\r\n]+|[\r\n]+$/g, "")
    _misses = 0
    if (!_pending) return
    // SplitParser doesn't deliver the empty line that ends a list, so a list
    // ends when the socket has been quiet for a moment instead.
    if (_pending.action === "list") {
      if (line === "") return
      if (line.indexOf("ERROR:") === 0 && _listBuffer.length === 0) { _finish(line); return }
      if (_listBuffer.length < 32) _listBuffer = _listBuffer.concat([line.substring(0, 64)])
      listQuiet.restart()
      return
    }
    if (line === "") return
    // Take only a reply of the shape this command expects, so a stray line
    // (a reply meant for another client) can't be mistaken for its answer.
    const isStatus = line === "OK" || line.indexOf("ERROR:") === 0
    if (_pending.action === "get" ? line === "OK" : !isStatus) return
    _finish(line.substring(0, 200))
  }

  function _reset() {
    _queue = []
    _pending = null
    _listBuffer = []
    replyTimeout.stop()
    listQuiet.stop()
  }

  // ---- Actions ---------------------------------------------------------------
  function refreshProfiles() {
    send("profile list", "list")
    refreshActive()
  }

  function refreshActive() {
    // Skip a poll while one is still queued, so a slow reply can't pile them up.
    if (_queue.some(function(j) { return j.action === "get" })) return
    send("profile get", "get")
  }

  function setProfile(name) {
    send("profile set " + name, "set", name)
  }

  function cycleProfile() {
    if (profiles.length < 2) return
    const i = profiles.indexOf(activeProfile)
    setProfile(profiles[(i + 1) % profiles.length])
  }

  function setDpi(value) {
    if (!isFinite(value) || value < 50 || value > 30000) return
    send("dpi " + Math.round(value), "dpi", Math.round(value))
  }

  function setOled(mode) {
    if (oledModes.indexOf(mode) < 0) return
    send("oled " + mode, "oled", mode)
  }

  function showMessage(text) {
    const clean = String(text).replace(/[\r\n\t]+/g, " ").trim().substring(0, 19)
    if (clean.length === 0) return
    send("oled message " + clean, "message")
  }

  function buzz() {
    send("vibrate " + vibrationDuration + " " + vibrationStrength, "buzz")
  }

  // Starts the X1 Control Panel: in the tray ("hide") to bring the API up, or
  // with its window to edit what the API can't reach (button force, tilt,
  // mappings). The executable comes from the widget setting, else from the
  // running app, else from a search of the usual install places.
  function startControlPanel(path, showWindow) {
    if (!active) return
    // A location set by hand is used as given; a found one must look right.
    const chosen = String(path || "")
    if (chosen.indexOf("/") === 0 && chosen.indexOf("\n") < 0) { _launch(chosen, showWindow); return }
    if (_validExe(knownPath)) { _launch(knownPath, showWindow); return }
    if (finder.running) return
    _launchAfterFind = showWindow ? "show" : "hide"
    finder.running = true
  }

  property string _launchAfterFind: ""

  function _validExe(path) {
    return typeof path === "string" && path.indexOf("/") === 0 && path.length < 1024
      && path.indexOf("\n") < 0 && /\/Swiftpoint X1 Control Panel$/.test(path)
  }

  function _launch(exe, showWindow) {
    appMissing = false
    const slash = exe.lastIndexOf("/")
    launcher.workingDirectory = slash > 0 ? exe.substring(0, slash) : "/"
    launcher.command = showWindow ? [exe] : [exe, "hide"]
    launcher.startDetached()
    if (!online) {
      launching = true
      launchGrace.restart()
    }
  }

  function reconnect() {
    _misses = 0
    link.connected = false
    Qt.callLater(function() { link.connected = root.active })
  }

  // ---- Plumbing ----------------------------------------------------------
  Socket {
    id: link
    path: root.socketPath
    connected: false
    parser: SplitParser {
      onRead: function(data) { root._onLine(data) }
    }
    onConnectionStateChanged: {
      root._reset()
      root.deviceAsleep = false
      if (connected) {
        root.launching = false
        root.appMissing = false
        if (!locator.running) locator.running = true
        root.lastError = ""
        root.refreshProfiles()
      }
    }
  }

  Process { id: launcher }

  // Reads the running Control Panel's executable, so Open works wherever it lives.
  Process {
    id: locator
    command: ["sh", "-c", "pid=$(pgrep -nx 'Swiftpoint X1 C') && readlink -f \"/proc/$pid/exe\""]
    stdout: StdioCollector {
      id: locatorOut
      onStreamFinished: {
        const path = String(locatorOut.text).trim()
        if (root._validExe(path)) root.knownPath = path
      }
    }
  }

  // Looks for the Control Panel in the usual places; newest version wins.
  Process {
    id: finder
    command: ["sh", "-c",
      "find \"$HOME\" /opt /mnt /media /run/media -maxdepth 4 -type f -name 'Swiftpoint X1 Control Panel' -perm -u+x 2>/dev/null | sort -V | tail -n 1"]
    stdout: StdioCollector {
      id: finderOut
      onStreamFinished: {
        const path = String(finderOut.text).trim()
        const mode = root._launchAfterFind
        root._launchAfterFind = ""
        if (root._validExe(path)) {
          root.knownPath = path
          if (mode) root._launch(path, mode === "show")
        } else {
          root.appMissing = true
        }
      }
    }
  }

  Timer {
    id: replyTimeout
    interval: 2500
    onTriggered: {
      // A list that got no lines at all is an empty list, not a failure.
      if (root._pending && root._pending.action === "list") {
        root._finish(root._listBuffer.slice())
        return
      }
      root._finish(null)
      // The Control Panel answers only its newest client. If another program
      // connected since, reconnecting makes this the newest one again.
      if (++root._misses >= 2) root.reconnect()
    }
  }

  Timer {
    id: listQuiet
    interval: 250
    onTriggered: root._finish(root._listBuffer.slice())
  }

  // Follows profile switches made on the mouse itself; the API doesn't push them.
  Timer {
    interval: Math.max(2, Math.min(60, root.pollSeconds)) * 1000
    running: root.active && root.online
    repeat: true
    onTriggered: root.refreshActive()
  }

  // Retries the socket while the Control Panel is closed.
  Timer {
    interval: root.launching ? 1000 : 10000
    running: root.active && !root.online
    repeat: true
    onTriggered: link.connected = true
  }

  Timer {
    id: launchGrace
    interval: 20000
    onTriggered: root.launching = false
  }

  // Socket doesn't always signal a connection made as it is created.
  onActiveChanged: {
    link.connected = active
    if (active) Qt.callLater(function() { if (root.online) root.refreshProfiles() })
  }

  function snapshot() {
    return {
      online: root.online,
      launching: root.launching,
      appMissing: root.appMissing,
      deviceAsleep: root.deviceAsleep,
      profiles: root.profiles.slice(),
      activeProfile: root.activeProfile,
      currentDpi: root.currentDpi,
      oledMode: root.oledMode,
      vibrationStrength: root.vibrationStrength,
      vibrationDuration: root.vibrationDuration,
      lastError: root.lastError
    }
  }

  onOnlineChanged: changed()
  onLaunchingChanged: changed()
  onAppMissingChanged: changed()
  onDeviceAsleepChanged: changed()
  onProfilesChanged: changed()
  onActiveProfileChanged: changed()
  onCurrentDpiChanged: changed()
  onOledModeChanged: changed()
  onVibrationStrengthChanged: changed()
  onVibrationDurationChanged: changed()
  onLastErrorChanged: changed()
}
