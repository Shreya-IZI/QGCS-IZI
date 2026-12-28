-- ============================================================================
-- IZI VisionLink — Local Offline Schema (SQLite 3)
-- Migration: 001_init.sql
--
-- Used inside Custom QGroundControl (`QGCS-IZI`) via QGCSqlHelper (WAL mode,
-- foreign_keys = ON). Stores offline missions, settings, flight metadata,
-- batched telemetry spool, AI detection events, and an idempotent sync outbox.
-- ============================================================================

PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
PRAGMA foreign_keys = ON;
PRAGMA user_version = 1;

-- Offline application / operator settings
CREATE TABLE IF NOT EXISTS app_settings (
    key         TEXT PRIMARY KEY,
    value       TEXT NOT NULL,
    updated_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

-- Cached authenticated user profile for offline operation
CREATE TABLE IF NOT EXISTS local_users (
    id              TEXT PRIMARY KEY,
    username        TEXT NOT NULL UNIQUE,
    email           TEXT NOT NULL UNIQUE,
    role_name       TEXT NOT NULL DEFAULT 'operator',
    full_name       TEXT NOT NULL DEFAULT '',
    last_login_at   TEXT,
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

-- Local UAV registry cache
CREATE TABLE IF NOT EXISTS uav_cache (
    id              TEXT PRIMARY KEY,
    serial_number   TEXT NOT NULL UNIQUE,
    callsign        TEXT NOT NULL,
    model           TEXT NOT NULL DEFAULT 'Multirotor',
    firmware        TEXT NOT NULL DEFAULT 'ArduPilot',
    owner_id        TEXT,
    status          TEXT NOT NULL DEFAULT 'offline',
    battery_pct     REAL,
    last_lat        REAL,
    last_lon        REAL,
    last_alt_m      REAL,
    last_seen_at    TEXT,
    metadata_json   TEXT NOT NULL DEFAULT '{}',
    sync_state      TEXT NOT NULL DEFAULT 'pending'
                    CHECK (sync_state IN ('pending', 'synced', 'conflict', 'failed')),
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

-- Offline mission plans
CREATE TABLE IF NOT EXISTS missions (
    id                  TEXT PRIMARY KEY,
    owner_id            TEXT NOT NULL,
    uav_id              TEXT,
    name                TEXT NOT NULL,
    description         TEXT NOT NULL DEFAULT '',
    status              TEXT NOT NULL DEFAULT 'planned'
                        CHECK (status IN ('draft', 'planned', 'uploaded', 'active', 'completed', 'aborted')),
    client_version      INTEGER NOT NULL DEFAULT 1,
    completed_at        TEXT,
    metadata_json       TEXT NOT NULL DEFAULT '{}',
    sync_state          TEXT NOT NULL DEFAULT 'pending'
                        CHECK (sync_state IN ('pending', 'synced', 'conflict', 'failed')),
    created_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_local_missions_owner_updated
    ON missions (owner_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_local_missions_sync
    ON missions (sync_state);

-- Ordered mission waypoints
CREATE TABLE IF NOT EXISTS mission_waypoints (
    id              TEXT PRIMARY KEY,
    mission_id      TEXT NOT NULL REFERENCES missions(id) ON DELETE CASCADE,
    seq             INTEGER NOT NULL CHECK (seq >= 1),
    command         TEXT NOT NULL DEFAULT 'WAYPOINT',
    lat             REAL NOT NULL CHECK (lat >= -90 AND lat <= 90),
    lon             REAL NOT NULL CHECK (lon >= -180 AND lon <= 180),
    alt_m           REAL NOT NULL DEFAULT 0,
    params_json     TEXT NOT NULL DEFAULT '{}',
    UNIQUE (mission_id, seq)
);

CREATE INDEX IF NOT EXISTS idx_local_waypoints_mission_seq
    ON mission_waypoints (mission_id, seq);

-- Flight session metadata (binary .bin/.tlog/.csv/video stay on local disk)
CREATE TABLE IF NOT EXISTS flight_sessions (
    id                  TEXT PRIMARY KEY,
    mission_id          TEXT REFERENCES missions(id) ON DELETE SET NULL,
    uav_id              TEXT,
    pilot_id            TEXT NOT NULL,
    status              TEXT NOT NULL DEFAULT 'active'
                        CHECK (status IN ('active', 'completed', 'aborted', 'failed')),
    started_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    ended_at            TEXT,
    duration_s          REAL,
    max_alt_m           REAL,
    distance_m          REAL,
    local_log_path      TEXT,
    log_format          TEXT,
    log_size_bytes      INTEGER,
    log_sha256          TEXT,
    remote_log_uri      TEXT,
    local_video_path    TEXT,
    summary_json        TEXT NOT NULL DEFAULT '{}',
    sync_state          TEXT NOT NULL DEFAULT 'pending'
                        CHECK (sync_state IN ('pending', 'synced', 'conflict', 'failed')),
    created_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_local_sessions_started
    ON flight_sessions (started_at DESC);
CREATE INDEX IF NOT EXISTS idx_local_sessions_sync
    ON flight_sessions (sync_state);

-- High-frequency telemetry spool waiting for batched upload to FastAPI/TimescaleDB
CREATE TABLE IF NOT EXISTS telemetry_spool (
    id                  INTEGER PRIMARY KEY AUTOINCREMENT,
    session_id          TEXT NOT NULL REFERENCES flight_sessions(id) ON DELETE CASCADE,
    seq                 INTEGER NOT NULL,
    recorded_at         TEXT NOT NULL,
    uav_id              TEXT,
    lat                 REAL,
    lon                 REAL,
    alt_amsl_m          REAL,
    alt_rel_m           REAL,
    ground_speed_mps    REAL,
    climb_rate_mps      REAL,
    roll_deg            REAL,
    pitch_deg           REAL,
    yaw_deg             REAL,
    gimbal_pitch_deg    REAL,
    gimbal_roll_deg     REAL,
    gimbal_yaw_deg      REAL,
    lrf_dist_m          REAL,
    baro_pressure_hpa   REAL,
    mag_x_mg            REAL,
    mag_y_mg            REAL,
    mag_z_mg            REAL,
    satellites          INTEGER,
    hdop                REAL,
    vdop                REAL,
    battery_pct         REAL,
    extra_json          TEXT NOT NULL DEFAULT '{}',
    uploaded            INTEGER NOT NULL DEFAULT 0 CHECK (uploaded IN (0, 1)),
    UNIQUE (session_id, seq)
);

CREATE INDEX IF NOT EXISTS idx_local_telemetry_pending
    ON telemetry_spool (uploaded, session_id, seq);

-- Local AI detection events (e.g. sea splash, target detection)
CREATE TABLE IF NOT EXISTS ai_detection_events (
    id                  TEXT PRIMARY KEY,
    session_id          TEXT REFERENCES flight_sessions(id) ON DELETE SET NULL,
    uav_id              TEXT,
    detected_at         TEXT NOT NULL,
    event_type          TEXT NOT NULL,
    confidence          REAL NOT NULL CHECK (confidence >= 0 AND confidence <= 1),
    lat                 REAL,
    lon                 REAL,
    alt_m               REAL,
    bbox_json           TEXT,
    local_snapshot_path TEXT,
    remote_snapshot_uri TEXT,
    metadata_json       TEXT NOT NULL DEFAULT '{}',
    sync_state          TEXT NOT NULL DEFAULT 'pending'
                        CHECK (sync_state IN ('pending', 'synced', 'conflict', 'failed')),
    created_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_local_detections_sync
    ON ai_detection_events (sync_state, detected_at DESC);

-- Transactional outbox for automatic background synchronization
CREATE TABLE IF NOT EXISTS sync_queue (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    idempotency_key TEXT NOT NULL UNIQUE,
    entity_type     TEXT NOT NULL
                    CHECK (entity_type IN ('mission', 'flight_session', 'uav', 'telemetry_batch', 'ai_detection')),
    entity_id       TEXT NOT NULL,
    operation       TEXT NOT NULL DEFAULT 'upsert'
                    CHECK (operation IN ('upsert', 'delete')),
    payload_json    TEXT NOT NULL,
    client_version  INTEGER NOT NULL DEFAULT 1,
    status          TEXT NOT NULL DEFAULT 'pending'
                    CHECK (status IN ('pending', 'in_flight', 'synced', 'failed', 'conflict')),
    retry_count     INTEGER NOT NULL DEFAULT 0,
    next_retry_at   TEXT,
    last_error      TEXT NOT NULL DEFAULT '',
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_sync_queue_ready
    ON sync_queue (status, next_retry_at, id);

-- Per-entity sync status watermark
CREATE TABLE IF NOT EXISTS sync_status (
    entity_type     TEXT NOT NULL,
    entity_id       TEXT NOT NULL,
    client_version  INTEGER NOT NULL DEFAULT 1,
    last_synced_at  TEXT,
    sync_state      TEXT NOT NULL DEFAULT 'pending',
    last_error      TEXT NOT NULL DEFAULT '',
    PRIMARY KEY (entity_type, entity_id)
);
