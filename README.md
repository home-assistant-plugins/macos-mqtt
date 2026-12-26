# macos-mqtt — turn your Mac into a Home Assistant device over MQTT

A tiny macOS menu-bar app that turns your Mac into an MQTT device that
**Home Assistant auto-discovers** (MQTT Discovery). No Bun/Node/Python — just a
single native, Developer-ID-signed `.app`.

## Features

### Controls
| Entity | Type | Action |
|--------|------|--------|
| Volume | `number` | System output volume (0–100) |
| Mute | `switch` | Mute / unmute |
| Brightness | `number` | External display brightness over DDC (needs `m1ddc`) — controls **all** displays when none configured |
| Stream RTSP URL | `text` | Play an RTSP stream on screen via VLC — HA sets this to trigger it |
| Stream fullscreen | `switch` | Whether the stream opens fullscreen |
| Stop stream | `button` | Close the stream window |
| Open app | `select` | Installed apps (auto-scanned) — **opens on selection** |
| Display | `switch` | Wake / sleep display — **state synced to real display power** |
| Notification | `text` | Show a banner on the Mac |
| Speak | `text` | Speak text through the Mac speakers (`say`) |
| Lock screen | `button` | Lock immediately |
| Run shortcut | `select` | macOS Shortcuts — **runs on selection** |
| Keep awake | `switch` | Prevent sleep (`caffeinate`) |
| Open URL | `text` | Open a web/deeplink |
| Sleep | `button` | Put the Mac to sleep |
| Play/Pause · Next · Previous | `button` | Media control (`nowplaying-cli`) |
| Audio output | `select` | Switch the default output device (CoreAudio) |

### Keyboard events
| Entity | Type | Notes |
|--------|------|-------|
| Keyboard | `event` | Fires on **F1–F12**, with held modifiers: `f5`, `ctrl+f5`, `alt+f5`, `cmd+f5`, `ctrl+alt+cmd+shift+f5`… Modifier order is always `ctrl`, `alt`, `cmd`, `shift`. On a PC keyboard the **Windows key is `cmd`**. Attributes: `key`, `modifiers`, `ctrl`, `alt`, `cmd`, `shift`. |

**200 ms after every key event** a `clear` event is published (empty `key`,
no modifiers) to reset it; if another key is pressed within those 200 ms, the
pending `clear` is skipped so it never wipes the newer event. Ignore
`event_type == 'clear'` in automations.

Listen-only: the keys still reach the active app. Needs **Input Monitoring**
(System Settings → Privacy & Security → Input Monitoring → MQTT Bridge); the app
starts listening as soon as it is granted. Auto-repeat is ignored (one event per
press). On Apple keyboards F1–F12 act as media keys by default — enable
*"Use F1, F2, etc. keys as standard function keys"* or hold **fn**. Turn it off in
Settings → *Keyboard*.

```yaml
trigger:
  - platform: state
    entity_id: event.mac_keyboard
condition:
  - condition: template
    value_template: "{{ trigger.to_state.attributes.event_type == 'ctrl+alt+f5' }}"
action:
  - service: light.toggle
    target: { entity_id: light.living_room }
```

### Sensors
| Sensor | Type | Notes |
|--------|------|-------|
| CPU / RAM / Disk | `sensor` % | System usage |
| Local IP | `sensor` | LAN address |
| WiFi | `sensor` dBm | Signal strength (hidden on Ethernet) |
| Bluetooth | `binary_sensor` | On / off |
| Uptime | `sensor` | Time since boot |
| Disk free | `sensor` GB | Free space |
| Now playing | `sensor` | Current track (title — artist) |
| Audio app | `sensor` | App(s) currently producing audio |
| Battery / Charging | `sensor` % / `binary_sensor` | **Only on machines with a battery** |

Everything is grouped under **one device** in HA. A live **Command Log** window
records every command received from the server.

> Original goal: when someone **rings the doorbell**, an HA automation sets
> *Stream RTSP URL* to the camera's RTSP → the Mac shows it fullscreen, no manual
> app needed. Example:
>
> ```yaml
> - service: switch.turn_on
>   target: { entity_id: switch.mac_stream_fullscreen }
> - service: text.set_value
>   target: { entity_id: text.mac_stream_rtsp_url }
>   data: { value: "rtsp://user:pass@192.168.1.50:8554/ch1" }
> ```

## Requirements

- macOS 13+
- **VLC** for RTSP casting — https://www.videolan.org (or set a different player path).
- **m1ddc** for external-display brightness: `brew install m1ddc` (optional).
- **nowplaying-cli** for media control / now-playing: `brew install nowplaying-cli` (optional).
- An MQTT broker (e.g. Mosquitto) that Home Assistant uses.

## Install

1. Download `MQTT-Bridge-x.y.z.dmg` from [Releases](../../releases), open it and drag
   **MQTT Bridge.app** into `Applications`.
2. Open it — an icon appears in the **menu bar**.
3. Click it → **MQTT Settings…**, enter broker host/port/user/password, set a
   *Node ID* → **Save & reconnect**.
4. In Home Assistant → **Settings → Devices** — the device appears automatically.
5. Click the menu icon → **Open at Login** to start it on boot.

Config is stored at `~/Library/Application Support/macos-mqtt/config.json` (chmod 600).
Log file: `~/Library/Logs/macos-mqtt.log`.

## Build from source

Needs Command Line Tools (`swift`), **no full Xcode required**.

```bash
# regenerate the icon (optional)
scripts/make_icon.sh

# build + sign (Developer ID) → produces a signed .dmg
SIGN_ID="Developer ID Application: YOUR NAME (TEAMID)" scripts/build.sh 2.1.0

# notarize the dmg for distribution (needs an app-specific password)
APPLE_ID="you@example.com" TEAM_ID="TEAMID" APP_PASSWORD="xxxx-xxxx-xxxx-xxxx" \
    scripts/notarize.sh 2.1.0
```

Outputs `dist/MQTT Bridge.app` and `dist/MQTT-Bridge-2.1.0.dmg`.

## Architecture

- **MQTTClient.swift** — hand-written MQTT 3.1.1 client over `Network.framework` (zero deps): CONNECT (user/pass + LWT), PUBLISH QoS 0/1 + retain, SUBSCRIBE, keepalive, auto-reconnect.
- **Bridge.swift** — builds HA MQTT-discovery payloads and routes commands ↔ actions.
- **SystemControls.swift** — volume/mute (osascript), brightness (m1ddc/DDC), cast (VLC), apps (`open`), shortcuts, media (`nowplaying-cli`), sensors, sleep/lock.
- **KeyMonitor.swift** — listen-only `CGEventTap` for F1–F12 + modifiers → HA `event` entity.
- **CoreAudioControls.swift** — list/switch the default output device and detect apps producing audio (native CoreAudio).
- **App / SettingsView / LogView** — SwiftUI menu-bar UI.

## License

MIT — see [LICENSE](LICENSE).
