#!/usr/bin/env python3
"""
Mock MAVLink Vehicle for QGroundControl Testing

This script simulates a MAVLink vehicle that QGC can connect to for testing
without actual hardware. Useful for UI development and testing.

Usage:
    ./mock_vehicle.py                     # UDP on localhost:14550
    ./mock_vehicle.py --port 14551        # Custom port
    ./mock_vehicle.py --tcp               # TCP connection
    ./mock_vehicle.py --sitl              # SITL-compatible mode
    ./mock_vehicle.py --system-id 2       # Custom system ID
    ./mock_vehicle.py --lat 37.7749 --lon -122.4194  # San Francisco

Environment variables:
    MOCK_VEHICLE_LAT    Initial latitude (default: 47.3977, Zurich)
    MOCK_VEHICLE_LON    Initial longitude (default: 8.5456, Zurich)
    MOCK_VEHICLE_ALT    Initial altitude in meters (default: 100)

Requirements:
    pip install pymavlink

Based on MAVLink protocol v2.0
"""

import argparse
import math
import os
import sys
import time
from dataclasses import dataclass, field

try:
    from pymavlink import mavutil
    from pymavlink.dialects.v20 import common as mavlink
except ImportError:
    print("Error: pymavlink not installed")
    print("Install with: pip install pymavlink")
    sys.exit(1)

# Default location (Zurich, Switzerland)
DEFAULT_LAT = 47.3977
DEFAULT_LON = 8.5456
DEFAULT_ALT = 100.0


def _get_default_lat() -> float:
    """Get default latitude from env var or use Zurich."""
    return float(os.environ.get("MOCK_VEHICLE_LAT", DEFAULT_LAT))


def _get_default_lon() -> float:
    """Get default longitude from env var or use Zurich."""
    return float(os.environ.get("MOCK_VEHICLE_LON", DEFAULT_LON))


def _get_default_alt() -> float:
    """Get default altitude from env var."""
    return float(os.environ.get("MOCK_VEHICLE_ALT", DEFAULT_ALT))


@dataclass
class VehicleState:
    """Current vehicle state."""

    lat: float = field(default_factory=_get_default_lat)
    lon: float = field(default_factory=_get_default_lon)
    alt: float = field(default_factory=_get_default_alt)
    heading: float = 0.0
    roll: float = 0.0
    pitch: float = 0.0
    yaw: float = 0.0
    groundspeed: float = 0.0
    airspeed: float = 0.0
    climb_rate: float = 0.0
    battery_voltage: float = 12.6
    battery_remaining: int = 100
    armed: bool = False
    mode: str = "STABILIZE"
    gps_fix: int = 3  # 3D fix
    satellites: int = 12


class MockVehicle:
    """Simulates a MAVLink vehicle."""

    def __init__(self, system_id=1, component_id=1):
        self.system_id = system_id
        self.component_id = component_id
        self.state = VehicleState()
        self.running = False
        self.connection = None
        self.start_time = time.time()

        # Mode mapping
        self.modes = {
            "STABILIZE": 0,
            "ACRO": 1,
            "ALT_HOLD": 2,
            "AUTO": 3,
            "GUIDED": 4,
            "LOITER": 5,
            "RTL": 6,
            "LAND": 9,
        }

        # Simulated ArduCopter parameters (including battery, nav, failsafe, fence, gimbal)
        self.params = {
            "SYSID_THISMAV": float(self.system_id),
            "BATT_CAPACITY": 5000.0,
            "BATT_LOW_VOLT": 10.5,
            "BATT_CRT_VOLT": 10.0,
            "RTL_ALT": 3000.0,
            "RTL_SPEED": 500.0,
            "WPNAV_SPEED": 500.0,
            "WPNAV_SPEED_UP": 250.0,
            "WPNAV_SPEED_DN": 150.0,
            "WPNAV_RADIUS": 200.0,
            "LOIT_SPEED": 1250.0,
            "LAND_SPEED": 50.0,
            "PILOT_SPEED_UP": 250.0,
            "ANGLE_MAX": 4500.0,
            "FENCE_ENABLE": 1.0,
            "FENCE_ALT_MAX": 120.0,
            "FENCE_RADIUS": 300.0,
            "FS_THR_ENABLE": 1.0,
            "FS_BATT_ENABLE": 2.0,
            "FS_GCS_ENABLE": 1.0,
            "MNT1_TYPE": 6.0,
            "MNT1_PITCH_MIN": -90.0,
            "MNT1_PITCH_MAX": 30.0,
            "MNT1_YAW_MIN": -180.0,
            "MNT1_YAW_MAX": 180.0,
            "FRAME_CLASS": 1.0,
            "FRAME_TYPE": 1.0,
            "ARMING_CHECK": 1.0,
            "RCMAP_ROLL": 1.0,
            "RCMAP_PITCH": 2.0,
            "RCMAP_THROTTLE": 3.0,
            "RCMAP_YAW": 4.0,
            "RC1_MIN": 1100.0,
            "RC1_MAX": 1900.0,
            "RC1_TRIM": 1500.0,
            "RC1_REVERSED": 0.0,
            "RC2_MIN": 1100.0,
            "RC2_MAX": 1900.0,
            "RC2_TRIM": 1500.0,
            "RC2_REVERSED": 0.0,
            "RC3_MIN": 1100.0,
            "RC3_MAX": 1900.0,
            "RC3_TRIM": 1100.0,
            "RC3_REVERSED": 0.0,
            "RC4_MIN": 1100.0,
            "RC4_MAX": 1900.0,
            "RC4_TRIM": 1500.0,
            "RC4_REVERSED": 0.0,
            "FLTMODE_CH": 5.0,
            "FLTMODE1": 0.0,
            "FLTMODE2": 2.0,
            "FLTMODE3": 5.0,
            "FLTMODE4": 3.0,
            "FLTMODE5": 6.0,
            "FLTMODE6": 9.0,
        }
        self.mission_items = []
        self._upload_expected = 0
        self._upload_type = mavlink.MAV_MISSION_TYPE_MISSION
        self._upload_items = {}
        self._current_mission_seq = 0

    def connect_udp(self, host="127.0.0.1", port=14550):
        """Connect via UDP."""
        self.connection = mavutil.mavlink_connection(
            f"udpout:{host}:{port}",
            source_system=self.system_id,
            source_component=self.component_id,
        )
        print(f"UDP connection to {host}:{port}")

    def connect_tcp(self, host="127.0.0.1", port=5760):
        """Connect via TCP (SITL-style)."""
        self.connection = mavutil.mavlink_connection(
            f"tcp:{host}:{port}",
            source_system=self.system_id,
            source_component=self.component_id,
        )
        print(f"TCP connection on {host}:{port}")

    def send_heartbeat(self):
        """Send heartbeat message."""
        base_mode = mavlink.MAV_MODE_FLAG_CUSTOM_MODE_ENABLED
        if self.state.armed:
            base_mode |= mavlink.MAV_MODE_FLAG_SAFETY_ARMED

        custom_mode = self.modes.get(self.state.mode, 0)

        self.connection.mav.heartbeat_send(
            mavlink.MAV_TYPE_QUADROTOR,
            mavlink.MAV_AUTOPILOT_ARDUPILOTMEGA,
            base_mode,
            custom_mode,
            mavlink.MAV_STATE_ACTIVE,
        )

    def send_sys_status(self):
        """Send system status."""
        voltage = int(self.state.battery_voltage * 1000)
        self.connection.mav.sys_status_send(
            0xFFFFFFFF,  # sensors present
            0xFFFFFFFF,  # sensors enabled
            0xFFFFFFFF,  # sensors health
            500,  # load (50%)
            voltage,  # voltage_battery (mV)
            -1,  # current_battery
            int(self.state.battery_remaining),
            0,
            0,
            0,
            0,
            0,
            0,
        )

    def send_gps(self):
        """Send GPS position."""
        lat = int(self.state.lat * 1e7)
        lon = int(self.state.lon * 1e7)
        alt = int(self.state.alt * 1000)

        self.connection.mav.gps_raw_int_send(
            int(time.time() * 1e6),
            self.state.gps_fix,
            lat,
            lon,
            alt,
            65535,  # eph
            65535,  # epv
            int(self.state.groundspeed * 100),
            int(self.state.heading * 100),
            self.state.satellites,
        )

    def send_global_position(self):
        """Send global position."""
        lat = int(self.state.lat * 1e7)
        lon = int(self.state.lon * 1e7)
        alt = int(self.state.alt * 1000)
        relative_alt = int(self.state.alt * 1000)

        self.connection.mav.global_position_int_send(
            int((time.time() - self.start_time) * 1000),
            lat,
            lon,
            alt,
            relative_alt,
            int(self.state.groundspeed * 100),  # vx
            0,  # vy
            int(self.state.climb_rate * 100),  # vz
            int(self.state.heading * 100),
        )

    def send_attitude(self):
        """Send attitude."""
        self.connection.mav.attitude_send(
            int((time.time() - self.start_time) * 1000),
            math.radians(self.state.roll),
            math.radians(self.state.pitch),
            math.radians(self.state.yaw),
            0,
            0,
            0,  # roll/pitch/yaw rates
        )

    def send_vfr_hud(self):
        """Send VFR HUD data."""
        self.connection.mav.vfr_hud_send(
            self.state.airspeed,
            self.state.groundspeed,
            int(self.state.heading),
            50,  # throttle
            self.state.alt,
            self.state.climb_rate,
        )

    def send_battery_status(self):
        """Send battery status."""
        voltages = [int(self.state.battery_voltage * 1000)] + [65535] * 9
        self.connection.mav.battery_status_send(
            0,  # id
            mavlink.MAV_BATTERY_FUNCTION_ALL,
            mavlink.MAV_BATTERY_TYPE_LIPO,
            25,  # temperature (0.1 C)
            voltages,
            -1,  # current
            -1,  # current consumed
            -1,  # energy consumed
            int(self.state.battery_remaining),
        )

    def send_home_position(self):
        """Send home position."""
        lat = int(self.state.lat * 1e7)
        lon = int(self.state.lon * 1e7)

        self.connection.mav.home_position_send(
            lat,
            lon,
            0,  # home position
            0,
            0,
            0,  # local position
            [1, 0, 0, 0],  # quaternion
            0,
            0,
            0,  # approach
        )

    def update_simulation(self, dt):
        """Update simulated vehicle state."""
        if self.state.armed and self.state.mode == "AUTO" and self.mission_items:
            if self._current_mission_seq < len(self.mission_items):
                item = self.mission_items[self._current_mission_seq]
                cmd = item["command"]
                t_lat = item["x"] / 1e7
                t_lon = item["y"] / 1e7
                t_alt = item["z"]
                # Non-positional commands (e.g. DO_SET_CAM_TRIGG_DIST) complete immediately
                if cmd in (
                    mavlink.MAV_CMD_NAV_WAYPOINT,
                    mavlink.MAV_CMD_NAV_TAKEOFF,
                    mavlink.MAV_CMD_NAV_SPLINE_WAYPOINT,
                ) and (abs(t_lat) > 0.001 or abs(t_lon) > 0.001):
                    dlat = t_lat - self.state.lat
                    dlon = t_lon - self.state.lon
                    dist_m = math.hypot(dlat * 111111.0, dlon * 111111.0 * math.cos(math.radians(self.state.lat)))
                    speed_ms = 12.0
                    step_m = speed_ms * dt
                    self.state.groundspeed = speed_ms
                    self.state.airspeed = speed_ms
                    if dist_m > 0.5:
                        self.state.heading = (math.degrees(math.atan2(dlon * math.cos(math.radians(self.state.lat)), dlat)) + 360.0) % 360.0
                        self.state.yaw = self.state.heading
                    if t_alt > 0.5:
                        self.state.alt += max(-2.0 * dt, min(2.0 * dt, t_alt - self.state.alt))
                    if dist_m <= max(step_m, 2.0):
                        self.state.lat = t_lat
                        self.state.lon = t_lon
                        self.connection.mav.mission_item_reached_send(self._current_mission_seq)
                        self._current_mission_seq += 1
                        if self._current_mission_seq < len(self.mission_items):
                            self.connection.mav.mission_current_send(self._current_mission_seq)
                    else:
                        ratio = step_m / dist_m
                        self.state.lat += dlat * ratio
                        self.state.lon += dlon * ratio
                elif cmd == mavlink.MAV_CMD_NAV_RETURN_TO_LAUNCH:
                    self.connection.mav.mission_item_reached_send(self._current_mission_seq)
                    self._current_mission_seq = len(self.mission_items)
                    self.state.mode = "RTL"
                    self.state.groundspeed = 0.0
                    self.state.armed = False
                    self.send_heartbeat()
                else:
                    self.connection.mav.mission_item_reached_send(self._current_mission_seq)
                    self._current_mission_seq += 1
                    if self._current_mission_seq < len(self.mission_items):
                        self.connection.mav.mission_current_send(self._current_mission_seq)
            else:
                self.state.groundspeed = 0.0
                self.state.armed = False
                self.send_heartbeat()
        elif self.state.armed:
            self.state.heading = (self.state.heading + 1) % 360
            self.state.yaw = self.state.heading
            self.state.lat += 0.00001 * math.cos(math.radians(self.state.heading))
            self.state.lon += 0.00001 * math.sin(math.radians(self.state.heading))
        else:
            self.state.groundspeed = 0.0
            self.state.airspeed = 0.0

        # Battery drain
        if self.state.armed:
            self.state.battery_remaining = max(0, self.state.battery_remaining - 0.01)
            self.state.battery_voltage = 10.5 + (self.state.battery_remaining / 100) * 2.1

    def handle_commands(self):
        """Handle all pending incoming MAVLink commands."""
        while True:
            msg = self.connection.recv_match(blocking=False)
            if msg is None:
                return

            msg_type = msg.get_type()

            if msg_type == "COMMAND_LONG":
                self.handle_command_long(msg)
            elif msg_type == "SET_MODE":
                self.handle_set_mode(msg)
            elif msg_type == "PARAM_REQUEST_LIST":
                self.send_parameters()
            elif msg_type == "PARAM_REQUEST_READ":
                self.handle_param_request_read(msg)
            elif msg_type == "PARAM_SET":
                self.handle_param_set(msg)
            elif msg_type == "MISSION_REQUEST_LIST":
                self.handle_mission_request_list(msg)
            elif msg_type == "MISSION_CLEAR_ALL":
                self.handle_mission_clear_all(msg)
            elif msg_type == "MISSION_COUNT":
                self.handle_mission_count(msg)
            elif msg_type in ("MISSION_ITEM_INT", "MISSION_ITEM"):
                self.handle_mission_item(msg)
            elif msg_type in ("MISSION_REQUEST_INT", "MISSION_REQUEST"):
                self.handle_mission_request(msg)
            elif msg_type == "MISSION_SET_CURRENT":
                self.handle_mission_set_current(msg)

    def handle_mission_request_list(self, msg):
        """Respond to MISSION_REQUEST_LIST so QGC initial connect succeeds without retries."""
        target_sys = msg.get_srcSystem()
        target_comp = msg.get_srcComponent()
        mission_type = getattr(msg, "mission_type", mavlink.MAV_MISSION_TYPE_MISSION)
        count = len(self.mission_items) if mission_type == mavlink.MAV_MISSION_TYPE_MISSION else 0
        try:
            self.connection.mav.mission_count_send(target_sys, target_comp, count, mission_type)
        except TypeError:
            self.connection.mav.mission_count_send(target_sys, target_comp, count)

    def handle_mission_clear_all(self, msg):
        """Acknowledge MISSION_CLEAR_ALL."""
        target_sys = msg.get_srcSystem()
        target_comp = msg.get_srcComponent()
        mission_type = getattr(msg, "mission_type", mavlink.MAV_MISSION_TYPE_MISSION)
        if mission_type == mavlink.MAV_MISSION_TYPE_MISSION:
            self.mission_items.clear()
        try:
            self.connection.mav.mission_ack_send(
                target_sys, target_comp, mavlink.MAV_MISSION_ACCEPTED, mission_type
            )
        except TypeError:
            self.connection.mav.mission_ack_send(
                target_sys, target_comp, mavlink.MAV_MISSION_ACCEPTED
            )

    def _send_mission_ack(self, target_sys, target_comp, result, mission_type):
        try:
            self.connection.mav.mission_ack_send(target_sys, target_comp, result, mission_type)
        except TypeError:
            self.connection.mav.mission_ack_send(target_sys, target_comp, result)

    def _send_mission_request(self, target_sys, target_comp, seq, mission_type):
        try:
            self.connection.mav.mission_request_int_send(target_sys, target_comp, seq, mission_type)
        except TypeError:
            try:
                self.connection.mav.mission_request_int_send(target_sys, target_comp, seq)
            except Exception:
                self.connection.mav.mission_request_send(target_sys, target_comp, seq)

    def handle_mission_count(self, msg):
        """Handle incoming mission upload (MISSION_COUNT)."""
        target_sys = msg.get_srcSystem()
        target_comp = msg.get_srcComponent()
        mission_type = getattr(msg, "mission_type", mavlink.MAV_MISSION_TYPE_MISSION)
        count = int(msg.count)
        if count <= 0:
            if mission_type == mavlink.MAV_MISSION_TYPE_MISSION:
                self.mission_items.clear()
            self._upload_expected = 0
            self._upload_items.clear()
            self._send_mission_ack(target_sys, target_comp, mavlink.MAV_MISSION_ACCEPTED, mission_type)
            return

        self._upload_expected = count
        self._upload_type = mission_type
        self._upload_items = {}
        self._send_mission_request(target_sys, target_comp, 0, mission_type)

    def handle_mission_item(self, msg):
        """Receive each uploaded MISSION_ITEM_INT / MISSION_ITEM and request the next."""
        target_sys = msg.get_srcSystem()
        target_comp = msg.get_srcComponent()
        mission_type = getattr(msg, "mission_type", self._upload_type)
        seq = int(msg.seq)
        is_int = msg.get_type() == "MISSION_ITEM_INT"
        self._upload_items[seq] = {
            "seq": seq,
            "frame": int(msg.frame),
            "command": int(msg.command),
            "current": int(msg.current),
            "autocontinue": int(msg.autocontinue),
            "param1": float(msg.param1),
            "param2": float(msg.param2),
            "param3": float(msg.param3),
            "param4": float(msg.param4),
            "x": int(msg.x) if is_int else int(round(float(msg.x) * 1e7)),
            "y": int(msg.y) if is_int else int(round(float(msg.y) * 1e7)),
            "z": float(msg.z),
            "mission_type": mission_type,
        }
        next_seq = seq + 1
        if next_seq < self._upload_expected:
            self._send_mission_request(target_sys, target_comp, next_seq, mission_type)
        else:
            if mission_type == mavlink.MAV_MISSION_TYPE_MISSION:
                self.mission_items = [
                    self._upload_items[i] for i in range(self._upload_expected) if i in self._upload_items
                ]
            self._upload_expected = 0
            self._upload_items.clear()
            self._send_mission_ack(target_sys, target_comp, mavlink.MAV_MISSION_ACCEPTED, mission_type)
            print(f"Mission upload complete ({len(self.mission_items)} items)")

    def handle_mission_request(self, msg):
        """Send stored mission item on MISSION_REQUEST_INT / MISSION_REQUEST."""
        target_sys = msg.get_srcSystem()
        target_comp = msg.get_srcComponent()
        mission_type = getattr(msg, "mission_type", mavlink.MAV_MISSION_TYPE_MISSION)
        seq = int(msg.seq)
        if mission_type != mavlink.MAV_MISSION_TYPE_MISSION or seq < 0 or seq >= len(self.mission_items):
            self._send_mission_ack(target_sys, target_comp, mavlink.MAV_MISSION_INVALID_SEQUENCE, mission_type)
            return
        item = self.mission_items[seq]
        if msg.get_type() == "MISSION_REQUEST_INT":
            try:
                self.connection.mav.mission_item_int_send(
                    target_sys,
                    target_comp,
                    item["seq"],
                    item["frame"],
                    item["command"],
                    item["current"],
                    item["autocontinue"],
                    item["param1"],
                    item["param2"],
                    item["param3"],
                    item["param4"],
                    item["x"],
                    item["y"],
                    item["z"],
                    mission_type,
                )
            except TypeError:
                self.connection.mav.mission_item_int_send(
                    target_sys,
                    target_comp,
                    item["seq"],
                    item["frame"],
                    item["command"],
                    item["current"],
                    item["autocontinue"],
                    item["param1"],
                    item["param2"],
                    item["param3"],
                    item["param4"],
                    item["x"],
                    item["y"],
                    item["z"],
                )
        else:
            self.connection.mav.mission_item_send(
                target_sys,
                target_comp,
                item["seq"],
                item["frame"],
                item["command"],
                item["current"],
                item["autocontinue"],
                item["param1"],
                item["param2"],
                item["param3"],
                item["param4"],
                item["x"] / 1e7,
                item["y"] / 1e7,
                item["z"],
            )

    def handle_mission_set_current(self, msg):
        """Acknowledge MISSION_SET_CURRENT with MISSION_CURRENT."""
        self._current_mission_seq = int(msg.seq)
        self.connection.mav.mission_current_send(self._current_mission_seq)

    def handle_param_request_read(self, msg):
        """Respond to single parameter read request."""
        items = list(self.params.items())
        param_id = msg.param_id.decode("utf-8", errors="ignore").rstrip("\x00") if isinstance(msg.param_id, bytes) else str(msg.param_id).rstrip("\x00")
        idx = msg.param_index
        if param_id and param_id in self.params:
            idx = list(self.params.keys()).index(param_id)
        if 0 <= idx < len(items):
            name, value = items[idx]
            self.connection.mav.param_value_send(
                name.encode("utf-8"),
                float(value),
                mavlink.MAV_PARAM_TYPE_REAL32,
                len(items),
                idx,
            )

    def handle_param_set(self, msg):
        """Update simulated parameter value and echo PARAM_VALUE back to QGC."""
        param_id = msg.param_id.decode("utf-8", errors="ignore").rstrip("\x00") if isinstance(msg.param_id, bytes) else str(msg.param_id).rstrip("\x00")
        if param_id in self.params:
            self.params[param_id] = float(msg.param_value)
            items = list(self.params.items())
            idx = list(self.params.keys()).index(param_id)
            self.connection.mav.param_value_send(
                param_id.encode("utf-8"),
                self.params[param_id],
                mavlink.MAV_PARAM_TYPE_REAL32,
                len(items),
                idx,
            )

    def handle_command_long(self, msg):
        """Handle COMMAND_LONG message."""
        cmd = msg.command

        if cmd == mavlink.MAV_CMD_COMPONENT_ARM_DISARM:
            arm = msg.param1 == 1
            self.state.armed = arm
            print(f"Vehicle {'armed' if arm else 'disarmed'}")
            self.send_command_ack(cmd, mavlink.MAV_RESULT_ACCEPTED)
            self.send_heartbeat()

        elif cmd == mavlink.MAV_CMD_DO_SET_MODE:
            custom_mode = int(msg.param2)
            for name, mode_id in self.modes.items():
                if mode_id == custom_mode:
                    self.state.mode = name
                    print(f"Mode changed to {name} (DO_SET_MODE)")
                    break
            self.send_command_ack(cmd, mavlink.MAV_RESULT_ACCEPTED)
            self.send_heartbeat()

        elif cmd == mavlink.MAV_CMD_MISSION_START:
            self.state.mode = "AUTO"
            self.state.armed = True
            self._current_mission_seq = 0
            print("Mission started (AUTO)")
            self.send_command_ack(cmd, mavlink.MAV_RESULT_ACCEPTED)
            self.send_heartbeat()
            self.connection.mav.mission_current_send(self._current_mission_seq)

        elif cmd == mavlink.MAV_CMD_NAV_RETURN_TO_LAUNCH:
            self.state.mode = "RTL"
            print("Mode changed to RTL")
            self.send_command_ack(cmd, mavlink.MAV_RESULT_ACCEPTED)
            self.send_heartbeat()

        elif cmd == mavlink.MAV_CMD_NAV_LAND:
            self.state.mode = "LAND"
            print("Mode changed to LAND")
            self.send_command_ack(cmd, mavlink.MAV_RESULT_ACCEPTED)
            self.send_heartbeat()

        elif cmd == mavlink.MAV_CMD_REQUEST_AUTOPILOT_CAPABILITIES:
            self.send_autopilot_version()
            self.send_command_ack(cmd, mavlink.MAV_RESULT_ACCEPTED)

        else:
            self.send_command_ack(cmd, mavlink.MAV_RESULT_ACCEPTED)

    def handle_set_mode(self, msg):
        """Handle SET_MODE message."""
        custom_mode = msg.custom_mode
        for name, mode_id in self.modes.items():
            if mode_id == custom_mode:
                self.state.mode = name
                print(f"Mode changed to {name}")
                self.send_heartbeat()
                break

    def send_command_ack(self, command, result):
        """Send command acknowledgment."""
        self.connection.mav.command_ack_send(command, result)

    def send_autopilot_version(self):
        """Send autopilot version info."""
        self.connection.mav.autopilot_version_send(
            mavlink.MAV_PROTOCOL_CAPABILITY_MISSION_FLOAT
            | mavlink.MAV_PROTOCOL_CAPABILITY_MISSION_INT
            | mavlink.MAV_PROTOCOL_CAPABILITY_PARAM_FLOAT
            | mavlink.MAV_PROTOCOL_CAPABILITY_COMMAND_INT,
            0x04000000,  # flight_sw_version (v4.0.0)
            0,  # middleware_sw_version
            0,  # os_sw_version
            0,  # board_version
            bytes(8),  # flight_custom_version
            bytes(8),  # middleware_custom_version
            bytes(8),  # os_custom_version
            0,  # vendor_id
            0,  # product_id
            0,  # uid
        )

    def send_system_time(self):
        """Send MAVLink SYSTEM_TIME with current UTC Unix epoch microseconds."""
        self.connection.mav.system_time_send(
            int(time.time() * 1e6),
            int((time.time() - self.start_time) * 1000),
        )

    def send_gimbal_attitude(self):
        """Send MAVLink v2 GIMBAL_DEVICE_ATTITUDE_STATUS so .tlog records gimbal telemetry."""
        # Pitch -15 deg, Roll 0 deg, Yaw follows vehicle heading
        pitch_rad = math.radians(-15.0)
        roll_rad = 0.0
        yaw_rad = math.radians(self.state.heading)
        cy, sy = math.cos(yaw_rad * 0.5), math.sin(yaw_rad * 0.5)
        cp, sp = math.cos(pitch_rad * 0.5), math.sin(pitch_rad * 0.5)
        cr, sr = math.cos(roll_rad * 0.5), math.sin(roll_rad * 0.5)
        q = [
            cr * cp * cy + sr * sp * sy,
            sr * cp * cy - cr * sp * sy,
            cr * sp * cy + sr * cp * sy,
            cr * cp * sy - sr * sp * cy,
        ]
        try:
            self.connection.mav.gimbal_device_attitude_status_send(
                0,
                0,
                int((time.time() - self.start_time) * 1000),
                mavlink.GIMBAL_DEVICE_FLAGS_ROLL_LOCK | mavlink.GIMBAL_DEVICE_FLAGS_PITCH_LOCK,
                q,
                0.0,
                0.0,
                0.0,
                0,
            )
        except Exception:
            pass

    def send_parameters(self):
        """Send parameter list."""
        items = list(self.params.items())
        for i, (name, value) in enumerate(items):
            self.connection.mav.param_value_send(
                name.encode("utf-8"),
                float(value),
                mavlink.MAV_PARAM_TYPE_REAL32,
                len(items),
                i,
            )

    def run(self, rate=10):
        """Main loop."""
        self.running = True
        dt = 1.0 / rate
        last_heartbeat = 0
        last_telemetry = 0

        print(f"Mock vehicle running (System ID: {self.system_id})")
        print("Press Ctrl+C to stop")

        try:
            while self.running:
                now = time.time()

                # Handle incoming commands
                self.handle_commands()

                # Send heartbeat and UTC system time at 1Hz
                if now - last_heartbeat >= 1.0:
                    self.send_heartbeat()
                    self.send_system_time()
                    last_heartbeat = now

                # Send telemetry at specified rate
                if now - last_telemetry >= dt:
                    self.send_sys_status()
                    self.send_gps()
                    self.send_global_position()
                    self.send_attitude()
                    self.send_vfr_hud()
                    self.send_gimbal_attitude()
                    self.update_simulation(dt)
                    last_telemetry = now

                time.sleep(0.01)

        except KeyboardInterrupt:
            print("\nStopping...")
        finally:
            self.running = False


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Mock MAVLink vehicle for QGroundControl testing",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=__doc__,
    )
    parser.add_argument("--host", default="127.0.0.1", help="Host address (default: 127.0.0.1)")
    parser.add_argument("--port", type=int, default=14550, help="Port number (default: 14550)")
    parser.add_argument("--tcp", action="store_true", help="Use TCP instead of UDP")
    parser.add_argument("--system-id", type=int, default=1, help="MAVLink system ID (default: 1)")
    parser.add_argument("--rate", type=int, default=10, help="Telemetry rate in Hz (default: 10)")
    parser.add_argument("--sitl", action="store_true", help="SITL-compatible mode (TCP on 5760)")
    parser.add_argument(
        "--lat",
        type=float,
        default=None,
        help=f"Initial latitude (default: env MOCK_VEHICLE_LAT or {DEFAULT_LAT})",
    )
    parser.add_argument(
        "--lon",
        type=float,
        default=None,
        help=f"Initial longitude (default: env MOCK_VEHICLE_LON or {DEFAULT_LON})",
    )
    parser.add_argument(
        "--alt",
        type=float,
        default=None,
        help=f"Initial altitude in meters (default: env MOCK_VEHICLE_ALT or {DEFAULT_ALT})",
    )

    args = parser.parse_args()

    vehicle = MockVehicle(system_id=args.system_id)

    # Override location from CLI if provided
    if args.lat is not None:
        vehicle.state.lat = args.lat
    if args.lon is not None:
        vehicle.state.lon = args.lon
    if args.alt is not None:
        vehicle.state.alt = args.alt

    print(
        f"Initial position: {vehicle.state.lat:.4f}, {vehicle.state.lon:.4f} @ {vehicle.state.alt:.0f}m"
    )

    if args.sitl:
        vehicle.connect_tcp(args.host, 5760)
    elif args.tcp:
        vehicle.connect_tcp(args.host, args.port)
    else:
        vehicle.connect_udp(args.host, args.port)

    vehicle.run(rate=args.rate)


if __name__ == "__main__":
    main()
