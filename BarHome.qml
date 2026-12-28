import QtQuick
import qs.sdk

BarFace {
    id: root

    tooltip: plugin ? plugin.t("name", "Home Assistant") : ""

    onClicked: root.togglePopup("home")

    PluginIcon {
        text: "󰟐"
        font.pixelSize: root.s(16)
        color: plugin && plugin.main && plugin.main.problem !== "" ? plugin.theme.red : plugin.theme.text
    }
}
