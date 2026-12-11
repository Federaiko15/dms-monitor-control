import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins

PluginSettings {
    id: root
    pluginId: "monitorControl"

    SelectionSetting {
        settingKey: "pillIcon"
        label: I18n.trFor("monitorControl", "Bar icon")
        description: I18n.trFor("monitorControl", "Icon shown in the bar")
        options: [
            {
                "label": I18n.trFor("monitorControl", "Monitor"),
                "value": "desktop_windows"
            },
            {
                "label": I18n.trFor("monitorControl", "Display settings"),
                "value": "display_settings"
            },
            {
                "label": I18n.trFor("monitorControl", "Screens"),
                "value": "monitor"
            },
            {
                "label": I18n.trFor("monitorControl", "Laptop and monitor"),
                "value": "devices"
            },
            {
                "label": I18n.trFor("monitorControl", "Brightness"),
                "value": "brightness_6"
            }
        ]
        defaultValue: "desktop_windows"
    }

    ToggleSetting {
        settingKey: "showCount"
        label: I18n.trFor("monitorControl", "Show active displays")
        description: I18n.trFor("monitorControl", "Shows how many displays are on next to the icon")
        defaultValue: false
    }

    ToggleSetting {
        settingKey: "expandByDefault"
        label: I18n.trFor("monitorControl", "Advanced settings always open")
        description: I18n.trFor("monitorControl", "Shows resolution, scale and rotation without pressing the tune button")
        defaultValue: false
    }

    SelectionSetting {
        settingKey: "scrollStep"
        label: I18n.trFor("monitorControl", "Scroll step")
        description: I18n.trFor("monitorControl", "Brightness change per wheel notch on the bar icon")
        options: [
            {
                "label": "1%",
                "value": "1"
            },
            {
                "label": "2%",
                "value": "2"
            },
            {
                "label": "5%",
                "value": "5"
            },
            {
                "label": "10%",
                "value": "10"
            }
        ]
        defaultValue: "5"
    }

    SelectionSetting {
        settingKey: "confirmSeconds"
        label: I18n.trFor("monitorControl", "Mode change confirmation")
        description: I18n.trFor("monitorControl", "A new resolution or refresh rate is reverted unless you keep it in time")
        options: [
            {
                "label": I18n.trFor("monitorControl", "Disabled"),
                "value": "0"
            },
            {
                "label": "5 s",
                "value": "5"
            },
            {
                "label": "10 s",
                "value": "10"
            },
            {
                "label": "15 s",
                "value": "15"
            },
            {
                "label": "30 s",
                "value": "30"
            }
        ]
        defaultValue: "10"
    }
}
