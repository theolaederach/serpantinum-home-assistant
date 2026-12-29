import QtQuick
import QtQuick.Layouts
import qs.sdk

ColumnLayout {
    id: root

    property var plugin: null
    property string error: ""
    readonly property var main: plugin.main

    signal connected()

    /**
     * Explains a connection problem.
     *
     * Args :
     * problem (string): a problem given by Main.connectTo or Main.problem.
     *
     * Return :
     * The text to show, "" when there is nothing to say (string)
     */
    function explain(problem: string): string {
        const texts = {
            "bad_url": plugin.t("error_bad_url", "This address is not valid"),
            "empty_token": plugin.t("error_empty_token", "Paste an access token"),
            "unauthorized": plugin.t("error_unauthorized", "Home Assistant refused the token"),
            "offline": plugin.t("error_offline", "Home Assistant does not answer at this address"),
            "not_ha": plugin.t("error_not_ha", "This address is not Home Assistant"),
            "no_token": plugin.t("error_no_token", "No token found for this server. Unlock your keyring and try again, or paste the token"),
            "no_secret_tool": plugin.t("error_no_secret_tool", "Install libsecret: the secret-tool command is missing"),
            "keyring": plugin.t("error_keyring", "The keyring is locked, or no keyring with Secret Service is running"),
            "blocked": plugin.t("blocked_text", "Allow network access and running programs in the settings of this plugin")
        };
        return texts[problem] || "";
    }

    /** Tries to connect with what the user typed. */
    function submit(): void {
        if (main.connecting) return;
        error = "";
        main.connectTo(address.text, token.text, problem => {
            error = problem;
            if (problem !== "") return;
            token.text = "";
            connected();
        });
    }

    spacing: plugin.s(10)
    onVisibleChanged: {
        // Never keep a token in a hidden field
        token.text = "";
        error = "";
        if (visible) address.text = main.url;
    }
    Component.onCompleted: address.text = main.url

    PluginText {
        Layout.fillWidth: true
        text: root.plugin.t("address", "Address")
        font.bold: true
    }

    PluginInput {
        id: address

        Layout.fillWidth: true
        implicitHeight: root.plugin.s(38)
        baseColor: root.plugin.theme.surface0
        placeholderText: "192.168.1.10"
        onAccepted: token.forceInputFocus()
    }

    PluginText {
        Layout.fillWidth: true
        Layout.topMargin: root.plugin.s(6)
        text: root.plugin.t("token", "Long-lived access token")
        font.bold: true
    }

    PluginInput {
        id: token

        // No settingKey here: the token must only go to the keyring
        Layout.fillWidth: true
        implicitHeight: root.plugin.s(38)
        baseColor: root.plugin.theme.surface0
        masked: true
        revealTyping: false
        onAccepted: root.submit()
    }

    PluginText {
        Layout.fillWidth: true
        text: root.plugin.t("token_help", "Create it in Home Assistant: your profile, Security, Long-lived access tokens. It is kept in your keyring.")
        font.pixelSize: root.plugin.s(12)
        color: root.plugin.theme.subtext0
        wrapMode: Text.Wrap
    }

    PluginText {
        Layout.fillWidth: true
        visible: text !== ""
        text: root.explain(root.error !== "" ? root.error : root.main.problem)
        color: root.plugin.theme.red
        wrapMode: Text.Wrap
    }

    PluginButton {
        // A locked keyring can look like one without the token
        visible: root.main.problem === "no_token" && !root.main.connecting
        text: root.plugin.t("retry", "Try again")
        onClicked: root.main.retry()
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: root.plugin.s(6)
        spacing: root.plugin.s(8)

        PluginButton {
            Layout.fillWidth: true
            implicitHeight: root.plugin.s(38)
            enabled: !root.main.connecting
            text: root.main.connecting ? root.plugin.t("connecting", "Connecting…") : root.plugin.t("connect", "Connect")
            accentColor: root.plugin.theme.mauve
            textColor: root.plugin.theme.crust
            onClicked: root.submit()
        }

        PluginButton {
            implicitHeight: root.plugin.s(38)
            visible: root.main.configured
            text: root.plugin.t("disconnect", "Disconnect")
            onClicked: root.main.disconnect()
        }
    }

    Item {
        Layout.fillHeight: true
    }
}
