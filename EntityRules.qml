import QtQml

// Pure rules about Home Assistant entities: no network, no settings, no UI
QtObject {
    id: root

    readonly property var domains: ["light", "switch", "input_boolean", "sensor", "binary_sensor", "cover", "climate", "media_player", "scene", "script", "button", "input_button", "number", "input_number"]
    readonly property var switchDomains: ["light", "switch", "input_boolean"]
    readonly property var launchDomains: ["scene", "script", "button", "input_button"]

    // supported_features bits defined by Home Assistant
    readonly property var features: ({
        "coverOpen": 1, "coverClose": 2, "coverPosition": 4, "coverStop": 8,
        "climateTarget": 1, "climateRange": 2,
        "mediaPause": 1, "mediaVolume": 4, "mediaPrevious": 16, "mediaNext": 32, "mediaTurnOn": 128, "mediaPlay": 16384
    })

    /**
     * Turns what the user typed into the base address of Home Assistant.
     *
     * Args :
     * input (string): an IP, a host name or a full URL.
     *
     * Return :
     * The base URL without a path, or "" when it is not valid (string)
     */
    function normalizeUrl(input: string): string {
        const text = input.trim();
        const hasScheme = /^[a-z][a-z0-9+.-]*:\/\//i.test(text);
        const match = /^(https?):\/\/([^\/?#]+)/i.exec(hasScheme ? text : "http://" + text);
        if (!match) return "";
        const host = match[2].toLowerCase();
        if (!/^(\[[0-9a-f:]+\]|[a-z0-9._-]+)(:\d{1,5})?$/.test(host)) return "";
        // Home Assistant listens on 8123 unless a full URL says otherwise
        const port = hasScheme || /:\d+$/.test(host) ? "" : ":8123";
        return match[1].toLowerCase() + "://" + host + port;
    }

    /**
     * Gets the domain of an entity.
     *
     * Args :
     * entityId (string): an id such as "light.kitchen".
     *
     * Return :
     * The domain, or "" when the id is not valid (string)
     */
    function domainOf(entityId: string): string {
        return /^[a-z0-9_]+\.[a-z0-9_]+$/.test(entityId) ? entityId.split(".")[0] : "";
    }

    /**
     * Tells whether the plugin can show an entity.
     *
     * Args :
     * entityId (string): the entity id.
     *
     * Return :
     * true when its domain is supported (bool)
     */
    function isSupported(entityId: string): bool {
        return domains.indexOf(domainOf(entityId)) >= 0;
    }

    /**
     * Tells whether an entity can be read and controlled now.
     *
     * Args :
     * entity (var): a state object, or null when the entity does not exist.
     *
     * Return :
     * true when it is available (bool)
     */
    function isAvailable(entity: var): bool {
        if (!entity) return false;
        // A scene or a button that never ran is "unknown" but still works
        if (entity.state === "unknown") return launchDomains.indexOf(domainOf(entity.entity_id)) >= 0;
        return entity.state !== "unavailable";
    }

    /**
     * Tells whether an entity should look switched on.
     *
     * Args :
     * entity (var): a state object, or null.
     *
     * Return :
     * true when it is active (bool)
     */
    function isActive(entity: var): bool {
        if (!isAvailable(entity)) return false;
        const domain = domainOf(entity.entity_id);
        if (domain === "cover") return entity.state !== "closed";
        if (domain === "climate") return entity.state !== "off";
        if (domain === "media_player") return entity.state === "playing" || entity.state === "buffering";
        return switchDomains.concat(["script", "binary_sensor"]).indexOf(domain) >= 0 && entity.state === "on";
    }

    /**
     * Checks a supported_features bit.
     *
     * Args :
     * entity (var): a state object.
     * bit (int): the bit to look for.
     *
     * Return :
     * true when the entity has the feature (bool)
     */
    function has(entity: var, bit: int): bool {
        return ((Number(entity.attributes.supported_features) || 0) & bit) !== 0;
    }

    /**
     * Describes a service call.
     *
     * Args :
     * entity (var): the target state object.
     * service (string): the service name, without its domain.
     * data (var): extra service data.
     * patch (var): what to change in the state before the answer arrives: { state, attributes }.
     *
     * Return :
     * An action: { entity, domain, service, data, patch } (var)
     */
    function action(entity: var, service: string, data: var, patch: var): var {
        return {
            "entity": entity.entity_id,
            "domain": domainOf(entity.entity_id),
            "service": service,
            "data": Object.assign({}, data, { "entity_id": entity.entity_id }),
            "patch": patch || {}
        };
    }

    /**
     * Finds what a click on the tile does.
     *
     * Args :
     * entity (var): a state object, or null.
     *
     * Return :
     * An action, or null when a click does nothing (var)
     */
    function primaryAction(entity: var): var {
        if (!isAvailable(entity)) return null;
        const domain = domainOf(entity.entity_id);
        if (switchDomains.indexOf(domain) >= 0) {
            const next = entity.state === "on" ? "off" : "on";
            return action(entity, "turn_" + next, {}, { "state": next });
        }
        if (domain === "scene" || domain === "script") return action(entity, "turn_on", {}, {});
        if (domain === "button" || domain === "input_button") return action(entity, "press", {}, {});
        if (domain === "cover") {
            const closed = entity.state === "closed" || entity.state === "closing";
            if (!has(entity, closed ? features.coverOpen : features.coverClose)) return null;
            return closed ? action(entity, "open_cover", {}, { "state": "opening" }) : action(entity, "close_cover", {}, { "state": "closing" });
        }
        if (domain === "media_player") {
            if (entity.state === "off") return has(entity, features.mediaTurnOn) ? action(entity, "turn_on", {}, { "state": "on" }) : null;
            if (!has(entity, features.mediaPlay | features.mediaPause)) return null;
            return action(entity, "media_play_pause", {}, { "state": entity.state === "playing" ? "paused" : "playing" });
        }
        return null;
    }

    /**
     * Rounds a value to a step, without floating point noise.
     *
     * Args :
     * value (real): the value to round.
     * step (real): the step, above 0.
     *
     * Return :
     * The rounded value (real)
     */
    function roundTo(value: real, step: real): real {
        const decimals = (String(step).split(".")[1] || "").length;
        return Number((Math.round(value / step) * step).toFixed(decimals));
    }

    /**
     * Lists the sliders of an entity. Those with primary set stay visible, the others are in the details.
     *
     * Args :
     * entity (var): a state object, or null.
     *
     * Return :
     * A list of { key, from, to, step, value, unit, primary } (var)
     */
    function sliders(entity: var): var {
        if (!isAvailable(entity)) return [];
        const domain = domainOf(entity.entity_id);
        const at = entity.attributes;
        const list = [];
        const add = (key, from, to, step, value, unit, primary) => list.push({ "key": key, "from": from, "to": to, "step": step, "value": value, "unit": unit, "primary": primary });

        if (domain === "light") {
            const modes = at.supported_color_modes || [];
            if (modes.some(mode => mode !== "onoff" && mode !== "unknown"))
                add("brightness", 0, 100, 1, entity.state === "on" ? Math.max(1, Math.round((at.brightness || 0) / 2.55)) : 0, "%", true);
            // Changing the color temperature would turn the light on, so it needs to be on already
            if (modes.indexOf("color_temp") >= 0 && entity.state === "on") {
                const low = at.min_color_temp_kelvin || 2000;
                add("color_temp", low, at.max_color_temp_kelvin || 6535, 50, at.color_temp_kelvin || low, " K", false);
            }
        } else if (domain === "cover") {
            if (has(entity, features.coverPosition) && typeof at.current_position === "number")
                add("position", 0, 100, 1, at.current_position, "%", true);
        } else if (domain === "media_player") {
            if (has(entity, features.mediaVolume) && typeof at.volume_level === "number")
                add("volume", 0, 100, 1, Math.round(at.volume_level * 100), "%", true);
        } else if (domain === "climate") {
            const low = at.min_temp !== undefined ? at.min_temp : 7;
            const high = at.max_temp !== undefined ? at.max_temp : 35;
            const step = at.target_temp_step || 0.5;
            if (has(entity, features.climateRange) && typeof at.target_temp_low === "number" && typeof at.target_temp_high === "number") {
                add("target_low", low, high, step, at.target_temp_low, "°", false);
                add("target_high", low, high, step, at.target_temp_high, "°", false);
            } else if (has(entity, features.climateTarget) && typeof at.temperature === "number") {
                add("target", low, high, step, at.temperature, "°", true);
            }
        } else if (domain === "number" || domain === "input_number") {
            const value = Number(entity.state);
            if (isFinite(value) && at.max > at.min)
                add("number", at.min, at.max, at.step || 1, value, at.unit_of_measurement ? " " + at.unit_of_measurement : "", true);
        }
        return list;
    }

    /**
     * Finds what moving a slider does.
     *
     * Args :
     * entity (var): a state object.
     * key (string): the slider key given by sliders().
     * value (real): the chosen value.
     *
     * Return :
     * An action, or null when the slider does not exist (var)
     */
    function sliderAction(entity: var, key: string, value: real): var {
        const slider = sliders(entity).find(entry => entry.key === key);
        if (!slider) return null;
        const at = entity.attributes;
        // The ends of the range are not always a multiple of the step
        const next = Math.max(slider.from, Math.min(slider.to, roundTo(value, slider.step)));
        switch (key) {
        case "brightness":
            if (next === 0) return action(entity, "turn_off", {}, { "state": "off" });
            return action(entity, "turn_on", { "brightness_pct": next }, { "state": "on", "attributes": { "brightness": Math.round(next * 2.55) } });
        case "color_temp":
            return action(entity, "turn_on", { "color_temp_kelvin": next }, { "attributes": { "color_temp_kelvin": next } });
        case "position":
            return action(entity, "set_cover_position", { "position": next }, { "attributes": { "current_position": next } });
        case "volume":
            return action(entity, "volume_set", { "volume_level": next / 100 }, { "attributes": { "volume_level": next / 100 } });
        case "target":
            return action(entity, "set_temperature", { "temperature": next }, { "attributes": { "temperature": next } });
        case "target_low": {
            // Home Assistant wants both ends of the range, in the right order
            const range = { "target_temp_low": Math.min(next, at.target_temp_high), "target_temp_high": at.target_temp_high };
            return action(entity, "set_temperature", range, { "attributes": range });
        }
        case "target_high": {
            const range = { "target_temp_low": at.target_temp_low, "target_temp_high": Math.max(next, at.target_temp_low) };
            return action(entity, "set_temperature", range, { "attributes": range });
        }
        case "number":
            return action(entity, "set_value", { "value": next }, { "state": String(next) });
        }
        return null;
    }

    /**
     * Lists the extra buttons shown in the details of an entity.
     *
     * Args :
     * entity (var): a state object, or null.
     *
     * Return :
     * A list of { key, icon, active, safe, action }. A safe button never asks for a confirmation (var)
     */
    function buttons(entity: var): var {
        if (!isAvailable(entity)) return [];
        const domain = domainOf(entity.entity_id);
        const list = [];
        const add = (key, icon, active, safe, act) => list.push({ "key": key, "icon": icon, "active": active, "safe": safe, "action": act });

        if (domain === "cover") {
            if (has(entity, features.coverOpen)) add("open", "󰁝", false, false, action(entity, "open_cover", {}, { "state": "opening" }));
            if (has(entity, features.coverStop)) add("stop", "󰓛", false, true, action(entity, "stop_cover", {}, {}));
            if (has(entity, features.coverClose)) add("close", "󰁅", false, false, action(entity, "close_cover", {}, { "state": "closing" }));
        } else if (domain === "climate") {
            for (const mode of entity.attributes.hvac_modes || [])
                add("mode_" + mode, "", mode === entity.state, false, action(entity, "set_hvac_mode", { "hvac_mode": mode }, { "state": mode }));
        } else if (domain === "media_player" && entity.state !== "off") {
            if (has(entity, features.mediaPrevious)) add("previous", "󰒮", false, false, action(entity, "media_previous_track", {}, {}));
            if (has(entity, features.mediaNext)) add("next", "󰒭", false, false, action(entity, "media_next_track", {}, {}));
        }
        return list;
    }

    /**
     * Picks the icon of an entity.
     *
     * Args :
     * entityId (string): the entity id.
     * entity (var): its state object, or null.
     *
     * Return :
     * A Nerd Font glyph (string)
     */
    function icon(entityId: string, entity: var): string {
        const kind = entity ? entity.attributes.device_class || "" : "";
        const byClass = { "temperature": "󰔏", "humidity": "󰖎", "energy": "󰉁", "power": "󰉁", "door": "󰠚", "motion": "󰶑", "occupancy": "󰶑" };
        const byDomain = {
            "light": "󰌵", "switch": "󰚥", "input_boolean": "󰔡", "sensor": "󰊚", "binary_sensor": "󰗡",
            "cover": "󱄜", "climate": "󰎓", "media_player": "󰓃", "scene": "󰏘", "script": "󰯂",
            "button": "󱊨", "input_button": "󱊨", "number": "󰘮", "input_number": "󰘮"
        };
        const domain = domainOf(entityId);
        if (domain === "sensor" || domain === "binary_sensor") return byClass[kind] || byDomain[domain];
        return byDomain[domain] || "󰟑";
    }

    /**
     * Applies an action to a state, to show its effect before the answer arrives.
     *
     * Args :
     * entity (var): the current state object.
     * patch (var): the patch of an action.
     *
     * Return :
     * A new state object (var)
     */
    function patched(entity: var, patch: var): var {
        return Object.assign({}, entity, {
            "state": patch.state !== undefined ? patch.state : entity.state,
            "attributes": Object.assign({}, entity.attributes, patch.attributes || {})
        });
    }
}
