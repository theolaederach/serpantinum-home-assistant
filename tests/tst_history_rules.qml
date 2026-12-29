import QtQuick
import QtTest
import ".."

TestCase {
    id: root

    readonly property real hour: 3600 * 1000
    // A clock hour in local time
    readonly property real base: new Date(2026, 0, 15, 10, 0, 0).getTime()

    name: "HistoryRules"

    HistoryRules {
        id: rules
    }

    /**
     * Builds points from pairs.
     *
     * Args :
     * pairs (var): a list of [hours after base, state].
     *
     * Return :
     * A list of { time, state } (var)
     */
    function points(pairs: var): var {
        return pairs.map(pair => ({ "time": base + pair[0] * hour, "state": pair[1] }));
    }

    function test_chartKind_data(): var {
        return [
            { tag: "binary", id: "binary_sensor.a", state: "off", at: {}, kind: "timeline" },
            { tag: "temperature", id: "sensor.a", state: "20", at: { "unit_of_measurement": "°C" }, kind: "line" },
            { tag: "unavailable", id: "sensor.a", state: "unavailable", at: { "unit_of_measurement": "°C" }, kind: "line" },
            { tag: "plain number", id: "sensor.a", state: "3", at: {}, kind: "line" },
            { tag: "meter", id: "sensor.a", state: "3", at: { "state_class": "total_increasing" }, kind: "bars" },
            { tag: "energy total", id: "sensor.a", state: "3", at: { "state_class": "total", "device_class": "energy" }, kind: "bars" },
            { tag: "other total", id: "sensor.a", state: "3", at: { "state_class": "total" }, kind: "line" },
            { tag: "text", id: "sensor.a", state: "sunny", at: {}, kind: "" },
            { tag: "timestamp", id: "sensor.a", state: "2026-01-01", at: { "device_class": "timestamp" }, kind: "" },
            { tag: "light", id: "light.a", state: "on", at: {}, kind: "" }
        ];
    }

    function test_chartKind(data: var): void {
        compare(rules.chartKind({ "entity_id": data.id, "state": data.state, "attributes": data.at }), data.kind);
    }

    function test_chartKindMissing(): void {
        compare(rules.chartKind(null), "");
    }

    function test_parse(): void {
        const at = hours => new Date(base + hours * hour).toISOString();
        const list = rules.parse([[{ "state": "1", "last_changed": at(-5) }, { "state": "2", "last_changed": at(1) }, { "state": "3", "last_changed": at(30) }]], base, base + 24 * hour);
        compare(list.length, 2);
        compare(list[0].time, base);
        compare(list[1].state, "2");
        compare(rules.parse([], base, base + hour).length, 0);
        compare(rules.parse(null, base, base + hour).length, 0);
    }

    function test_segments(): void {
        const runs = rules.segments(points([[0, "1"], [1, "2"], [2, "unavailable"], [3, "4"]]), base + 5 * hour);
        compare(runs.length, 2);
        compare(runs[0].length, 3);
        compare(runs[0][2].time, base + 2 * hour);
        compare(runs[1][1].time, base + 5 * hour);
        compare(runs[1][1].value, 4);
        compare(rules.segments([], base).length, 0);
    }

    function test_stats(): void {
        // 10 lasts 3 hours and 20 lasts 1 hour
        const result = rules.stats(rules.segments(points([[0, "10"], [3, "20"]]), base + 4 * hour));
        compare(result.min, 10);
        compare(result.max, 20);
        fuzzyCompare(result.average, 12.5, 0.001);
        compare(rules.stats([]), null);
    }

    function test_downsampleKeepsPeaks(): void {
        const run = [];
        for (let i = 0; i < 10000; i++) run.push({ "time": base + i * 1000, "value": i === 5003 ? 999 : (i === 7001 ? -50 : i % 3) });
        const small = rules.downsample(run, 100);
        verify(small.length <= 301);
        verify(small.some(point => point.value === 999));
        verify(small.some(point => point.value === -50));
        compare(small[0].time, run[0].time);
        compare(small[small.length - 1].time, run[run.length - 1].time);
        for (let i = 1; i < small.length; i++) verify(small[i].time > small[i - 1].time);
    }

    function test_hourlyBars(): void {
        const list = points([[0.5, "100"], [0.75, "101"], [1.5, "103"], [1.6, "102.9"], [1.7, "103"], [2.5, "0.5"], [3.2, "unavailable"], [3.4, "2"]]);
        const bars = rules.hourlyBars(list, base + 0.5 * hour, base + 3.5 * hour);
        compare(bars.length, 4);
        compare(bars[0].from, base + 0.5 * hour);
        compare(bars[3].to, base + 3.5 * hour);
        fuzzyCompare(bars[0].value, 1, 0.001);
        // The small drop does not count
        fuzzyCompare(bars[1].value, 2, 0.001);
        // The meter started again from zero
        fuzzyCompare(bars[2].value, 0.5, 0.001);
        fuzzyCompare(bars[3].value, 1.5, 0.001);
        compare(rules.hourlyBars([], base, base + hour).length, 0);
    }

    function test_periods(): void {
        const list = rules.periods(points([[0, "off"], [1, "on"], [2, "on"], [3, "off"]]), base + 4 * hour);
        compare(list.map(period => period.state).join(), "off,on,off");
        compare(list[1].to, base + 3 * hour);
        compare(list[2].to, base + 4 * hour);
    }

    function test_valueAt(): void {
        const list = points([[1, "a"], [2, "b"], [3, "c"]]);
        compare(rules.valueAt(list, base), "");
        compare(rules.valueAt(list, base + hour), "a");
        compare(rules.valueAt(list, base + 2.5 * hour), "b");
        compare(rules.valueAt(list, base + 9 * hour), "c");
    }

    function test_scale_data(): var {
        return [
            { tag: "temperature", low: 19.2, high: 21.7 },
            { tag: "flat", low: 21.5, high: 21.5 },
            { tag: "zero", low: 0, high: 0 },
            { tag: "small", low: 0, high: 0.03 },
            { tag: "large", low: -200, high: 12000 }
        ];
    }

    function test_scale(data: var): void {
        const axis = rules.scale(data.low, data.high);
        verify(axis.from <= data.low && axis.to >= data.high && axis.to > axis.from);
        verify(axis.ticks.length >= 3 && axis.ticks.length <= 7, axis.ticks.length);
    }

    function test_timeTicks(): void {
        const ticks = rules.timeTicks(base, base + rules.day);
        compare(ticks.map(time => new Date(time).getHours()).join(), "12,18,0,6");
    }
}
