import React, { useCallback, useEffect, useRef, useState } from "react";
import { TILE_SIZE, latLngToWorld, worldToLatLng } from "../mapMath";

const MIN_ZOOM = 2;
const MAX_ZOOM = 18;
const PADDING = 40;

function fitPath(points, width, height) {
    const lats = points.map((point) => point[1]);
    const lngs = points.map((point) => point[2]);
    const [south, north, west, east] = [Math.min(...lats), Math.max(...lats), Math.min(...lngs), Math.max(...lngs)];
    let zoom = MAX_ZOOM;
    for (; zoom > MIN_ZOOM; zoom -= 1) {
        const topLeft = latLngToWorld(north, west, zoom);
        const bottomRight = latLngToWorld(south, east, zoom);
        if (bottomRight.x - topLeft.x <= width - 2 * PADDING && bottomRight.y - topLeft.y <= height - 2 * PADDING) break;
    }
    return { lat: (south + north) / 2, lng: (west + east) / 2, zoom };
}

// Shows the whole flight path, with the part already flown highlighted.
export default function ReplayMap({ points, index, position }) {
    const canvasRef = useRef(null);
    const tiles = useRef(new Map());
    const drag = useRef(null);
    const [view, setView] = useState(null);
    const [, setRevision] = useState(0);
    const redraw = useCallback(() => setRevision((value) => value + 1), []);

    useEffect(() => {
        const canvas = canvasRef.current;
        setView(fitPath(points, canvas.clientWidth, canvas.clientHeight));
        const handleWheel = (event) => {
            event.preventDefault();
            setView((old) => old && { ...old, zoom: Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, old.zoom + (event.deltaY < 0 ? 1 : -1))) });
        };
        canvas.addEventListener("wheel", handleWheel, { passive: false });
        const observer = new ResizeObserver(redraw);
        observer.observe(canvas);
        return () => {
            canvas.removeEventListener("wheel", handleWheel);
            observer.disconnect();
        };
    }, [points, redraw]);

    useEffect(() => {
        const canvas = canvasRef.current;
        const { clientWidth: width, clientHeight: height } = canvas;
        if (!view || width === 0) return;
        const ratio = window.devicePixelRatio || 1;
        canvas.width = Math.round(width * ratio);
        canvas.height = Math.round(height * ratio);
        const ctx = canvas.getContext("2d");
        ctx.scale(ratio, ratio);
        ctx.fillStyle = "#06090f";
        ctx.fillRect(0, 0, width, height);

        const center = latLngToWorld(view.lat, view.lng, view.zoom);
        const left = center.x - width / 2;
        const top = center.y - height / 2;
        const tileCount = 2 ** view.zoom;
        for (const layer of ["satellite", "labels"]) {
            for (let tx = Math.floor(left / TILE_SIZE); tx <= Math.floor((left + width) / TILE_SIZE); tx += 1) {
                for (let ty = Math.max(0, Math.floor(top / TILE_SIZE)); ty <= Math.min(tileCount - 1, Math.floor((top + height) / TILE_SIZE)); ty += 1) {
                    const url = `/admin/tiles/${layer}/${view.zoom}/${((tx % tileCount) + tileCount) % tileCount}/${ty}.png`;
                    let image = tiles.current.get(url);
                    if (!image) {
                        image = new Image();
                        image.onload = redraw;
                        image.src = url;
                        tiles.current.set(url, image);
                    }
                    if (image.complete && image.naturalWidth > 0) {
                        ctx.drawImage(image, Math.round(tx * TILE_SIZE - left), Math.round(ty * TILE_SIZE - top), TILE_SIZE, TILE_SIZE);
                    }
                }
            }
        }

        const toScreen = (lat, lng) => {
            const point = latLngToWorld(lat, lng, view.zoom);
            return [point.x - left, point.y - top];
        };
        const path = points.map((point) => toScreen(point[1], point[2]));
        const here = toScreen(position.lat, position.lng);
        const drawLine = (line, color, lineWidth) => {
            ctx.beginPath();
            line.forEach(([x, y]) => ctx.lineTo(x, y));
            ctx.strokeStyle = color;
            ctx.lineWidth = lineWidth;
            ctx.stroke();
        };
        const drawDot = ([x, y], radius, color) => {
            ctx.beginPath();
            ctx.arc(x, y, radius, 0, Math.PI * 2);
            ctx.fillStyle = color;
            ctx.fill();
            ctx.strokeStyle = "#ffffff";
            ctx.lineWidth = 2;
            ctx.stroke();
        };
        const drawLabel = (text, [x, y]) => {
            ctx.font = "600 12px Inter, system-ui, sans-serif";
            ctx.lineWidth = 3;
            ctx.strokeStyle = "#06090f";
            ctx.strokeText(text, x + 9, y - 9);
            ctx.fillStyle = "#ffffff";
            ctx.fillText(text, x + 9, y - 9);
        };
        ctx.lineJoin = "round";
        ctx.lineCap = "round";
        drawLine(path, "rgba(6, 9, 15, 0.75)", 6);
        drawLine(path, "rgba(255, 255, 255, 0.75)", 2.5);
        drawLine([...path.slice(0, index + 1), here], "#3b9cff", 4);
        const end = path[path.length - 1];
        const isClosed = Math.hypot(end[0] - path[0][0], end[1] - path[0][1]) < 45;
        drawDot(path[0], 5, "#06090f");
        drawLabel(isClosed ? "Start / End" : "Start", path[0]);
        if (!isClosed) {
            drawDot(end, 5, "#06090f");
            drawLabel("End", end);
        }
        drawDot(here, 8, "#3b9cff");
    });

    function handlePointerMove(event) {
        if (!drag.current) return;
        const { x, y, start } = drag.current;
        const world = latLngToWorld(start.lat, start.lng, start.zoom);
        setView({ ...worldToLatLng(world.x - (event.clientX - x), world.y - (event.clientY - y), start.zoom), zoom: start.zoom });
    }

    return (
        <div className="replay-map">
            <canvas
                ref={canvasRef}
                role="img"
                aria-label="Map of the flight path"
                onPointerDown={(event) => {
                    if (!view) return;
                    event.currentTarget.setPointerCapture(event.pointerId);
                    drag.current = { x: event.clientX, y: event.clientY, start: view };
                }}
                onPointerMove={handlePointerMove}
                onPointerUp={() => { drag.current = null; }}
                onPointerCancel={() => { drag.current = null; }}
            />
            <button
                className="button button-secondary button-sm"
                type="button"
                onClick={() => setView(fitPath(points, canvasRef.current.clientWidth, canvasRef.current.clientHeight))}
            >
                Show whole flight
            </button>
        </div>
    );
}
