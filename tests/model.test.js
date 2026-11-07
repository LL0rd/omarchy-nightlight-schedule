// Run with: TZ=Europe/Sofia node tests/model.test.js
const assert = require("assert")
const M = require("../Model.js")
const at = s => new Date(s).getTime()

// Sunrise/sunset for Varna, 2026-11-07 (reference: 06:51 / 16:53 local, ±3 min)
const sun = M.sunTimes(at("2026-11-07T12:00"), 43.219, 27.910)
const hm = t => { const d = new Date(t); return d.getHours() * 60 + d.getMinutes() }
assert(Math.abs(hm(sun.sunrise) - (6 * 60 + 51)) <= 3, "sunrise")
assert(Math.abs(hm(sun.sunset) - (16 * 60 + 53)) <= 3, "sunset")
assert.strictEqual(M.sunTimes(at("2026-06-21T12:00"), 78.2, 15.6), null, "polar day")

const cfg = M.normalizeConfig({ mode: "times", start: "20:00", end: "07:00", temperature: 4000, transition: 30 })
const t = s => M.desiredState(at(s), cfg)
assert.strictEqual(t("2026-11-07T12:00").temperature, 6500)
assert.strictEqual(t("2026-11-07T12:00").nextChange, at("2026-11-07T20:00"))
assert.strictEqual(t("2026-11-07T20:15").temperature, 5250, "halfway into the evening fade")
assert.strictEqual(t("2026-11-07T23:00").temperature, 4000)
assert.strictEqual(t("2026-11-08T03:00").nextChange, at("2026-11-08T06:30"), "override lasts until the morning fade")
assert.strictEqual(t("2026-11-08T06:45").temperature, 5250, "halfway into the morning fade")
assert.strictEqual(t("2026-11-08T07:00").temperature, 6500)

// Same-day window and instant switching
const day = M.normalizeConfig({ mode: "times", start: "13:00", end: "14:00", temperature: 3000, transition: 0 })
assert.strictEqual(M.desiredState(at("2026-11-07T13:00"), day).temperature, 3000)
assert.strictEqual(M.desiredState(at("2026-11-07T14:00"), day).temperature, 6500)

// Off and sanitising
assert.strictEqual(M.desiredState(at("2026-11-07T23:00"), M.normalizeConfig({})).temperature, 6500)
const bad = M.normalizeConfig({ mode: "evil", temperature: 1e9, start: "99:99", transition: 7, location: { latitude: 500 } })
assert.deepStrictEqual([bad.mode, bad.temperature, bad.start, bad.transition, bad.location], ["off", 6000, "20:00", 30, null])

console.log("model tests passed")
