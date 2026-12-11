# Monitor Control

A [DankMaterialShell](https://github.com/AvengeMedia/DankMaterialShell) bar widget for niri that puts per-display controls in a popout:

- brightness and contrast over DDC/CI (external monitors)
- resolution / refresh rate, scale, rotation and VRR
- drag-to-arrange layout map
- apply changes live, then save them or roll back
- power off all monitors


## Requirements

- DMS >= 2.1.0
- niri
- `ddcutil` for brightness/contrast, and access to the `/dev/i2c-*` devices (usually by being in the `i2c` group)

## Install

From DMS: **Settings → Plugins → Browse**, or:

```sh
dms plugins install monitorControl
```

Manually:

```sh
git clone https://github.com/Federaiko15/dms-monitor-control ~/.config/dms/plugins/dms-monitor-control
dms restart
```

Then enable it in **Settings → Plugins** and add the widget to the bar.

## Notes

Saving writes the layout to `~/.config/niri/dms/outputs.kdl` through DMS, the same file used by **Settings → Displays**.

Translations: English, Italian.

## License

MIT
