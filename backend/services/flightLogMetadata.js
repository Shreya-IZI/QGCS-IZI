const crypto = require("node:crypto");
const fs = require("node:fs");

const HEAD_BYTES = 64 * 1024;
const TAIL_BYTES = 64 * 1024;
// The first GPS fix can come after a long parameter list and start-up on the ground
const BIN_HEAD_BYTES = 16 * 1024 * 1024;
const BIN_TAIL_BYTES = 1024 * 1024;
const MIN_TIMESTAMP_US = 1500000000000000n;
const MAX_TIMESTAMP_US = 2200000000000000n;
const MAX_DURATION_US = 43200000000n;
const CSV_HEADER_PREFIX = "Timestamp,Event,";

function invalidLog(message) {
    const error = new Error(message);
    error.statusCode = 400;
    return error;
}

// Each .tlog record is an 8-byte big-endian microsecond timestamp followed by a MAVLink frame.
function tlogTimestampAt(buffer, index) {
    const magic = buffer[index + 8];
    return magic === 0xfd || magic === 0xfe ? buffer.readBigUInt64BE(index) : null;
}

function readTlogTimes(head, tail) {
    let first = null;
    for (let i = 0; i + 9 <= head.length && first === null; i += 1) {
        const timestamp = tlogTimestampAt(head, i);
        if (timestamp !== null && timestamp > MIN_TIMESTAMP_US && timestamp < MAX_TIMESTAMP_US) {
            first = timestamp;
        }
    }
    if (first === null) {
        return {};
    }
    let last = first;
    for (let i = tail.length - 9; i >= 0; i -= 1) {
        const timestamp = tlogTimestampAt(tail, i);
        if (timestamp !== null && timestamp >= first && timestamp - first <= MAX_DURATION_US) {
            last = timestamp;
            break;
        }
    }
    return {
        recordedAt: new Date(Number(first / 1000n)),
        durationSeconds: Number(last - first) / 1e6,
    };
}

// Every record starts with these two bytes and a message type
const BIN_SYNC = [0xa3, 0x95];
const BIN_FMT_TYPE = 0x80;
const BIN_FMT_LENGTH = 89;
const BIN_FIELD_SIZES = {
    a: 64, b: 1, B: 1, h: 2, H: 2, i: 4, I: 4, f: 4, n: 4, N: 16, Z: 64, c: 2, C: 2, e: 4, E: 4, L: 4, d: 8, M: 1, q: 8, Q: 8, g: 2,
};
const GPS_EPOCH_MS = Date.UTC(1980, 0, 6);
const GPS_LEAP_SECONDS = 18;
const WEEK_MS = 7 * 24 * 60 * 60 * 1000;

function isBinRecord(buffer, index, type) {
    return buffer[index] === BIN_SYNC[0] && buffer[index + 1] === BIN_SYNC[1] && buffer[index + 2] === type;
}

// Reads a record that describes the layout of another record type.
function binFormatAt(buffer, index) {
    const text = (start, length) => buffer.toString("latin1", start, start + length).replace(/\0.*$/s, "");
    const labels = text(index + 25, 64).split(",");
    const fields = {};
    let offset = 3;
    [...text(index + 9, 16)].forEach((format, field) => {
        fields[labels[field]] = { offset, format };
        offset += BIN_FIELD_SIZES[format];
    });
    // An unknown field type would shift every later field, so such a record is only skipped over
    return {
        type: buffer[index + 3],
        length: buffer[index + 4],
        name: text(index + 5, 4),
        fields: offset === buffer[index + 4] ? fields : {},
    };
}

function findGpsFormat(head) {
    for (let i = 0; i + BIN_FMT_LENGTH <= head.length; i += 1) {
        if (isBinRecord(head, i, BIN_FMT_TYPE)) {
            const format = binFormatAt(head, i);
            if (format.name === "GPS") {
                return ["Status", "GMS", "GWk"].every((label) => format.fields[label]) ? format : null;
            }
        }
    }
    return null;
}

function binGpsTimeAt(buffer, index, gps) {
    const next = index + gps.length;
    // Checking that another record follows rules out matching bytes inside other data
    if (!isBinRecord(buffer, index, gps.type) || next + 2 > buffer.length
        || buffer[next] !== BIN_SYNC[0] || buffer[next + 1] !== BIN_SYNC[1]) {
        return null;
    }
    const week = buffer.readUInt16LE(index + gps.fields.GWk.offset);
    if (buffer[index + gps.fields.Status.offset] < 3 || week === 0) {
        return null;
    }
    return GPS_EPOCH_MS + week * WEEK_MS + buffer.readUInt32LE(index + gps.fields.GMS.offset) - GPS_LEAP_SECONDS * 1000;
}

// ArduPilot logs have no clock of their own, so the flight time comes from the GPS records.
function readBinTimes(head, tail) {
    const gps = findGpsFormat(head);
    let first = null;
    for (let i = 0; gps && i < head.length && first === null; i += 1) {
        first = binGpsTimeAt(head, i, gps);
    }
    let last = null;
    for (let i = tail.length - 1; first !== null && i >= 0 && last === null; i -= 1) {
        last = binGpsTimeAt(tail, i, gps);
    }
    if (first === null || last === null || last < first || last - first > Number(MAX_DURATION_US / 1000n)) {
        return {};
    }
    return { recordedAt: new Date(first), endedAt: new Date(last) };
}

function csvRowTime(row) {
    const time = new Date(row.split(",", 1)[0]);
    return Number.isNaN(time.getTime()) ? null : time;
}

function readCsvTimes(head, tail) {
    const headText = head.toString("utf8").replace(/^\uFEFF/, "");
    if (!headText.startsWith(CSV_HEADER_PREFIX)) {
        throw invalidLog("This CSV is not an IZI GCS telemetry log.");
    }
    const first = headText.split(/\r?\n/).slice(1).map(csvRowTime).find(Boolean);
    if (!first) {
        throw invalidLog("This telemetry CSV has no recorded rows.");
    }
    // The first tail line may be cut off, and is the header when the whole file fits in the tail
    const last = tail.toString("utf8").split(/\r?\n/).slice(1).map(csvRowTime).filter(Boolean).at(-1) || first;
    return { recordedAt: first, durationSeconds: Math.max(0, (last - first) / 1000) };
}

async function readFlightLogTimes(filePath, extension) {
    const isBin = extension === ".bin";
    if (!isBin && extension !== ".tlog" && extension !== ".csv") {
        return {};
    }
    const file = await fs.promises.open(filePath, "r");
    try {
        const { size } = await file.stat();
        const head = Buffer.alloc(Math.min(isBin ? BIN_HEAD_BYTES : HEAD_BYTES, size));
        await file.read(head, 0, head.length, 0);
        const tail = Buffer.alloc(Math.min(isBin ? BIN_TAIL_BYTES : TAIL_BYTES, size));
        await file.read(tail, 0, tail.length, size - tail.length);
        if (isBin) {
            return readBinTimes(head, tail);
        }
        return extension === ".tlog" ? readTlogTimes(head, tail) : readCsvTimes(head, tail);
    } finally {
        await file.close();
    }
}

async function hashFile(filePath) {
    const hash = crypto.createHash("sha256");
    for await (const chunk of fs.createReadStream(filePath)) {
        hash.update(chunk);
    }
    return hash.digest("hex");
}

module.exports = { BIN_FMT_LENGTH, BIN_FMT_TYPE, BIN_SYNC, binFormatAt, hashFile, isBinRecord, readFlightLogTimes };
