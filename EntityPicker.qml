import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.sdk

ColumnLayout {
    id: root

    property var plugin: null
    readonly property var main: plugin.main
    // Entities that match the search and are not tiles yet, sorted by name
    readonly property var results: {
        if (!visible) return [];
        const words = search.text.toLowerCase().split(/\s+/).filter(word => word !== "");
        const used = main.tiles.map(tile => tile.entity);
        const nameOf = id => String(main.states[id].attributes.friendly_name || id);
        return Object.keys(main.states)
            .filter(id => main.rules.isSupported(id) && used.indexOf(id) < 0)
            .filter(id => words.every(word => (nameOf(id) + " " + id).toLowerCase().indexOf(word) >= 0))
            .sort((a, b) => nameOf(a).localeCompare(nameOf(b)));
    }

    spacing: plugin.s(10)
    onVisibleChanged: {
        if (!visible) return;
        search.text = "";
        search.forceInputFocus();
    }

    PluginInput {
        id: search

        Layout.fillWidth: true
        implicitHeight: root.plugin.s(38)
        baseColor: root.plugin.theme.surface0
        leadingIcon: "󰍉"
        placeholderText: root.plugin.t("search", "Search a name or an id")
        showClearButton: true
    }

    PluginText {
        Layout.fillWidth: true
        Layout.topMargin: root.plugin.s(20)
        visible: root.results.length === 0
        horizontalAlignment: Text.AlignHCenter
        text: root.main.hasStates ? root.plugin.t("no_result", "No entity found") : root.plugin.t("loading", "Loading…")
        color: root.plugin.theme.subtext0
    }

    ListView {
        id: list

        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: root.plugin.s(6)
        boundsBehavior: Flickable.StopAtBounds
        model: ScriptModel {
            values: root.results
        }

        delegate: PluginCard {
            id: row

            required property string modelData
            readonly property var entity: root.main.states[modelData] || null

            width: list.width
            implicitHeight: root.plugin.s(50)
            baseColor: mouse.containsMouse ? root.plugin.theme.surface1 : root.plugin.theme.surface0

            MouseArea {
                id: mouse

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.main.addTile(row.modelData)
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: root.plugin.s(12)
                anchors.rightMargin: root.plugin.s(12)
                spacing: root.plugin.s(10)

                PluginIcon {
                    Layout.preferredWidth: root.plugin.s(22)
                    text: root.main.rules.icon(row.modelData, row.entity)
                    font.pixelSize: root.plugin.s(18)
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    PluginText {
                        Layout.fillWidth: true
                        text: root.main.nameOf(row.modelData)
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                    }

                    PluginText {
                        Layout.fillWidth: true
                        text: row.modelData
                        textFormat: Text.PlainText
                        font.pixelSize: root.plugin.s(11)
                        color: root.plugin.theme.subtext0
                        elide: Text.ElideRight
                    }
                }

                PluginIcon {
                    text: "󰐕"
                    color: root.plugin.theme.mauve
                }
            }
        }
    }
}
