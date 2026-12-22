# IZI GCS — Software Requirements Specification (SRS) & Compliance Matrix

**Document ID:** IZI-GCS-SRS-001  
**Version:** 1.0.0  
**Target Platform:** IZI Ground Control Station (`IZI_GCS`, based on QGroundControl / Qt 6.11.1)  
**Target Hardware:** Getac Ruggedized Laptop / Tablet (Windows x64/ARM64, Linux x86_64)  
**Organization:** IZI Venture Private Limited  
**Date:** 2026-12-15  

---

## 1. Purpose & Scope

This Software Requirements Specification (SRS) defines the functional, interface, performance, safety, and deployment requirements for **IZI GCS**, a tactical Ground Control Station built on top of QGroundControl (`src/`) with a dedicated customization and payload-integration layer (`custom/`). It also provides a traceability matrix mapping operational requirements (including Chandipur DRDO evaluation criteria) to implemented software modules.

---

## 2. System Overview

IZI GCS provides unified command, control, telemetry visualization, dual EO/IR video display, payload/gimbal control, mission planning, and synchronized data logging for autonomous UAS operations (PX4 and ArduPilot) and optional tethered power stations (Elistair Safe-T).

### Key Capabilities
- **Autonomous Flight & Mission Control:** Waypoint planning, survey grids, takeoff/land, Return-To-Home (RTH), altitude hold, geofencing, and emergency motor kill (E-STOP).
- **Dual EO/IR Payload & Gimbal Integration:** Live RGB (EO) and Thermal (IR) RTSP/UDP video streams, Picture-in-Picture (PIP) & split-screen modes, digital zoom, thermal palette switching, and Gremsy VIO gimbal pan/tilt/yaw/zoom + Laser Rangefinder (LRF).
- **2D Tactical Mapping & GIS Overlays:** Offline map support, live aircraft trajectory, waypoints, dynamic camera ground-footprint FOV polygon, and Moving Target Indicator (MTI) markers.
- **Synchronized Logging & LAN Broadcast:** Rate-governed CSV logging (`CompanyCsvLogger`) and UDP LAN telemetry broadcast (`CompanyDataOutput`).
- **Air-Gapped Field Readiness:** Self-contained Windows installers (`IZI_GCS.exe`) and Linux AppImage/DEB packages with zero runtime cloud dependencies.

---

## 3. Functional Requirements

| Req ID | Category | Requirement Description | Implementation Module(s) |
| :--- | :--- | :--- | :--- |
| **REQ-HW-01** | Hardware & OS | Support Getac ruggedized laptops/tablets (10"+ daylight-readable display, Windows x64/ARM64 and Linux x86_64). | `custom/CMakeLists.txt`, `.github/workflows/windows.yml`, `.github/workflows/linux.yml` |
| **REQ-LINK-01** | Connectivity | Direct home-screen and top-bar vehicle connection via UDP, TCP, or Serial/USB with configurable IP and port. | `custom/ui/HomeScreen.qml`, `custom/ui/TopBar.qml`, `custom/ui/ConnectVehicleCard.qml`, `src/Comms/` |
| **REQ-MAP-01** | Mapping Engine | 2D tactical map supporting offline map tile sets and raster imports (`.qct`, `.zip`, `.tar.gz`, `.db`, `.tif`, `.tiff`, `.gif`). | `custom/ui/TacticalMapView.qml`, `custom/ui/SettingsView.qml`, `src/QtLocationPlugin/` |
| **REQ-MAP-02** | GIS Overlays | Display platform location, flight trajectory polyline, mission waypoints, real-time camera FOV ground polygon, and MTI target marker. | `custom/ui/TacticalMapView.qml`, `custom/ui/CompanyTelemetry.qml` |
| **REQ-OSD-01** | Telemetry Overlay | Real-time video HUD/OSD showing coordinates, Pitch/Roll/Yaw, Magnetometer, Altitude, LRF distance, Focal Length / FOV, and millisecond-synchronized timestamp (`hh:mm:ss.zzz`). | `custom/ui/CameraView.qml`, `custom/ui/PrimaryFlightDisplay.qml`, `custom/ui/AttitudeHorizonHUD.qml` |
| **REQ-CTRL-01** | Flight Control | Autonomous Takeoff, Land, Hold, RTL, Waypoint Navigation, Altitude Hold, and dynamic Geofencing. | `custom/ui/DashboardView.qml`, `custom/ui/MissionPlannerView.qml`, `custom/ui/SafetyFailsafesModal.qml`, `src/MissionManager/` |
| **REQ-CAM-01** | Payload & Gimbal | Full Pan/Tilt/Yaw/Zoom gimbal control via UI and USB Joystick, plus EO/IR dual stream viewing, PIP swap, and thermal palette control. | `custom/src/GremsyVioLink.cc`, `custom/src/GremsyVioPayloadAdapter.cc`, `custom/ui/CameraView.qml`, `custom/ui/CameraPipCard.qml` |
| **REQ-REC-01** | GCS Recording | Local video recording (MP4/AVI via GStreamer), snapshot capture, and synchronized millisecond timestamping. | `src/VideoManager/`, `custom/ui/CameraView.qml`, `custom/src/CompanyCsvLogger.cc` |
| **REQ-LOG-01** | CSV Telemetry | Export timestamped CSV files at the GCS containing GPS, Autopilot PRY, Gimbal PRY, LRF distance, Barometer pressure/alt, Mag XYZ, FOV, and snapshot/record events. | `custom/src/CompanyCsvLogger.h/.cc`, `custom/ui/FlightLogsView.qml` |
| **REQ-LAN-01** | UDP LAN Output | Transmit GPS, Autopilot PRY, Gimbal PRY, LRF, Barometer, Magnetometer, and FOV over Ethernet LAN via UDP socket at 1/2/5/10 Hz to a configurable IP/port. | `custom/src/CompanyDataOutput.h/.cc`, `custom/src/CompanyNetworkSettings.h/.cc` |
| **REQ-SAFE-01** | Failsafes & Safety | Auto-RTH triggers on low battery, RC/data-link loss, and geofence breach; prominent Armed E-STOP motor kill; pre-flight GO/NO-GO diagnostics. | `custom/ui/SafetyFailsafesModal.qml`, `custom/ui/TopBar.qml`, `custom/ui/SystemDiagnosticsView.qml`, `custom/ui/PreFlightChecklistModal.qml` |
| **REQ-JOY-01** | Joystick Persistence | Persist selected transmitter mode (Mode 1–4) and button assignments across application restarts. | `src/Joystick/`, `custom/ui/SettingsView.qml` |

---

## 4. Non-Functional Requirements

- **NFR-01 (Null & Fault Safety):** All vehicle references in C++ and QML must null-check `activeVehicle` before dereferencing; production code avoids `Q_ASSERT` in favor of defensive early returns.
- **NFR-02 (Storage Protection):** `CompanyCsvLogger` monitors free disk space every 10 samples and halts logging safely if available storage drops below **200 MB**.
- **NFR-03 (Air-Gapped Operation):** All UI assets, fonts (`Inter`, `JetBrainsMono`), offline map caches, and video decoders operate locally without internet access.
- **NFR-04 (Low-Latency Rendering):** UI animations and overlays avoid heavy shader passes to maintain smooth frame rates on rugged field tablets.

---

## 5. DRDO Compliance Traceability Matrix

| DRDO Evaluation Area | Target Specification | Verification Method | Status |
| :--- | :--- | :--- | :--- |
| Ruggedized Hardware | 10"+ Getac laptop/tablet (Windows/Linux) | Install & launch packaged binary | Implemented |
| 2D Mapping & Offline Maps | Offline maps + `.tif`/`.gif` + trajectory + FOV polygon + MTI | `TacticalMapView` + `QGCMapEngine` test | Implemented |
| Video HUD & Timestamping | Coordinates, PRY, Mag, Alt, FOV, `hh:mm:ss.zzz` | `CameraView` OSD + drone time sync | Implemented |
| Autonomous & Payload Control | Takeoff/Land/Waypoints/Geofence + PTZ camera | `MissionPlannerView` + `GremsyVioLink` | Implemented |
| Local Recording & Snapshots | MP4/AVI recording + snapshot + CSV event correlation | `VideoManager` + `CompanyCsvLogger` | Implemented |
| GCS CSV File | All autopilot, GPS, baro, mag, gimbal, LRF, FOV fields | Inspect generated `.csv` header & rows | Implemented |
| UDP LAN Telemetry Output | UDP socket broadcast to configured IP/port | `CompanyDataOutput` + UDP listener check | Implemented (`IZI_TEST_TELEMETRY_V1` schema) |
| Failsafe Routines | Auto-RTH on low battery / link loss / geofence + E-STOP | `SafetyFailsafesModal` + `TopBar` E-STOP | Implemented |
