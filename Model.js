// Pure schedule math for the night light: no QML, no I/O, so it can be unit
// tested with node (see tests/model.test.js).

var DAY_TEMPERATURE = 6500
var MIN_TEMPERATURE = 2500
var MAX_TEMPERATURE = 6000
var DEFAULT_TEMPERATURE = 4000
var MODES = ["off", "times", "sun"]
var TRANSITIONS = [0, 15, 30, 60]

function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }

function parseClock(value, fallback) {
  var m = /^([01]?\d|2[0-3]):([0-5]\d)$/.exec(String(value || ""))
  return m ? Number(m[1]) * 60 + Number(m[2]) : fallback
}

function formatClock(minutes) {
  var m = ((Math.round(minutes) % 1440) + 1440) % 1440
  var h = Math.floor(m / 60), mm = m % 60
  return (h < 10 ? "0" : "") + h + ":" + (mm < 10 ? "0" : "") + mm
}

function normalizeConfig(raw) {
  var c = raw && typeof raw === "object" && !Array.isArray(raw) ? raw : {}
  var loc = c.location && typeof c.location === "object" ? c.location : {}
  var lat = Number(loc.latitude), lon = Number(loc.longitude)
  var hasLoc = isFinite(lat) && isFinite(lon) && Math.abs(lat) <= 90 && Math.abs(lon) <= 180
  var temp = Math.round(Number(c.temperature) / 100) * 100
  var transition = Number(c.transition)
  return {
    mode: MODES.indexOf(c.mode) >= 0 ? c.mode : "off",
    temperature: isFinite(temp) && temp > 0 ? clamp(temp, MIN_TEMPERATURE, MAX_TEMPERATURE) : DEFAULT_TEMPERATURE,
    start: formatClock(parseClock(c.start, 20 * 60)),
    end: formatClock(parseClock(c.end, 7 * 60)),
    transition: TRANSITIONS.indexOf(transition) >= 0 ? transition : 30,
    location: hasLoc ? {
      name: typeof loc.name === "string" ? loc.name.slice(0, 80) : "",
      latitude: lat,
      longitude: lon
    } : null
  }
}

// Sunrise equation (NOAA / Wikipedia), accurate to about a minute.
// Returns { sunrise, sunset } as epoch ms for the local calendar day of
// `dayMs`, or null in polar day/night.
function sunTimes(dayMs, latitude, longitude) {
  var rad = Math.PI / 180
  var d = new Date(dayMs)
  var noon = new Date(d.getFullYear(), d.getMonth(), d.getDate(), 12, 0, 0).getTime()
  var jd = noon / 86400000 + 2440587.5
  var n = Math.round(jd - 2451545.0 + 0.0008 + longitude / 360) 
  var jStar = n - longitude / 360
  var M = (357.5291 + 0.98560028 * jStar) % 360
  var C = 1.9148 * Math.sin(M * rad) + 0.02 * Math.sin(2 * M * rad) + 0.0003 * Math.sin(3 * M * rad)
  var lambda = (M + C + 180 + 102.9372) % 360
  var jTransit = 2451545.0 + jStar + 0.0053 * Math.sin(M * rad) - 0.0069 * Math.sin(2 * lambda * rad)
  var sinDecl = Math.sin(lambda * rad) * Math.sin(23.4397 * rad)
  var cosDecl = Math.cos(Math.asin(sinDecl))
  var cosOmega = (Math.sin(-0.833 * rad) - Math.sin(latitude * rad) * sinDecl) / (Math.cos(latitude * rad) * cosDecl)
  if (cosOmega < -1 || cosOmega > 1) return null
  var omega = Math.acos(cosOmega) / rad
  var toMs = function(j) { return Math.round((j - 2440587.5) * 86400000) }
  return { sunrise: toMs(jTransit - omega / 360), sunset: toMs(jTransit + omega / 360) }
}

function localMinutesToMs(dayMs, minutes) {
  var d = new Date(dayMs)
  return new Date(d.getFullYear(), d.getMonth(), d.getDate(), 0, minutes, 0).getTime()
}

// Night intervals [start, end) that could contain or follow `nowMs`.
function nightIntervals(nowMs, cfg) {
  var out = []
  for (var off = -1; off <= 1; off++) {
    var day = nowMs + off * 86400000
    if (cfg.mode === "times") {
      var s = parseClock(cfg.start, 1200), e = parseClock(cfg.end, 420)
      if (s === e) continue
      var startMs = localMinutesToMs(day, s)
      var endMs = localMinutesToMs(day + (e <= s ? 86400000 : 0), e)
      out.push({ start: startMs, end: endMs })
    } else if (cfg.mode === "sun" && cfg.location) {
      var today = sunTimes(day, cfg.location.latitude, cfg.location.longitude)
      var tomorrow = sunTimes(day + 86400000, cfg.location.latitude, cfg.location.longitude)
      if (today && tomorrow) out.push({ start: today.sunset, end: tomorrow.sunrise })
    }
  }
  return out
}

// What the screen should show at `nowMs`:
//   { temperature, night, nextChange }  (nextChange: epoch ms of the next
//   boundary a manual override lasts until, null when the schedule is off).
function desiredState(nowMs, cfg) {
  var day = { temperature: DAY_TEMPERATURE, night: false, nextChange: null, fading: false }
  if (cfg.mode === "off") return day
  var intervals = nightIntervals(nowMs, cfg)
  var fadeMs = cfg.transition * 60000
  var next = null
  for (var i = 0; i < intervals.length; i++) {
    var iv = intervals[i]
    var fade = Math.min(fadeMs, (iv.end - iv.start) / 2)
    if (nowMs >= iv.start && nowMs < iv.end) {
      var f = 1
      if (fade > 0 && nowMs < iv.start + fade) f = (nowMs - iv.start) / fade
      else if (fade > 0 && nowMs >= iv.end - fade) f = (iv.end - nowMs) / fade
      var t = Math.round((DAY_TEMPERATURE + (cfg.temperature - DAY_TEMPERATURE) * clamp(f, 0, 1)) / 50) * 50
      return { temperature: t, night: true, nextChange: iv.end - fade, fading: f < 1, nightStart: iv.start, nightEnd: iv.end }
    }
    if (iv.start > nowMs && (next === null || iv.start < next.start)) next = iv
  }
  if (next) { day.nextChange = next.start; day.nightStart = next.start; day.nightEnd = next.end }
  return day
}

if (typeof module !== "undefined") {
  module.exports = { DAY_TEMPERATURE: DAY_TEMPERATURE, MIN_TEMPERATURE: MIN_TEMPERATURE, MAX_TEMPERATURE: MAX_TEMPERATURE,
    TRANSITIONS: TRANSITIONS, parseClock: parseClock, formatClock: formatClock, normalizeConfig: normalizeConfig,
    sunTimes: sunTimes, nightIntervals: nightIntervals, desiredState: desiredState }
}
