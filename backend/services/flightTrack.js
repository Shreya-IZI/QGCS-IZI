const { BIN_SYNC, BIN_FMT_LENGTH, BIN_FMT_TYPE, binFormatAt, isBinRecord } = require("./flightLogMetadata");

const SAMPLE_INTERVAL_MS = 500;
const MAX_POINTS = 1500;
const EARTH_RADIUS_M = 6371000;
const DISARM_CONFIRM_MS = 3000;
const MIN_TIME_MS = Date.UTC(2017, 6, 1);
const MAX_TIME_MS = Date.UTC(2039, 0, 1);

function distanceM(a, b) {
    const rad = Math.PI / 180;
    const dLat = (b.lat - a.lat) * rad;
    const dLng = (b.lng - a.lng) * rad;
    const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * rad) * Math.cos(b.lat * rad) * Math.sin(dLng / 2) ** 2;
    return 2 * EARTH_RADIUS_M * Math.asin(Math.min(1, Math.sqrt(h)));
}

const round = (value, digits) => (Number.isFinite(value) ? Number(value.toFixed(digits)) : null);

// Collects one flight for each time the drone was armed.
function createRecorder() {
    const flights = [];
    let flight = null;
    let battery = null;

    function setArmed(armed, ms) {
        if (armed && !flight) {
            flight = {
                startMs: ms, endMs: ms, distance: 0, maxAltitude: null, maxSpeed: null, batteryStart: null, batteryEnd: null, points: [],
            };
        } else if (!armed && flight) {
            flight.endMs = ms;
            const lastSecond = (ms - flight.startMs) / 1000;
            flight.points = flight.points.filter((point) => point[0] <= lastSecond);
            // A drone without a battery monitor reports 0% for the whole flight
            if (!flight.points.some((point) => point[5] > 0)) {
                flight.batteryStart = null;
                flight.batteryEnd = null;
                flight.points.forEach((point) => { point[5] = null; });
            }
            if (flight.points.length > 1) {
                flights.push(flight);
            }
            flight = null;
        }
    }

    function setBattery(percent) {
        if (percent >= 0 && percent <= 100) {
            battery = percent;
        }
    }

    function addPosition(ms, lat, lng, altitude, speed) {
        const isValid = Math.abs(lat) <= 90 && Math.abs(lng) <= 180 && (lat !== 0 || lng !== 0);
        if (!flight || !isValid || ms < flight.startMs) {
            return;
        }
        flight.endMs = Math.max(flight.endMs, ms);
        flight.batteryStart ??= battery;
        flight.batteryEnd = battery;
        if (Number.isFinite(altitude)) {
            flight.maxAltitude = Math.max(flight.maxAltitude ?? altitude, altitude);
        }
        if (Number.isFinite(speed)) {
            flight.maxSpeed = Math.max(flight.maxSpeed ?? speed, speed);
        }
        // Counting only real movement keeps GPS noise while hovering out of the distance
        const here = { lat, lng };
        flight.anchor ??= here;
        const moved = distanceM(flight.anchor, here);
        if (moved >= 1) {
            flight.distance += moved;
            flight.anchor = here;
        }
        if (flight.lastSampleMs === undefined || ms - flight.lastSampleMs >= SAMPLE_INTERVAL_MS) {
            flight.lastSampleMs = ms;
            flight.points.push([
                round((ms - flight.startMs) / 1000, 1), round(lat, 7), round(lng, 7), round(altitude, 1), round(speed, 1), battery,
            ]);
        }
    }

    function finish() {
        if (flight) {
            setArmed(false, flight.endMs);
        }
        const step = Math.ceil(flights.reduce((sum, item) => sum + item.points.length, 0) / MAX_POINTS);
        return flights.map((item) => ({
            startedAt: new Date(item.startMs).toISOString(),
            durationSeconds: round((item.endMs - item.startMs) / 1000, 1),
            distanceM: Math.round(item.distance),
            maxAltitudeM: round(item.maxAltitude, 1),
            maxSpeedMps: round(item.maxSpeed, 1),
            batteryStart: item.batteryStart,
            batteryEnd: item.batteryEnd,
            // Each point is [seconds, latitude, longitude, height above home, speed, battery]
            points: item.points.filter((point, index) => index % step === 0 || index === item.points.length - 1),
        }));
    }

    return { setArmed, setBattery, addPosition, finish };
}

// Feeds a stream to `parse(buffer, isLast)`, which returns how many bytes it has used.
async function parseChunks(stream, parse) {
    let rest = Buffer.alloc(0);
    for await (const chunk of stream) {
        const buffer = rest.length > 0 ? Buffer.concat([rest, chunk]) : chunk;
        rest = buffer.subarray(parse(buffer, false));
    }
    parse(rest, true);
}

async function readTlog(stream, recorder) {
    let droneId = null;
    let disarmedMs = null;
    const payload = Buffer.alloc(255);

    function handleMessage(ms, systemId, componentId, messageId) {
        if (componentId !== 1 || (droneId !== null && systemId !== droneId)) {
            return;
        }
        if (messageId === 0 && payload[5] !== 8) {
            // Autopilot type 8 means the sender is not a flight controller
            droneId = systemId;
            if ((payload[6] & 0x80) !== 0) {
                disarmedMs = null;
                recorder.setArmed(true, ms);
                return;
            }
            // A second, disarmed flight controller with the same ID must not end the flight
            disarmedMs ??= ms;
            if (ms - disarmedMs >= DISARM_CONFIRM_MS) {
                recorder.setArmed(false, disarmedMs);
            }
        } else if (messageId === 1) {
            recorder.setBattery(payload.readInt8(30));
        } else if (messageId === 33) {
            const speed = Math.hypot(payload.readInt16LE(20), payload.readInt16LE(22)) / 100;
            recorder.addPosition(ms, payload.readInt32LE(4) / 1e7, payload.readInt32LE(8) / 1e7, payload.readInt32LE(16) / 1000, speed);
        }
    }

    function recordLength(buffer, index) {
        const isV2 = buffer[index + 8] === 0xfd;
        if (!isV2 && buffer[index + 8] !== 0xfe) {
            return 0;
        }
        return 8 + buffer[index + 9] + (isV2 ? 12 + ((buffer[index + 10] & 1) ? 13 : 0) : 8);
    }

    await parseChunks(stream, (buffer, isLast) => {
        let i = 0;
        while (i + 20 <= buffer.length) {
            const length = recordLength(buffer, i);
            const next = i + length;
            // A following record confirms that this one was found at the right place
            if (length > 0 && next + 9 > buffer.length && !(isLast && next <= buffer.length)) {
                break;
            }
            const ms = Number(buffer.readBigUInt64BE(i) / 1000n);
            const isRecord = length > 0 && ms > MIN_TIME_MS && ms < MAX_TIME_MS
                && (next + 9 > buffer.length || recordLength(buffer, next) > 0);
            if (!isRecord) {
                i += 1;
                continue;
            }
            const isV2 = buffer[i + 8] === 0xfd;
            const start = i + (isV2 ? 18 : 14);
            payload.fill(0);
            buffer.copy(payload, 0, start, start + buffer[i + 9]);
            if (isV2) {
                handleMessage(ms, buffer[i + 13], buffer[i + 14], buffer.readUIntLE(i + 15, 3));
            } else {
                handleMessage(ms, buffer[i + 11], buffer[i + 12], buffer[i + 13]);
            }
            i = next;
        }
        return i;
    });
}

async function readCsv(stream, recorder) {
    let columns = null;

    function handleLine(line) {
        const cells = line.split(",");
        if (!columns) {
            columns = new Map(cells.map((name, index) => [name.replace(/^\uFEFF/, ""), index]));
            return;
        }
        const number = (name) => Number.parseFloat(cells[columns.get(name)]);
        const ms = Date.parse(cells[0]);
        if (cells[1] === "TELEMETRY" && Number.isFinite(ms)) {
            recorder.setBattery(number("BatteryPercent"));
            recorder.setArmed(number("Armed") === 1, ms);
            recorder.addPosition(ms, number("Latitude_deg"), number("Longitude_deg"), number("AltRel_m"), number("GroundSpeed_mps"));
        }
    }

    // The last line has no line break when the app was closed while writing it
    await parseChunks(stream, (buffer, isLast) => {
        const end = isLast ? buffer.length : buffer.lastIndexOf(0x0a) + 1;
        buffer.toString("utf8", 0, end).split(/\r?\n/).filter(Boolean).forEach(handleLine);
        return end;
    });
}

const BIN_READERS = {
    B: (buffer, index) => buffer[index],
    L: (buffer, index) => buffer.readInt32LE(index) / 1e7,
    Q: (buffer, index) => Number(buffer.readBigUInt64LE(index)),
    e: (buffer, index) => buffer.readInt32LE(index) / 100,
    f: (buffer, index) => buffer.readFloatLE(index),
};

// ArduPilot times count from power-up, so `startedMs` (the time of the first GPS record) anchors them.
async function readBin(stream, recorder, startedMs) {
    const formats = new Map();
    let speed = NaN;
    let firstGpsUs = null;
    const pending = [];

    function handleRecord(buffer, index, format) {
        const read = (label) => {
            const field = format.fields[label];
            return field && BIN_READERS[field.format] ? BIN_READERS[field.format](buffer, index + field.offset) : NaN;
        };
        if ((read("I") || read("Inst") || read("Instance")) > 0) {
            return null;
        }
        const timeUs = read("TimeUS");
        switch (format.name) {
        case "GPS":
            speed = read("Spd");
            if (firstGpsUs === null && read("Status") >= 3) {
                firstGpsUs = timeUs;
            }
            return null;
        case "BAT": {
            const percent = read("RemPct");
            return () => recorder.setBattery(percent);
        }
        case "ARM": {
            const armed = read("ArmState") === 1;
            return (toMs) => recorder.setArmed(armed, toMs(timeUs));
        }
        case "POS": {
            const [lat, lng, altitude, current] = [read("Lat"), read("Lng"), read("RelHomeAlt"), speed];
            return (toMs) => recorder.addPosition(toMs(timeUs), lat, lng, altitude, current);
        }
        default:
            return null;
        }
    }

    const toMs = (timeUs) => startedMs + (timeUs - firstGpsUs) / 1000;
    await parseChunks(stream, (buffer, isLast) => {
        let i = 0;
        while (i + 3 <= buffer.length) {
            const type = buffer[i + 2];
            const isFormat = type === BIN_FMT_TYPE;
            const length = isFormat ? BIN_FMT_LENGTH : formats.get(type)?.length;
            if (!isBinRecord(buffer, i, type) || !length) {
                i += 1;
                continue;
            }
            const next = i + length;
            if (next + 2 > buffer.length && !(isLast && next <= buffer.length)) {
                break;
            }
            if (next + 2 <= buffer.length && (buffer[next] !== BIN_SYNC[0] || buffer[next + 1] !== BIN_SYNC[1])) {
                i += 1;
                continue;
            }
            if (isFormat) {
                const format = binFormatAt(buffer, i);
                formats.set(format.type, format);
            } else {
                const event = handleRecord(buffer, i, formats.get(type));
                if (event) {
                    pending.push(event);
                }
            }
            if (firstGpsUs !== null && pending.length > 0) {
                pending.splice(0).forEach((event) => event(toMs));
            }
            i = next;
        }
        return i;
    });
}

// Resolves to the flights in a log, or to null when the file format cannot be replayed.
async function readFlights({ stream, fileFormat, recordedAt, endedAt }) {
    const recorder = createRecorder();
    if (fileFormat === ".tlog") {
        await readTlog(stream, recorder);
    } else if (fileFormat === ".csv") {
        await readCsv(stream, recorder);
    } else if (fileFormat === ".bin" && endedAt) {
        await readBin(stream, recorder, recordedAt.getTime());
    } else {
        stream.destroy();
        return null;
    }
    return recorder.finish();
}

module.exports = { readFlights };
