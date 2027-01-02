#!/usr/bin/env python3
"""Shows and saves the UDP telemetry sent by IZIGCS.

Copy this one file to the receiving computer. It needs Python 3.8 or newer and nothing else.

    python3 udp_telemetry_receiver.py                  listen on port 14445 and save to a CSV file
    python3 udp_telemetry_receiver.py --port 15000     listen on another port
    python3 udp_telemetry_receiver.py --no-save        only show

In IZIGCS set this computer's IP address and the same port under Settings, UDP Telemetry Broadcast.
Allow the port for incoming UDP in this computer's firewall. Stop with Ctrl+C.
"""

import argparse
import csv
import datetime
import json
import os
import socket
import sys
import time

FIELDS = [
    ("GPS", "gps", [("Latitude", "latitude_deg", "deg"), ("Longitude", "longitude_deg", "deg"),
                    ("Altitude", "alt_amsl_m", "m"), ("Height", "alt_rel_m", "m"),
                    ("Satellites", "satellites", ""), ("HDOP", "hdop", ""), ("VDOP", "vdop", "")]),
    ("Autopilot", "autopilot", [("Pitch", "pitch_deg", "deg"), ("Roll", "roll_deg", "deg"), ("Yaw", "yaw_deg", "deg")]),
    ("Gimbal", "gimbal", [("Pitch", "pitch_deg", "deg"), ("Roll", "roll_deg", "deg"), ("Yaw", "yaw_deg", "deg")]),
    ("LRF", "lrf", [("Distance", "distance_m", "m")]),
    ("Barometer", "barometer", [("Height", "altitude_m", "m"), ("Pressure height", "pressure_altitude_m", "m"),
                                ("Pressure", "pressure_hpa", "hPa")]),
    ("Magnetometer", "magnetometer", [("MagX", "mag_x_mg", "mG"), ("MagY", "mag_y_mg", "mG"), ("MagZ", "mag_z_mg", "mG")]),
]


class Counter:
    """Counts packets that never arrived, from the gaps in their numbers."""

    def __init__(self):
        self.received = 0
        self.lost = 0
        self._next = None

    def add(self, number):
        self.received += 1
        if not isinstance(number, int):
            return
        if self._next is None or number == 0 or number < self._next - 100:
            pass  # first packet, or the sender was restarted
        elif number < self._next:
            self.lost = max(0, self.lost - 1)  # late, so it was not lost after all
            return
        else:
            self.lost += number - self._next
        self._next = number + 1


def group(packet, key):
    value = packet.get(key)
    return value if isinstance(value, dict) else {}


def show_value(value):
    if value is None:
        return "--"
    if isinstance(value, float):
        return f"{value:.7f}" if abs(value) < 1000 and value != round(value, 4) else f"{value:g}"
    return str(value)


def screen(packet, counter, sender, rate):
    header = group(packet, "header")
    autopilot = group(packet, "autopilot")
    lines = [f"From {sender}   {rate:.1f} packets/s   received {counter.received}   lost {counter.lost}",
             f"Sent {header.get('timestamp_utc', '--')}   mode {show_value(autopilot.get('flight_mode'))}"
             f"   armed {show_value(autopilot.get('armed'))}", ""]
    for title, key, fields in FIELDS:
        values = group(packet, key)
        status = str(values.get("status", "?"))
        age = values.get("age_ms")
        note = f"{status}, {age / 1000:.1f} s old" if status == "old" and isinstance(age, (int, float)) else status
        lines.append(f"{title:<13} [{note}]")
        lines += [f"    {name:<16} {show_value(values.get(field)):>16} {unit}" for name, field, unit in fields]
    return "\n".join(lines)


def row(packet, received_at):
    header = group(packet, "header")
    result = [received_at, header.get("timestamp_utc"), header.get("sequence_number"), header.get("system_id")]
    for _, key, fields in FIELDS:
        values = group(packet, key)
        result += [values.get("status"), values.get("age_ms")] + [values.get(field) for _, field, _ in fields]
    return ["" if value is None else value for value in result]


def columns():
    result = ["received_utc", "sent_utc", "sequence_number", "system_id"]
    for _, key, fields in FIELDS:
        result += [f"{key}_status", f"{key}_age_ms"] + [f"{key}_{field}" for _, field, _ in fields]
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--port", type=int, default=14445)
    parser.add_argument("--bind", default="0.0.0.0", help="address of this computer to listen on (default: all)")
    parser.add_argument("--file", help="CSV file to write (default: a new one in this folder)")
    parser.add_argument("--no-save", action="store_true", help="only show, do not save")
    parser.add_argument("--seconds", type=float, help="stop by itself after this time")
    options = parser.parse_args()

    receiver = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        receiver.bind((options.bind, options.port))
    except (OSError, OverflowError) as error:
        sys.exit(f"Cannot listen on {options.bind}:{options.port}: {error}")
    receiver.settimeout(0.5)

    file = writer = None
    if not options.no_save:
        stamp = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
        path = options.file or f"telemetry_{stamp}.csv"
        try:
            file = open(path, "x", newline="", encoding="utf-8")
        except OSError as error:
            sys.exit(f"Cannot create {path}: {error}")
        writer = csv.writer(file)
        writer.writerow(columns())
        print(f"Saving to {os.path.abspath(path)}")
    print(f"Waiting for data on UDP port {options.port}. Stop with Ctrl+C.")

    if os.name == "nt":
        os.system("")  # turns on cursor control in the Windows console
    live = sys.stdout.isatty()
    counter = Counter()
    unreadable = 0
    times = []
    last_shown = 0.0
    last_packet = None
    started = time.monotonic()
    try:
        while options.seconds is None or time.monotonic() - started < options.seconds:
            now = time.monotonic()
            try:
                data, sender = receiver.recvfrom(65535)
            except socket.timeout:
                if live and last_packet is not None and now - last_packet > 2:
                    print(f"\rNo data for {now - last_packet:.0f} s   ", end="", flush=True)
                continue
            try:
                packet = json.loads(data)
                if not isinstance(packet, dict) or "header" not in packet:
                    raise ValueError
            except ValueError:
                unreadable += 1
                continue
            now = time.monotonic()
            last_packet = now
            counter.add(group(packet, "header").get("sequence_number"))
            times = [t for t in times if now - t < 5] + [now]
            if writer:
                writer.writerow(row(packet, datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="milliseconds")))
            if live and now - last_shown > 0.2:
                last_shown = now
                rate = (len(times) - 1) / (times[-1] - times[0]) if len(times) > 1 else 0.0
                print("\033[2J\033[H" + screen(packet, counter, sender[0], rate), flush=True)
                if file:
                    file.flush()
    except KeyboardInterrupt:
        pass
    finally:
        if file:
            file.close()
        receiver.close()
    print(f"\nReceived {counter.received} packets, {counter.lost} lost, {unreadable} unreadable.")


if __name__ == "__main__":
    main()
