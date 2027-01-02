import React, { useEffect, useRef, useState } from "react";
import { formatDateTime, formatDuration } from "../api";
import ReplayMap from "./ReplayMap";

const [TIME, LAT, LNG, HEIGHT, SPEED, BATTERY] = [0, 1, 2, 3, 4, 5];
const PLAYBACK_SPEEDS = [1, 5, 10, 30];
const CHART = { width: 600, height: 150, left: 44, right: 12, top: 12, bottom: 24 };

const formatValue = (value, unit, digits = 0) => (Number.isFinite(value) ? `${value.toFixed(digits)}${unit}` : "—");
const formatClock = (seconds) => `${Math.floor(seconds / 60)}:${String(Math.floor(seconds % 60)).padStart(2, "0")}`;
const formatDistance = (meters) => (meters >= 1000 ? `${(meters / 1000).toFixed(2)} km` : `${meters} m`);

function lastIndexAt(points, seconds) {
    let low = 0;
    let high = points.length - 1;
    while (low < high) {
        const middle = Math.ceil((low + high) / 2);
        if (points[middle][TIME] <= seconds) low = middle;
        else high = middle - 1;
    }
    return low;
}

function positionAt(points, index, seconds) {
    const from = points[index];
    const to = points[index + 1] || from;
    const span = to[TIME] - from[TIME];
    const part = span > 0 ? Math.max(0, Math.min(1, (seconds - from[TIME]) / span)) : 0;
    return { lat: from[LAT] + (to[LAT] - from[LAT]) * part, lng: from[LNG] + (to[LNG] - from[LNG]) * part };
}

function niceStep(range) {
    const magnitude = 10 ** Math.floor(Math.log10(range / 3));
    return magnitude * ([1, 2, 5, 10].find((factor) => factor * magnitude >= range / 3));
}

function TimeChart({ title, points, field, unit, min, max, duration, seconds, onSeek }) {
    const [hoverSeconds, setHoverSeconds] = useState(null);
    const known = points.filter((point) => Number.isFinite(point[field]));
    const plotWidth = CHART.width - CHART.left - CHART.right;
    const plotHeight = CHART.height - CHART.top - CHART.bottom;
    const x = (time) => CHART.left + (time / duration) * plotWidth;
    const y = (value) => CHART.top + (1 - (value - min) / (max - min)) * plotHeight;
    const step = niceStep(max - min);
    const ticks = [];
    for (let tick = Math.ceil(min / step) * step; tick <= max; tick += step) ticks.push(tick);

    function secondsAt(event) {
        const box = event.currentTarget.getBoundingClientRect();
        const chartX = ((event.clientX - box.left) / box.width) * CHART.width;
        return Math.max(0, Math.min(duration, ((chartX - CHART.left) / plotWidth) * duration));
    }

    const hovered = hoverSeconds === null || known.length === 0 ? null : known[lastIndexAt(known, hoverSeconds)];
    return (
        <section className="card replay-chart">
            <h2>{title}</h2>
            {known.length === 0 ? <p className="muted">Not reported in this log.</p> : (
                <div className="replay-plot">
                    <svg
                        viewBox={`0 0 ${CHART.width} ${CHART.height}`}
                        role="img"
                        aria-label={`${title} during the flight`}
                        onPointerMove={(event) => setHoverSeconds(secondsAt(event))}
                        onPointerLeave={() => setHoverSeconds(null)}
                        onClick={(event) => onSeek(secondsAt(event))}
                    >
                        {ticks.map((tick) => (
                            <g key={tick}>
                                <line className="replay-grid" x1={CHART.left} x2={CHART.width - CHART.right} y1={y(tick)} y2={y(tick)} />
                                <text x={CHART.left - 6} y={y(tick) + 4} textAnchor="end">{Number(tick.toFixed(2))}</text>
                            </g>
                        ))}
                        {[0, duration / 2, duration].map((time, index) => (
                            <text key={time} x={x(time)} y={CHART.height - 6} textAnchor={["start", "middle", "end"][index]}>{formatClock(time)}</text>
                        ))}
                        <path className="replay-line" d={known.map((point, index) => `${index ? "L" : "M"}${x(point[TIME]).toFixed(1)} ${y(point[field]).toFixed(1)}`).join("")} />
                        <line className="replay-playhead" x1={x(seconds)} x2={x(seconds)} y1={CHART.top} y2={CHART.height - CHART.bottom} />
                        {hovered && <circle className="replay-dot" cx={x(hovered[TIME])} cy={y(hovered[field])} r="4.5" />}
                    </svg>
                    {hovered && (
                        <span className="replay-tooltip" style={{ left: `${Math.max(12, Math.min(88, (x(hovered[TIME]) / CHART.width) * 100))}%` }}>
                            {`${formatClock(hovered[TIME])} • ${hovered[field]}${unit}`}
                        </span>
                    )}
                </div>
            )}
        </section>
    );
}

export default function FlightReplay({ log, flights, onClose }) {
    const [flightIndex, setFlightIndex] = useState(0);
    const [seconds, setSeconds] = useState(0);
    const [playing, setPlaying] = useState(false);
    const [speed, setSpeed] = useState(10);
    const lastFrame = useRef(0);

    const flight = flights[flightIndex];
    const { points } = flight;
    const duration = Math.max(flight.durationSeconds, points[points.length - 1][TIME], 1);
    const index = lastIndexAt(points, seconds);
    const current = points[index];
    const heights = points.map((point) => point[HEIGHT]).filter(Number.isFinite);

    useEffect(() => {
        if (!playing) return undefined;
        lastFrame.current = performance.now();
        let frame = requestAnimationFrame(function advance(now) {
            const elapsed = Math.max(0, now - lastFrame.current) / 1000;
            lastFrame.current = now;
            setSeconds((value) => Math.min(duration, value + elapsed * speed));
            frame = requestAnimationFrame(advance);
        });
        return () => cancelAnimationFrame(frame);
    }, [playing, speed, duration]);

    useEffect(() => {
        if (seconds >= duration) setPlaying(false);
    }, [seconds, duration]);

    function togglePlaying() {
        if (!playing && seconds >= duration) setSeconds(0);
        setPlaying(!playing);
    }

    const hasBattery = Number.isFinite(flight.batteryStart) && Number.isFinite(flight.batteryEnd);
    const summary = [
        ["Duration", formatDuration(flight.durationSeconds)],
        ["Distance", formatDistance(flight.distanceM)],
        ["Maximum height", formatValue(flight.maxAltitudeM, " m", 1)],
        ["Maximum speed", formatValue(flight.maxSpeedMps, " m/s", 1)],
        ["Battery used", hasBattery ? `${Math.max(0, flight.batteryStart - flight.batteryEnd)}%` : "Not reported"],
    ];
    const chart = { points, duration, seconds, onSeek: setSeconds };

    return (
        <div>
            <div className="page-heading">
                <div>
                    <h1>Flight Replay</h1>
                    <p className="muted">{`${log.originalName} • ${formatDateTime(flight.startedAt)}`}</p>
                </div>
                <div className="heading-actions">
                    {flights.length > 1 && (
                        <label className="select-wrap">
                            <select
                                aria-label="Flight in this log"
                                value={flightIndex}
                                onChange={(e) => { setFlightIndex(Number(e.target.value)); setSeconds(0); setPlaying(false); }}
                            >
                                {flights.map((item, number) => (
                                    <option key={item.startedAt} value={number}>{`Flight ${number + 1} of ${flights.length} • ${formatDateTime(item.startedAt)}`}</option>
                                ))}
                            </select>
                        </label>
                    )}
                    <button className="button button-secondary" type="button" onClick={onClose}>Back to Flight Logs</button>
                </div>
            </div>

            <div className="replay-summary" aria-label="Flight summary">
                {summary.map(([label, value]) => (
                    <article key={label} className="card"><span>{label}</span><strong>{value}</strong></article>
                ))}
            </div>

            <section className="card replay-player">
                <ReplayMap key={flightIndex} points={points} index={index} position={positionAt(points, index, seconds)} />
                <div className="replay-controls">
                    <button className="button button-primary" type="button" onClick={togglePlaying}>{playing ? "Pause" : "Play"}</button>
                    <input
                        type="range"
                        aria-label="Flight time"
                        aria-valuetext={formatClock(seconds)}
                        min={0}
                        max={duration}
                        step={0.1}
                        value={seconds}
                        onChange={(e) => setSeconds(Number(e.target.value))}
                    />
                    <label className="select-wrap">
                        <select aria-label="Playback speed" value={speed} onChange={(e) => setSpeed(Number(e.target.value))}>
                            {PLAYBACK_SPEEDS.map((value) => <option key={value} value={value}>{`${value}×`}</option>)}
                        </select>
                    </label>
                </div>
                <p className="replay-readout">
                    <span>{`${formatClock(seconds)} / ${formatClock(duration)}`}</span>
                    <span>{`Height ${formatValue(current[HEIGHT], " m", 1)}`}</span>
                    <span>{`Speed ${formatValue(current[SPEED], " m/s", 1)}`}</span>
                    <span>{`Battery ${formatValue(current[BATTERY], "%")}`}</span>
                    <span>{`${current[LAT].toFixed(6)}, ${current[LNG].toFixed(6)}`}</span>
                </p>
            </section>

            <div className="replay-charts">
                <TimeChart title="Height above home (m)" field={HEIGHT} unit=" m" min={Math.min(0, ...heights)} max={Math.max(5, ...heights) * 1.1} {...chart} />
                <TimeChart title="Battery (%)" field={BATTERY} unit="%" min={0} max={100} {...chart} />
            </div>
        </div>
    );
}
