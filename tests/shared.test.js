// Leader election between the bar widgets (Shared.js). Run: node tests/shared.test.js
const fs = require("fs")
const path = require("path")

const src = fs.readFileSync(path.join(__dirname, "..", "Shared.js"), "utf8").replace(".pragma library", "")
const S = new Function(src + "; return { register, unregister, leader, broadcast, get last() { return last }, widgets }")()

let passed = 0, failed = 0
function check(name, ok) {
  ok ? passed++ : failed++
  console.log((ok ? "PASS " : "FAIL ") + name)
}

const widget = name => ({ name, lead: false, got: null, promote() { this.lead = true }, receive(s) { this.got = s } })
const a = widget("a"), b = widget("b"), c = widget("c")

check("first widget leads", S.register(a) === true)
check("second widget follows", S.register(b) === false)
check("registering twice doesn't duplicate", S.register(b) === false && S.widgets.length === 2)

const boom = { promote() {}, receive() { throw new Error("broken widget") } }
S.register(boom)
S.register(c)
S.broadcast({ activeProfile: "Desktop" })
check("broadcast reaches every widget, even past a broken one", [a, b, c].every(w => w.got && w.got.activeProfile === "Desktop"))
check("last state is kept for widgets that arrive later", S.last.activeProfile === "Desktop")
S.unregister(boom)

S.unregister(b)
check("a follower leaving keeps the leader", S.leader() === a && !c.lead)
S.unregister(a)
check("the leader leaving promotes the next widget", S.leader() === c && c.lead)
S.unregister(c)
S.unregister(c)
check("no widgets, no leader", S.leader() === null)

console.log(`RESULT passed=${passed} failed=${failed}`)
process.exit(failed ? 1 : 0)
