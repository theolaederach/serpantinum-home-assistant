import QtQuick
import qs.sdk

PluginMain {
    id: root

    readonly property alias rules: entityRules
    readonly property alias historyRules: historyRulesObject
    readonly property bool allowed: plugin !== null && plugin.permissions.has("network") && plugin.permissions.has("exec")
    readonly property string url: plugin ? plugin.setting("url", "") : ""
    readonly property var tiles: plugin ? plugin.setting("tiles", []) : []
    readonly property bool configured: url !== ""

    property bool popupShown: false
    property bool connecting: false
    // "", "offline", "unauthorized", "no_token", "no_secret_tool", "keyring"
    property string problem: ""
    // Shown for a few seconds after an action failed
    property string message: ""
    property var states: ({})
    property bool hasStates: false

    property string token: ""
    // The server that the token belongs to: it is never sent to another one
    property string tokenServer: ""
    property bool tokenLoading: false
    property var tokenWaiters: []
    property bool polling: false
    property int actionCount: 0
    // Until when the shown state of an entity wins over the one of the server
    property var holds: ({})

    // Asking again cannot fix these, and Home Assistant may ban an address after many refused tokens
    readonly property bool stopped: ["unauthorized", "no_token", "no_secret_tool", "keyring"].indexOf(problem) >= 0

    /**
     * Sends a request to Home Assistant.
     *
     * Args :
     * server (string): the base URL.
     * secret (string): the access token.
     * path (string): the path, starting with "/api/".
     * body (var): the data to post, or null for a GET.
     * done (var): called with (status, json).
     */
    function request(server: string, secret: string, path: string, body: var, done: var): void {
        const options = {
            "method": body === null ? "GET" : "POST",
            "headers": { "Authorization": "Bearer " + secret, "Content-Type": "application/json" },
            "timeout": body === null ? 8000 : 15000
        };
        if (body !== null) options.body = JSON.stringify(body);
        const sent = plugin.fetch(server + path, options, (status, text, json) => done(status, json));
        if (!sent) done(0, null);
    }

    /**
     * Gives the token, reading it from the keyring the first time.
     *
     * Args :
     * done (var): called with (ok) once the token is known or missing.
     */
    function withToken(done: var): void {
        if (token !== "" && tokenServer === url) {
            done(true);
            return;
        }
        tokenWaiters.push(done);
        if (tokenLoading) return;
        tokenLoading = true;
        const server = url;
        secrets.load(server, (found, value) => {
            tokenLoading = false;
            // The user may have changed the server meanwhile
            if (server === url && token === "") {
                token = value;
                tokenServer = server;
                problem = found;
            }
            const waiters = tokenWaiters;
            tokenWaiters = [];
            for (const waiter of waiters) waiter(token !== "");
        });
    }

    /**
     * Checks an address and a token, and saves them when they work.
     *
     * Args :
     * address (string): what the user typed.
     * secret (string): the access token.
     * done (var): called with (problem), "" when connected.
     */
    function connectTo(address: string, secret: string, done: var): void {
        const server = entityRules.normalizeUrl(address);
        const clean = secret.replace(/\s/g, "");
        if (server === "") {
            done("bad_url");
            return;
        }
        if (clean === "") {
            done("empty_token");
            return;
        }
        const finish = result => {
            connecting = false;
            done(result);
        };
        connecting = true;
        request(server, clean, "/api/", null, (status, json) => {
            if (status === 401 || status === 403) return finish("unauthorized");
            if (status === 0) return finish("offline");
            if (status !== 200 || !json || json.message === undefined) return finish("not_ha");
            secrets.save(server, clean, failure => {
                if (failure !== "") return finish(failure);
                const old = url;
                if (old !== "" && old !== server) secrets.clear(old);
                token = clean;
                tokenServer = server;
                problem = "";
                plugin.setSetting("url", server);
                finish("");
                // When the address changed, onUrlChanged starts the update
                if (url === server) refresh();
            });
        });
    }

    /** Forgets the server and its token. The tiles stay, for the next connection. */
    function disconnect(): void {
        if (url !== "") secrets.clear(url);
        token = "";
        problem = "";
        states = {};
        hasStates = false;
        plugin.setSetting("url", "");
    }

    /** Tries again after a problem that stopped the updates. */
    function retry(): void {
        problem = "";
        refresh();
    }

    /** Reads every state, unless a read is already running. */
    function refresh(): void {
        if (!allowed || url === "" || polling || stopped) return;
        polling = true;
        withToken(ok => {
            if (!ok) {
                polling = false;
                return;
            }
            const server = url;
            const startedAt = actionCount;
            request(server, token, "/api/states", null, (status, json) => {
                polling = false;
                if (server !== url) return;
                if (!checkStatus(status) || !Array.isArray(json)) return;
                // This answer may be older than an action sent meanwhile
                if (startedAt !== actionCount) return;
                store(json);
                hasStates = true;
            });
        });
    }

    /**
     * Updates the problem from the status of an answer.
     *
     * Args :
     * status (int): the HTTP status, 0 when there was no answer.
     *
     * Return :
     * true when the request worked (bool)
     */
    function checkStatus(status: int): bool {
        const next = status === 200 || status === 201 ? "" : (status === 401 || status === 403 ? "unauthorized" : "offline");
        if (next !== problem && next !== "") plugin.log.warn("Home Assistant answered with status " + status);
        problem = next;
        return next === "";
    }

    /**
     * Replaces all states, except those held by a recent action.
     *
     * Args :
     * list (var): the state objects sent by Home Assistant.
     */
    function store(list: var): void {
        const now = Date.now();
        const next = {};
        for (const entity of list) {
            const held = holds[entity.entity_id] > now && states[entity.entity_id];
            next[entity.entity_id] = held ? states[entity.entity_id] : entity;
        }
        states = next;
    }

    /**
     * Runs an action and shows its effect right away.
     *
     * Args :
     * action (var): an action made by EntityRules.
     */
    function run(action: var): void {
        const before = states[action.entity];
        if (!before || token === "" || tokenServer !== url) return;
        actionCount++;
        // Held while the request runs, then a little longer for devices that report late
        holds[action.entity] = Date.now() + 17000;
        states = Object.assign({}, states, { [action.entity]: entityRules.patched(before, action.patch) });
        request(url, token, "/api/services/" + action.domain + "/" + action.service, action.data, (status, json) => {
            actionCount++;
            if (status === 200 || status === 201) {
                holds[action.entity] = Date.now() + 1500;
                return;
            }
            plugin.log.error(action.domain + "." + action.service + " failed with status " + status);
            holds[action.entity] = 0;
            if (states[action.entity]) states = Object.assign({}, states, { [action.entity]: before });
            // A 401 or no answer is about the connection, anything else about this action only
            if (status === 0 || status === 401 || status === 403) checkStatus(status);
            message = plugin.t("action_failed", "Home Assistant refused the action");
            messageTimer.restart();
            refresh();
        });
    }

    /**
     * Finds the name of a tile.
     *
     * Args :
     * entityId (string): the entity id.
     *
     * Return :
     * The name chosen by the user, else the one of Home Assistant, else the id (string)
     */
    function nameOf(entityId: string): string {
        const tile = tiles.find(entry => entry.entity === entityId);
        if (tile && tile.name) return tile.name;
        const entity = states[entityId];
        return entity && entity.attributes.friendly_name ? entity.attributes.friendly_name : entityId;
    }

    /**
     * Writes a number the way the user's language does.
     *
     * Args :
     * text (string): a number as sent by Home Assistant.
     *
     * Return :
     * The localized number, or the same text when it is not a number (string)
     */
    function localNumber(text: string): string {
        if (!/^-?\d+(\.\d+)?$/.test(text)) return text;
        const decimals = Math.min(2, (text.split(".")[1] || "").length);
        return Number(text).toLocaleString(Qt.locale(), "f", decimals);
    }

    /**
     * Describes the state of an entity in words.
     *
     * Args :
     * entity (var): a state object, or null.
     *
     * Return :
     * The text to show under the name (string)
     */
    function stateText(entity: var): string {
        if (!entity) return hasStates ? plugin.t("state_missing", "Not found") : "…";
        const at = entity.attributes;
        const domain = entityRules.domainOf(entity.entity_id);
        const known = plugin.t("state_" + entity.state, entity.state);
        if (!entityRules.isAvailable(entity)) return known;
        if (entityRules.launchDomains.indexOf(domain) >= 0) return entityRules.isActive(entity) ? plugin.t("running", "Running") : plugin.t("run", "Run");
        if (domain === "sensor" || domain === "number" || domain === "input_number") {
            if (at.device_class === "timestamp") return new Date(entity.state).toLocaleString(Qt.locale(), Locale.ShortFormat);
            const unit = at.unit_of_measurement;
            return localNumber(entity.state) + (unit ? (unit === "%" || unit === "°" ? "" : " ") + unit : "");
        }
        if (domain === "binary_sensor") {
            if (["door", "window", "garage_door", "opening"].indexOf(at.device_class) >= 0) return entity.state === "on" ? plugin.t("state_open", "Open") : plugin.t("state_closed", "Closed");
            if (["motion", "occupancy", "presence"].indexOf(at.device_class) >= 0) return entity.state === "on" ? plugin.t("detected", "Detected") : plugin.t("clear", "Clear");
        }
        if (domain === "climate" && typeof at.current_temperature === "number") return known + " · " + localNumber(String(at.current_temperature)) + "°";
        if (domain === "media_player" && at.media_title) return at.media_title;
        return known;
    }

    /**
     * Changes one tile.
     *
     * Args :
     * entityId (string): the entity of the tile.
     * changes (var): the fields to replace: name, confirm.
     */
    function updateTile(entityId: string, changes: var): void {
        plugin.setSetting("tiles", tiles.map(tile => tile.entity === entityId ? Object.assign({}, tile, changes) : tile));
    }

    /**
     * Adds a tile at the end.
     *
     * Args :
     * entityId (string): the entity to show.
     */
    function addTile(entityId: string): void {
        if (!entityRules.isSupported(entityId) || tiles.some(tile => tile.entity === entityId)) return;
        plugin.setSetting("tiles", tiles.concat([{ "entity": entityId, "name": "", "confirm": false }]));
    }

    /**
     * Removes a tile.
     *
     * Args :
     * entityId (string): the entity of the tile.
     */
    function removeTile(entityId: string): void {
        plugin.setSetting("tiles", tiles.filter(tile => tile.entity !== entityId));
    }

    /**
     * Moves a tile.
     *
     * Args :
     * entityId (string): the entity of the tile.
     * offset (int): -1 to move it up, 1 to move it down.
     */
    function moveTile(entityId: string, offset: int): void {
        const list = tiles.slice();
        const from = list.findIndex(tile => tile.entity === entityId);
        const to = from + offset;
        if (from < 0 || to < 0 || to >= list.length) return;
        list.splice(to, 0, list.splice(from, 1)[0]);
        plugin.setSetting("tiles", list);
    }

    /**
     * Runs the main action of a tile from its fresh state, even when the popup is closed.
     *
     * Args :
     * entityId (string): the entity of the tile.
     */
    function toggleTile(entityId: string): void {
        withToken(ok => {
            if (!ok) return;
            request(url, token, "/api/states/" + entityId, null, (status, json) => {
                // 404 only means that this entity does not exist
                if (status === 404) {
                    plugin.log.warn(entityId + " does not exist");
                    return;
                }
                if (!checkStatus(status) || !json) return;
                states = Object.assign({}, states, { [entityId]: json });
                const action = entityRules.primaryAction(json);
                if (action) run(action);
            });
        });
    }

    /**
     * Reads the last 24 hours of an entity.
     *
     * Args :
     * entityId (string): the entity id.
     * done (var): called with (ok, points, start, end), where points come from HistoryRules.parse().
     */
    function loadHistory(entityId: string, done: var): void {
        const end = Date.now();
        const start = end - historyRulesObject.day;
        if (!allowed || url === "" || stopped) {
            done(false, [], start, end);
            return;
        }
        withToken(ok => {
            if (!ok) {
                done(false, [], start, end);
                return;
            }
            const server = url;
            const path = "/api/history/period/" + encodeURIComponent(new Date(start).toISOString())
                + "?filter_entity_id=" + encodeURIComponent(entityId)
                + "&end_time=" + encodeURIComponent(new Date(end).toISOString())
                + "&minimal_response&no_attributes";
            request(server, token, path, null, (status, json) => {
                if (server !== url) return;
                const read = status === 200 && Array.isArray(json);
                if (!read) plugin.log.error("The history of " + entityId + " failed with status " + status);
                // Any other status is about the history only, which can be turned off in Home Assistant
                if (status === 0 || status === 401 || status === 403) checkStatus(status);
                done(read, read ? historyRulesObject.parse(json, start, end) : [], start, end);
            });
        });
    }

    onUrlChanged: {
        if (tokenServer !== url) token = "";
        states = {};
        hasStates = false;
        problem = "";
        if (popupShown) refresh();
    }
    onPopupShownChanged: {
        if (!popupShown) return;
        // The keyring may have been started or unlocked since the last time
        if (["no_token", "no_secret_tool", "keyring"].indexOf(problem) >= 0) retry();
        else refresh();
    }

    EntityRules {
        id: entityRules
    }

    HistoryRules {
        id: historyRulesObject
    }

    SecretStore {
        id: secrets
        plugin: root.plugin
    }

    Timer {
        interval: 2000
        running: root.popupShown && root.allowed && root.configured && !root.stopped
        repeat: true
        onTriggered: root.refresh()
    }

    Timer {
        id: messageTimer
        interval: 4000
        onTriggered: root.message = ""
    }

    Ipc {
        function status(): string {
            if (!root.allowed) return "blocked";
            if (!root.configured) return "not configured";
            return root.problem !== "" ? root.problem : "ok";
        }

        function refresh(): void {
            root.retry();
        }

        function toggle(entity: string): string {
            const tile = root.tiles.find(entry => entry.entity === entity);
            if (!root.allowed || !root.configured) return "error: not configured";
            if (!tile) return "error: not one of your tiles";
            if (tile.confirm) return "error: this tile asks for a confirmation";
            if (root.stopped) return "error: " + root.problem;
            root.toggleTile(entity);
            return "ok";
        }
    }
}
