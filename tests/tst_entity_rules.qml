import QtQuick
import QtTest
import ".."

TestCase {
    id: root

    name: "EntityRules"

    EntityRules {
        id: rules
    }

    /**
     * Builds a state object.
     *
     * Args :
     * id (string): the entity id.
     * state (string): the state.
     * attributes (var): the attributes.
     *
     * Return :
     * The state object (var)
     */
    function entity(id: string, state: string, attributes: var): var {
        return { "entity_id": id, "state": state, "attributes": attributes || {} };
    }

    function test_normalizeUrl_data(): var {
        return [
            { "tag": "ip", "input": "192.168.1.10", "output": "http://192.168.1.10:8123" },
            { "tag": "ip and port", "input": " 192.168.1.10:80 ", "output": "http://192.168.1.10:80" },
            { "tag": "name", "input": "homeassistant.local", "output": "http://homeassistant.local:8123" },
            { "tag": "dashboard", "input": "http://ha:8123/lovelace/0", "output": "http://ha:8123" },
            { "tag": "https", "input": "https://ha.example.com/", "output": "https://ha.example.com" },
            { "tag": "ipv6", "input": "[fe80::1]", "output": "http://[fe80::1]:8123" },
            { "tag": "empty", "input": "", "output": "" },
            { "tag": "other scheme", "input": "file:///etc/passwd", "output": "" },
            { "tag": "credentials", "input": "http://good@evil.com", "output": "" }
        ];
    }

    function test_normalizeUrl(data: var): void {
        compare(rules.normalizeUrl(data.input), data.output);
    }

    function test_domains(): void {
        verify(rules.isSupported("light.desk"));
        verify(!rules.isSupported("lock.door"));
        compare(rules.domainOf("light/../x.y"), "");
    }

    function test_availability(): void {
        verify(!rules.isAvailable(null));
        verify(!rules.isAvailable(entity("light.a", "unavailable")));
        verify(!rules.isAvailable(entity("sensor.a", "unknown")));
        verify(rules.isAvailable(entity("scene.a", "unknown")));
        compare(rules.primaryAction(entity("light.a", "unavailable")), null);
        compare(rules.sliders(null).length, 0);
    }

    function test_brightness(): void {
        const light = entity("light.a", "on", { "brightness": 128, "supported_color_modes": ["brightness"] });
        compare(rules.sliders(light)[0].value, 50);
        compare(rules.sliderAction(light, "brightness", 40.2).data.brightness_pct, 40);
        compare(rules.sliderAction(light, "brightness", 0).service, "turn_off");
        const dim = entity("light.a", "on", { "brightness": 1, "supported_color_modes": ["brightness"] });
        compare(rules.sliders(dim)[0].value, 1);
        compare(rules.sliders(entity("light.a", "on", { "supported_color_modes": ["onoff"] })).length, 0);
    }

    function test_colorTemperature(): void {
        const at = { "supported_color_modes": ["color_temp"], "min_color_temp_kelvin": 2202, "max_color_temp_kelvin": 6500 };
        compare(rules.sliders(entity("light.a", "on", at)).length, 2);
        compare(rules.sliders(entity("light.a", "off", at)).length, 1);
        compare(rules.sliderAction(entity("light.a", "on", at), "color_temp", 2202).data.color_temp_kelvin, 2202);
    }

    function test_cover(): void {
        const full = entity("cover.a", "open", { "current_position": 60, "supported_features": 15 });
        compare(rules.sliders(full)[0].value, 60);
        compare(rules.buttons(full).length, 3);
        verify(rules.buttons(full).find(button => button.key === "stop").safe);
        const simple = entity("cover.a", "closed", { "supported_features": 3 });
        compare(rules.sliders(simple).length, 0);
        compare(rules.primaryAction(simple).service, "open_cover");
    }

    function test_climate(): void {
        const single = entity("climate.a", "heat", { "temperature": 20.5, "target_temp_step": 0.1, "supported_features": 1, "hvac_modes": ["off", "heat"] });
        compare(rules.sliderAction(single, "target", 20.30000001).data.temperature, 20.3);
        compare(rules.buttons(single).length, 2);
        const range = entity("climate.a", "heat_cool", { "temperature": null, "target_temp_low": 18, "target_temp_high": 24, "supported_features": 3 });
        compare(rules.sliders(range).map(slider => slider.key), ["target_low", "target_high"]);
        const data = rules.sliderAction(range, "target_low", 30).data;
        compare(data.target_temp_low, 24);
        compare(data.target_temp_high, 24);
    }

    function test_media(): void {
        const player = entity("media_player.a", "playing", { "volume_level": 0.4, "supported_features": 4 | 1 });
        compare(rules.sliders(player)[0].value, 40);
        compare(rules.sliderAction(player, "volume", 55).data.volume_level, 0.55);
        compare(rules.primaryAction(player).patch.state, "paused");
        compare(rules.primaryAction(entity("media_player.a", "off")), null);
    }

    function test_number(): void {
        const number = entity("input_number.a", "5", { "min": 0, "max": 10, "step": 0.5 });
        compare(rules.sliderAction(number, "number", 7.4).data.value, 7.5);
    }

    function test_patchKeepsOriginal(): void {
        const light = entity("light.a", "off", { "friendly_name": "A" });
        const next = rules.patched(light, { "state": "on", "attributes": { "brightness": 10 } });
        compare(next.state, "on");
        compare(next.attributes.friendly_name, "A");
        compare(light.state, "off");
    }
}
