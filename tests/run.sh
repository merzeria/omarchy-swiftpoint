#!/bin/bash
# Runs the plugin's tests.
#   tests/run.sh          offline tests: no mouse or Control Panel needed
#   tests/run.sh --live   also drives the real mouse (switches profiles and back,
#                         sets the DPI to $SWIFTPOINT_TEST_DPI or 1600, vibrates)
set -u
cd "$(dirname "$0")/.."

status=0
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

run_qs() {
  # Quickshell won't import a folder outside the config's own, so each test
  # runs from a temporary copy that imports the plugin by its full path.
  local name; name=$(basename "$(dirname "$1")")
  mkdir -p "$work/$name"
  sed "s|@PLUGIN_DIR@|file://$PWD|" "$1" > "$work/$name/shell.qml"
  # Quickshell logs every line with a level prefix; keep only the results.
  timeout 120 qs -p "$work/$name/shell.qml" 2>&1 | sed 's/\x1b\[[0-9;]*m//g' \
    | grep -E 'PASS|FAIL|SKIP|RESULT|ERROR|Error' | grep -v 'Failed to register with host portal' | sed 's/^ *WARN qml: //'
  return "${PIPESTATUS[0]}"
}

echo "== Manifest"
omarchy plugin validate . || status=1

echo "== Leader election (Shared.js)"
node tests/shared.test.js || status=1

echo "== Reply parsing (Link.qml, offline)"
run_qs tests/offline/shell.qml || status=1

if [[ ${1:-} == --live ]]; then
  echo "== Live (Link.qml against the X1 Control Panel)"
  if [[ ! -S /tmp/swiftpoint.x1.v2.command ]]; then
    echo "The X1 Control Panel isn't running with X1 API turned on."; exit 1
  fi
  command -v socat >/dev/null || { echo "Live tests need socat (sudo pacman -S socat)."; exit 1; }
  if (( $(ss -x 2>/dev/null | grep -c 'swiftpoint.x1') > 0 )); then
    cat <<'EOF'
Something (most likely the plugin on your bar) is connected to the X1 API, and
the Control Panel only answers its newest client, so the two would steal each other's replies.
Disable it while testing, then enable it again afterwards:
  omarchy plugin disable io.github.merzeria.swiftpoint && omarchy restart shell
  tests/run.sh --live
  omarchy plugin enable io.github.merzeria.swiftpoint && omarchy restart shell
EOF
    exit 1
  fi
  run_qs tests/live/shell.qml || status=1
fi

exit $status
