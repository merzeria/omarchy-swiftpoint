import QtQuick
import Quickshell
import "@PLUGIN_DIR@" as Plugin

// Reply parsing in Link.qml, fed with fake lines; never connects to anything.
// Run through tests/run.sh, which fills in @PLUGIN_DIR@.
ShellRoot {
  id: t
  property int passed: 0
  property int failed: 0
  property int step: 0

  function check(name, ok, detail) {
    if (ok) { passed++; console.warn("PASS", name) }
    else { failed++; console.warn("FAIL", name, detail === undefined ? "" : JSON.stringify(detail)) }
  }

  function expect(command, action, value) {
    link._listBuffer = []
    link._pending = { command: command, action: action, value: value === undefined ? "" : value }
  }

  Plugin.Link { id: link }

  property var steps: [
    function() {
      expect("profile get", "get")
      link._onLine("ERROR: No active device connected")
      t.check("sleeping mouse -> deviceAsleep, no error shown", link.deviceAsleep && link.lastError === "", [link.deviceAsleep, link.lastError])

      expect("profile get", "get")
      link._onLine("OK")
      t.check("stray OK ignored while waiting for a profile name", link._pending !== null)
      link._onLine("\nDesktop")
      t.check("mouse wakes, glued newline stripped", !link.deviceAsleep && link.activeProfile === "Desktop", [link.deviceAsleep, link.activeProfile])

      expect("dpi 800", "dpi", 800)
      link._onLine("Global")
      t.check("stray name ignored while waiting for OK", link._pending !== null && link.currentDpi !== 800)
      link._onLine("OK")
      t.check("then OK applies", link.currentDpi === 800, link.currentDpi)

      expect("oled bogus", "oled", "x")
      link._onLine("ERROR: Unknown OLED subcommand")
      t.check("app errors are shown", link.lastError === "Unknown OLED subcommand", link.lastError)
      expect("profile get", "get")
      link._onLine("Desktop")
      t.check("a background poll keeps a click's error", link.lastError === "Unknown OLED subcommand", link.lastError)
      expect("dpi 800", "dpi", 800)
      link._onLine("OK")
      t.check("the next successful click clears it", link.lastError === "", link.lastError)

      expect("profile list", "list")
      link._onLine("Global"); link._onLine("<img src=x>"); link._onLine("")
    },
    function() {
      t.check("list ends after a quiet gap, markup kept as plain text", link._pending === null
        && JSON.stringify(link.profiles) === '["Global","<img src=x>"]', link.profiles)
      expect("profile list", "list")
      for (var i = 0; i < 40; i++) link._onLine("P" + i + "-" + "x".repeat(100))
    },
    function() {
      t.check("list capped at 32 names of 64 characters", link.profiles.length === 32 && link.profiles[0].length === 64,
        [link.profiles.length, link.profiles[0] ? link.profiles[0].length : 0])
      t.check("snapshot carries the state", link.snapshot().activeProfile === "Desktop" && link.snapshot().profiles.length === 32)
      var before = link._queue.length
      link.setDpi(NaN); link.setDpi(0); link.setDpi(99999); link.setOled("bogus"); link.showMessage("   ")
      t.check("invalid commands are never queued", link._queue.length === before)
      link.startControlPanel("/nonexistent/Swiftpoint X1 Control Panel", false)
      t.check("an inactive Link never launches anything", !link.launching)
      t.check("valid executable path accepted", link._validExe("/opt/x1/Swiftpoint X1 Control Panel"))
      t.check("other executables rejected", !link._validExe("/usr/bin/sh") && !link._validExe("relative/Swiftpoint X1 Control Panel")
        && !link._validExe("/a\n/Swiftpoint X1 Control Panel"))
      console.warn("RESULT passed=" + t.passed + " failed=" + t.failed)
      Qt.exit(t.failed ? 1 : 0)
    }
  ]

  Timer {
    interval: 400
    running: true
    repeat: true
    onTriggered: {
      try { t.steps[t.step++]() } catch (e) { t.check("step " + t.step + " threw", false, String(e)); Qt.exit(1) }
      if (t.step >= t.steps.length) running = false
    }
  }
}
