import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.sdk

Flickable {
    id: root

    property var plugin: null
    property bool editing: false

    // origin is where the tile is in the grid
    signal historyRequested(string entityId, rect origin)

    /**
     * Scrolls the grid, for the wheel events that sliders catch.
     *
     * Args :
     * delta (real): the wheel movement.
     */
    function scrollBy(delta: real): void {
        contentY = Math.max(0, Math.min(Math.max(0, contentHeight - height), contentY - delta));
    }

    contentWidth: width
    contentHeight: grid.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    clip: true

    GridLayout {
        id: grid

        width: root.width
        columns: 2
        uniformCellWidths: true
        columnSpacing: root.plugin.s(8)
        rowSpacing: root.plugin.s(8)

        Repeater {
            // Ids keep the tiles alive while the states refresh
            model: ScriptModel {
                values: root.plugin.main ? root.plugin.main.tiles.map(tile => tile.entity) : []
            }

            EntityTile {
                id: entityTile

                required property string modelData

                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                Layout.columnSpan: wide ? 2 : 1
                plugin: root.plugin
                entityId: modelData
                editing: root.editing
                onWheelMoved: delta => root.scrollBy(delta)
                onHistoryRequested: root.historyRequested(modelData, entityTile.mapToItem(root, 0, 0, entityTile.width, entityTile.height))
            }
        }
    }
}
