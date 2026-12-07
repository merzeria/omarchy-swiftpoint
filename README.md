# Swiftpoint for Omarchy

A bar widget for the [Omarchy](https://omarchy.org) shell that puts your Swiftpoint mouse's
everyday settings one click away: switch profiles, change DPI, pick what the OLED screen shows,
send it a short message, and test the vibration.

![The Swiftpoint popup on the Omarchy bar](screenshots/popup.png)

It talks to Swiftpoint's own **X1 Control Panel** through the API the Control Panel offers to
scripts, so it changes exactly what the Control Panel would. Built and tested with a **Swiftpoint
Z3** and X1 Control Panel **3.2.1.0** (the experimental Linux version).

> Not made by or affiliated with Swiftpoint.

## What you get

- **On the bar:** a mouse icon and the active profile's name. It follows profile switches you
  make on the mouse itself within a few seconds.
- **Left-click** opens a popup with:
  - **Profile:** every profile on the mouse; click one to switch.
  - **DPI:** 400, 800, 1200, 1600, 2000 or 3200.
  - **OLED display:** show the profile, DPI, battery, force, angles or cube, or turn it off.
  - **OLED message:** type up to 19 characters and press Enter or **Show** to put them on the screen.
  - **Vibration:** strength and length sliders, and **Buzz** to feel the result.
  - **Open Control Panel** for everything else.
- **Right-click** jumps to the next profile.
- Works on every monitor's bar at once, in all 50 of Omarchy's languages.

What the API can't change (button force, tilt, button mappings) still lives in the Control Panel.
To switch those quickly, save them in different profiles and switch profiles from the bar.

## Setup

You need the X1 Control Panel installed, allowed to reach the mouse, running, and with its API
turned on. The plugin can't work without it.

### 1. Install the X1 Control Panel

Download the Linux version from Swiftpoint's
[X1 Control Panel Experimental Linux Version](https://support.swiftpoint.com/portal/en/kb/articles/x1-control-panel-linux)
page and extract it anywhere you like, for example `~/Applications`. The plugin finds it by
itself in your home folder, `/opt`, `/mnt` or `/media`. If you keep it somewhere else, see
[Settings](#settings).

### 2. Let it reach the mouse

From inside the extracted folder, install Swiftpoint's udev rules, then unplug the receiver and
plug it back in:

```bash
sudo cp 60-Swiftpoint.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules && sudo udevadm trigger
```

### 3. Turn on the X1 API

Start the Control Panel, open its settings and turn on **X1 API** ("Allows third-party
apps/scripts to send commands to the mouse").

You can also turn it on while the Control Panel is closed, by setting `X1API=true` in
`~/.config/Swiftpoint X1 Control Panel/settings.ini`.

### 4. Add the plugin

```bash
omarchy plugin add https://github.com/merzeria/omarchy-swiftpoint --enable
```

It asks where on the bar to put the widget.

### 5. Optional: start the Control Panel at login

The Control Panel doesn't start by itself. Until it runs, the widget shows a crossed-out mouse,
and its popup has a **Start Control Panel** button that starts it in the tray. To have it start
at login instead, add this line to `~/.config/hypr/autostart.lua`, with your own folder:

```lua
o.launch_on_start([[sh -c 'cd "$HOME/Applications/Swiftpoint X1 Control Panel 3.2.1.0" && exec "./Swiftpoint X1 Control Panel" hide']])
```

`hide` starts it in the tray without opening its window.

## What the icon tells you

| Bar shows | Meaning |
| --- | --- |
| 󰍽 and the profile name | Connected, mouse awake |
| 󰍽 dimmed, no name | The mouse is asleep or switched off. Move it. |
| 󰍾 (crossed out), dimmed | The X1 Control Panel isn't running, or its X1 API setting is off |

Good to know:

- **DPI and the OLED mode can't be read back** from the mouse, so a button only shows as selected
  after you pick it here. Switching profiles may return the DPI to what that profile has saved.
- **Only one program at a time** can talk to the X1 API: the Control Panel answers whichever
  connected last. If you use your own scripts on it, the widget reconnects by itself afterwards.

## Settings

Change them with `omarchy bar set`:

| Setting | Default | What it does |
| --- | --- | --- |
| `appPath` | empty (find it) | Full path to the `Swiftpoint X1 Control Panel` executable. Only used by the Start and Open Control Panel buttons. |
| `showProfileName` | `true` | Show the profile name next to the icon, or just the icon. |
| `pollSeconds` | `5` | How often to check for profile switches made on the mouse (2–60). |

```bash
omarchy bar set io.github.merzeria.swiftpoint appPath "/path/to/Swiftpoint X1 Control Panel"
omarchy bar set io.github.merzeria.swiftpoint showProfileName false --json
```

## Updating and removing

```bash
omarchy plugin update io.github.merzeria.swiftpoint
omarchy plugin remove io.github.merzeria.swiftpoint
```

## Troubleshooting

- **Crossed-out icon although the Control Panel runs:** the X1 API is off (step 3), or the
  Control Panel was started before you turned it on. Quit it from the tray and start it again.
- **"Couldn't find the X1 Control Panel":** it's somewhere the plugin doesn't look. Set
  `appPath` (see [Settings](#settings)).
- **The Control Panel says it has no permission to access the device:** redo step 2 and replug
  the receiver.
- **The name doesn't update after a profile switch:** wait for the next check (5 seconds by
  default), or open the popup, which checks straight away.

## Development

The plugin lives in `~/.config/omarchy/plugins/io.github.merzeria.swiftpoint/`, which
`omarchy plugin add` made as a git clone of this repository. You can work on it right there.

| File | What it does |
| --- | --- |
| `BarWidget.qml` | The bar icon and the popup. One copy runs on each monitor's bar. |
| `Link.qml` | The connection to the X1 API: the command queue, reply parsing, and the mouse's state. |
| `Shared.js` | Picks one widget to lead. Only the leader's Link connects; it shares the state with the others, and they send their clicks to it. |
| `i18n/*.json` | The text, one file per Omarchy language. `en.json` is the reference. |
| `tests/` | Offline tests, and live tests against the real mouse. |

**After changing a file, restart the shell** with `omarchy restart shell`. Saving reloads most
plugins, but a widget already on the bar can keep running its old code until the shell restarts.

**Run the tests:**

```bash
tests/run.sh          # no mouse needed
tests/run.sh --live   # also drives the real mouse
```

The live tests switch to another profile and back, set the DPI to 1600 (set
`SWIFTPOINT_TEST_DPI` to use another value), change the OLED screen and back, and vibrate the
mouse. They need `socat`, the Control Panel running and the mouse awake. Disable the plugin on
the bar while they run, because it would compete for the API; `tests/run.sh --live` tells you how.

**Publish a change:** bump `version` in `manifest.json`, then commit and push. Everyone who
installed the plugin gets it with `omarchy plugin update`.

### The X1 API

The Control Panel listens on the local socket `/tmp/swiftpoint.x1.v2.command` while X1 API is on.
Send one command per line and read one reply line: `OK`, `ERROR: <reason>` or a value.
`profile list` replies with one profile per line followed by an empty line.

| Command | Reply |
| --- | --- |
| `profile list` | profile names, then an empty line |
| `profile get` | the active profile's name |
| `profile set <name>` | `OK`, even if no profile has that name |
| `dpi <value>` | `OK` |
| `vibrate <ms> <strength 0–100>` | `OK` |
| `oled profile\|dpi\|battery\|force\|angles\|cube\|blank` | `OK` |
| `oled message <up to 19 characters>` | `OK` |

While the mouse sleeps, every command answers `ERROR: No active device connected`. The Control
Panel replies only to its most recently connected client. It also accepts `oled image`,
`oled override`, `rgb` and `imu` commands, which this plugin doesn't use.

## Translations

Every Omarchy language is included. The translations other than English were machine-assisted;
corrections are welcome as pull requests to `i18n/<language>.json`.

## License

[MIT](LICENSE)
