# omarchy-nightlight-schedule

**KDE-style Night Light for Omarchy / Hyprland: a color temperature slider, custom times or sunset to sunrise, and smooth transitions, right in the Omarchy bar.**

[Omarchy](https://omarchy.org) has a night light, but only as an on/off switch with a fixed 4000 K. Scheduling it means editing `hyprsunset.conf` by hand, and there is no "from sunset to sunrise" at all. This plugin adds the missing parts, like Night Light in KDE Plasma or Night Shift on macOS.

![Omarchy Night Light panel with color temperature slider and schedule: custom times 8:00 PM to 7:00 AM with a 30 minute transition](screenshots/panel.png)

## Features

- **Color temperature slider** from 2500 K (warm) to 6000 K. Dragging previews the change live, and the chosen warmth holds like a manual switch until the next scheduled change.
- **Schedule**:
  - **Manual**: switch it on and off yourself.
  - **Custom times**, e.g. 20:00 to 07:00, adjustable in 15 minute steps.
  - **Sunset to sunrise**, calculated locally for your location. The location comes from Omarchy's weather setting or is detected the same way the Omarchy weather widget does it.
- **Smooth transitions** (instant, 15, 30 or 60 minutes) instead of a hard switch.
- **Manual override like KDE**: switching manually (panel, right-click on the bar icon, the Omarchy menu, `omarchy toggle nightlight`) holds until the next scheduled change. Then the schedule takes over again. **Resume schedule** does it right away.
- Bar icon shows the current state (sun or moon). Left-click opens the panel, right-click switches.
- English and German, following the language set in Omarchy.
- Scriptable through IPC.

## Requirements

- [Omarchy](https://omarchy.org) 4.5 or newer (Quickshell-based Omarchy shell). Tested on Omarchy 4.5.0.
- `hyprsunset` (ships with Omarchy).

## Installation

```bash
omarchy plugin add https://github.com/LL0rd/omarchy-nightlight-schedule.git --enable
```

The night light icon appears in the right section of the bar. Move it with `omarchy bar move ll0rd.nightlight-schedule --section <section>`.

Update with `omarchy plugin update`, uninstall with `omarchy plugin remove ll0rd.nightlight-schedule`.

## Configuration

Everything is set in the panel. The settings live in `~/.config/omarchy/nightlight-schedule.json` and can be edited by hand. Changes apply immediately.

```json
{
  "mode": "sun",
  "temperature": 4000,
  "start": "20:00",
  "end": "07:00",
  "transition": 30,
  "location": { "name": "Berlin", "latitude": 52.52, "longitude": 13.405 }
}
```

| Key | Values |
|---|---|
| `mode` | `off` (manual), `times`, `sun` |
| `temperature` | 2500 – 6000 (Kelvin, steps of 100) |
| `start`, `end` | `HH:MM`, used by `times` |
| `transition` | `0`, `15`, `30`, `60` minutes. The evening fade starts at `start` / sunset, the morning fade ends at `end` / sunrise. |
| `location` | Used by `sun`. Filled in by **Detect location**. Set it by hand for a fixed place. |

**Privacy:** sunrise and sunset are calculated on your machine. To detect the location, the plugin uses Omarchy's own weather location (`omarchy-weather-location --set`) if you set one. Otherwise it asks `geo.omarchy.org`, the IP lookup the Omarchy weather widget uses as well. Nothing else leaves your machine.

## IPC / scripting

```bash
omarchy-shell nightlight-schedule status   # JSON: mode, temperatures, next change, sunrise/sunset
omarchy-shell nightlight-schedule on       # switch on (holds until the next scheduled change)
omarchy-shell nightlight-schedule off
omarchy-shell nightlight-schedule toggle
omarchy-shell nightlight-schedule resume   # drop a manual override, follow the schedule
omarchy-shell nightlight-schedule.panel toggle
```

## How it works

The plugin is a shell service plus a bar widget. The service checks the schedule every 20 seconds and sets the temperature with `hyprctl hyprsunset temperature`, the same way Omarchy's own night light does. During a transition it steps the temperature in 50 K steps. If someone else switches the night light, the service notices and treats it as a manual override. It also catches up by itself after suspend.

While the mode is **Manual** and you have not switched anything, the plugin leaves the screen alone. Omarchy's toggle keeps working as before.

## Limitations

- Changing a time in the panel goes in 15 minute steps. For other times, edit the JSON file.
- In polar day or night there is no sunset or sunrise, so `sun` mode stays on daylight.

## Development

```bash
TZ=Europe/Sofia node tests/model.test.js   # schedule and sun position math
omarchy plugin validate .
```

## Related searches

Omarchy night light schedule · Omarchy night shift · Omarchy blue light filter · Hyprland night light sunset sunrise · hyprsunset GUI · hyprsunset schedule automatic · Omarchy change night light temperature · Hyprland redshift / gammastep alternative · KDE Night Light for Hyprland · f.lux for Omarchy

## Credits

Built on Omarchy's shell UI kit and its `omarchy.nightlight` service by David Heinemeier Hansson and contributors (MIT).

## License

[MIT](LICENSE)
