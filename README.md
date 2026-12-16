# Monitor Control

A [DankMaterialShell](https://github.com/AvengeMedia/DankMaterialShell) bar widget for niri that puts per-display controls in a popout:

- brightness and contrast over DDC/CI (external monitors)
- resolution / refresh rate, scale, rotation and VRR
- drag-to-arrange layout map
- apply changes live, then save them or roll back
- power off all monitors

<p>
  <img src="screenshots/popout.png" width="450" alt="Monitor Control popout">
</p>

## Requirements

- DMS >= 2.1.0
- niri
- `ddcutil` for brightness/contrast, and access to the `/dev/i2c-*` devices (usually by being in the `i2c` group)

## Install

```sh
git clone https://github.com/Federaiko15/dms-monitor-control ~/.config/dms/plugins/dms-monitor-control
dms restart
```

Then enable it in **Settings → Plugins** and add the widget to the bar.

## How it works

The plugin is written in QML with inline JavaScript, like every DMS/Quickshell plugin. It is split into `MonitorControl.qml` (logic and popout), `MonitorCard.qml` (one card per display), `MonitorMap.qml` (the drag-to-arrange map) and `MonitorControlSettings.qml`.

- **Reading displays**: outputs, modes, positions and scale come from DMS's `NiriService`, which talks to niri over IPC.
- **Changing them**: `NiriService.applyOutputConfig` applies changes live. After a resolution or refresh rate change, a countdown banner appears (10 s by default). If you don't press **Keep**, the plugin reverts the change, in case the screen goes black. **Save** writes the layout to `outputs.kdl` so it survives a restart. **Roll back** reloads the config with `niri msg action load-config-file`.
- **Brightness and contrast**:
  - Laptop panels use the `backlight` device through DMS's `BrightnessService`.
  - External monitors use **DDC/CI**: commands sent to the monitor over the cable with `ddcutil`. The plugin finds the right I²C bus under `/sys/class/drm/card*-*/i2c-*`. Contrast is VCP code `12`. DDC is slow, so slider moves are batched and the value is sent once it settles.
  - Scrolling on the bar icon changes the brightness of the display that bar is on.
- **Power off**: `niri msg action power-off-monitors`, run after a 1 s delay so the click itself doesn't wake the screens again.

## Notes

Saving writes the layout to `~/.config/niri/dms/outputs.kdl` through DMS, the same file used by **Settings → Displays**.

Translations: English, Italian.

## License

MIT
