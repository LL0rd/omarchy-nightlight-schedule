import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

// Night light scheduler. Owns the hyprsunset temperature while a schedule is
// set: fixed times or sunset to sunrise, with a gradual transition. A manual
// switch (from the panel, the Omarchy menu or `omarchy toggle nightlight`)
// overrides the schedule until its next change, like KDE's Night Light.
//
// Settings: ~/.config/omarchy/nightlight-schedule.json (watched, hand edits apply live).
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string home: Quickshell.env("HOME")
  readonly property string configPath: home + "/.config/omarchy/nightlight-schedule.json"
  readonly property string weatherLocationPath: home + "/.local/state/omarchy/settings/weather.json"

  property var rawConfig: ({})
  readonly property var config: Model.normalizeConfig(rawConfig)
  property bool configLoaded: false

  // What the schedule wants right now, refreshed by the tick.
  property var desired: Model.desiredState(Date.now(), config)
  // Manual override: { temperature, until } (until = epoch ms or null = until changed).
  property var override: null
  readonly property int targetTemperature: override ? override.temperature : desired.temperature

  property var appliedTemperature: null   // what we last set
  property var actualTemperature: null    // what hyprsunset reports
  property real lastApplyAt: 0
  readonly property bool active: (actualTemperature !== null ? actualTemperature : (appliedTemperature || Model.DAY_TEMPERATURE)) < Model.DAY_TEMPERATURE

  property bool detectingLocation: false
  property var sunToday: config.location ? Model.sunTimes(Date.now(), config.location.latitude, config.location.longitude) : null

  function log(msg) { console.log("nightlight-schedule " + new Date().toISOString() + " " + msg) }

  // ---------- Config ----------

  function saveConfig(patch) {
    var merged = Object.assign({}, rawConfig || {}, patch || {})
    rawConfig = merged
    configFile.setText(JSON.stringify(Model.normalizeConfig(merged), null, 2) + "\n")
    evaluate()
  }

  function setMode(mode) {
    saveConfig({ mode: mode })
    override = null
    // Turning the schedule off also ends a night it started.
    if (mode === "off" && appliedTemperature !== null && appliedTemperature < Model.DAY_TEMPERATURE) apply(Model.DAY_TEMPERATURE)
    if (mode === "sun" && !config.location) detectLocation()
    evaluate()
  }

  // The temperature slider is a direct control, like KDE's: moving it shows the
  // new warmth right away and holds it until the schedule's next change (in
  // Manual mode: until switched off). This makes it work even when the night
  // light was switched on outside the plugin, where `override` is still null.
  function holdTemperature(temp) {
    var d = Model.desiredState(Date.now(), config)
    return { temperature: temp, until: config.mode === "off" ? null : d.nextChange }
  }

  // Live feedback while dragging: apply without saving, and pin the value so
  // the 20 s tick does not snap the screen back to the schedule mid-drag.
  function previewTemperature(temp) {
    var t = Model.normalizeConfig({ temperature: temp }).temperature
    if (targetTemperature === t) return
    override = holdTemperature(t)
    apply(t)
  }

  // Release: keep the previewed temperature and persist it to the config.
  function setTemperature(temp) {
    var t = Model.normalizeConfig({ temperature: temp }).temperature
    override = holdTemperature(t)
    saveConfig({ temperature: t })
  }

  // ---------- Manual on/off ----------

  function setManual(on) {
    var temp = on ? config.temperature : Model.DAY_TEMPERATURE
    var d = Model.desiredState(Date.now(), config)
    // Switching to what the schedule wants anyway just resumes the schedule.
    if (config.mode !== "off" && (d.temperature < Model.DAY_TEMPERATURE) === on) override = null
    else override = { temperature: temp, until: config.mode === "off" ? null : d.nextChange }
    log("manual " + (on ? "on" : "off") + (override && override.until ? " until " + new Date(override.until).toISOString() : ""))
    evaluate()
  }

  function toggle() { setManual(!active) }

  function resumeSchedule() {
    override = null
    evaluate()
  }

  // ---------- Engine ----------

  property string lastMode: ""

  function evaluate() {
    var now = Date.now()
    // A new mode starts from its own schedule, not from a choice made under the old one.
    if (config.mode !== lastMode) {
      if (lastMode !== "") override = null
      lastMode = config.mode
    }
    desired = Model.desiredState(now, config)
    sunToday = config.location ? Model.sunTimes(now, config.location.latitude, config.location.longitude) : null
    if (override && override.until !== null && now >= override.until) {
      log("override expired")
      override = null
    }
    // Schedule off and no manual choice: leave the screen to whoever else drives it.
    if (config.mode === "off" && !override) return
    if (appliedTemperature !== targetTemperature || actualTemperature === null && targetTemperature < Model.DAY_TEMPERATURE)
      apply(targetTemperature)
  }

  function apply(temp) {
    if (applyProcess.running) { pendingApply = temp; return }
    appliedTemperature = temp
    lastApplyAt = Date.now()
    applyProcess.command = ["bash", "-c",
      'pgrep -x hyprsunset >/dev/null || { setsid uwsm-app -- hyprsunset >/dev/null 2>&1 & sleep 1; }; ' +
      'hyprctl hyprsunset temperature "$1" >/dev/null' +
      // Even daylight tints the screen, so day also restores the identity matrix.
      (temp >= Model.DAY_TEMPERATURE ? ' && hyprctl hyprsunset identity >/dev/null' : '') +
      // Keep Omarchy's own night light indicator in sync.
      '; omarchy-shell nightlight refresh >/dev/null 2>&1 || true',
      "_", String(temp)]
    applyProcess.running = true
  }
  property var pendingApply: null

  // Someone else switched the night light (Omarchy menu, keybinding, CLI):
  // treat it as a manual override until the schedule's next change.
  function handleProbe(temp) {
    actualTemperature = temp
    if (applyProcess.running || Date.now() - lastApplyAt < 5000) return
    if (temp === null || appliedTemperature === null) return
    if ((temp < Model.DAY_TEMPERATURE) !== (appliedTemperature < Model.DAY_TEMPERATURE)) {
      var d = Model.desiredState(Date.now(), config)
      override = { temperature: temp < Model.DAY_TEMPERATURE ? temp : Model.DAY_TEMPERATURE, until: config.mode === "off" ? null : d.nextChange }
      appliedTemperature = override.temperature
      log("external change to " + temp + " K, holding until next schedule change")
    }
  }

  // ---------- Location (sunset/sunrise) ----------

  function detectLocation() {
    if (locationProcess.running) return
    detectingLocation = true
    // Omarchy's weather location if set by hand, else the same lookup the
    // weather widget uses (geo.omarchy.org).
    locationProcess.running = true
  }

  function applyLocation(raw) {
    detectingLocation = false
    try {
      var data = JSON.parse(String(raw || ""))
      var lat = Number(data.latitude), lon = Number(data.longitude)
      if (!isFinite(lat) || !isFinite(lon)) throw new Error("no coordinates")
      saveConfig({ location: { name: String(data.name || "").slice(0, 80), latitude: lat, longitude: lon } })
      log("location " + data.name + " " + lat + "," + lon)
    } catch (e) {
      log("location lookup failed")
    }
  }

  // ---------- Processes ----------

  FileView {
    id: configFile
    path: root.configPath
    watchChanges: true
    // Without atomic writes the watcher can read the file mid-write, fail to
    // parse it, and quietly reset the config (and the slider) to defaults.
    atomicWrites: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { root.rawConfig = JSON.parse(text() || "{}") || {} } catch (e) { root.rawConfig = {} }
      root.configLoaded = true
      if (root.config.mode === "sun" && !root.config.location) root.detectLocation()
      root.evaluate()
    }
    onLoadFailed: {
      root.rawConfig = {}
      root.configLoaded = true
    }
  }

  Process {
    id: applyProcess
    onExited: {
      if (root.pendingApply !== null) {
        var t = root.pendingApply
        root.pendingApply = null
        root.apply(t)
        return
      }
      probeProcess.running = true
    }
  }

  Process {
    id: probeProcess
    // Only a clean answer counts: while hyprsunset is not running, hyprctl's
    // error text carries numbers of its own (the socket path).
    command: ["bash", "-c", "out=$(hyprctl hyprsunset temperature 2>/dev/null) && printf '%s\\n' \"$out\""]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var m = /^\s*([0-9]{3,5})\s*$/.exec(String(text || ""))
        root.handleProbe(m ? Number(m[1]) : null)
      }
    }
  }

  Process {
    id: locationProcess
    command: ["bash", "-c",
      'f="$1"; if [ -f "$f" ] && jq -e ".latitude and .longitude" "$f" >/dev/null 2>&1; then cat "$f"; ' +
      'else curl -fsS --max-time 5 https://geo.omarchy.org/; fi', "_", root.weatherLocationPath]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.applyLocation(text) }
    onExited: function(code) { if (code !== 0) root.detectingLocation = false }
  }

  // 20 s is fine-grained enough for transitions (steps of 50 K) and catches
  // up by itself after suspend or a clock change.
  Timer {
    interval: 20000
    running: root.configLoaded
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      root.evaluate()
      if (!probeProcess.running && !applyProcess.running) probeProcess.running = true
    }
  }

  function statusJson() {
    return JSON.stringify({
      mode: config.mode,
      temperature: config.temperature,
      start: config.start,
      end: config.end,
      transition: config.transition,
      location: config.location,
      active: active,
      appliedTemperature: appliedTemperature,
      actualTemperature: actualTemperature,
      scheduleTemperature: desired.temperature,
      nextChange: desired.nextChange ? new Date(desired.nextChange).toISOString() : null,
      override: override ? { temperature: override.temperature, until: override.until ? new Date(override.until).toISOString() : null } : null,
      sunrise: sunToday ? new Date(sunToday.sunrise).toISOString() : null,
      sunset: sunToday ? new Date(sunToday.sunset).toISOString() : null
    })
  }

  IpcHandler {
    target: "nightlight-schedule"
    function status(): string { return root.statusJson() }
    function on(): string { root.setManual(true); return "on" }
    function off(): string { root.setManual(false); return "off" }
    function toggle(): string { var was = root.active; root.toggle(); return was ? "off" : "on" }
    function resume(): string { root.resumeSchedule(); return "resumed" }
  }
}
