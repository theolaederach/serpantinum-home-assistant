import QtQuick
import QtQuick.Layouts
import qs.sdk

// The last 24 hours of one sensor: its value now, a chart and a summary
ColumnLayout {
    id: root

    property var plugin: null
    property string entityId: ""
    // True while the view is open
    property bool active: false

    readonly property var main: plugin.main
    readonly property var rules: main.historyRules
    readonly property var entity: main.states[entityId] || null
    readonly property string kind: rules.chartKind(entity)

    property bool loading: false
    property bool failed: false
    property var points: []
    property real start: 0
    property real end: 1
    // Tells the answer of the current request from older ones
    property int requestId: 0

    readonly property var segments: kind === "line" ? rules.segments(points, end) : []
    readonly property var bars: kind === "bars" ? rules.hourlyBars(points, start, end) : []
    readonly property bool hasData: kind === "line" ? segments.length > 0 : (kind === "bars" ? bars.length > 0 : kind !== "" && points.length > 0)
    readonly property var summary: {
        if (!hasData) return [];
        if (kind === "bars") return [{ "label": plugin.t("history_total", "Total over 24 h"), "value": bars.reduce((sum, bar) => sum + bar.value, 0) }];
        const result = kind === "line" ? rules.stats(segments) : null;
        if (!result) return [];
        return [
            { "label": plugin.t("history_min", "Min"), "value": result.min },
            { "label": plugin.t("history_average", "Average"), "value": result.average },
            { "label": plugin.t("history_max", "Max"), "value": result.max }
        ];
    }

    /**
     * Writes a state of the entity, with its unit.
     *
     * Args :
     * state (string): the state.
     *
     * Return :
     * The text (string)
     */
    function textOf(state: string): string {
        return main.stateText(entity ? Object.assign({}, entity, { "state": state }) : null);
    }

    /** Reads the history again. The current chart stays until the answer arrives. */
    function load(): void {
        const id = ++requestId;
        loading = true;
        main.loadHistory(entityId, (ok, list, from, to) => {
            // The user may have opened another sensor meanwhile
            if (id !== requestId) return;
            loading = false;
            failed = !ok;
            if (!ok) return;
            start = from;
            end = to;
            points = list;
        });
    }

    onActiveChanged: {
        // Any answer still on its way is now too old
        requestId++;
        if (!active) return;
        points = [];
        failed = false;
        load();
    }

    spacing: plugin.s(14)

    Timer {
        interval: 60000
        running: root.active && root.main.popupShown
        repeat: true
        onTriggered: root.load()
    }

    PluginText {
        Layout.fillWidth: true
        text: root.main.stateText(root.entity)
        textFormat: Text.PlainText
        font.pixelSize: root.plugin.s(28)
        font.weight: Font.Black
        elide: Text.ElideRight
    }

    PluginText {
        Layout.fillWidth: true
        Layout.topMargin: -root.plugin.s(10)
        text: root.plugin.t("history_title", "Last 24 hours")
        font.pixelSize: root.plugin.s(12)
        color: root.plugin.theme.subtext0
    }

    HistoryChart {
        Layout.fillWidth: true
        Layout.fillHeight: root.kind !== "timeline"
        visible: root.hasData
        plugin: root.plugin
        kind: root.kind
        entity: root.entity
        points: root.points
        segments: root.segments
        bars: root.bars
        start: root.start
        end: root.end
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root.summary.length > 0
        spacing: root.plugin.s(8)
        uniformCellSizes: true

        Repeater {
            model: root.summary

            ColumnLayout {
                id: figure

                required property var modelData

                Layout.fillWidth: true
                spacing: root.plugin.s(1)

                PluginText {
                    Layout.fillWidth: true
                    text: figure.modelData.label
                    font.pixelSize: root.plugin.s(11)
                    color: root.plugin.theme.subtext0
                    elide: Text.ElideRight
                }

                PluginText {
                    Layout.fillWidth: true
                    text: root.textOf(String(Number(figure.modelData.value.toFixed(2))))
                    textFormat: Text.PlainText
                    font.pixelSize: root.plugin.s(14)
                    font.bold: true
                    elide: Text.ElideRight
                }
            }
        }
    }

    // What the two colors of the timeline mean
    RowLayout {
        visible: root.hasData && root.kind === "timeline"
        spacing: root.plugin.s(6)

        Repeater {
            model: ["on", "off"]

            RowLayout {
                id: legend

                required property string modelData

                Layout.rightMargin: root.plugin.s(10)
                spacing: root.plugin.s(6)

                Rectangle {
                    implicitWidth: root.plugin.s(10)
                    implicitHeight: root.plugin.s(10)
                    radius: root.plugin.s(3)
                    color: legend.modelData === "on" ? root.plugin.theme.mauve : root.plugin.theme.surface2
                }

                PluginText {
                    text: root.textOf(legend.modelData)
                    textFormat: Text.PlainText
                    font.pixelSize: root.plugin.s(12)
                    color: root.plugin.theme.subtext0
                }
            }
        }
    }

    PluginText {
        Layout.fillWidth: true
        Layout.topMargin: root.plugin.s(60)
        visible: !root.hasData
        horizontalAlignment: Text.AlignHCenter
        text: {
            if (root.failed) return root.plugin.t("history_failed", "The history could not be read");
            return root.loading ? root.plugin.t("loading", "Loading…") : root.plugin.t("history_empty", "No data over the last 24 hours");
        }
        color: root.plugin.theme.subtext0
        wrapMode: Text.Wrap
    }

    PluginButton {
        Layout.alignment: Qt.AlignHCenter
        visible: !root.hasData && root.failed
        text: root.plugin.t("retry", "Try again")
        accentColor: root.plugin.theme.mauve
        textColor: root.plugin.theme.crust
        onClicked: root.load()
    }

    // Keeps everything at the top when no chart fills the height
    Item {
        Layout.fillHeight: true
        visible: !root.hasData || root.kind === "timeline"
    }
}
