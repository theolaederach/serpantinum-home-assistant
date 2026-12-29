import QtQuick
import QtQuick.Layouts
import qs.sdk

// A slider with its label and value. It reports a value once the user lets go
ColumnLayout {
    id: root

    property var plugin: null
    // An entry of EntityRules.sliders()
    property var slider: null
    property string label: ""
    property color trackColor: plugin.theme.surface1
    readonly property real source: slider ? slider.value : 0

    signal chosen(real value)
    signal wheelMoved(real delta)

    spacing: plugin.s(4)

    RowLayout {
        Layout.fillWidth: true
        visible: root.label !== ""

        PluginText {
            Layout.fillWidth: true
            text: root.label
            font.pixelSize: root.plugin.s(11)
            color: root.plugin.theme.subtext0
            elide: Text.ElideRight
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: root.plugin.s(10)

        PluginSlider {
            id: control

            property real picked: 0

            Layout.fillWidth: true
            from: root.slider ? root.slider.from : 0
            to: root.slider ? root.slider.to : 100
            stepSize: root.slider ? root.slider.step : 1
            keyStep: stepSize
            // A double click restores the default value, which must not turn anything off
            defaultValue: root.source
            showValueBubble: false
            backgroundColor: root.trackColor
            onMoved: value => picked = value
            onDragFinished: {
                root.chosen(picked);
                // Go back to the real value when the action waits for a confirmation
                value = root.source;
            }

            Binding {
                target: control
                property: "value"
                value: root.source
                when: !control.isDragging
                restoreMode: Binding.RestoreNone
            }

            // Scrolling the list must not change a device
            MouseArea {
                anchors.fill: parent
                z: 10
                acceptedButtons: Qt.NoButton
                cursorShape: Qt.PointingHandCursor
                onWheel: wheel => root.wheelMoved(wheel.angleDelta.y)
            }
        }

        PluginText {
            Layout.preferredWidth: Math.max(root.plugin.s(44), implicitWidth)
            horizontalAlignment: Text.AlignRight
            text: root.slider ? root.plugin.main.localNumber(String(root.plugin.main.rules.roundTo(control.effectiveValue, root.slider.step))) + root.slider.unit : ""
            textFormat: Text.PlainText
            font.pixelSize: root.plugin.s(12)
            font.bold: true
        }
    }
}
