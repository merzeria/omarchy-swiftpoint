import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Shared.js" as Shared

// One copy of this widget runs per bar. The first one leads (Shared.js): its
// Link holds the shell's only connection to the X1 Control Panel and passes
// the mouse's state to the others, which send their clicks back to it.
BarWidget {
  id: root
  moduleName: "io.github.merzeria.swiftpoint"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // Empty means "find it": the Link reads it from the running app or searches for it.
  readonly property string appPath: settings && settings.appPath ? String(settings.appPath) : ""
  readonly property bool showProfileName: !settings || settings.showProfileName !== false
  readonly property int pollSeconds: settings && settings.pollSeconds ? Number(settings.pollSeconds) : 5

  readonly property var dpiPresets: [400, 800, 1200, 1600, 2000, 3200]
  readonly property var oledModes: link.oledModes

  // ---- Shared state --------------------------------------------------------
  property bool isLeader: false
  property var mouse: ({})

  readonly property bool online: mouse.online === true
  readonly property bool launching: mouse.launching === true
  readonly property bool appMissing: mouse.appMissing === true
  readonly property bool asleep: online && mouse.deviceAsleep === true
  readonly property bool ready: online && !asleep
  readonly property var profiles: Array.isArray(mouse.profiles) ? mouse.profiles : []
  readonly property string activeProfile: mouse.activeProfile ? String(mouse.activeProfile) : ""
  readonly property int currentDpi: mouse.currentDpi ? Number(mouse.currentDpi) : 0
  readonly property string oledMode: mouse.oledMode ? String(mouse.oledMode) : ""
  readonly property int vibrationStrength: mouse.vibrationStrength !== undefined ? Number(mouse.vibrationStrength) : 60
  readonly property int vibrationDuration: mouse.vibrationDuration !== undefined ? Number(mouse.vibrationDuration) : 250
  readonly property string lastError: mouse.lastError ? String(mouse.lastError) : ""

  Link {
    id: link
    active: root.isLeader
    pollSeconds: root.pollSeconds
    onChanged: Shared.broadcast(link.snapshot())
  }

  // Called by Shared.js.
  function receive(state) { root.mouse = state }
  function promote() {
    root.isLeader = true
    Shared.broadcast(link.snapshot())
  }
  function perform(action, value) {
    switch (action) {
    case "refresh": link.refreshProfiles(); break
    case "profile": link.setProfile(value); break
    case "cycle": link.cycleProfile(); break
    case "dpi": link.setDpi(value); break
    case "oled": link.setOled(value); break
    case "message": link.showMessage(value); break
    case "buzz": link.buzz(); break
    case "strength": link.vibrationStrength = Math.max(0, Math.min(100, Math.round(value))); break
    case "duration": link.vibrationDuration = Math.max(50, Math.min(1000, Math.round(value / 50) * 50)); break
    case "start": link.startControlPanel(value.path, value.show); break
    }
  }

  // Runs an action on the leader's Link, wherever it is.
  function act(action, value) {
    const lead = Shared.leader()
    if (lead) lead.perform(action, value)
  }

  Component.onCompleted: {
    root.isLeader = Shared.register(root)
    if (Shared.last) root.mouse = Shared.last
  }
  Component.onDestruction: Shared.unregister(root)

  function setProfile(name) { act("profile", name) }
  function cycleProfile() { act("cycle") }
  function setDpi(value) { act("dpi", value) }
  function setOled(mode) { act("oled", mode) }
  function showMessage(text) { act("message", text) }
  function buzz() { act("buzz") }
  function setVibrationStrength(v) { act("strength", v) }
  function setVibrationDuration(v) { act("duration", v) }
  function startControlPanel(showWindow) { act("start", { path: root.appPath, show: showWindow }) }

  property bool popupOpen: false
  function close() { popupOpen = false }
  onPopupOpenChanged: if (popupOpen && online) act("refresh")

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- Bar -----------------------------------------------------------------
  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    dimmed: !root.ready
    text: {
      const glyph = root.online ? "󰍽" : "󰍾"
      if (root.vertical || !root.showProfileName || !root.ready || root.activeProfile === "") return glyph
      return glyph + " " + root.activeProfile
    }
    tooltipText: !root.online ? strings.t("tooltip.offline")
      : root.asleep ? strings.t("tooltip.asleep")
      : strings.t("tooltip.profile").arg(root.activeProfile)
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton && root.ready) root.cycleProfile()
      else root.popupOpen = !root.popupOpen
    }
  }

  // ---- Popup ---------------------------------------------------------------
  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    wrapMode: Text.Wrap
  }

  component Header: PanelSectionHeader {
    foreground: Commons.Color.popups.text
    topPadding: Style.space(6)
  }

  component Chip: Button {
    bordered: true
    foreground: Commons.Color.popups.text
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(330))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(6)

      Label {
        width: parent.width
        text: strings.t("title")
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      Label {
        width: parent.width
        opacity: 0.7
        text: root.appMissing && !root.online ? strings.t("status.missing")
          : root.asleep ? strings.t("status.asleep")
          : root.online ? strings.t("status.online")
          : root.launching ? strings.t("status.starting")
          : strings.t("status.offline")
      }

      Chip {
        visible: !root.online
        enabled: !root.launching
        text: strings.t("action.start")
        onClicked: root.startControlPanel(false)
      }

      // Everything below needs the API and an awake mouse.
      Column {
        visible: root.ready
        width: parent.width
        spacing: Style.space(6)

        Header { text: strings.t("section.profile") }
        Flow {
          width: parent.width
          spacing: Style.space(6)
          Repeater {
            model: root.profiles
            Chip {
              required property string modelData
              text: modelData
              selected: modelData === root.activeProfile
              onClicked: root.setProfile(modelData)
            }
          }
        }
        Label {
          visible: root.profiles.length === 0
          opacity: 0.7
          text: strings.t("profiles.none")
        }

        Header { text: strings.t("section.dpi") }
        Flow {
          width: parent.width
          spacing: Style.space(6)
          Repeater {
            model: root.dpiPresets
            Chip {
              required property int modelData
              text: Commons.I18n.formatNumber(modelData)
              selected: modelData === root.currentDpi
              onClicked: root.setDpi(modelData)
            }
          }
        }

        Header { text: strings.t("section.oled") }
        Flow {
          width: parent.width
          spacing: Style.space(6)
          Repeater {
            model: root.oledModes
            Chip {
              required property string modelData
              text: strings.t("oled." + modelData)
              selected: modelData === root.oledMode
              onClicked: root.setOled(modelData)
            }
          }
        }

        Header { text: strings.t("section.message") }
        Row {
          width: parent.width
          spacing: Style.space(6)
          TextField {
            id: messageField
            width: parent.width - sendButton.width - parent.spacing
            maximumLength: 19
            placeholderText: strings.t("message.placeholder")
            onAccepted: root.showMessage(text)
          }
          Chip {
            id: sendButton
            anchors.verticalCenter: parent.verticalCenter
            text: strings.t("message.send")
            onClicked: root.showMessage(messageField.text)
          }
        }

        Header { text: strings.t("section.vibration") }
        Label { text: strings.t("vibration.strength").arg(Commons.I18n.formatNumber(root.vibrationStrength)) }
        PanelSlider {
          width: parent.width
          minimum: 0
          maximum: 100
          step: 5
          integer: true
          value: root.vibrationStrength
          fillColor: Commons.Color.popups.text
          knobColor: Commons.Color.popups.text
          onMoved: function(v) { root.setVibrationStrength(v) }
          onReleased: function(v) { root.setVibrationStrength(v) }
        }
        Label { text: strings.t("vibration.duration").arg(Commons.I18n.formatNumber(root.vibrationDuration)) }
        PanelSlider {
          width: parent.width
          minimum: 50
          maximum: 1000
          step: 50
          integer: true
          value: root.vibrationDuration
          fillColor: Commons.Color.popups.text
          knobColor: Commons.Color.popups.text
          onMoved: function(v) { root.setVibrationDuration(v) }
          onReleased: function(v) { root.setVibrationDuration(v) }
        }
        Row {
          spacing: Style.space(6)
          topPadding: Style.space(4)
          Chip {
            text: "󰕦 " + strings.t("vibration.test")
            onClicked: root.buzz()
          }
          Chip {
            text: strings.t("action.open")
            onClicked: root.startControlPanel(true)
          }
        }
      }

      Label {
        visible: root.lastError !== ""
        width: parent.width
        color: Commons.Color.urgent
        text: strings.t("error").arg(root.lastError)
      }
    }
  }
}
