import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets

StyledRect {
    id: card

    required property var controller
    required property string outputName

    readonly property var monitor: controller.monitorMap[outputName] ?? null
    readonly property bool active: monitor?.enabled ?? false
    property bool expanded: controller.expandByDefault

    readonly property string brightnessDevice: {
        void (controller.ddcDeviceByOutput);
        void (BrightnessService.devices);
        return controller.brightnessDeviceFor(outputName);
    }
    readonly property var brightnessInfo: {
        void (BrightnessService.devices);
        return brightnessDevice ? BrightnessService.getCurrentDeviceInfoByName(brightnessDevice) : null;
    }
    readonly property int brightness: {
        void (BrightnessService.brightnessVersion);
        return brightnessDevice ? BrightnessService.getDeviceBrightness(brightnessDevice) : 0;
    }
    // value being written straight to the display while the slider moves, -1 when idle
    property int liveBrightness: -1
    readonly property var contrastInfo: controller.contrast[outputName] ?? null

    // ---- Mode helpers ---------------------------------------------------

    readonly property var resolutions: {
        const seen = {};
        const list = [];
        for (const mode of (monitor?.modes ?? [])) {
            const label = mode.width + " × " + mode.height;
            if (seen[label])
                continue;
            seen[label] = true;
            list.push({
                "label": label,
                "width": mode.width,
                "height": mode.height
            });
        }
        list.sort((a, b) => b.width * b.height - a.width * a.height || b.width - a.width);
        return list;
    }
    readonly property string resolutionLabel: monitor?.mode ? monitor.mode.width + " × " + monitor.mode.height : ""

    function ratesFor(width, height) {
        const seen = {};
        const list = [];
        for (const mode of (monitor?.modes ?? [])) {
            if (mode.width !== width || mode.height !== height)
                continue;
            const label = controller.refreshLabel(mode);
            if (seen[label])
                continue;
            seen[label] = true;
            list.push({
                "label": label,
                "mode": mode
            });
        }
        list.sort((a, b) => b.mode.refresh_rate - a.mode.refresh_rate);
        return list;
    }

    readonly property var rates: monitor?.mode ? ratesFor(monitor.mode.width, monitor.mode.height) : []
    readonly property string rateLabel: monitor?.mode ? controller.refreshLabel(monitor.mode) : ""

    function scaleLabel(scale) {
        return Math.round(scale * 100) + "%";
    }

    readonly property var scales: {
        const values = [0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3];
        const current = monitor?.scale ?? 1;
        if (!values.some(v => Math.abs(v - current) < 0.005))
            values.push(current);
        values.sort((a, b) => a - b);
        return values;
    }

    readonly property var transformLabels: [I18n.trFor("monitorControl", "Normal"), "90°", "180°", "270°", I18n.trFor("monitorControl", "Flipped"), I18n.trFor("monitorControl", "Flipped 90°"), I18n.trFor("monitorControl", "Flipped 180°"), I18n.trFor("monitorControl", "Flipped 270°")]
    readonly property string transformLabel: {
        const index = controller.transforms.findIndex(t => t.key === (monitor?.transform ?? "Normal"));
        return transformLabels[Math.max(0, index)];
    }

    readonly property string subtitle: {
        if (!monitor)
            return outputName;
        const parts = [outputName];
        if (!active) {
            parts.push(I18n.trFor("monitorControl", "Off"));
        } else {
            parts.push(monitor.mode.width + "×" + monitor.mode.height);
            parts.push(controller.refreshLabel(monitor.mode));
        }
        if (monitor.inches > 0)
            parts.push(monitor.inches + "″");
        return parts.join(" · ");
    }

    // Dropdowns and the toggle keep whatever the user picked, so push the real
    // state back into them whenever it changes or a change is rejected.
    function sync() {
        powerToggle.checked = active;
        resolutionDropdown.currentValue = resolutionLabel;
        rateDropdown.currentValue = rateLabel;
        scaleDropdown.currentValue = scaleLabel(monitor?.scale ?? 1);
        transformDropdown.currentValue = transformLabel;
        vrrToggle.checked = monitor?.vrrEnabled ?? false;
    }

    Component.onCompleted: sync()
    onMonitorChanged: sync()

    Connections {
        target: card.controller
        function onSyncRequested() {
            card.sync();
        }
    }

    width: parent?.width ?? 0
    height: content.implicitHeight + Theme.spacingM * 2
    radius: Theme.cornerRadius
    color: Theme.foregroundColor(Theme.cardSurface)

    Column {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.spacingM
        spacing: Theme.spacingS

        // Header: identity, advanced toggle, power switch
        Item {
            width: parent.width
            height: Math.max(iconChip.height, titleColumn.implicitHeight)

            Rectangle {
                id: iconChip
                width: Theme.iconButtonSize
                height: Theme.iconButtonSize
                radius: Theme.fullRadius(width, height)
                color: card.active ? Theme.primaryContainer : Theme.chipSurface
                anchors.verticalCenter: parent.verticalCenter

                DIcon {
                    anchors.centerIn: parent
                    name: !card.active ? "desktop_access_disabled" : ((card.monitor?.internal ?? false) ? "laptop" : "desktop_windows")
                    size: Theme.iconSizeMedium
                    color: card.active ? Theme.onPrimaryContainer : Theme.surfaceVariantText
                }
            }

            Column {
                id: titleColumn
                anchors.left: iconChip.right
                anchors.leftMargin: Theme.spacingM
                anchors.right: headerActions.left
                anchors.rightMargin: Theme.spacingS
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                StyledText {
                    width: parent.width
                    text: card.monitor?.title ?? card.outputName
                    color: Theme.surfaceText
                    font.pixelSize: Theme.fontSizeLarge
                    font.weight: Theme.fontWeightMedium
                    elide: Text.ElideRight
                }

                StyledText {
                    width: parent.width
                    text: card.subtitle
                    color: Theme.surfaceVariantText
                    font.pixelSize: Theme.fontSizeSmall
                    elide: Text.ElideRight
                }
            }

            Row {
                id: headerActions
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.spacingS

                DActionButton {
                    visible: card.active
                    iconName: "tune"
                    iconColor: card.expanded ? Theme.primary : Theme.surfaceVariantText
                    backgroundColor: card.expanded ? Theme.withAlpha(Theme.primary, 0.14) : "transparent"
                    tooltipText: I18n.trFor("monitorControl", "Resolution, scale and rotation")
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: card.expanded = !card.expanded
                }

                DToggle {
                    id: powerToggle
                    anchors.verticalCenter: parent.verticalCenter
                    Accessible.name: card.monitor?.title ?? card.outputName
                    onToggled: checked => card.controller.setOutputEnabled(card.outputName, checked)
                }
            }
        }

        // Brightness: backlight for the built-in panel, DDC/CI for external ones
        DSlider {
            id: brightnessSlider

            visible: card.active && card.brightnessDevice !== ""
            width: parent.width
            minimum: BrightnessService.brightnessMinimum(card.brightnessInfo)
            maximum: BrightnessService.brightnessMaximum(card.brightnessInfo)
            startIcon: BrightnessService.brightnessIconName(card.brightnessInfo, value)
            unit: BrightnessService.brightnessUnit(card.brightnessInfo)
            Accessible.name: I18n.trFor("monitorControl", "Brightness")
            onSliderValueChanged: newValue => {
                if (card.controller.liveBrightness(card.brightnessDevice, newValue))
                    card.liveBrightness = newValue;
            }
            onSliderDragFinished: finalValue => {
                if (card.liveBrightness < 0)
                    return;
                card.controller.commitBrightness(card.brightnessDevice, finalValue, () => {
                    if (card.liveBrightness === finalValue)
                        card.liveBrightness = -1;
                });
            }

            Binding {
                target: brightnessSlider
                property: "value"
                value: card.liveBrightness >= 0 ? card.liveBrightness : card.brightness
                restoreMode: Binding.RestoreNone
                when: !brightnessSlider.isDragging
            }
        }

        DSlider {
            id: contrastSlider

            visible: card.active && card.contrastInfo !== null
            width: parent.width
            minimum: 0
            maximum: card.contrastInfo?.max ?? 100
            startIcon: "contrast"
            Accessible.name: I18n.trFor("monitorControl", "Contrast")
            onSliderValueChanged: newValue => card.controller.setContrast(card.outputName, newValue)

            Binding {
                target: contrastSlider
                property: "value"
                value: card.contrastInfo?.value ?? 50
                restoreMode: Binding.RestoreNone
                when: !contrastSlider.isDragging
            }
        }

        StyledText {
            visible: card.active && card.brightnessDevice === ""
            width: parent.width
            text: I18n.trFor("monitorControl", "No brightness control found for this display")
            color: Theme.surfaceVariantText
            font.pixelSize: Theme.fontSizeSmall
            wrapMode: Text.WordWrap
        }

        // Advanced settings
        Column {
            visible: card.active && card.expanded
            width: parent.width
            spacing: Theme.spacingXS

            component SettingRow: Item {
                property string label: ""
                default property alias control: slot.data

                width: parent?.width ?? 0
                height: Math.max(Theme.iconButtonSize, slot.childrenRect.height)

                StyledText {
                    anchors.left: parent.left
                    anchors.right: slot.left
                    anchors.rightMargin: Theme.spacingS
                    anchors.verticalCenter: parent.verticalCenter
                    text: parent.label
                    color: Theme.surfaceText
                    font.pixelSize: Theme.fontSizeMedium
                    elide: Text.ElideRight
                }

                Row {
                    id: slot
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            Rectangle {
                width: parent.width
                height: 1
                color: Theme.outlineVariant
                opacity: 0.6
            }

            SettingRow {
                label: I18n.trFor("monitorControl", "Resolution")

                DDropdown {
                    id: resolutionDropdown
                    compactMode: true
                    dropdownWidth: 190
                    alignPopupRight: true
                    options: card.resolutions.map(r => r.label)
                    Accessible.name: I18n.trFor("monitorControl", "Resolution")
                    onValueChanged: value => {
                        const resolution = card.resolutions.find(r => r.label === value);
                        if (!resolution)
                            return;
                        const available = card.ratesFor(resolution.width, resolution.height);
                        if (available.length === 0)
                            return;
                        const same = available.find(r => r.label === card.rateLabel);
                        card.controller.setMode(card.outputName, card.controller.modeString((same || available[0]).mode));
                    }
                }
            }

            SettingRow {
                label: I18n.trFor("monitorControl", "Refresh rate")

                DDropdown {
                    id: rateDropdown
                    compactMode: true
                    dropdownWidth: 190
                    alignPopupRight: true
                    options: card.rates.map(r => r.label)
                    Accessible.name: I18n.trFor("monitorControl", "Refresh rate")
                    onValueChanged: value => {
                        const rate = card.rates.find(r => r.label === value);
                        if (rate)
                            card.controller.setMode(card.outputName, card.controller.modeString(rate.mode));
                    }
                }
            }

            SettingRow {
                label: I18n.trFor("monitorControl", "Scale")

                DDropdown {
                    id: scaleDropdown
                    compactMode: true
                    dropdownWidth: 190
                    alignPopupRight: true
                    options: card.scales.map(s => card.scaleLabel(s))
                    Accessible.name: I18n.trFor("monitorControl", "Scale")
                    onValueChanged: value => {
                        const scale = card.scales.find(s => card.scaleLabel(s) === value);
                        if (scale !== undefined)
                            card.controller.setScale(card.outputName, scale);
                    }
                }
            }

            SettingRow {
                label: I18n.trFor("monitorControl", "Rotation")

                DDropdown {
                    id: transformDropdown
                    compactMode: true
                    dropdownWidth: 190
                    alignPopupRight: true
                    options: card.transformLabels
                    Accessible.name: I18n.trFor("monitorControl", "Rotation")
                    onValueChanged: value => {
                        const index = card.transformLabels.indexOf(value);
                        if (index >= 0)
                            card.controller.setTransform(card.outputName, card.controller.transforms[index].key);
                    }
                }
            }

            SettingRow {
                visible: card.monitor?.vrrSupported ?? false
                label: I18n.trFor("monitorControl", "Variable refresh rate")

                DToggle {
                    id: vrrToggle
                    Accessible.name: I18n.trFor("monitorControl", "Variable refresh rate")
                    onToggled: checked => card.controller.setVrr(card.outputName, checked)
                }
            }
        }
    }
}
