# IZI GCS — Software Architecture & Design Document (SADD)

**Document ID:** IZI-GCS-SADD-001  
**Version:** 1.0.0  
**Base Platform:** QGroundControl (Qt 6.11.1, C++20, QML/QtQuick, GStreamer)  
**Organization:** IZI Venture Private Limited  
**Date:** 2026-12-15  

---

## 1. Architectural Overview

IZI GCS is structured using QGroundControl's **Custom Plugin Architecture**, cleanly separating upstream flight-stack/MAVLink infrastructure (`src/`) from IZI's tactical UI, payload adapters, logging, LAN broadcast, and tether subsystems (`custom/`).

```text
+-----------------------------------------------------------------------+
|                       QML Tactical Frontend (custom/ui/)               |
|  HomeScreen | TopBar | DashboardView | TacticalMapView | CameraView   |
|  PrimaryFlightDisplay | SystemDiagnosticsView | MissionPlannerView    |
|  SettingsView | FlightLogsView | CompanyTelemetry | CompanyTheme      |
+-----------------------------------+-----------------------------------+
                                    | Q_PROPERTY / Q_INVOKABLE / Signals
+-----------------------------------v-----------------------------------+
|                   IZI Custom C++ Layer (custom/src/)                   |
|  CustomPlugin | CustomOptions | CompanyPayloadInterface               |
|  GremsyVioLink | GremsyVioPayloadAdapter | SimulatedPayloadAdapter    |
|  CompanyCsvLogger | CompanyDataOutput | CompanyNetworkSettings        |
|  CompanyFlightLogManager | SafeTManager (custom/src/tether/)          |
+-----------------------------------+-----------------------------------+
                                    | C++ Core APIs & MAVLink Hooks
+-----------------------------------v-----------------------------------+
|                 Upstream QGC Core Engine (src/)                        |
|  Vehicle | MultiVehicleManager | FactSystem | FirmwarePlugin          |
|  Comms (UDP/TCP/Serial) | MAVLink | MissionManager | VideoManager     |
|  Joystick | Gimbal | QtLocationPlugin | Settings | LogManager         |
+-----------------------------------------------------------------------+
```

---

## 2. Directory & Module Architecture

### 2.1 Upstream Core (`src/`)
- **`Vehicle/` & `FactSystem/`:** `MultiVehicleManager` manages `activeVehicle`. All autopilot parameters and telemetry flow through `Fact` and `FactGroup` objects (e.g., `VehicleGPSFactGroup`, battery, attitude).
- **`FirmwarePlugin/`:** Abstracts PX4 vs. ArduPilot differences behind a unified interface.
- **`Comms/` & `MAVLink/`:** `LinkManager` manages `UDPConfiguration`, `TCPConfiguration`, and `SerialConfiguration`; `MAVLinkProtocol` handles MAVLink v2 framing and routing.
- **`VideoManager/`:** GStreamer-backed `GstVideoReceiver` for low-latency RTSP/UDP/UVC decoding, local recording, and snapshot capture.
- **`MissionManager/` & `QtLocationPlugin/`:** Waypoint/geofence state machine and offline/online map tile engine.

### 2.2 IZI Custom Layer (`custom/`)
- **Build Integration:** `custom/CMakeLists.txt` and `custom/cmake/CustomOverrides.cmake` register custom C++ sources, QML resources, fonts (`custom/res/fonts/`), icons, and Windows executable naming (`IZI_GCS.exe`).
- **Plugin Entry Point:** `CustomPlugin` (`QGCCorePlugin` subclass) and `CustomOptions` (`QGCOptions` subclass) override root window creation (`createRootWindow`), palette overrides, and register QML singletons.
- **Tactical UI (`custom/ui/`):** Written with Qt 6 `pragma ComponentBehavior: Bound` for strict compile-time binding safety. `CompanyTheme.qml` provides dark/light tactical palettes; `CompanyTelemetry.qml` aggregates vehicle, sensor, gimbal, and LRF properties into a single reactive QML singleton.
- **Modular Settings (`custom/ui/settings/`):** Reusable `SettingsSection`, `SettingsField`, `SettingsButton`, `SettingsSegment`, `SettingsSwitch`, and `SettingsStyle` components.

---

## 3. Key Subsystem Designs

### 3.1 Payload & Gimbal Subsystem (`GremsyVioLink` & `CompanyPayloadInterface`)
- **Isolation from Autopilot Links:** `GremsyVioLink` opens a dedicated `QUdpSocket` directly to the Gremsy VIO payload so that payload heartbeats (System ID `1`) never collide with QGC's autopilot vehicle link.
- **Reliable Command Delivery:** `PARAM_EXT_SET` and `COMMAND_LONG` requests are tracked in `_pending` (`MaxAttempts = 3`, `AckTimeoutMs = 1000`, `LinkTimeoutMs = 3000`) and retried until `PARAM_EXT_ACK` / `COMMAND_ACK` is received.
- **Adapter Pattern:** `CompanyPayloadInterface` exposes unified properties (pitch, roll, yaw, FOV, zoom, LRF distance, thermal palette) to QML, implemented by `GremsyVioPayloadAdapter` (hardware) or `SimulatedPayloadAdapter` (bench testing).

### 3.2 Dual EO/IR Video & OSD Pipeline
- `CameraView.qml` and `CameraPipCard.qml` support simultaneous primary and Picture-in-Picture (PIP) streams (EO RGB + IR Thermal), instant sensor swap, split-screen layout, digital zoom, and thermal palette switching.
- `osdLayer` renders live telemetry overlays (coordinates, altitude, attitude, gimbal azimuth, FOV, LRF distance, and `CompanyCsvLogger.formattedHmsMs` drone-synchronized time).

### 3.3 Telemetry Logging & UDP LAN Broadcast (`CompanyCsvLogger` & `CompanyDataOutput`)
- **Single-Decode Reuse:** `CompanyCsvLogger` subscribes to `Vehicle::mavlinkMessageReceived` to capture raw `SCALED_PRESSURE` / `HIGHRES_IMU` / `RAW_IMU` / `DISTANCE_SENSOR` / gimbal messages and writes rate-governed CSV rows plus snapshot/recording events.
- **UDP Broadcast:** `CompanyDataOutput` reads cached values from `CompanyCsvLogger`, `Vehicle`, `CompanyPayloadInterface`, and `VideoManager` on a `QTimer` (1, 2, 5, or 10 Hz) and transmits JSON datagrams via `QUdpSocket`—avoiding duplicate MAVLink parsing.

### 3.4 Tethered Station Subsystem (`custom/src/tether/`)
- `TetherPlugin` and `TetherOptions` extend the GCS for tethered operations (`IZI_PRODUCT_TETHERED`).
- `SafeTManager` communicates through the `SafeTTransport` Hardware Abstraction Layer (Mock, Ethernet, or Serial) to monitor tether length, tension, station voltage/current/power, drum temperature, winch status, and safety alarms (`highTensionAlarm`, `powerCutoffAlarm`, `lengthLimitAlarm`, `slackAlarm`).

---

## 4. Safety & Reliability Patterns

1. **Multi-Vehicle Null Safety:** Every C++ slot and QML binding checks `activeVehicle` (`_hasVehicle`) before accessing facts or sending commands.
2. **Defensive Error Handling:** Production C++ avoids `Q_ASSERT`, using explicit guard clauses and `qCWarning` logging categories.
3. **Disk-Space Guard:** `CompanyCsvLogger` aborts logging automatically if free disk space falls below 200 MB.
4. **Armed E-STOP:** `TopBar.qml` surfaces an immediate Emergency Motor Kill control whenever `root._hasVehicle && root._isArmed`.
