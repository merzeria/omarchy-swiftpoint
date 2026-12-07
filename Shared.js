.pragma library

// One copy of this library exists per shell, shared by every bar's widget.
// The first widget leads: its Link holds the only connection to the X1
// Control Panel (which answers only its most recent client) and it hands the
// mouse's state to the others. When the leader goes, the next one takes over.

var widgets = []
var last = null

function register(widget) {
  if (widgets.indexOf(widget) < 0) widgets.push(widget)
  return widgets[0] === widget
}

function unregister(widget) {
  var i = widgets.indexOf(widget)
  if (i < 0) return
  widgets.splice(i, 1)
  if (i === 0 && widgets.length > 0) widgets[0].promote()
}

function leader() {
  return widgets.length > 0 ? widgets[0] : null
}

function broadcast(state) {
  last = state
  for (var i = 0; i < widgets.length; i++) {
    try { widgets[i].receive(state) } catch (e) {}
  }
}
