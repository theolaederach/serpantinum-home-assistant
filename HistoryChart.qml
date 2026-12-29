import QtQuick
import QtQuick.Shapes
import qs.sdk

// Draws the history of one entity: a line, hourly bars or a timeline
Item {
    id: root

    property var plugin: null
    property string kind: ""
    property var entity: null
    // The list given by HistoryRules.parse()
    property var points: []
    // Results of HistoryRules, used by the line and by the bars
    property var segments: []
    property var bars: []
    property real start: 0
    property real end: 1

    readonly property var rules: plugin.main.historyRules
    readonly property var periods: kind === "timeline" ? rules.periods(points, end) : []
    readonly property var axis: {
        if (kind === "bars") return rules.scale(0, bars.reduce((most, bar) => Math.max(most, bar.value), 0) || 1);
        const summary = kind === "line" ? rules.stats(segments) : null;
        return summary ? rules.scale(summary.min, summary.max) : { "from": 0, "to": 1, "decimals": 0, "ticks": [] };
    }
    readonly property color dataColor: plugin.theme.mauve

    // The time under the mouse
    readonly property real hoverTime: start + Math.max(0, Math.min(1, mouse.mouseX / plot.width)) * (end - start)
    readonly property var hoverBar: kind === "bars" ? bars.find(bar => hoverTime >= bar.from && hoverTime <= bar.to) || null : null
    readonly property string hoverState: mouse.containsMouse && kind !== "bars" ? rules.valueAt(points, hoverTime) : ""
    // The value under the mouse, NaN when there is none to point at
    readonly property real hoverValue: kind === "line" ? rules.numberOf(hoverState) : (hoverBar ? hoverBar.value : NaN)

    /**
     * Places a time on the horizontal axis.
     *
     * Args :
     * time (real): the time.
     *
     * Return :
     * The position in the plot (real)
     */
    function xOf(time: real): real {
        return (time - start) / (end - start) * plot.width;
    }

    /**
     * Places a value on the vertical axis.
     *
     * Args :
     * value (real): the value.
     *
     * Return :
     * The position in the plot (real)
     */
    function yOf(value: real): real {
        return plot.height * (1 - (value - axis.from) / (axis.to - axis.from));
    }

    /**
     * Writes a time the way the user's language does.
     *
     * Args :
     * time (real): the time.
     *
     * Return :
     * Hours and minutes (string)
     */
    function timeText(time: real): string {
        return new Date(time).toLocaleTimeString(Qt.locale(), Locale.ShortFormat);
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
        return entity && state !== "" ? plugin.main.stateText(Object.assign({}, entity, { "state": state })) : "—";
    }

    /**
     * Builds the line. A value holds until the next one, so it is drawn as steps.
     *
     * Return :
     * An SVG path (string)
     */
    function linePath(): string {
        if (kind !== "line" || plot.width <= 0 || plot.height <= 0) return "";
        return segments.map(run => rules.downsample(run, 300).map((point, index) => {
            const x = xOf(point.time).toFixed(1);
            const y = yOf(point.value).toFixed(1);
            return index === 0 ? "M " + x + " " + y : "H " + x + " V " + y;
        }).join(" ")).join(" ");
    }

    implicitHeight: plugin.s(kind === "timeline" ? 100 : 280)

    // Horizontal grid lines and their values
    Repeater {
        model: root.axis.ticks

        Item {
            required property real modelData

            x: 0
            y: plot.y + root.yOf(modelData)
            width: root.width

            Rectangle {
                x: plot.x
                width: plot.width
                height: 1
                color: root.plugin.theme.surface1
            }

            PluginText {
                width: plot.x - root.plugin.s(8)
                anchors.verticalCenter: parent.top
                horizontalAlignment: Text.AlignRight
                text: parent.modelData.toLocaleString(Qt.locale(), "f", root.axis.decimals)
                font.pixelSize: root.plugin.s(10)
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: root.plugin.s(7)
                color: root.plugin.theme.subtext0
            }
        }
    }

    Repeater {
        model: root.rules.timeTicks(root.start, root.end)

        PluginText {
            required property real modelData

            // Labels near an edge stay inside the chart
            x: Math.max(plot.x, Math.min(plot.x + plot.width - width, plot.x + root.xOf(modelData) - width / 2))
            y: plot.y + plot.height + root.plugin.s(6)
            text: root.timeText(modelData)
            font.pixelSize: root.plugin.s(10)
            color: root.plugin.theme.subtext0
        }
    }

    Item {
        id: plot

        x: root.kind === "timeline" ? 0 : root.plugin.s(44)
        // Room for the bubble above the data
        y: root.plugin.s(38)
        width: root.width - x
        height: root.height - y - root.plugin.s(24)

        Shape {
            anchors.fill: parent
            visible: root.kind === "line"
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeColor: root.dataColor
                strokeWidth: 2
                fillColor: "transparent"
                joinStyle: ShapePath.RoundJoin

                PathSvg {
                    path: root.linePath()
                }
            }
        }

        Repeater {
            model: root.bars

            Rectangle {
                required property var modelData

                x: root.xOf(modelData.from) + 1
                y: root.yOf(modelData.value)
                width: Math.max(1, root.xOf(modelData.to) - root.xOf(modelData.from) - 2)
                height: plot.height - y
                topLeftRadius: Math.min(4, width / 2, height)
                topRightRadius: topLeftRadius
                color: root.dataColor
                opacity: !mouse.containsMouse || (root.hoverBar !== null && root.hoverBar.from === modelData.from) ? 1 : 0.5
            }
        }

        Repeater {
            model: root.periods

            Rectangle {
                required property var modelData

                visible: modelData.state === "on" || modelData.state === "off"
                x: root.xOf(modelData.from)
                // A very short period stays visible
                width: Math.max(modelData.state === "on" ? 2 : 0, root.xOf(modelData.to) - x)
                height: plot.height
                z: modelData.state === "on" ? 1 : 0
                color: modelData.state === "on" ? root.dataColor : root.plugin.theme.surface2
            }
        }

        Rectangle {
            visible: mouse.containsMouse && root.kind !== "bars"
            x: Math.min(plot.width - 1, root.xOf(root.hoverTime))
            z: 2
            width: 1
            height: parent.height
            color: root.plugin.theme.text
        }

        // The point of the line under the mouse
        Rectangle {
            visible: mouse.containsMouse && root.kind === "line" && !isNaN(root.hoverValue)
            x: root.xOf(root.hoverTime) - width / 2
            y: visible ? root.yOf(root.hoverValue) - height / 2 : 0
            z: 3
            width: root.plugin.s(12)
            height: width
            radius: width / 2
            color: root.dataColor
            // A ring of the card color sets the point apart from the line
            border.width: 2
            border.color: root.plugin.theme.surface0
        }

        MouseArea {
            id: mouse

            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
        }
    }

    // The bubble sits above the hovered value, or at the top without one
    Rectangle {
        visible: mouse.containsMouse
        x: Math.max(0, Math.min(root.width - width, plot.x + root.xOf(root.hoverBar ? (root.hoverBar.from + root.hoverBar.to) / 2 : root.hoverTime) - width / 2))
        y: isNaN(root.hoverValue) ? 0 : Math.max(0, plot.y + root.yOf(root.hoverValue) - height - root.plugin.s(10))
        width: bubble.implicitWidth + root.plugin.s(16)
        height: root.plugin.s(28)
        radius: root.plugin.s(8)
        color: root.plugin.theme.surface2

        PluginText {
            id: bubble

            anchors.centerIn: parent
            textFormat: Text.PlainText
            font.pixelSize: root.plugin.s(12)
            text: {
                if (!mouse.containsMouse) return "";
                if (root.kind !== "bars") return root.timeText(root.hoverTime) + "  ·  " + root.textOf(root.hoverState);
                const bar = root.hoverBar;
                return bar ? root.timeText(bar.from) + " – " + root.timeText(bar.to) + "  ·  " + root.textOf(String(Number(bar.value.toFixed(2)))) : "";
            }
        }
    }
}
