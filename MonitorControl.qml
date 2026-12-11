import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Plugins

PluginComponent {
    id: root

    layerNamespacePlugin: "monitor-control"

    // ---- Settings -------------------------------------------------------

    readonly property string pillIcon: pluginData.pillIcon || "desktop_windows"
    readonly property bool showCount: pluginData.showCount ?? false
    readonly property bool expandByDefault: pluginData.expandByDefault ?? false
    readonly property int scrollStep: parseInt(pluginData.scrollStep ?? "5") || 5
    readonly property int confirmSeconds: {
        const parsed = parseInt(pluginData.confirmSeconds ?? "10");
        return isNaN(parsed) ? 10 : parsed;
    }

    // ---- Output state ---------------------------------------------------

    readonly property bool supported: CompositorService.isNiri
    readonly property var outputsRaw: supported ? (NiriService.outputs || ({})) : ({})
    readonly property var monitorMap: {
        const map = {};
        for (const name in outputsRaw)
            map[name] = describeOutput(name, outputsRaw[name]);
        return map;
    }
    property var monitorNames: []
    readonly property int enabledCount: monitorNames.filter(n => monitorMap[n]?.enabled).length

    // name -> "ddc:i2c-N", read once from sysfs
    property var ddcDeviceByOutput: ({})
    // name -> { value, max }
    property var contrast: ({})
    // { name, title, previous, remaining } while a mode change waits for confirmation
    property var pending: null
    // live state differs from the saved niri config (shared by every bar instance)
    property bool dirty: PluginService.getGlobalVar("monitorControl", "dirty", false)
    // last known config of each output, used to bring a display back the way it was
    property var _lastConfig: ({})
    property var _vrrTouched: ({})
    // Proc ids are shared shell-wide and debounced, so each bar instance needs its own
    readonly property string _uid: Math.random().toString(36).slice(2, 10)

    signal syncRequested

    readonly property var transforms: [
        {
            "key": "Normal",
            "niri": "normal"
        },
        {
            "key": "90",
            "niri": "90"
        },
        {
            "key": "180",
            "niri": "180"
        },
        {
            "key": "270",
            "niri": "270"
        },
        {
            "key": "Flipped",
            "niri": "flipped"
        },
        {
            "key": "Flipped90",
            "niri": "flipped-90"
        },
        {
            "key": "Flipped180",
            "niri": "flipped-180"
        },
        {
            "key": "Flipped270",
            "niri": "flipped-270"
        }
    ]

    onMonitorMapChanged: {
        const names = Object.keys(monitorMap).sort((a, b) => a.localeCompare(b, undefined, {
                "numeric": true
            }));
        if (names.join("|") !== monitorNames.join("|"))
            monitorNames = names;
        for (const name of names) {
            const snap = snapshot(name);
            if (snap)
                _lastConfig[name] = snap;
        }
        syncRequested();
    }

    Component.onCompleted: scanDdcBuses()

    Connections {
        target: PluginService
        function onGlobalVarChanged(pluginId, varName) {
            if (pluginId === "monitorControl" && varName === "dirty")
                root.dirty = PluginService.getGlobalVar("monitorControl", "dirty", false);
        }
    }

    Connections {
        target: WlrOutputService
        enabled: root.supported
        function onStateChanged() {
            refetchTimer.restart();
        }
    }

    Timer {
        id: refetchTimer
        interval: 300
        onTriggered: NiriService.fetchOutputs()
    }

    Timer {
        id: confirmTimer
        interval: 1000
        repeat: true
        running: root.pending !== null
        onTriggered: {
            const p = root.pending;
            if (!p)
                return;
            if (p.remaining <= 1) {
                root.revertPending();
                return;
            }
            root.pending = Object.assign({}, p, {
                "remaining": p.remaining - 1
            });
        }
    }

    function describeOutput(name, o) {
        const mode = (o.current_mode !== null && o.current_mode !== undefined && o.modes) ? (o.modes[o.current_mode] || null) : null;
        const enabled = !!mode && !!o.logical;
        const internal = BrightnessService.isInternalPanelName(name);
        const phys = o.physical_size;
        const inches = (phys && phys[0] > 0 && phys[1] > 0) ? Math.round(Math.sqrt(phys[0] * phys[0] + phys[1] * phys[1]) / 25.4) : 0;
        const model = (o.model && o.model !== "Unknown") ? o.model : "";
        return {
            "name": name,
            "title": internal ? I18n.trFor("monitorControl", "Built-in display") : (model || name),
            "internal": internal,
            "enabled": enabled,
            "modes": o.modes || [],
            "mode": mode,
            "scale": o.logical?.scale ?? 1,
            "transform": o.logical?.transform ?? "Normal",
            "x": o.logical?.x ?? 0,
            "y": o.logical?.y ?? 0,
            "lw": o.logical?.width ?? 0,
            "lh": o.logical?.height ?? 0,
            "vrrSupported": o.vrr_supported ?? false,
            "vrrEnabled": o.vrr_enabled ?? false,
            "inches": inches
        };
    }

    function modeString(mode) {
        return mode.width + "x" + mode.height + "@" + (mode.refresh_rate / 1000).toFixed(3);
    }

    function refreshLabel(mode) {
        return parseFloat((mode.refresh_rate / 1000).toFixed(2)) + " Hz";
    }

    function niriTransform(key) {
        return transforms.find(t => t.key === key)?.niri ?? "normal";
    }

    function snapshot(name) {
        const m = monitorMap[name];
        if (!m || !m.enabled)
            return null;
        return {
            "mode": modeString(m.mode),
            "scale": m.scale,
            "transformKey": m.transform,
            "x": m.x,
            "y": m.y,
            "vrr": m.vrrEnabled
        };
    }

    function setDirty(value) {
        PluginService.setGlobalVar("monitorControl", "dirty", value);
        dirty = value;
    }

    // ---- Applying changes -----------------------------------------------

    function apply(name, config, onDone) {
        if (!supported)
            return;
        NiriService.applyOutputConfig(name, config, (ok, message) => {
            if (ok) {
                setDirty(true);
            } else {
                ToastService.showError(I18n.trFor("monitorControl", "Display change failed"), String(message || "").trim(), "", "monitor-control");
                syncRequested();
            }
            if (onDone)
                onDone(ok);
        });
    }

    function disableOutput(name, onDone) {
        const snap = snapshot(name);
        if (snap) {
            _lastConfig[name] = snap;
            pluginService?.savePluginData("monitorControl", "last_" + name, snap);
        }
        if (pending?.name === name)
            pending = null;
        apply(name, {
            "disabled": true
        }, onDone);
    }

    function enableOutput(name, onDone) {
        const m = monitorMap[name];
        if (!m)
            return;
        const snap = _lastConfig[name] || pluginData["last_" + name] || null;
        const config = {
            "disabled": false
        };
        if (snap) {
            if (m.modes.some(mode => modeString(mode) === snap.mode))
                config.mode = snap.mode;
            config.scale = snap.scale;
            config.transform = niriTransform(snap.transformKey);
            config.position = {
                "x": snap.x,
                "y": snap.y
            };
            if (m.vrrSupported)
                config.vrr = snap.vrr;
        }
        apply(name, config, onDone);
    }

    function setOutputEnabled(name, on) {
        const m = monitorMap[name];
        if (!m || m.enabled === on)
            return;
        if (on) {
            enableOutput(name);
            return;
        }
        if (enabledCount <= 1) {
            ToastService.showWarning(I18n.trFor("monitorControl", "At least one display must stay on"), "", "", "monitor-control");
            syncRequested();
            return;
        }
        disableOutput(name);
    }

    function showOnly(name) {
        const m = monitorMap[name];
        if (!m)
            return;
        const turnOffOthers = () => {
            for (const other of monitorNames) {
                if (other !== name && monitorMap[other]?.enabled)
                    disableOutput(other);
            }
        };
        if (m.enabled) {
            turnOffOthers();
            return;
        }
        enableOutput(name, ok => {
            if (ok)
                turnOffOthers();
        });
    }

    function enableAll() {
        for (const name of monitorNames) {
            if (monitorMap[name] && !monitorMap[name].enabled)
                enableOutput(name);
        }
    }

    function setMode(name, modeStr) {
        const m = monitorMap[name];
        if (!m || !m.enabled)
            return;
        const current = modeString(m.mode);
        if (modeStr === current)
            return;
        const previous = (pending && pending.name === name) ? pending.previous : current;
        apply(name, {
            "mode": modeStr
        }, ok => {
            if (!ok)
                return;
            if (confirmSeconds <= 0 || previous === modeStr) {
                if (pending?.name === name)
                    pending = null;
                return;
            }
            pending = {
                "name": name,
                "title": m.title,
                "previous": previous,
                "remaining": confirmSeconds
            };
        });
    }

    function keepPending() {
        pending = null;
    }

    function revertPending() {
        const p = pending;
        pending = null;
        if (p)
            apply(p.name, {
                "mode": p.previous
            });
    }

    function setScale(name, scale) {
        apply(name, {
            "scale": scale
        });
    }

    function setTransform(name, key) {
        apply(name, {
            "transform": niriTransform(key)
        });
    }

    function setVrr(name, on) {
        _vrrTouched[name] = true;
        apply(name, {
            "vrr": on
        });
    }

    // Drop a display at a logical position: it snaps to the nearest free edge of
    // another display, then the whole layout is shifted back to start at 0,0.
    function moveOutput(name, px, py) {
        const me = monitorMap[name];
        if (!me || !me.enabled)
            return;
        const others = monitorNames.map(n => monitorMap[n]).filter(o => o && o.enabled && o.name !== name);
        if (others.length === 0)
            return;
        const w = me.lw;
        const h = me.lh;
        let best = null;

        const consider = (x, y) => {
            x = Math.round(x);
            y = Math.round(y);
            for (const o of others) {
                if (x < o.x + o.lw && x + w > o.x && y < o.y + o.lh && y + h > o.y)
                    return;
            }
            const distance = Math.abs(x - px) + Math.abs(y - py);
            if (!best || distance < best.distance)
                best = {
                    "x": x,
                    "y": y,
                    "distance": distance
                };
        };
        const snapAxis = (value, low, high, anchors, threshold) => {
            const clamped = Math.max(low, Math.min(high, value));
            let snapped = clamped;
            let closest = threshold;
            for (const anchor of anchors) {
                const delta = Math.abs(clamped - anchor);
                if (delta <= closest) {
                    closest = delta;
                    snapped = anchor;
                }
            }
            return snapped;
        };

        for (const o of others) {
            const overlapY = Math.min(h, o.lh) * 0.25;
            const y = snapAxis(py, o.y - h + overlapY, o.y + o.lh - overlapY, [o.y, o.y + o.lh - h, o.y + (o.lh - h) / 2], Math.max(h, o.lh) * 0.08);
            consider(o.x + o.lw, y);
            consider(o.x - w, y);

            const overlapX = Math.min(w, o.lw) * 0.25;
            const x = snapAxis(px, o.x - w + overlapX, o.x + o.lw - overlapX, [o.x, o.x + o.lw - w, o.x + (o.lw - w) / 2], Math.max(w, o.lw) * 0.08);
            consider(x, o.y + o.lh);
            consider(x, o.y - h);
        }
        if (!best)
            return;

        const positions = {};
        for (const o of others)
            positions[o.name] = {
                "x": o.x,
                "y": o.y
            };
        positions[name] = {
            "x": best.x,
            "y": best.y
        };
        let minX = Infinity;
        let minY = Infinity;
        for (const n in positions) {
            minX = Math.min(minX, positions[n].x);
            minY = Math.min(minY, positions[n].y);
        }
        for (const n in positions) {
            const target = {
                "x": positions[n].x - minX,
                "y": positions[n].y - minY
            };
            const current = monitorMap[n];
            if (target.x !== current.x || target.y !== current.y)
                apply(n, {
                    "position": target
                });
        }
    }

    // ---- Persistence ----------------------------------------------------

    // Writes the live layout to niri/dms/outputs.kdl through DMS, so it survives
    // config reloads and restarts and stays in sync with Settings > Displays.
    function saveConfig() {
        if (!supported)
            return;
        pending = null;
        const data = JSON.parse(JSON.stringify(NiriService.outputs || {}));
        const settings = JSON.parse(JSON.stringify(SessionData.niriOutputSettings || {}));
        const disabledById = {};

        for (const name in data) {
            const output = data[name];
            const id = NiriService.getOutputIdentifier(output, name);
            const off = output.current_mode === null || output.current_mode === undefined || !output.logical;
            if (!settings[id])
                settings[id] = {};
            disabledById[id] = off;
            if (off) {
                settings[id].disabled = true;
                const snap = _lastConfig[name] || pluginData["last_" + name] || null;
                if (snap) {
                    output.configured_mode = snap.mode;
                    output.logical = {
                        "x": snap.x,
                        "y": snap.y,
                        "scale": snap.scale,
                        "transform": snap.transformKey
                    };
                    output.vrr_enabled = snap.vrr;
                }
            } else {
                delete settings[id].disabled;
            }
            if (_vrrTouched[name])
                delete settings[id].vrrOnDemand;
        }

        NiriService.generateOutputsConfig(data, settings, ok => {
            if (!ok) {
                ToastService.showError(I18n.trFor("monitorControl", "Could not save the display configuration"), "", "", "monitor-control");
                return;
            }
            for (const id in disabledById) {
                const was = !!SessionData.getNiriOutputSetting(id, "disabled", false);
                if (was !== disabledById[id])
                    SessionData.setNiriOutputSetting(id, "disabled", disabledById[id] ? true : null);
            }
            for (const name in _vrrTouched) {
                const id = data[name] ? NiriService.getOutputIdentifier(data[name], name) : "";
                if (id && SessionData.getNiriOutputSetting(id, "vrrOnDemand", null))
                    SessionData.setNiriOutputSetting(id, "vrrOnDemand", null);
            }
            _vrrTouched = {};
            setDirty(false);
            ToastService.showInfo(I18n.trFor("monitorControl", "Display configuration saved"), "", "", "monitor-control");
        });
    }

    // Drops every temporary change by making niri re-read its config.
    function restoreSaved() {
        pending = null;
        Proc.runCommand("monitorControl-restore-" + _uid, ["niri", "msg", "action", "load-config-file"], (output, exitCode) => {
            if (exitCode !== 0) {
                ToastService.showError(I18n.trFor("monitorControl", "Display change failed"), String(output || "").trim(), "", "monitor-control");
                return;
            }
            _vrrTouched = {};
            setDirty(false);
            NiriService.fetchOutputs();
        });
    }

    function powerOffMonitors() {
        closePopout();
        Quickshell.execDetached(["sh", "-c", "sleep 1; niri msg action power-off-monitors"]);
    }

    function openDisplaySettings() {
        closePopout();
        PopoutService.openSettingsWithTab("display_config");
    }

    // ---- Brightness and contrast ----------------------------------------

    function scanDdcBuses() {
        Proc.runCommand("monitorControl-ddc-scan-" + _uid, ["sh", "-c", "ls -d /sys/class/drm/card*-*/i2c-* 2>/dev/null"], (output, exitCode) => {
            const map = {};
            for (const line of String(output || "").split("\n")) {
                const match = line.trim().match(/\/card\d+-([^/]+)\/i2c-(\d+)$/);
                if (match)
                    map[match[1]] = "ddc:i2c-" + match[2];
            }
            ddcDeviceByOutput = map;
        });
    }

    function brightnessDeviceFor(name) {
        const devices = BrightnessService.devices || [];
        const screen = Quickshell.screens.find(s => s.name === name);
        if (screen) {
            const pinned = BrightnessService.pinnedDevices(SettingsData.getScreenDisplayName(screen));
            if (pinned.length > 0)
                return pinned[0];
        }
        if (BrightnessService.isInternalPanelName(name)) {
            const backlight = devices.find(d => d.class === "backlight");
            if (backlight)
                return backlight.id;
        }
        const ddc = ddcDeviceByOutput[name];
        if (ddc && devices.some(d => d.id === ddc))
            return ddc;
        return "";
    }

    function ddcBusFor(name) {
        if (BrightnessService.isInternalPanelName(name))
            return "";
        const device = ddcDeviceByOutput[name] || "";
        return device.startsWith("ddc:i2c-") ? device.slice(8) : "";
    }

    function readContrast(name) {
        const bus = ddcBusFor(name);
        if (!bus || !monitorMap[name]?.enabled)
            return;
        Proc.runCommand("monitorControl-contrast-get-" + name + "-" + _uid, ["ddcutil", "getvcp", "12", "--bus", bus, "--brief"], (output, exitCode) => {
            const match = String(output || "").match(/VCP\s+12\s+C\s+(\d+)\s+(\d+)/);
            if (exitCode !== 0 || !match)
                return;
            const next = Object.assign({}, contrast);
            next[name] = {
                "value": parseInt(match[1]),
                "max": parseInt(match[2]) || 100
            };
            contrast = next;
        });
    }

    function setContrast(name, value) {
        const bus = ddcBusFor(name);
        if (!bus)
            return;
        const next = Object.assign({}, contrast);
        next[name] = {
            "value": value,
            "max": contrast[name]?.max ?? 100
        };
        contrast = next;
        ddcWrite(bus, "12", value);
    }

    // Direct DDC writes, one at a time per bus: while a write is in flight only the
    // newest value per VCP code is kept, so the display follows the slider as it moves.
    property var _ddcQueues: ({})

    function ddcQueue(bus) {
        if (!_ddcQueues[bus])
            _ddcQueues[bus] = {
                "busy": false,
                "started": 0,
                "failed": false,
                "next": {},
                "idle": []
            };
        return _ddcQueues[bus];
    }

    function ddcWrite(bus, vcp, value) {
        ddcQueue(bus).next[vcp] = value;
        ddcPump(bus);
    }

    function ddcWhenIdle(bus, callback) {
        ddcQueue(bus).idle.push(callback);
        ddcPump(bus);
    }

    function ddcPump(bus) {
        const queue = ddcQueue(bus);
        if (queue.busy && Date.now() - queue.started < 3000)
            return;
        const codes = Object.keys(queue.next);
        if (codes.length === 0) {
            queue.busy = false;
            const callbacks = queue.idle;
            queue.idle = [];
            for (const callback of callbacks)
                callback();
            return;
        }
        const vcp = codes[0];
        const value = queue.next[vcp];
        delete queue.next[vcp];
        queue.busy = true;
        queue.started = Date.now();
        Proc.runCommand("monitorControl-ddc-" + bus + "-" + _uid, ["ddcutil", "setvcp", vcp, String(value), "--bus", bus, "--noverify", "--skip-ddc-checks"], (output, exitCode) => {
            if (exitCode !== 0 && !queue.failed)
                ToastService.showError(I18n.trFor("monitorControl", "Could not reach the display over DDC"), String(output || "").trim(), "", "monitor-control");
            queue.failed = exitCode !== 0;
            queue.busy = false;
            ddcPump(bus);
        }, 0);
    }

    // The DMS backend only applies DDC brightness once the value settles, so plain
    // DDC devices are written directly while dragging. Returns true when it did.
    function liveBrightness(device, value) {
        const bus = liveDdcBus(device);
        if (!bus) {
            BrightnessService.setBrightness(value, device, true);
            return false;
        }
        ddcWrite(bus, "10", value);
        return true;
    }

    // Hands the final value to DMS after the last direct write, so its state,
    // OSD and saved value agree with the display.
    function commitBrightness(device, value, onDone) {
        const bus = liveDdcBus(device);
        if (!bus) {
            if (onDone)
                onDone();
            return;
        }
        ddcWhenIdle(bus, () => {
            BrightnessService.setBrightness(value, device, true);
            if (onDone)
                onDone();
        });
    }

    function liveDdcBus(device) {
        const match = String(device || "").match(/^ddc:i2c-(\d+)$/);
        if (!match)
            return "";
        const info = BrightnessService.getCurrentDeviceInfoByName(device);
        if (!info || info.class !== "ddc" || info.max !== 100 || SessionData.getBrightnessExponential(device))
            return "";
        return match[1];
    }

    function popoutOpened() {
        if (supported)
            NiriService.fetchOutputs();
        for (const name of monitorNames)
            readContrast(name);
    }

    function refreshAll() {
        scanDdcBuses();
        BrightnessService.rescanDevices();
        popoutOpened();
    }

    property real _wheelAccumulator: 0

    // Scrolling on the bar icon changes the brightness of the display that bar is on.
    function scrollBrightness(delta) {
        _wheelAccumulator += delta;
        const notches = Math.trunc(_wheelAccumulator / 120);
        if (notches === 0)
            return;
        _wheelAccumulator -= notches * 120;
        const name = parentScreen?.name ?? "";
        const device = brightnessDeviceFor(name) || BrightnessService.getDefaultDevice();
        if (!device)
            return;
        const info = BrightnessService.getCurrentDeviceInfoByName(device);
        const low = BrightnessService.brightnessMinimum(info);
        const high = BrightnessService.brightnessMaximum(info);
        const next = Math.max(low, Math.min(high, BrightnessService.getDeviceBrightness(device) + notches * scrollStep));
        BrightnessService.setBrightness(next, device, false);
    }

    // ---- Bar pill -------------------------------------------------------

    readonly property color pillColor: Theme.widgetIconColor
    readonly property string countText: enabledCount + "/" + monitorNames.length

    pillRightClickAction: () => root.openDisplaySettings()

    horizontalBarPill: Component {
        Row {
            spacing: Theme.spacingXS

            DIcon {
                name: root.pillIcon
                size: root.iconSize
                color: root.pillColor
                anchors.verticalCenter: parent.verticalCenter
            }

            StyledText {
                visible: root.showCount && root.monitorNames.length > 0
                text: root.countText
                font.pixelSize: root.textSize
                color: Theme.widgetTextColor
                anchors.verticalCenter: parent.verticalCenter
            }

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => root.scrollBrightness(event.angleDelta.y)
            }
        }
    }

    verticalBarPill: Component {
        Column {
            spacing: Theme.spacingXS

            DIcon {
                name: root.pillIcon
                size: root.iconSize
                color: root.pillColor
                anchors.horizontalCenter: parent.horizontalCenter
            }

            StyledText {
                visible: root.showCount && root.monitorNames.length > 0
                text: root.countText
                font.pixelSize: root.textSize
                color: Theme.widgetTextColor
                anchors.horizontalCenter: parent.horizontalCenter
            }

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => root.scrollBrightness(event.angleDelta.y)
            }
        }
    }

    // ---- Popout ---------------------------------------------------------

    popoutWidth: 440

    popoutContent: Component {
        PopoutComponent {
            id: popout

            headerText: I18n.trFor("monitorControl", "Displays")
            detailsText: {
                if (!root.supported)
                    return I18n.trFor("monitorControl", "Display configuration needs the niri compositor");
                return I18n.trFor("monitorControl", "%1 of %2 on").arg(root.enabledCount).arg(root.monitorNames.length);
            }

            Component.onCompleted: root.popoutOpened()

            headerActions: Component {
                Row {
                    spacing: Theme.spacingXS

                    DActionButton {
                        iconName: "bedtime"
                        tooltipText: I18n.trFor("monitorControl", "Turn screens off until next input")
                        visible: root.supported
                        onClicked: root.powerOffMonitors()
                    }

                    DActionButton {
                        iconName: "refresh"
                        tooltipText: I18n.trFor("monitorControl", "Rescan displays")
                        onClicked: root.refreshAll()
                    }

                    DActionButton {
                        iconName: "settings"
                        tooltipText: I18n.trFor("monitorControl", "Open display settings")
                        onClicked: root.openDisplaySettings()
                    }
                }
            }

            Column {
                width: parent.width
                spacing: Theme.spacingM

                // Keep / revert banner after a resolution or refresh rate change
                StyledRect {
                    visible: root.pending !== null
                    width: parent.width
                    height: confirmRow.implicitHeight + Theme.spacingM * 2
                    radius: Theme.cornerRadius
                    color: Theme.withAlpha(Theme.warning, 0.16)

                    Row {
                        id: confirmRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: Theme.spacingM
                        spacing: Theme.spacingS

                        StyledText {
                            width: parent.width - revertButton.width - keepButton.width - Theme.spacingS * 2
                            anchors.verticalCenter: parent.verticalCenter
                            text: I18n.trFor("monitorControl", "Keep this mode? Reverting in %1 s").arg(root.pending?.remaining ?? 0)
                            color: Theme.surfaceText
                            font.pixelSize: Theme.fontSizeMedium
                            wrapMode: Text.WordWrap
                        }

                        DButton {
                            id: revertButton
                            text: I18n.trFor("monitorControl", "Revert")
                            backgroundColor: Theme.chipSurface
                            textColor: Theme.surfaceText
                            anchors.verticalCenter: parent.verticalCenter
                            onClicked: root.revertPending()
                        }

                        DButton {
                            id: keepButton
                            text: I18n.trFor("monitorControl", "Keep")
                            anchors.verticalCenter: parent.verticalCenter
                            onClicked: root.keepPending()
                        }
                    }
                }

                MonitorMap {
                    visible: root.enabledCount > 1
                    controller: root
                }

                // Quick layouts
                Flow {
                    visible: root.supported && root.monitorNames.length > 1
                    width: parent.width
                    spacing: Theme.spacingS

                    Repeater {
                        model: root.monitorNames

                        DButton {
                            required property string modelData
                            readonly property var monitor: root.monitorMap[modelData] ?? null
                            readonly property bool active: (monitor?.enabled ?? false) && root.enabledCount === 1

                            text: I18n.trFor("monitorControl", "Only %1").arg(monitor?.title ?? modelData)
                            iconName: (monitor?.internal ?? false) ? "laptop" : "desktop_windows"
                            buttonHeight: Theme.buttonHeightXS
                            backgroundColor: active ? Theme.primary : Theme.chipSurface
                            textColor: active ? Theme.onPrimary : Theme.surfaceText
                            onClicked: root.showOnly(modelData)
                        }
                    }

                    DButton {
                        readonly property bool active: root.enabledCount === root.monitorNames.length

                        text: I18n.trFor("monitorControl", "All displays")
                        iconName: "view_column_2"
                        buttonHeight: Theme.buttonHeightXS
                        backgroundColor: active ? Theme.primary : Theme.chipSurface
                        textColor: active ? Theme.onPrimary : Theme.surfaceText
                        onClicked: root.enableAll()
                    }
                }

                Repeater {
                    model: root.monitorNames

                    MonitorCard {
                        required property string modelData

                        controller: root
                        outputName: modelData
                    }
                }

                // Empty state
                Column {
                    visible: root.monitorNames.length === 0
                    width: parent.width
                    spacing: Theme.spacingS
                    topPadding: Theme.spacingL
                    bottomPadding: Theme.spacingL

                    DIcon {
                        name: "desktop_access_disabled"
                        size: Theme.iconSizeLarge
                        color: Theme.surfaceVariantText
                        anchors.horizontalCenter: parent.horizontalCenter
                    }

                    StyledText {
                        text: I18n.trFor("monitorControl", "No displays detected")
                        color: Theme.surfaceVariantText
                        font.pixelSize: Theme.fontSizeMedium
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                }

                // Unsaved changes
                Row {
                    visible: root.dirty && root.supported
                    width: parent.width
                    spacing: Theme.spacingS

                    StyledText {
                        width: parent.width - restoreButton.width - saveButton.width - Theme.spacingS * 2
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.trFor("monitorControl", "Temporary until saved")
                        color: Theme.surfaceVariantText
                        font.pixelSize: Theme.fontSizeSmall
                        wrapMode: Text.WordWrap
                    }

                    DButton {
                        id: restoreButton
                        text: I18n.trFor("monitorControl", "Restore")
                        iconName: "undo"
                        backgroundColor: Theme.chipSurface
                        textColor: Theme.surfaceText
                        anchors.verticalCenter: parent.verticalCenter
                        onClicked: root.restoreSaved()
                    }

                    DButton {
                        id: saveButton
                        text: I18n.trFor("monitorControl", "Save")
                        iconName: "save"
                        anchors.verticalCenter: parent.verticalCenter
                        onClicked: root.saveConfig()
                    }
                }
            }
        }
    }
}
