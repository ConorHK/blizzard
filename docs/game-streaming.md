# Game streaming

`abhartach` hosts Sunshine for Moonlight clients (NVIDIA Shield TV on the LAN and `dullahan` locally or over Tailscale).

## Host lifecycle (`abhartach`)

Sunshine manages the entire session lifecycle via `global_prep_cmd` (`stream-mode start` / `stream-mode stop --remote`) and the foreground `sunshine-big-picture` watcher, so every Moonlight client behaves identically with no SSH wrapper:

```
Moonlight connects to abhartach
  -> global_prep_cmd.do: stream-mode start
       - records pre-stream lock state, active workspace, and default PipeWire sink
       - cancels any pending post-stream suspend timer
       - wakes DPMS and unlocks hyprlock
       - holds systemd-inhibit (idle:sleep) so controller-only play never triggers hypridle
       - pauses dunst notifications and closes the eww sidebar
       - enables virtual HDMI-A-2 at the client's native resolution/FPS (and HDR if requested)
         and disables physical DP-1 / DP-2 (falls back to DP-1 before reboot)
       - switches to dedicated workspace `name:stream` with VRR off and float+center rules
         for windowed games/launchers
  -> app cmd: sunshine-big-picture
       - stops any desktop Steam instance and runs Steam Big Picture inside
         `gamescope -e` (matching the stream monitor's resolution, FPS, and HDR
         via `gamescope-wsi`) fullscreen on `name:stream` so gamescope composites
         both Big Picture and the in-game overlay directly
       - exits when Steam/gamescope exits, causing Sunshine to cleanly end the
         Moonlight stream
  -> global_prep_cmd.undo: stream-mode stop --remote
       - releases systemd-inhibit, reloads Hyprland (restores DP-1/DP-2 and normal tiling),
         restores workspace, PipeWire sink, dunst, and sidebar
       - if the desk was locked before the stream, re-locks, turns DPMS off, and schedules
         auto-suspend in 15m (aborted if unlocked, streaming again, or SSH is active)
```

### Virtual display

`blizzard.sunshine.virtualOutput = "HDMI-A-2"` forces an unused RX 7900 XT HDMI 2.1 port active with a generated 4K@120/60 + 1440p@144/120/60 + 1080p@120/60 HDR10 EDID (`drm.edid_firmware` + `video=HDMI-A-2:e`). `HDMI-A-2` is disabled in normal Hyprland usage and only enabled during streams, keeping desk monitors dark while preserving zero-copy `kms` capture. Reboot `abhartach` once after deploying for the kernel parameters to take effect (until then, `stream-mode` falls back to `DP-1`).

### Local breakout on `abhartach`

Press **`SUPER + SHIFT + M`** (works even while desk monitors are off) or run `stream-mode breakout`:

- Immediately restarts Sunshine to terminate the Moonlight stream.
- Closes Big Picture and restores `DP-1`/`DP-2`, regular Hyprland tiling, PipeWire audio, notifications, and sidebar.
- Leaves the session unlocked and cancels any post-stream auto-suspend timer.

## Laptop client (`dullahan`)

`remote-play` (also exposed in Vicinae as **RemotePlay**) checks whether Sunshine (`192.168.0.37:47984` on LAN, or `abhartach:47984` over Tailscale) is reachable; if not, it asks `sluagh` to run `wake-abhartach`, waits for port `47984`, and runs `moonlight stream` into `"Steam Big Picture"` with `--quit-after`.

- Automatically picks a LAN profile (`--bitrate 30000`, direct `192.168.0.37` when paired on LAN) vs a remote Tailscale profile (`--packet-size 1200 --bitrate 10000 --video-codec HEVC` to stay under WireGuard's 1280-byte MTU).
- Extra arguments pass through to Moonlight and override defaults, e.g. `remote-play --bitrate 15000`.
- Pair a new client once via Sunshine's web UI on port `47990`.
- Away from home, the tailnet ACL ([modules/tailnet/acl.nix](../modules/tailnet/acl.nix)) allows `tag:workstation` and `tag:client` to reach Sunshine's ports on `abhartach`.

## Living room Bluetooth via USB/IP (`puca` -> `abhartach`)

Android TV 11 on the Shield intercepts the DualSense PS button as `KEYCODE_HOME` and drops touchpad/gyro features over Bluetooth. Instead, `puca` (`192.168.0.165`, near the couch) exports its TP-Link UB500 USB Bluetooth dongle (`2357:0604`) over Linux `usbip` (`usbip-server`) strictly to `abhartach` (`192.168.0.37`), which attaches it via `usbip-client` (`usbip-attach-2357-0604.service`) as a local Bluetooth adapter (`hci1`).

- `usbip-attach-2357-0604.service` cleanly detaches before sleep and re-attaches on boot/resume (and auto-recovers if `puca` reboots); a udev rule disables USB autosuspend on attached interfaces because `vhci_hcd` does not propagate remote wakeup for idle Bluetooth reconnects.
- Pair the DualSense directly to the UB500 adapter on `abhartach` (`bluetoothctl` → `list` → `select <UB500-MAC>` → `pair`/`trust`/`connect`) for native Linux `hid-playstation` support (PS button opens Steam Overlay, touchpad, gyro, haptics, and multi-controller co-op).

## Living room trigger (DualSense -> Shield -> Home Assistant)

`puca` (`192.168.0.165`) runs Home Assistant on the same LAN as `abhartach` (`74:56:3c:b6:f0:7e`) and the NVIDIA Shield, so it can send Wake-on-LAN directly and launch Moonlight straight into Steam Big Picture via ADB.

### 1. NVIDIA Shield setup

1. Enable **HDMI-CEC** on the Shield and TV so waking the Shield via the DualSense PS button turns on the TV and switches HDMI input automatically.
2. Pair the DualSense to the Shield via Bluetooth (using Slot 1: hold `PS + Triangle` for 5s when powered off so you can reserve other slots for `abhartach`/`dullahan`).
3. In **Moonlight Android settings**:
   - Enable **Use PlayStation button as Home/Guide** so the PS button opens the Steam Overlay in-game (`L1 + R1 + Start + Select` force-quits a frozen stream).
   - Enable **Mouse emulation** (hold **Options/Start** ~2s to toggle right-stick cursor control when a launcher or dialog needs a mouse — Android TV 11 on the Shield does not pass DualSense touchpad swipes over Bluetooth).
   - Enable **HEVC** (and **HDR** if the TV supports HDR10) at **4K 60fps** (wired Ethernet recommended).
4. Sideload **MacroDroid** onto the Shield (`adb install`) and add one macro:
   - **Trigger**: `Bluetooth Event -> Device Connected` (`DualSense Wireless Controller`)
   - **Action**: `HTTP Request (POST)` to `http://192.168.0.165:8123/api/webhook/start_game_stream`
   - Do **not** add a disconnect macro to end the stream — a dead controller battery would kill an active game. Exit via Steam Big Picture, Moonlight quit, or `SUPER + SHIFT + M` on `abhartach`.

### 2. Moonlight `UUID` and `AppId`

- Host `UUID`: `86B09B26-D75F-F926-6C1E-84CF8980E2AC`
- `"Steam Big Picture"` `AppId`: `1093255277`

### 3. Home Assistant configuration (`puca`)

Add the Wake-on-LAN integration and automation in Home Assistant (`/config/configuration.yaml` and `/config/automations.yaml`):

```yaml
# configuration.yaml
wake_on_lan:

command_line:
  - binary_sensor:
      name: abhartach Sunshine
      command: "nc -z -w 2 192.168.0.37 47984 && echo ON || echo OFF"
      payload_on: "ON"
      payload_off: "OFF"
      scan_interval: 5
```

```yaml
# automations.yaml
- alias: "Start Steam Big Picture on Shield"
  id: start_steam_big_picture_shield
  mode: single
  triggers:
    - trigger: webhook
      webhook_id: start_game_stream
      local_only: true
  actions:
    - action: wake_on_lan.send_magic_packet
      data:
        mac: "74:56:3c:b6:f0:7e"
    - wait_template: "{{ is_state('binary_sensor.abhartach_sunshine', 'on') }}"
      timeout: "00:01:00"
      continue_on_timeout: false
    - action: androidtv.adb_command
      target:
        entity_id: media_player.android_tv_192_168_0_116
      data:
        command: >-
          am start -n com.limelight/com.limelight.ShortcutTrampoline
          --es "UUID" "86B09B26-D75F-F926-6C1E-84CF8980E2AC"
          --es "Name" "abhartach"
          --es "AppId" "1093255277"
```
