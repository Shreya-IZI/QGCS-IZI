# IZI GCS — Interface Control Document (ICD)

**Document ID:** IZI-GCS-ICD-001  
**Version:** 1.0.0  
**Scope:** Vehicle Links, Gremsy VIO Payload, EO/IR Video, UDP LAN Telemetry, CSV Schema, Safe-T Tether  
**Organization:** IZI Venture Private Limited  
**Date:** 2026-12-15  

---

## 1. Autopilot & Telemetry Link Interfaces (`src/Comms/`)

| Link Type | Default Endpoint / Port | Direction | Protocol | Notes |
| :--- | :--- | :--- | :--- | :--- |
| **Standard MAVLink UDP** | Listen UDP `14550` | Bidirectional | MAVLink v2 | Primary autopilot telemetry & command link |
| **Telemetry UDP** | Listen UDP `14551` | Bidirectional | MAVLink v2 | Alternate telemetry UDP port |
| **Local TCP** | `127.0.0.1:5760` | Bidirectional | MAVLink v2 | SITL / local bridge |
| **Companion TCP** | `192.168.168.11:5760` | Bidirectional | MAVLink v2 | Onboard companion / IP radio TCP server |
| **Gremsy G1 Telemetry** | Listen UDP `14565` | Bidirectional | MAVLink v2 | Dedicated G1 telemetry preset |
| **USB / SiK Serial** | Auto-detected (`/dev/tty*`, `COMx`) | Bidirectional | MAVLink v2 | Pixhawk USB OTG & 433/915 MHz SiK radios |

---

## 2. Gremsy VIO Payload & Gimbal Interface (`GremsyVioLink`)

- **Transport:** Dedicated `QUdpSocket` (`open(host, remotePort, localPort)`), isolated from QGC `LinkManager`.
- **Target Component IDs:**
  - Camera Component: `MAV_COMP_ID_CAMERA2` (auto-updated from heartbeat)
  - Payload Management Component: `MAV_COMP_ID_USER2` (`PayloadComponentId`)
  - Gimbal Component: `MAV_COMP_ID_GIMBAL` (learned from heartbeat)
- **Reliability Parameters:** `MaxAttempts = 3`, `AckTimeoutMs = 1000 ms`, `LinkTimeoutMs = 3000 ms`.
- **Supported Operations:**
  - `setCameraParam(paramId, uint32_t value)` via `PARAM_EXT_SET` (verified with `PARAM_EXT_ACK`).
  - `sendCameraCommand(...)`, `sendPayloadCommand(...)`, `sendGimbalCommand(...)` via `COMMAND_LONG` (verified with `COMMAND_ACK`).

---

## 3. Video Stream Interfaces (`CompanyNetworkSettings` & `VideoManager`)

| Stream | Default Preset / Format | Protocol | Source |
| :--- | :--- | :--- | :--- |
| **Primary Video (UDP)** | Port `5600` (H.264 / H.265) | UDP RTP | `VideoSettings.udpUrl` |
| **Ethernet pMDDL (RTSP)** | `rtsp://127.0.0.1:...` | RTSP (TCP/UDP) | `VideoSettings.rtspUrl` |
| **Dual EO / IR Feeds** | Configurable `eoVideoUrl`, `irVideoUrl`, `thermalVideoUrl` / `thermalVideoPort` | RTSP / UDP | `CompanyNetworkSettings` |

---

## 4. UDP LAN Telemetry Broadcast (`CompanyDataOutput`)

- **Transport:** Unicast/Broadcast `QUdpSocket`
- **Default Destination Port:** `14445` (configurable IPv4 & port via `CompanyNetworkSettings`)
- **Transmit Rates:** `1 Hz`, `2 Hz`, `5 Hz` (default), `10 Hz`
- **Payload Format:** UTF-8 JSON object (`protocol: "IZI_TEST_TELEMETRY_V1"`, `icd_status: "PENDING_DRDO_ICD_SPECIFICATION"`)

### JSON Datagram Schema

```json
{
  "header": {
    "protocol": "IZI_TEST_TELEMETRY_V1",
    "icd_status": "PENDING_DRDO_ICD_SPECIFICATION",
    "timestamp_utc": "2026-12-15T11:30:00.123Z",
    "sequence_number": 42,
    "system_id": 1
  },
  "gps": {
    "valid": true,
    "latitude_deg": 21.448000,
    "longitude_deg": 87.032000,
    "alt_amsl_m": 125.4,
    "alt_rel_m": 120.0,
    "satellites": 14,
    "hdop": 0.85,
    "vdop": 1.10
  },
  "autopilot": {
    "pitch_deg": 1.2,
    "roll_deg": -0.5,
    "yaw_deg": 182.4,
    "flight_mode": "LOITER",
    "armed": true
  },
  "gimbal": {
    "available": true,
    "pitch_deg": -35.0,
    "roll_deg": 0.0,
    "yaw_deg": 180.0
  },
  "lrf": {
    "available": true,
    "distance_m": 215.6
  },
  "barometer": {
    "available": true,
    "pressure_hpa": 1008.4,
    "altitude_m": 120.0
  },
  "magnetometer": {
    "available": true,
    "mag_x_mg": 210.5,
    "mag_y_mg": -45.2,
    "mag_z_mg": 412.0
  },
  "payload": {
    "fov_deg": 48.5,
    "simulation": false,
    "model": "Gremsy VIO"
  }
}
```

---

## 5. GCS CSV Telemetry & Event Log Schema (`CompanyCsvLogger`)

Each CSV file begins with metadata lines followed by the exact header row below:

| Column | Units / Format | Description |
| :--- | :--- | :--- |
| `Timestamp` | UTC / `hh:mm:ss.zzz` | Drone-synchronized or UTC timestamp |
| `Event` | String | `TELEMETRY`, `SNAPSHOT`, `RECORD_START`, `RECORD_STOP` |
| `Latitude_deg` | Degrees | WGS84 Latitude |
| `Longitude_deg` | Degrees | WGS84 Longitude |
| `AltAMSL_m` | Meters | Altitude Above Mean Sea Level |
| `AltRel_m` | Meters | Relative Altitude above Home |
| `Satellites` | Integer | GNSS satellite count |
| `HDOP` / `VDOP` | Dimensionless | Horizontal & Vertical Dilution of Precision |
| `Pitch_deg`, `Roll_deg`, `Yaw_deg` | Degrees | Autopilot attitude |
| `GimbalPitch_deg`, `GimbalRoll_deg`, `GimbalYaw_deg` | Degrees | Gimbal attitude |
| `LRF_Distance_m` | Meters | Laser Rangefinder slant range |
| `BaroPressure_hPa` | hPa | Barometric pressure |
| `MagX_mG`, `MagY_mG`, `MagZ_mG` | milligauss | 3-axis magnetometer readings |
| `FOV_deg` | Degrees | Active camera horizontal FOV |
| `EventDetails` | String | Filename / duration metadata for snapshot & record events |

*When built with `IZI_PRODUCT_TETHERED`, 6 additional columns are included between `FOV_deg` and `EventDetails`: `TetherTension_N`, `TetherLength_m`, `StationVoltage_V`, `StationCurrent_A`, `DrumTemp_C`, `WinchStatus`.*

---

## 6. Elistair Safe-T Tether Interface (`SafeTManager`)

- **Transports (`SafeTManager::TransportType`):** `Mock (0)`, `Ethernet (1)`, `Serial (2)`.
- **Monitored Telemetry:** `tensionN` (N), `tetherLengthM` (m), `cableSpeedMps` (m/s), `stationVoltageV` (V), `stationCurrentA` (A), `stationPowerW` / `stationPowerKW`, `drumTempC` (°C), `winchStatus`, `hoverDurationSec`.
- **Alarms:** `highTensionAlarm`, `powerCutoffAlarm`, `lengthLimitAlarm`, `slackAlarm`.
