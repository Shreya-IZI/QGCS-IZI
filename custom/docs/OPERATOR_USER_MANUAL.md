# IZI GCS — Operator User Manual & Field SOP

**Document ID:** IZI-GCS-OPS-001  
**Version:** 1.0.0  
**Target Hardware:** Getac Rugged Laptop / Tablet (Windows & Linux)  
**Organization:** IZI Venture Private Limited  
**Date:** 2026-12-15  

---

## 1. Launching & Connecting to a Vehicle

### 1.1 Launch
- **Windows (Getac):** Double-click `IZI_GCS.exe` (or the Desktop/Start Menu shortcut).
- **Linux:** Run `./QGroundControl-x86_64.AppImage`.

### 1.2 Home Screen & Top Bar Quick Connect
1. From the **Home Screen**, click **Connect Vehicle** (or use the Top Bar **Disconnected / Connect Vehicle** pill at any time).
2. Select the link protocol (**UDP** or **TCP**), enter the target **IP Address** (e.g., `192.168.168.11` for TCP or local listen for UDP) and **Port** (e.g., `14550` / `14551` UDP, `5760` TCP), and click **Connect**.
3. Alternatively, open **Settings → Network & Links** to use 1-click **Fast Presets** (`+ Standard UDP (14550)`, `+ Telemetry UDP (14551)`, `+ Local TCP (127.0.0.1:5760)`, `+ Companion TCP (192.168.168.11:5760)`).

---

## 2. Dashboard Navigation (`DashboardView` & `Sidebar`)

| Module / Tab | Purpose |
| :--- | :--- |
| **Fly → MAP** | 2D tactical map with offline map tiles, aircraft position, trajectory, waypoints, live camera FOV polygon, and MTI target marker. |
| **Fly → CAMERA** | Dual EO/IR video feed, Picture-in-Picture (PIP) & split-screen toggle, digital zoom, thermal palette selector, Gremsy VIO gimbal control, recording, and snapshot capture. |
| **Fly → PFD** | Primary Flight Display (`PrimaryFlightDisplay.qml` & `AttitudeHorizonHUD.qml`) with artificial horizon, airspeed/groundspeed, altitude, heading, and flight mode. |
| **Fly → SYSTEM** | 4-tile GO/NO-GO Readiness Strip (`DATA LINK`, `GNSS / NAV`, `POWER / BATT`, `AVIONICS / EKF`), GNSS satellites/DOP, sensor health, and power bus telemetry. |
| **Plan** | Autonomous mission creation (Takeoff, Waypoints, Survey, RTL, Land) and Geofence configuration (`MissionPlannerView.qml`). |
| **Analyze / Logs** | Review saved CSV telemetry logs and `.tlog` flight logs (`FlightLogsView.qml`). |
| **Configure** | Vehicle parameters (`ParametersView.qml`) and Vehicle Setup / Calibration. |
| **Settings** | Data Logging, Network & Links, Joystick & RC, Offline Maps, and Tether (`SettingsView.qml`). |

---

## 3. Camera, Thermal (IR) & Gimbal Operation

### 3.1 Connecting EO & IR Feeds
1. Open **Settings → Network & Links**.
2. Configure **Primary RGB / EO Video** (UDP port `5600` or RTSP URL) and **Thermal / IR Video** URL/port, then click **Save**.
3. Switch to **Fly → CAMERA**.

### 3.2 PIP, Split-Screen & Thermal Palettes
- Use the **PIP Card** (`CameraPipCard.qml`) in the corner to preview the secondary feed and click **Swap** to switch EO and IR between main view and PIP.
- Enable **Split View** to monitor EO and IR side by side.
- Use the **VIO Palette Bar** to switch thermal color palettes and adjust **Digital Zoom** (`1x`–`8x`).

### 3.3 Recording & Snapshots
- Click **Record** to save local MP4/AVI video; click **Snapshot** to capture a still frame.
- Both actions automatically log a synchronized `RECORD_START`, `RECORD_STOP`, or `SNAPSHOT` event row in the active CSV telemetry log with drone-synced `hh:mm:ss.zzz` timestamps.

---

## 4. Joystick & Gimbal Control

1. Connect the USB HID controller/gamepad to the Getac laptop.
2. Open **Settings → Joystick & RC**.
3. Verify the controller appears under **Hardware Transmitter & Joystick Subsystem** and confirm live axis deflection bars move.
4. Click **Enable Joystick Flight Control (MAVLink)** (if no vehicle is connected yet, clicking arms **Auto-Enable on Connect**).
5. Select your **Transmitter Stick Mode (Mode 1–4)** and assign gimbal/payload buttons, then click **SAVE ALL JOYSTICK SETTINGS** so settings persist across restarts.

---

## 5. Offline Maps (Air-Gapped Field SOP)

1. Before deployment, open **Settings → Offline Maps** while connected to the internet to cache a map region, **or** prepare an offline map archive/raster file (`.qct`, `.zip`, `.tar.gz`, `.db`, `.tif`, `.tiff`, `.gif`).
2. In the field, click **Import Offline Map Package** in **Settings → Offline Maps** and select the package.
3. Verify the cached tiles appear in **Fly → MAP** with internet disconnected.

---

## 6. Pre-Flight Safety, Failsafes & Emergency Procedures

1. **Pre-Flight Check:** Open **Fly → SYSTEM** and confirm all 4 tiles (`DATA LINK`, `GNSS / NAV`, `POWER / BATT`, `AVIONICS / EKF`) are green (`GO`).
2. **Failsafe Configuration:** Open **Safety / Failsafes** (`SafetyFailsafesModal.qml`) to verify Auto-RTH triggers for Low Battery, RC/Data-Link Loss, and Geofence breach.
3. **In-Flight Emergency:**
   - Use **RTL** in the left Flight Control rail for autonomous Return-To-Home.
   - Use **E-STOP** (visible in the Top Bar whenever the vehicle is Armed) **only** for immediate emergency motor kill.
