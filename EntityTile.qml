import QtQuick
import QtQuick.Layouts
import qs.sdk

PluginCard {
    id: root

    property var plugin: null
    property string entityId: ""
    property bool editing: false

    readonly property var main: plugin.main
    readonly property var tile: main.tiles.find(entry => entry.entity === entityId) || ({})
    readonly property var entity: main.states[entityId] || null
    readonly property bool available: main.rules.isAvailable(entity) && main.problem === ""
    readonly property bool active: main.rules.isActive(entity)
    readonly property var primary: main.rules.primaryAction(entity)
    readonly property var sliders: main.rules.sliders(entity)
    readonly property var mainSlider: sliders.find(slider => slider.primary) || null
    readonly property var otherSliders: sliders.filter(slider => !slider.primary)
    readonly property var buttons: main.rules.buttons(entity)
    readonly property bool hasDetails: otherSliders.length > 0 || buttons.length > 0
    // The chart that a click opens, "" for none
    readonly property string chartKind: main.historyRules.chartKind(entity)
    // Wide tiles take the full width of the grid
    readonly property bool wide: editing || mainSlider !== null || hasDetails

    property bool expanded: false
    readonly property bool hovered: mouse.enabled && mouse.containsMouse
    // What lies on the tile stays one shade above it
    readonly property color raisedColor: hovered && !pending ? plugin.theme.surface2 : plugin.theme.surface1
    // The action that waits for a second click
    property var pending: null

    signal wheelMoved(real delta)
    signal historyRequested()

    /**
     * Runs an action, or asks for a second click first when the tile wants a confirmation.
     *
     * Args :
     * action (var): an action made by EntityRules, or null.
     * safe (bool): true to never ask.
     */
    function request(action: var, safe: bool): void {
        if (!action || !available) return;
        if (tile.confirm && !safe) {
            pending = action;
            confirmTimer.restart();
        } else {
            main.run(action);
        }
    }

    /** Handles a click on the tile: it opens the chart, confirms the waiting action, or runs the main one. */
    function press(): void {
        if (chartKind !== "") {
            historyRequested();
        } else if (pending) {
            const action = pending;
            pending = null;
            confirmTimer.stop();
            if (available) main.run(action);
        } else {
            request(primary, false);
        }
    }

    /** Saves the name typed by the user. */
    function saveName(): void {
        const name = nameInput.text.trim();
        if (nameInput.edited && name !== (tile.name || "")) main.updateTile(entityId, { "name": name });
        nameInput.edited = false;
    }

    implicitHeight: layout.implicitHeight + plugin.s(24)
    baseColor: pending ? plugin.theme.surface2 : (hovered ? plugin.theme.surface1 : plugin.theme.surface0)
    onEditingChanged: {
        pending = null;
        if (!editing) saveName();
    }

    Timer {
        id: confirmTimer
        interval: 3000
        onTriggered: root.pending = null
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        // The past of an unavailable sensor can still be read
        enabled: !root.editing && (root.chartKind !== "" || (root.available && (root.primary !== null || root.pending !== null)))
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.press()
    }

    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.plugin.s(12)
        spacing: root.plugin.s(10)

        RowLayout {
            Layout.fillWidth: true
            opacity: root.available || root.editing ? 1 : 0.5
            spacing: root.plugin.s(10)

            Rectangle {
                implicitWidth: root.plugin.s(36)
                implicitHeight: root.plugin.s(36)
                radius: width / 2
                color: root.active ? root.plugin.theme.mauve : root.raisedColor

                PluginIcon {
                    anchors.centerIn: parent
                    text: root.main.rules.icon(root.entityId, root.entity)
                    font.pixelSize: root.plugin.s(18)
                    color: root.active ? root.plugin.theme.crust : root.plugin.theme.text
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                visible: !root.editing
                spacing: root.plugin.s(1)

                PluginText {
                    Layout.fillWidth: true
                    text: root.main.nameOf(root.entityId)
                    textFormat: Text.PlainText
                    font.bold: true
                    elide: Text.ElideRight
                }

                PluginText {
                    Layout.fillWidth: true
                    text: root.pending ? root.plugin.t("confirm", "Confirm?") : root.main.stateText(root.entity)
                    textFormat: Text.PlainText
                    font.pixelSize: root.plugin.s(12)
                    color: root.pending ? root.plugin.theme.peach : root.plugin.theme.subtext0
                    elide: Text.ElideRight
                }
            }

            PluginInput {
                id: nameInput

                // Not bound to a setting: names are part of the tile list
                Layout.fillWidth: true
                visible: root.editing
                placeholderText: root.entity && root.entity.attributes.friendly_name ? root.entity.attributes.friendly_name : root.entityId
                onVisibleChanged: if (visible) text = root.tile.name || ""
                Component.onCompleted: text = root.tile.name || ""
                onAccepted: root.saveName()
                onHasFocusChanged: if (!hasFocus) root.saveName()
            }

            PluginIconButton {
                visible: !root.editing && root.hasDetails
                size: root.plugin.s(28)
                icon: root.expanded ? "󰅃" : "󰅀"
                accentColor: root.raisedColor
                onClicked: root.expanded = !root.expanded
            }
        }

        SliderRow {
            Layout.fillWidth: true
            visible: !root.editing && root.mainSlider !== null
            enabled: root.available
            plugin: root.plugin
            slider: root.mainSlider
            trackColor: root.raisedColor
            onChosen: value => root.request(root.main.rules.sliderAction(root.entity, root.mainSlider.key, value), false)
            onWheelMoved: delta => root.wheelMoved(delta)
        }

        TileDetails {
            Layout.fillWidth: true
            visible: !root.editing && root.expanded && root.hasDetails
            enabled: root.available
            plugin: root.plugin
            sliders: root.otherSliders
            buttons: root.buttons
            trackColor: root.raisedColor
            onSliderChosen: (key, value) => root.request(root.main.rules.sliderAction(root.entity, key, value), false)
            onButtonClicked: button => root.request(button.action, button.safe)
            onWheelMoved: delta => root.wheelMoved(delta)
        }

        RowLayout {
            Layout.fillWidth: true
            visible: root.editing
            spacing: root.plugin.s(6)

            PluginButton {
                visible: root.main.rules.domainOf(root.entityId).indexOf("sensor") < 0
                icon: "󰕥"
                text: root.plugin.t("ask_confirm", "Ask for confirmation")
                accentColor: root.tile.confirm ? root.plugin.theme.mauve : root.plugin.theme.surface1
                textColor: root.tile.confirm ? root.plugin.theme.crust : root.plugin.theme.text
                onClicked: root.main.updateTile(root.entityId, { "confirm": !root.tile.confirm })
            }

            Item {
                Layout.fillWidth: true
            }

            PluginIconButton {
                icon: "󰁝"
                accentColor: root.plugin.theme.surface1
                onClicked: root.main.moveTile(root.entityId, -1)
            }

            PluginIconButton {
                icon: "󰁅"
                accentColor: root.plugin.theme.surface1
                onClicked: root.main.moveTile(root.entityId, 1)
            }

            PluginIconButton {
                icon: "󰅖"
                accentColor: root.plugin.theme.surface1
                textColor: root.plugin.theme.red
                onClicked: root.main.removeTile(root.entityId)
            }
        }
    }
}
