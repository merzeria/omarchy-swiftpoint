import QtQuick
import Quickshell
import Quickshell.Io
import "@PLUGIN_DIR@" as Plugin

// Drives Link.qml against the real X1 Control Panel and mouse. It switches
// profiles (then returns to the one you were on), sets the DPI to
// SWIFTPOINT_TEST_DPI (default 1600), changes the OLED screen (then back to
// the profile screen) and vibrates the mouse briefly.
// Run through tests/run.sh --live, which checks nothing else holds the API.
ShellRoot {
  id: t
  property int passed: 0
  property int failed: 0
  property int step: 0
  property int changes: 0
  property string startProfile: ""
  property string otherProfile: ""
  readonly property int testDpi: Number(Quickshell.env("SWIFTPOINT_TEST_DPI") || 1600)

  function check(name, ok, detail) {
    if (ok) { passed++; console.warn("PASS", name) }
    else { failed++; console.warn("FAIL", name, detail === undefined ? "" : JSON.stringify(detail)) }
  }

  Plugin.Link { id: link; onChanged: t.changes++ }

  // A second client, to take the Control Panel's replies away from the Link.
  Process {
    id: rival
    command: ["sh", "-c", "(printf 'profile get\\n'; sleep 3) | socat - UNIX-CONNECT:/tmp/swiftpoint.x1.v2.command"]
  }

  // [action, wait in ms before the next step]
  property var steps: [
    [function() { link.active = true }, 900],
    [function() {
      t.check("connects to the X1 API", link.online, "is the Control Panel running with X1 API on?")
      t.check("mouse is awake", !link.deviceAsleep, "move the mouse and run again")
      t.check("lists profiles", link.profiles.length > 0, link.profiles)
      t.check("reads the active profile", link.profiles.indexOf(link.activeProfile) >= 0, [link.activeProfile, link.profiles])
      t.check("no error after connecting", link.lastError === "", link.lastError)
      t.check("changed() fires", t.changes > 0)
      t.startProfile = link.activeProfile
      t.otherProfile = link.profiles.filter(function(p) { return p !== t.startProfile })[0] || ""
      if (t.otherProfile) link.setProfile(t.otherProfile)
    }, 900],
    [function() {
      if (t.otherProfile) t.check("switches profile (mouse confirms)", link.activeProfile === t.otherProfile, link.activeProfile)
      else console.warn("SKIP profile switching: only one profile")
      link.setProfile(t.startProfile)
    }, 900],
    [function() {
      t.check("switches back", link.activeProfile === t.startProfile, link.activeProfile)
      link.setProfile("No such profile " + Date.now())
    }, 900],
    [function() {
      t.check("unknown profile: label stays on the real profile", link.activeProfile === t.startProfile, link.activeProfile)
      link.setDpi(t.testDpi)
    }, 700],
    [function() {
      t.check("sets DPI " + t.testDpi, link.currentDpi === t.testDpi && link.lastError === "", [link.currentDpi, link.lastError])
      link.send("imu", "probe")
    }, 700],
    [function() {
      t.check("shows the app's errors", link.lastError.indexOf("IMU") >= 0, link.lastError)
      for (var i = 0; i < link.oledModes.length; i++) link.setOled(link.oledModes[i])
    }, 3000],
    [function() {
      t.check("queued OLED modes all answered in order", link.oledMode === "blank" && link.lastError === "", [link.oledMode, link.lastError])
      t.check("queue drained", link._queue.length === 0 && link._pending === null, link._queue.length)
      link.showMessage("Swiftpoint test OK")
    }, 1500],
    [function() {
      t.check("shows an OLED message", link.lastError === "", link.lastError)
      link.showMessage("ab\nprofile set " + (t.otherProfile || t.startProfile) + " and more")
    }, 1200],
    [function() { link.activeProfile = "?"; link.refreshActive() }, 700],
    [function() {
      t.check("a newline can't smuggle in a second command", link.activeProfile === t.startProfile, link.activeProfile)
      link.vibrationStrength = 40; link.vibrationDuration = 200; link.buzz()
    }, 900],
    [function() { t.check("vibrates", link.lastError === "", link.lastError); link.setOled("profile") }, 700],
    [function() { rival.running = true }, 600],
    [function() { link.refreshActive() }, 2800],
    [function() { link.refreshActive() }, 3200],
    [function() { link.activeProfile = "?"; link.refreshActive() }, 1000],
    [function() {
      t.check("recovers after another program takes over the API", link.online && link.activeProfile === t.startProfile,
        [link.online, link.activeProfile, link.lastError])
      t.check("finds the running Control Panel's executable", link._validExe(link.knownPath), link.knownPath)
      link.active = false
    }, 500],
    [function() {
      t.check("disconnects when inactive", !link.online)
      console.warn("RESULT passed=" + t.passed + " failed=" + t.failed)
      Qt.exit(t.failed ? 1 : 0)
    }, 100]
  ]

  Timer {
    id: runner
    interval: 300
    running: true
    onTriggered: {
      var s = t.steps[t.step++]
      try { s[0]() } catch (e) { t.check("step " + t.step + " threw", false, String(e)) }
      if (t.step < t.steps.length) { interval = s[1]; restart() }
    }
  }
}
