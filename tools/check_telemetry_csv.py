#!/usr/bin/env python3
"""Shows which required parameters a telemetry CSV file of IZIGCS really contains.

    python3 check_telemetry_csv.py                     check the newest log on this computer
    python3 check_telemetry_csv.py flight.csv          check this file
    python3 check_telemetry_csv.py flight.csv > report.txt

Only reads the file. Needs Python 3.8 or newer and nothing else. A value counts as real when it is a number and the drone
or gimbal had reported within the last 3 seconds. Files from older versions have no gimbal age: there, gimbal values count
only while the drone was reporting, and a gimbal that went silent alone cannot be seen. The exit code is 0 if every parameter has real values, otherwise 1.
"""

import argparse
import csv
import glob
import math
import os
import sys

LIVE_MS = 3000
FULL_SHARE = 95.0

# group, parameter, columns, who reports it
REQUIRED = [
    ("GPS", "Latitude", "Latitude_deg", "drone"),
    ("GPS", "Longitude", "Longitude_deg", "drone"),
    ("GPS", "Altitude above sea level", "AltAMSL_m", "drone"),
    ("GPS", "Satellites", "Satellites", "drone"),
    ("GPS", "HDOP", "HDOP", "drone"),
    ("GPS", "VDOP", "VDOP", "drone"),
    ("Autopilot", "Pitch", "Pitch_deg", "drone"),
    ("Autopilot", "Roll", "Roll_deg", "drone"),
    ("Autopilot", "Yaw", "Yaw_deg", "drone"),
    ("Gimbal", "Pitch", "GimbalPitch_deg", "gimbal"),
    ("Gimbal", "Roll", "GimbalRoll_deg", "gimbal"),
    ("Gimbal", "Yaw", "GimbalYaw_deg", "gimbal"),
    ("LRF", "Distance", "LRF_Distance_m", "laser"),
    ("Barometer", "Height above home", "AltRel_m", "drone"),
    ("Barometer", "Height from pressure", "PressureAlt_m", "drone"),
    ("Barometer", "Pressure", "BaroPressure_hPa", "drone"),
    ("Magnetometer", "MagX", "MagX_mG", "drone"),
    ("Magnetometer", "MagY", "MagY_mG", "drone"),
    ("Magnetometer", "MagZ", "MagZ_mG", "drone"),
]


def number(text):
    try:
        value = float(text)
    except (TypeError, ValueError):
        return None
    return value if math.isfinite(value) else None


def is_recent(row, column):
    """True as well if the file does not have this age or it is not known."""
    age = number(row.get(column))
    return age is None or age < LIVE_MS


def real_value(row, column, source):
    value = number(row.get(column))
    if value is None:
        return None
    if source == "drone" and not is_recent(row, "DroneDataAge_ms"):
        return None
    if source == "gimbal" and not is_recent(row, "GimbalDataAge_ms" if "GimbalDataAge_ms" in row else "DroneDataAge_ms"):
        return None
    if column == "AltAMSL_m" and row.get("GPSFixType") == "No Fix":
        return None  # older versions wrote a height here anyway
    return value


def newest_log():
    folder = os.path.join(os.path.expanduser("~"), "Documents", "IZIGCS Daily", "Telemetry")
    files = glob.glob(os.path.join(folder, "*_telemetry.csv"))
    return max(files, key=os.path.getmtime) if files else None


def read(path):
    with open(path, newline="", encoding="utf-8", errors="replace") as file:
        reader = csv.DictReader(line for line in file if not line.startswith("#"))
        columns = reader.fieldnames or []
        rows = [row for row in reader if row.get("Event") == "TELEMETRY"]
    # A log that is still being written, or was cut off, can end in the middle of a row
    if rows and rows[-1].get(columns[-1]) is None:
        rows.pop()
    return columns, rows


def describe(columns, rows, column, source):
    if column not in columns:
        return "NO COLUMN", 0.0, ""
    values = [value for value in (real_value(row, column, source) for row in rows) if value is not None]
    share = 100.0 * len(values) / len(rows)
    if not values:
        return "NO VALUES", share, ""
    low, high = min(values), max(values)
    note = "always {:g}".format(low) if low == high else "{:g} to {:g}".format(low, high)
    return ("OK" if share >= FULL_SHARE else "PARTLY"), share, note


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("file", nargs="?", help="telemetry CSV file; the newest one if left out")
    path = parser.parse_args().file or newest_log()
    if not path:
        sys.exit("No telemetry file found. Give its name.")
    try:
        columns, rows = read(path)
    except OSError as error:
        sys.exit("Cannot read the file: {}".format(error))
    if "Event" not in columns:
        sys.exit("This is not a telemetry file of IZIGCS.")
    if not rows:
        sys.exit("The file has no telemetry rows.")

    print("File:    {}".format(path))
    print("Time:    {} to {}".format(rows[0].get("Timestamp"), rows[-1].get("Timestamp")))
    print("Rows:    {}, {} columns".format(len(rows), len(columns)))
    silent = sum(not is_recent(row, "DroneDataAge_ms") for row in rows)
    if "DroneDataAge_ms" not in columns:
        print("Note:    older file without the age of the drone's data; repeated values cannot be seen")
    elif silent:
        print("Note:    the drone was silent in {} rows; these do not count".format(silent))
    if "GimbalDataAge_ms" not in columns:
        print("Note:    older file without the age of the gimbal's data; repeated angles cannot be seen")

    print("\n{:<13} {:<25} {:<10} {:>7}  {}".format("Group", "Parameter", "Result", "Real", "Values"))
    bad = 0
    for group, title, column, source in REQUIRED:
        result, share, note = describe(columns, rows, column, source)
        bad += result != "OK"
        print("{:<13} {:<25} {:<10} {:>6.1f}%  {}".format(group, title, result, share, note).rstrip())
    print("\n{} of {} parameters have real values in at least {:g}% of the rows.".format(
        len(REQUIRED) - bad, len(REQUIRED), FULL_SHARE))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
