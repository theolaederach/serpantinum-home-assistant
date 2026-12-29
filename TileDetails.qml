import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.sdk

// The controls of a tile that stay hidden until it is unfolded
ColumnLayout {
    id: root

    property var plugin: null
    property var sliders: []
    property var buttons: []
    property color trackColor: plugin.theme.surface1

    signal sliderChosen(string key, real value)
    signal buttonClicked(var button)
    signal wheelMoved(real delta)

    /**
     * Finds the label of a button.
     *
     * Args :
     * key (string): the button key given by EntityRules.
     *
     * Return :
     * The label (string)
     */
    function labelOf(key: string): string {
        if (key.startsWith("mode_")) return plugin.t("state_" + key.slice(5), key.slice(5));
        return plugin.t("button_" + key, key);
    }

    spacing: plugin.s(10)

    Repeater {
        // Keys keep a slider alive, and its drag, while the states refresh
        model: ScriptModel {
            values: root.sliders.map(slider => slider.key)
        }

        SliderRow {
            required property string modelData

            Layout.fillWidth: true
            plugin: root.plugin
            label: root.plugin.t("slider_" + modelData, modelData)
            slider: root.sliders.find(entry => entry.key === modelData) || null
            trackColor: root.trackColor
            onChosen: value => root.sliderChosen(modelData, value)
            onWheelMoved: delta => root.wheelMoved(delta)
        }
    }

    Flow {
        Layout.fillWidth: true
        visible: root.buttons.length > 0
        spacing: root.plugin.s(6)

        Repeater {
            model: ScriptModel {
                values: root.buttons.map(button => button.key)
            }

            PluginButton {
                required property string modelData
                readonly property var button: root.buttons.find(entry => entry.key === modelData) || null
                readonly property bool active: button !== null && button.active

                icon: button ? button.icon : ""
                text: root.labelOf(modelData)
                accentColor: active ? root.plugin.theme.mauve : root.plugin.theme.surface2
                textColor: active ? root.plugin.theme.crust : root.plugin.theme.text
                onClicked: if (button) root.buttonClicked(button)
            }
        }
    }
}
