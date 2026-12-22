# IZI GCS — Factory & Field Acceptance Test Plan (ATP)

**Document ID:** IZI-GCS-ATP-001  
**Version:** 1.0.0  
**Scope:** Software & Hardware Integration Verification (Bench & Field)  
**Organization:** IZI Venture Private Limited  
**Date:** 2026-12-15  

---

## 1. Test Environment & Prerequisites

- **GCS Hardware:** Getac ruggedized laptop/tablet (Windows x64/ARM64 or Linux x86_64).
- **Software Build:** `IZI_GCS` v1.0.0 (`main` branch).
- **Test Bench / Field Setup:** Autopilot (Cube Orange / PX4 / ArduPilot or SITL), Gremsy VIO EO/IR gimbal + LRF, USB HID Joystick, Ethernet LAN receiver (for UDP telemetry verification).

---

## 2. Acceptance Test Cases

### Section A: Application Startup & Vehicle Connectivity
| Test ID | Test Case | Procedure | Expected Result | Pass / Fail |
| :--- | :--- | :--- | :--- | :--- |
| **ATP-01** | Clean Launch | Launch `IZI_GCS.exe` / AppImage on target Getac unit. | App opens to Home Screen within 5s with no missing DLL/QML errors. | [ ] |
| **ATP-02** | UDP/TCP Quick Connect | Enter IP/port in Home Screen / Top Bar Connect dialog and click Connect. | Top Bar transitions from `Disconnected` to `Connected` and displays vehicle mode/battery/GPS. | [ ] |
| **ATP-03** | System Readiness Strip | Open **Fly → SYSTEM**. | `DATA LINK`, `GNSS / NAV`, `POWER / BATT`, `AVIONICS / EKF` tiles show live status. | [ ] |

### Section B: 2D Mapping, Offline Maps & GIS Overlays
| Test ID | Test Case | Procedure | Expected Result | Pass / Fail |
| :--- | :--- | :--- | :--- | :--- |
| **ATP-04** | Offline Map Operation | Disconnect internet; import/load offline map in **Settings → Offline Maps**; open **Fly → MAP**. | Map tiles/raster render clearly with zero network access. | [ ] |
| **ATP-05** | Trajectory & Waypoints | Upload a 3-waypoint mission and move/fly vehicle. | Waypoints and live trajectory polyline render accurately on 2D map. | [ ] |
| **ATP-06** | Camera FOV Polygon & MTI | Point gimbal and activate target tracking/MTI. | Dynamic FOV polygon tracks gimbal yaw/pitch/FOV; MTI marker appears at target coordinate. | [ ] |

### Section C: EO/IR Camera, Thermal, Gimbal & Recording
| Test ID | Test Case | Procedure | Expected Result | Pass / Fail |
| :--- | :--- | :--- | :--- | :--- |
| **ATP-07** | Dual EO & IR Feeds | Configure EO & IR RTSP/UDP URLs; open **Fly → CAMERA**. | Primary stream and PIP card render smoothly with low latency. | [ ] |
| **ATP-08** | PIP Swap & Split View | Click PIP Swap and toggle Split View. | EO and IR swap cleanly between main view and PIP; Split View displays both side by side. | [ ] |
| **ATP-09** | Gimbal Control & Zoom | Command Pan/Tilt/Yaw via UI and USB Joystick; adjust Digital Zoom; switch Thermal Palette. | Gimbal responds smoothly; zoom and thermal palette update in real time. | [ ] |
| **ATP-10** | Video Recording & Snapshot | Start/stop recording (MP4/AVI) and capture a snapshot. | Files are saved locally; OSD shows `hh:mm:ss.zzz` drone-synced time; CSV logs `RECORD_START`/`RECORD_STOP`/`SNAPSHOT`. | [ ] |

### Section D: CSV Logging, UDP LAN Output & Joystick Persistence
| Test ID | Test Case | Procedure | Expected Result | Pass / Fail |
| :--- | :--- | :--- | :--- | :--- |
| **ATP-11** | CSV Telemetry Export | Enable logging in **Settings → Data Logging**, run 30s, open saved `.csv`. | CSV contains all header columns (`Latitude_deg` through `FOV_deg` + `EventDetails`) with valid data. | [ ] |
| **ATP-12** | UDP LAN Broadcast | Enable UDP Output to a LAN receiver IP on port `14445` at `5 Hz`. | Receiver gets `IZI_TEST_TELEMETRY_V1` JSON packets with GPS, autopilot, gimbal, LRF, baro, mag, and FOV. | [ ] |
| **ATP-13** | Joystick Mode Persistence | Set Stick Mode (e.g., Mode 2) & button mapping, click **SAVE ALL JOYSTICK SETTINGS**, restart app. | Selected mode and button assignments are retained after restart. | [ ] |

### Section E: Safety, Failsafes & E-STOP
| Test ID | Test Case | Procedure | Expected Result | Pass / Fail |
| :--- | :--- | :--- | :--- | :--- |
| **ATP-14** | Failsafe & Auto-RTH | Trigger simulated RC/link loss or low-battery failsafe. | Vehicle enters RTL/Auto-RTH as configured in `SafetyFailsafesModal`. | [ ] |
| **ATP-15** | Armed E-STOP | Arm vehicle (props off on bench) and verify Top Bar `E-STOP`. | `E-STOP` button appears only when Armed and disarms/kills motors when triggered. | [ ] |

---

## 3. Sign-Off

| Role | Name | Signature | Date |
| :--- | :--- | :--- | :--- |
| **Software Lead (IZI)** | | | |
| **QA / Test Engineer (IZI)** | | | |
| **Customer / DRDO Representative** | | | |
