-- ============================================================================
-- IZI VisionLink — Central Cloud Schema (PostgreSQL 16 + TimescaleDB)
-- Migration: 001_init.sql
--
-- Notes:
--   * High-frequency telemetry lives in a TimescaleDB hypertable
--     (`telemetry_records`), separate from relational mission tables.
--   * Large binary flight logs (.bin/.tlog/.ulg/.csv) and videos are stored
--     in object/file storage (GCS / S3 / disk); only URIs, sizes, and SHA-256
--     digests are persisted here.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS timescaledb;

-- ----------------------------------------------------------------------------
-- 1. roles_permissions
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS roles_permissions (
    role_name       VARCHAR(32) PRIMARY KEY,
    display_name    VARCHAR(64) NOT NULL,
    permissions     JSONB       NOT NULL DEFAULT '[]'::jsonb,
    description     TEXT        NOT NULL DEFAULT '',
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO roles_permissions (role_name, display_name, permissions, description)
VALUES
    ('admin',    'Administrator', '["users:read","users:write","uavs:read","uavs:write","missions:read","missions:write","sessions:read","sessions:write","telemetry:read","telemetry:write","detections:read","detections:write","sync:read","sync:write","reports:read"]'::jsonb, 'Full fleet and system administration access'),
    ('operator', 'Operator',      '["uavs:read","uavs:write","missions:read","missions:write","sessions:read","sessions:write","telemetry:read","telemetry:write","detections:read","detections:write","sync:read","sync:write"]'::jsonb, 'UAV pilot and mission planning operator'),
    ('analyst',  'Analyst',       '["uavs:read","missions:read","sessions:read","telemetry:read","detections:read","reports:read"]'::jsonb, 'Read-only access to missions, telemetry, detections, and reports'),
    ('viewer',   'Viewer',        '["uavs:read","missions:read","sessions:read","detections:read"]'::jsonb, 'Basic dashboard viewer')
ON CONFLICT (role_name) DO NOTHING;

-- ----------------------------------------------------------------------------
-- 2. users
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS users (
    id              UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    username        VARCHAR(64) NOT NULL UNIQUE,
    email           VARCHAR(255) NOT NULL UNIQUE,
    password_hash   TEXT        NOT NULL,
    role_name       VARCHAR(32) NOT NULL REFERENCES roles_permissions(role_name) ON UPDATE CASCADE,
    status          VARCHAR(20) NOT NULL DEFAULT 'active'
                    CHECK (status IN ('active', 'suspended', 'pending')),
    full_name       VARCHAR(120) NOT NULL DEFAULT '',
    last_login_at   TIMESTAMPTZ,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_users_role_status ON users (role_name, status);

-- ----------------------------------------------------------------------------
-- 3. uav_registry
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS uav_registry (
    id              UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    serial_number   VARCHAR(64) NOT NULL UNIQUE,
    callsign        VARCHAR(64) NOT NULL,
    model           VARCHAR(64) NOT NULL DEFAULT 'Multirotor',
    firmware        VARCHAR(32) NOT NULL DEFAULT 'ArduPilot'
                    CHECK (firmware IN ('ArduPilot', 'PX4', 'Custom', 'Unknown')),
    owner_id        UUID        REFERENCES users(id) ON DELETE SET NULL,
    status          VARCHAR(20) NOT NULL DEFAULT 'offline'
                    CHECK (status IN ('offline', 'ready', 'flying', 'maintenance', 'retired')),
    battery_pct     DOUBLE PRECISION CHECK (battery_pct IS NULL OR (battery_pct >= 0 AND battery_pct <= 100)),
    last_lat        DOUBLE PRECISION CHECK (last_lat IS NULL OR (last_lat >= -90 AND last_lat <= 90)),
    last_lon        DOUBLE PRECISION CHECK (last_lon IS NULL OR (last_lon >= -180 AND last_lon <= 180)),
    last_alt_m      DOUBLE PRECISION,
    last_seen_at    TIMESTAMPTZ,
    metadata        JSONB       NOT NULL DEFAULT '{}'::jsonb,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_uav_registry_owner_status ON uav_registry (owner_id, status);
CREATE INDEX IF NOT EXISTS idx_uav_registry_last_seen ON uav_registry (last_seen_at DESC);

-- ----------------------------------------------------------------------------
-- 4. missions
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS missions (
    id                  UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    owner_id            UUID        NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    uav_id              UUID        REFERENCES uav_registry(id) ON DELETE SET NULL,
    name                VARCHAR(140) NOT NULL,
    description         TEXT        NOT NULL DEFAULT '',
    status              VARCHAR(24) NOT NULL DEFAULT 'planned'
                        CHECK (status IN ('draft', 'planned', 'uploaded', 'active', 'completed', 'aborted')),
    client_id           VARCHAR(64),
    client_version      INTEGER     NOT NULL DEFAULT 1,
    client_updated_at   TIMESTAMPTZ,
    completed_at        TIMESTAMPTZ,
    metadata            JSONB       NOT NULL DEFAULT '{}'::jsonb,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_missions_owner_updated ON missions (owner_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_missions_uav_status ON missions (uav_id, status);

-- ----------------------------------------------------------------------------
-- 5. mission_waypoints
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS mission_waypoints (
    id              UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    mission_id      UUID        NOT NULL REFERENCES missions(id) ON DELETE CASCADE,
    seq             INTEGER     NOT NULL CHECK (seq >= 1),
    command         VARCHAR(40) NOT NULL DEFAULT 'WAYPOINT',
    lat             DOUBLE PRECISION NOT NULL CHECK (lat >= -90 AND lat <= 90),
    lon             DOUBLE PRECISION NOT NULL CHECK (lon >= -180 AND lon <= 180),
    alt_m           DOUBLE PRECISION NOT NULL DEFAULT 0,
    params          JSONB       NOT NULL DEFAULT '{}'::jsonb,
    UNIQUE (mission_id, seq)
);

CREATE INDEX IF NOT EXISTS idx_mission_waypoints_mission_seq ON mission_waypoints (mission_id, seq);

-- ----------------------------------------------------------------------------
-- 6. flight_sessions
--    Stores metadata & URIs to external object/disk storage (no raw BLOBs).
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS flight_sessions (
    id                  UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    mission_id          UUID        REFERENCES missions(id) ON DELETE SET NULL,
    uav_id              UUID        REFERENCES uav_registry(id) ON DELETE SET NULL,
    pilot_id            UUID        NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    status              VARCHAR(24) NOT NULL DEFAULT 'active'
                        CHECK (status IN ('active', 'completed', 'aborted', 'failed')),
    started_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    ended_at            TIMESTAMPTZ,
    duration_s          DOUBLE PRECISION CHECK (duration_s IS NULL OR duration_s >= 0),
    max_alt_m           DOUBLE PRECISION,
    distance_m          DOUBLE PRECISION,
    log_storage_uri     TEXT,
    log_format          VARCHAR(16),
    log_size_bytes      BIGINT CHECK (log_size_bytes IS NULL OR log_size_bytes >= 0),
    log_sha256          VARCHAR(64),
    video_storage_uri   TEXT,
    summary             JSONB       NOT NULL DEFAULT '{}'::jsonb,
    client_id           VARCHAR(64),
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_flight_sessions_pilot_started ON flight_sessions (pilot_id, started_at DESC);
CREATE INDEX IF NOT EXISTS idx_flight_sessions_uav_started ON flight_sessions (uav_id, started_at DESC);
CREATE INDEX IF NOT EXISTS idx_flight_sessions_mission ON flight_sessions (mission_id);

-- ----------------------------------------------------------------------------
-- 7. telemetry_records (TimescaleDB Hypertable)
--    High-frequency time-series separated from relational mission tables.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS telemetry_records (
    recorded_at         TIMESTAMPTZ NOT NULL,
    session_id          UUID        NOT NULL REFERENCES flight_sessions(id) ON DELETE CASCADE,
    seq                 BIGINT      NOT NULL,
    uav_id              UUID        REFERENCES uav_registry(id) ON DELETE SET NULL,
    lat                 DOUBLE PRECISION CHECK (lat IS NULL OR (lat >= -90 AND lat <= 90)),
    lon                 DOUBLE PRECISION CHECK (lon IS NULL OR (lon >= -180 AND lon <= 180)),
    alt_amsl_m          DOUBLE PRECISION,
    alt_rel_m           DOUBLE PRECISION,
    ground_speed_mps    DOUBLE PRECISION,
    climb_rate_mps      DOUBLE PRECISION,
    roll_deg            DOUBLE PRECISION,
    pitch_deg           DOUBLE PRECISION,
    yaw_deg             DOUBLE PRECISION,
    gimbal_pitch_deg    DOUBLE PRECISION,
    gimbal_roll_deg     DOUBLE PRECISION,
    gimbal_yaw_deg      DOUBLE PRECISION,
    lrf_dist_m          DOUBLE PRECISION,
    baro_pressure_hpa   DOUBLE PRECISION,
    mag_x_mg            DOUBLE PRECISION,
    mag_y_mg            DOUBLE PRECISION,
    mag_z_mg            DOUBLE PRECISION,
    satellites          INTEGER,
    hdop                DOUBLE PRECISION,
    vdop                DOUBLE PRECISION,
    battery_pct         DOUBLE PRECISION,
    extra               JSONB       NOT NULL DEFAULT '{}'::jsonb,
    PRIMARY KEY (recorded_at, session_id, seq)
);

SELECT create_hypertable(
    'telemetry_records',
    'recorded_at',
    chunk_time_interval => INTERVAL '1 day',
    if_not_exists => TRUE
);

CREATE INDEX IF NOT EXISTS idx_telemetry_session_time
    ON telemetry_records (session_id, recorded_at DESC);
CREATE INDEX IF NOT EXISTS idx_telemetry_uav_time
    ON telemetry_records (uav_id, recorded_at DESC);

-- Recommended compression policy for older chunks (uncomment on TimescaleDB prod):
-- ALTER TABLE telemetry_records SET (
--     timescaledb.compress,
--     timescaledb.compress_segmentby = 'session_id',
--     timescaledb.compress_orderby = 'recorded_at DESC, seq DESC'
-- );
-- SELECT add_compression_policy('telemetry_records', INTERVAL '7 days', if_not_exists => TRUE);

-- ----------------------------------------------------------------------------
-- 8. ai_detection_events
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS ai_detection_events (
    id              UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    session_id      UUID        REFERENCES flight_sessions(id) ON DELETE SET NULL,
    uav_id          UUID        REFERENCES uav_registry(id) ON DELETE SET NULL,
    detected_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    event_type      VARCHAR(64) NOT NULL,
    confidence      DOUBLE PRECISION NOT NULL CHECK (confidence >= 0 AND confidence <= 1),
    lat             DOUBLE PRECISION CHECK (lat IS NULL OR (lat >= -90 AND lat <= 90)),
    lon             DOUBLE PRECISION CHECK (lon IS NULL OR (lon >= -180 AND lon <= 180)),
    alt_m           DOUBLE PRECISION,
    bbox            JSONB,
    snapshot_uri    TEXT,
    metadata        JSONB       NOT NULL DEFAULT '{}'::jsonb,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_ai_detections_session_time ON ai_detection_events (session_id, detected_at DESC);
CREATE INDEX IF NOT EXISTS idx_ai_detections_type_time ON ai_detection_events (event_type, detected_at DESC);

-- ----------------------------------------------------------------------------
-- 9. sync_status
--    Tracks idempotent synchronization state per GCS client and entity.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS sync_status (
    id              UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    client_id       VARCHAR(64) NOT NULL,
    user_id         UUID        REFERENCES users(id) ON DELETE CASCADE,
    entity_type     VARCHAR(40) NOT NULL
                    CHECK (entity_type IN ('mission', 'flight_session', 'uav', 'telemetry_batch', 'ai_detection')),
    entity_id       UUID        NOT NULL,
    idempotency_key VARCHAR(128) NOT NULL,
    client_version  INTEGER     NOT NULL DEFAULT 1,
    sync_state      VARCHAR(20) NOT NULL DEFAULT 'synced'
                    CHECK (sync_state IN ('pending', 'synced', 'conflict', 'failed')),
    last_error      TEXT        NOT NULL DEFAULT '',
    synced_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (client_id, entity_type, entity_id),
    UNIQUE (idempotency_key)
);

CREATE INDEX IF NOT EXISTS idx_sync_status_user_state ON sync_status (user_id, sync_state, synced_at DESC);
