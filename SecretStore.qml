import QtQuick
import Quickshell.Io

// Keeps the access token in the keyring, through the secret-tool program.
// It speaks the Secret Service standard, so any keyring that offers it works: GNOME Keyring, KWallet, KeePassXC...
Item {
    id: root

    property var plugin: null

    /**
     * Builds the attributes that identify a token. The server is one of them, so a token only goes to the server it was made for.
     *
     * Args :
     * server (string): the base URL of Home Assistant.
     *
     * Return :
     * The attributes, as program arguments (var)
     */
    function attributes(server: string): var {
        return ["application", plugin.id, "server", server];
    }

    /**
     * Names what went wrong with secret-tool.
     *
     * Args :
     * code (int): the exit code, -1 when the program could not start.
     * err (string): what it wrote to stderr.
     *
     * Return :
     * "" when it worked, "no_secret_tool", "keyring" or "no_token" (string)
     */
    function problemOf(code: int, err: string): string {
        if (code === 0) return "";
        if (code === -1) return "no_secret_tool";
        // secret-tool stays silent when there is no such entry, and with some keyrings also when they stay locked
        if (err.trim() === "") return "no_token";
        plugin.log.error("secret-tool: " + err.trim());
        return "keyring";
    }

    /**
     * Reads the token of a server.
     *
     * Args :
     * server (string): the base URL of Home Assistant.
     * done (var): called with (problem, token).
     */
    function load(server: string, done: var): void {
        const started = plugin.exec(["secret-tool", "lookup"].concat(attributes(server)), (code, out, err) => {
            const token = out.trim();
            const problem = problemOf(code, err);
            done(problem === "" && token === "" ? "no_token" : problem, token);
        });
        if (!started) done("blocked", "");
    }

    /**
     * Saves the token of a server. It goes through stdin, because arguments are visible to every program.
     *
     * Args :
     * server (string): the base URL of Home Assistant.
     * token (string): the access token.
     * done (var): called with (problem).
     */
    function save(server: string, token: string, done: var): void {
        if (!plugin.permissions.has("exec")) {
            done("blocked");
            return;
        }
        const command = ["secret-tool", "store", "--label=Serpantinum: Home Assistant"].concat(attributes(server));
        const writer = writerComponent.createObject(root, { "command": command, "secret": token, "done": done });
        writer.running = true;
    }

    /**
     * Deletes the token of a server.
     *
     * Args :
     * server (string): the base URL of Home Assistant.
     */
    function clear(server: string): void {
        plugin.exec(["secret-tool", "clear"].concat(attributes(server)), (code, out, err) => problemOf(code, err));
    }

    Component {
        id: writerComponent

        Process {
            id: writer

            property string secret: ""
            property var done: null
            property bool finished: false

            function finish(code: int): void {
                if (finished) return;
                finished = true;
                const problem = root.problemOf(code, errors.text);
                // Saving never misses an entry: a silent failure is a keyring problem
                done(problem === "no_token" ? "keyring" : problem);
                destroy();
            }

            stdinEnabled: true
            stderr: StdioCollector { id: errors }
            onStarted: {
                write(secret);
                secret = "";
                // Closing stdin tells secret-tool that the token is complete
                stdinEnabled = false;
            }
            onExited: exitCode => finish(exitCode)
            onRunningChanged: if (!running) Qt.callLater(finish, -1)
        }
    }
}
