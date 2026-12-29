import QtQml

// Pure rules about the history of an entity: no network, no settings, no UI. Times are in milliseconds
QtObject {
    id: root

    readonly property real day: 24 * 3600 * 1000

    /**
     * Reads a state as a number.
     *
     * Args :
     * state (var): a state as sent by Home Assistant.
     *
     * Return :
     * The number, or NaN when the state is not one (real)
     */
    function numberOf(state: var): real {
        const text = String(state).trim();
        return text !== "" && isFinite(Number(text)) ? Number(text) : NaN;
    }

    /**
     * Picks the chart that suits an entity.
     *
     * Args :
     * entity (var): a state object, or null.
     *
     * Return :
     * "timeline", "bars", "line", or "" when there is nothing to draw (string)
     */
    function chartKind(entity: var): string {
        if (!entity) return "";
        const domain = entity.entity_id.split(".")[0];
        const at = entity.attributes;
        if (domain === "binary_sensor") return "timeline";
        if (domain !== "sensor" || ["timestamp", "date", "enum"].indexOf(at.device_class) >= 0) return "";
        // A meter only makes sense by how much it grew
        if (at.state_class === "total_increasing" || (at.state_class === "total" && at.device_class === "energy")) return "bars";
        return at.unit_of_measurement || at.state_class || !isNaN(numberOf(entity.state)) ? "line" : "";
    }

    /**
     * Reads the answer of the history API for one entity.
     *
     * Args :
     * json (var): the answer, a list that holds one list of states per entity.
     * start (real): the start of the period.
     * end (real): the end of the period.
     *
     * Return :
     * A list of { time, state } in time order (var)
     */
    function parse(json: var, start: real, end: real): var {
        const points = [];
        for (const entry of Array.isArray(json) && Array.isArray(json[0]) ? json[0] : []) {
            const time = Date.parse(entry.last_changed || entry.last_updated);
            if (isNaN(time) || time > end) continue;
            // The first state began before the period
            points.push({ "time": Math.max(start, time), "state": String(entry.state) });
        }
        return points.sort((a, b) => a.time - b.time);
    }

    /**
     * Splits the points into numeric runs, cut where the sensor had no value.
     *
     * Args :
     * points (var): the list given by parse().
     * end (real): the end of the period.
     *
     * Return :
     * A list of runs. Each one is a list of { time, value } that ends when its last value does (var)
     */
    function segments(points: var, end: real): var {
        const runs = [];
        let run = [];
        const close = time => {
            if (run.length > 0) runs.push(run.concat([{ "time": time, "value": run[run.length - 1].value }]));
            run = [];
        };
        for (const point of points) {
            const value = numberOf(point.state);
            if (isNaN(value)) close(point.time);
            else run.push({ "time": point.time, "value": value });
        }
        close(end);
        return runs;
    }

    /**
     * Reduces a run to what the screen can show, without losing its peaks.
     *
     * Args :
     * run (var): a run given by segments().
     * count (int): the number of intervals.
     *
     * Return :
     * The run, with at most the lowest, highest and last point of each interval, and its first point (var)
     */
    function downsample(run: var, count: int): var {
        if (run.length <= count * 3) return run;
        const first = run[0].time;
        const size = (run[run.length - 1].time - first) / count || 1;
        const kept = [run[0]];
        let index = 0;
        while (index < run.length) {
            const bucket = Math.floor((run[index].time - first) / size);
            let low = index;
            let high = index;
            let last = index;
            while (index < run.length && Math.floor((run[index].time - first) / size) === bucket) {
                if (run[index].value < run[low].value) low = index;
                if (run[index].value > run[high].value) high = index;
                last = index++;
            }
            const picked = [low, high, last].sort((a, b) => a - b);
            for (let i = 0; i < picked.length; i++)
                if (picked[i] !== 0 && (i === 0 || picked[i] !== picked[i - 1])) kept.push(run[picked[i]]);
        }
        return kept;
    }

    /**
     * Sums up the runs. The average counts how long each value lasted.
     *
     * Args :
     * runs (var): the list given by segments().
     *
     * Return :
     * { min, max, average }, or null without any value (var)
     */
    function stats(runs: var): var {
        if (runs.length === 0) return null;
        let min = Infinity;
        let max = -Infinity;
        let sum = 0;
        let duration = 0;
        for (const run of runs) {
            for (let i = 0; i < run.length; i++) {
                min = Math.min(min, run[i].value);
                max = Math.max(max, run[i].value);
                if (i === 0) continue;
                const span = run[i].time - run[i - 1].time;
                sum += run[i - 1].value * span;
                duration += span;
            }
        }
        return { "min": min, "max": max, "average": duration > 0 ? sum / duration : runs[0][0].value };
    }

    /**
     * Computes how much a meter grew in each clock hour. The first and last hours may be partial.
     *
     * Args :
     * points (var): the list given by parse().
     * start (real): the start of the period.
     * end (real): the end of the period.
     *
     * Return :
     * A list of { from, to, value }, empty when the meter gave no value (var)
     */
    function hourlyBars(points: var, start: real, end: real): var {
        const readings = points.map(point => ({ "time": point.time, "value": numberOf(point.state) })).filter(point => !isNaN(point.value));
        if (readings.length === 0) return [];
        const hour = 3600 * 1000;
        const first = new Date(start).setMinutes(0, 0, 0);
        const bars = [];
        for (let from = first; from < end; from += hour)
            bars.push({ "from": Math.max(start, from), "to": Math.min(end, from + hour), "value": 0 });
        let previous = readings[0].value;
        for (const reading of readings) {
            let growth = reading.value - previous;
            if (growth < 0) {
                // A small drop is noise, a big one means that the meter started again from zero
                if (reading.value > previous * 0.9) continue;
                growth = Math.max(0, reading.value);
            }
            previous = reading.value;
            const index = Math.min(bars.length - 1, Math.floor((reading.time - first) / hour));
            bars[index].value += growth;
        }
        return bars;
    }

    /**
     * Groups the states of a binary sensor into periods.
     *
     * Args :
     * points (var): the list given by parse().
     * end (real): the end of the period.
     *
     * Return :
     * A list of { from, to, state }, where neighbours always differ (var)
     */
    function periods(points: var, end: real): var {
        const list = [];
        for (const point of points) {
            const last = list[list.length - 1];
            if (last && last.state === point.state) continue;
            if (last) last.to = point.time;
            list.push({ "from": point.time, "to": end, "state": point.state });
        }
        return list;
    }

    /**
     * Finds the state at a given time.
     *
     * Args :
     * points (var): the list given by parse().
     * time (real): the time to look at.
     *
     * Return :
     * The state, or "" before the first point (string)
     */
    function valueAt(points: var, time: real): string {
        let low = 0;
        let high = points.length;
        // Binary search of the first point after that time
        while (low < high) {
            const middle = (low + high) >> 1;
            if (points[middle].time <= time) low = middle + 1;
            else high = middle;
        }
        return low > 0 ? points[low - 1].state : "";
    }

    /**
     * Makes a vertical axis with round numbers.
     *
     * Args :
     * low (real): the lowest value to show.
     * high (real): the highest value to show.
     *
     * Return :
     * { from, to, decimals, ticks } (var)
     */
    function scale(low: real, high: real): var {
        // A flat line still needs some height
        const pad = high > low ? 0 : (Math.abs(low) * 0.05 || 1);
        const raw = (high - low + 2 * pad) / 4;
        const power = Math.pow(10, Math.floor(Math.log10(raw)));
        const step = [1, 2, 5, 10].find(factor => factor * power >= raw * 0.999) * power;
        const first = Math.floor((low - pad) / step + 1e-6);
        const last = Math.ceil((high + pad) / step - 1e-6);
        const ticks = [];
        for (let i = first; i <= last; i++) ticks.push(i * step);
        return { "from": first * step, "to": last * step, "decimals": Math.max(0, -Math.floor(Math.log10(step) + 1e-6)), "ticks": ticks };
    }

    /**
     * Lists the times to label: midnight, 6, 12 and 18 o'clock.
     *
     * Args :
     * start (real): the start of the period.
     * end (real): the end of the period.
     *
     * Return :
     * A list of times (var)
     */
    function timeTicks(start: real, end: real): var {
        const ticks = [];
        for (let time = new Date(start).setMinutes(0, 0, 0); time <= end; time += 3600 * 1000)
            if (time >= start && new Date(time).getHours() % 6 === 0) ticks.push(time);
        return ticks;
    }
}
