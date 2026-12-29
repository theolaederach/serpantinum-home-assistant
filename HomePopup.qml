import QtQuick
import QtQuick.Layouts
import qs.sdk

Popup {
    id: root

    readonly property var main: plugin ? plugin.main : null
    // What the user opened: "tiles", "edit", "add", "history" or "setup"
    property string page: "tiles"
    // The sensor of the history page, and where its tile is in the grid
    property string historyEntity: ""
    property rect historyOrigin: Qt.rect(0, 0, 0, 0)
    // Without a working token there is only the setup form to show
    readonly property bool setupRequired: main !== null && (!main.configured || main.problem === "unauthorized" || main.problem === "no_token")
    readonly property string view: {
        if (!main || !main.allowed) return "blocked";
        if (setupRequired || page === "setup") return "setup";
        if (main.stopped) return "problem";
        return page;
    }

    property real intro: 0
    property var exitCallback: null

    /**
     * Plays the closing animation. The shell calls it before it hides the popup.
     *
     * Args :
     * done (var): called when the animation ends.
     */
    function startExit(done: var): void {
        exitCallback = done;
        introAnimation.stop();
        exitAnimation.restart();
    }

    onVisibleChanged: {
        introAnimation.stop();
        exitAnimation.stop();
        intro = 0;
        if (visible) introAnimation.restart();
    }
    Component.onCompleted: if (visible) introAnimation.restart()
    onShownChanged: if (!shown) page = "tiles"

    // Home Assistant is only asked for states while the popup is open
    Binding {
        target: root.main
        property: "popupShown"
        value: root.shown
        when: root.main !== null
    }

    NumberAnimation {
        id: introAnimation
        target: root
        property: "intro"
        to: 1
        duration: 500
        easing.type: Easing.OutExpo
    }

    SequentialAnimation {
        id: exitAnimation

        NumberAnimation {
            target: root
            property: "intro"
            to: 0
            duration: 150
            easing.type: Easing.InQuart
        }
        ScriptAction {
            script: {
                root.exitCallback();
                if (root.visible) introAnimation.restart();
            }
        }
    }

    // A centered message with an optional button
    component Notice: ColumnLayout {
        id: notice

        property string glyph: ""
        property string title: ""
        property string text: ""
        property string button: ""

        signal clicked()

        spacing: root.plugin.s(8)

        Item {
            Layout.fillHeight: true
        }

        PluginIcon {
            Layout.alignment: Qt.AlignHCenter
            text: notice.glyph
            font.pixelSize: root.plugin.s(34)
            color: root.plugin.theme.overlay1
        }

        PluginText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: notice.title
            font.pixelSize: root.plugin.s(14)
            font.bold: true
            wrapMode: Text.Wrap
        }

        PluginText {
            Layout.fillWidth: true
            visible: text !== ""
            horizontalAlignment: Text.AlignHCenter
            text: notice.text
            font.pixelSize: root.plugin.s(12)
            color: root.plugin.theme.subtext0
            wrapMode: Text.Wrap
        }

        PluginButton {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: root.plugin.s(6)
            visible: notice.button !== ""
            text: notice.button
            accentColor: root.plugin.theme.mauve
            textColor: root.plugin.theme.crust
            onClicked: notice.clicked()
        }

        Item {
            Layout.fillHeight: true
        }
    }

    PluginCard {
        anchors.fill: parent
        baseColor: root.plugin.theme.base
        opacity: root.intro
        scale: 0.95 + 0.05 * root.intro
        transform: Translate { y: root.plugin.s(20) * (1 - root.intro) }

        // The views need the main object of the plugin, which may still be loading
        Loader {
            anchors.fill: parent
            anchors.margins: root.plugin.s(20)
            active: root.main !== null
            sourceComponent: content
        }
    }

    Component {
        id: content

        ColumnLayout {
            spacing: root.plugin.s(16)

            RowLayout {
                Layout.fillWidth: true
                spacing: root.plugin.s(8)

                PluginIconButton {
                    visible: root.view === "history"
                    icon: "󰁍"
                    onClicked: root.page = "tiles"
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: root.plugin.s(2)

                    PluginText {
                        Layout.fillWidth: true
                        text: {
                            if (root.view === "history") return root.main.nameOf(root.historyEntity);
                            return root.view === "add" ? root.plugin.t("add_title", "Add a tile") : root.plugin.t("name", "Home Assistant");
                        }
                        textFormat: Text.PlainText
                        font.pixelSize: root.plugin.s(20)
                        font.weight: Font.Black
                        elide: Text.ElideRight
                    }

                    PluginText {
                        readonly property bool failed: root.main.problem !== "" || root.main.message !== ""

                        Layout.fillWidth: true
                        visible: ["tiles", "edit", "add", "history"].indexOf(root.view) >= 0
                        text: {
                            if (root.main.problem !== "") return root.plugin.t("offline", "Connection lost, trying again");
                            if (root.main.message !== "") return root.main.message;
                            return root.main.hasStates ? root.plugin.t("connected", "Connected") : root.plugin.t("loading", "Loading…");
                        }
                        font.pixelSize: root.plugin.s(12)
                        color: failed ? root.plugin.theme.red : (root.main.hasStates ? root.plugin.theme.green : root.plugin.theme.subtext0)
                        elide: Text.ElideRight
                    }
                }

                PluginIconButton {
                    visible: root.view === "edit"
                    icon: "󰐕"
                    onClicked: root.page = "add"
                }

                PluginIconButton {
                    visible: root.view === "tiles" || root.view === "edit" || root.view === "add"
                    icon: root.view === "tiles" ? "󰏫" : "󰄬"
                    accentColor: root.view === "tiles" ? root.plugin.theme.surface0 : root.plugin.theme.mauve
                    textColor: root.view === "tiles" ? root.plugin.theme.text : root.plugin.theme.crust
                    onClicked: root.page = root.view === "tiles" ? "edit" : (root.view === "add" ? "edit" : "tiles")
                }

                PluginIconButton {
                    visible: root.main.allowed && !root.setupRequired && root.view !== "history"
                    icon: root.page === "setup" ? "󰅖" : "󰒓"
                    onClicked: root.page = root.page === "setup" ? "tiles" : "setup"
                }
            }

            Item {
                id: stage

                // 0 shows the grid, 1 shows the history
                property real grow: root.view === "history" ? 1 : 0

                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.view === "history" || ((root.view === "tiles" || root.view === "edit") && root.main.tiles.length > 0)

                Behavior on grow {
                    NumberAnimation {
                        duration: 250
                        easing.type: Easing.OutExpo
                    }
                }

                // The grid stays loaded under the history, to keep its scroll position
                TileGrid {
                    anchors.fill: parent
                    visible: stage.grow < 1
                    enabled: root.view !== "history"
                    opacity: 1 - stage.grow
                    plugin: root.plugin
                    editing: root.view === "edit"
                    onHistoryRequested: (entityId, origin) => {
                        root.historyEntity = entityId;
                        root.historyOrigin = origin;
                        root.page = "history";
                    }
                }

                // Grows from the tile to the whole area
                PluginCard {
                    x: root.historyOrigin.x * (1 - stage.grow)
                    y: root.historyOrigin.y * (1 - stage.grow)
                    width: root.historyOrigin.width + (stage.width - root.historyOrigin.width) * stage.grow
                    height: root.historyOrigin.height + (stage.height - root.historyOrigin.height) * stage.grow
                    visible: stage.grow > 0
                    enabled: root.view === "history"
                    opacity: Math.min(1, stage.grow * 2)
                    baseColor: root.plugin.theme.surface0
                    clip: true

                    HistoryView {
                        // Laid out at its final size, so that nothing moves inside while the card grows
                        x: root.plugin.s(16)
                        y: root.plugin.s(16)
                        width: stage.width - root.plugin.s(32)
                        height: stage.height - root.plugin.s(32)
                        plugin: root.plugin
                        entityId: root.historyEntity
                        active: root.view === "history"
                    }
                }
            }

            Notice {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: (root.view === "tiles" || root.view === "edit") && root.main.tiles.length === 0
                glyph: "󰟑"
                title: root.plugin.t("empty", "No tile yet")
                text: root.plugin.t("empty_text", "Pick the lights, sensors and scenes you want here")
                button: root.plugin.t("add_title", "Add a tile")
                onClicked: root.page = "add"
            }

            EntityPicker {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.view === "add"
                plugin: root.plugin
            }

            SetupView {
                id: setup

                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.view === "setup"
                plugin: root.plugin
                onConnected: root.page = "tiles"
            }

            Notice {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.view === "blocked"
                glyph: "󰌾"
                title: root.plugin.t("blocked", "Permission needed")
                text: root.plugin.t("blocked_text", "Allow network access and running programs in the settings of this plugin")
            }

            Notice {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.view === "problem"
                glyph: "󰌆"
                title: root.plugin.t("problem", "The token could not be read")
                text: setup.explain(root.main.problem)
                button: root.plugin.t("retry", "Try again")
                onClicked: root.main.retry()
            }
        }
    }
}
