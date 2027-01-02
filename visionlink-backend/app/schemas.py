"""Pydantic request and response schemas for IZI VisionLink API."""

from __future__ import annotations

from datetime import datetime
from typing import Any, Literal

from pydantic import BaseModel, ConfigDict, Field

RoleName = Literal["admin", "operator", "analyst", "viewer"]
UavStatus = Literal["offline", "ready", "flying", "maintenance", "retired"]
FirmwareType = Literal["ArduPilot", "PX4", "Custom", "Unknown"]
MissionStatus = Literal["draft", "planned", "uploaded", "active", "completed", "aborted"]
SessionStatus = Literal["active", "completed", "aborted", "failed"]
SyncEntityType = Literal["mission", "flight_session", "uav", "telemetry_batch", "ai_detection"]


class RegisterRequest(BaseModel):
    username: str = Field(min_length=3, max_length=64, pattern=r"^[a-zA-Z0-9_.-]+$")
    email: str = Field(min_length=5, max_length=255)
    password: str = Field(min_length=8, max_length=128)
    full_name: str = Field(default="", max_length=120)


class LoginRequest(BaseModel):
    identifier: str = Field(min_length=1, max_length=255)
    password: str = Field(min_length=1, max_length=128)


class RoleOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    role_name: str
    display_name: str
    permissions: list[str]
    description: str


class UserOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    username: str
    email: str
    role_name: str
    status: str
    full_name: str
    last_login_at: datetime | None = None
    created_at: datetime


class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    expires_in: int
    user: UserOut


class UavCreate(BaseModel):
    serial_number: str = Field(min_length=1, max_length=64)
    callsign: str = Field(min_length=1, max_length=64)
    model: str = Field(default="Multirotor", max_length=64)
    firmware: FirmwareType = "ArduPilot"
    status: UavStatus = "offline"
    battery_pct: float | None = Field(default=None, ge=0.0, le=100.0)
    metadata: dict[str, Any] = Field(default_factory=dict)


class UavUpdate(BaseModel):
    callsign: str | None = Field(default=None, min_length=1, max_length=64)
    model: str | None = Field(default=None, max_length=64)
    firmware: FirmwareType | None = None
    status: UavStatus | None = None
    battery_pct: float | None = Field(default=None, ge=0.0, le=100.0)
    last_lat: float | None = Field(default=None, ge=-90.0, le=90.0)
    last_lon: float | None = Field(default=None, ge=-180.0, le=180.0)
    last_alt_m: float | None = None
    metadata: dict[str, Any] | None = None


class UavOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    serial_number: str
    callsign: str
    model: str
    firmware: str
    owner_id: str | None = None
    status: str
    battery_pct: float | None = None
    last_lat: float | None = None
    last_lon: float | None = None
    last_alt_m: float | None = None
    last_seen_at: datetime | None = None
    metadata: dict[str, Any] = Field(default_factory=dict, validation_alias="metadata_json")
    updated_at: datetime


class WaypointIn(BaseModel):
    seq: int = Field(ge=1)
    command: str = Field(default="WAYPOINT", max_length=40)
    lat: float = Field(ge=-90.0, le=90.0)
    lon: float = Field(ge=-180.0, le=180.0)
    alt_m: float = 0.0
    params: dict[str, Any] = Field(default_factory=dict)


class WaypointOut(WaypointIn):
    model_config = ConfigDict(from_attributes=True)
    id: str


class MissionCreate(BaseModel):
    id: str | None = Field(default=None, max_length=36)
    uav_id: str | None = None
    name: str = Field(min_length=1, max_length=140)
    description: str = Field(default="", max_length=2000)
    status: MissionStatus = "planned"
    client_id: str | None = Field(default=None, max_length=64)
    client_version: int = Field(default=1, ge=1)
    client_updated_at: datetime | None = None
    metadata: dict[str, Any] = Field(default_factory=dict)
    waypoints: list[WaypointIn] = Field(default_factory=list, max_length=1000)


class MissionOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    owner_id: str
    uav_id: str | None = None
    name: str
    description: str
    status: str
    client_id: str | None = None
    client_version: int
    completed_at: datetime | None = None
    metadata: dict[str, Any] = Field(default_factory=dict, validation_alias="metadata_json")
    waypoints: list[WaypointOut] = Field(default_factory=list)
    created_at: datetime
    updated_at: datetime


class SessionCreate(BaseModel):
    id: str | None = Field(default=None, max_length=36)
    mission_id: str | None = None
    uav_id: str | None = None
    status: SessionStatus = "active"
    started_at: datetime | None = None
    ended_at: datetime | None = None
    duration_s: float | None = Field(default=None, ge=0.0)
    max_alt_m: float | None = None
    distance_m: float | None = None
    summary: dict[str, Any] = Field(default_factory=dict)
    client_id: str | None = Field(default=None, max_length=64)


class SessionUpdate(BaseModel):
    status: SessionStatus | None = None
    ended_at: datetime | None = None
    duration_s: float | None = Field(default=None, ge=0.0)
    max_alt_m: float | None = None
    distance_m: float | None = None
    video_storage_uri: str | None = None
    summary: dict[str, Any] | None = None


class SessionOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    mission_id: str | None = None
    uav_id: str | None = None
    pilot_id: str
    status: str
    started_at: datetime
    ended_at: datetime | None = None
    duration_s: float | None = None
    max_alt_m: float | None = None
    distance_m: float | None = None
    log_storage_uri: str | None = None
    log_format: str | None = None
    log_size_bytes: int | None = None
    log_sha256: str | None = None
    video_storage_uri: str | None = None
    summary: dict[str, Any] = Field(default_factory=dict)
    created_at: datetime
    updated_at: datetime


class TelemetryPointIn(BaseModel):
    recorded_at: datetime
    seq: int = Field(ge=0)
    uav_id: str | None = None
    lat: float | None = Field(default=None, ge=-90.0, le=90.0)
    lon: float | None = Field(default=None, ge=-180.0, le=180.0)
    alt_amsl_m: float | None = None
    alt_rel_m: float | None = None
    ground_speed_mps: float | None = None
    climb_rate_mps: float | None = None
    roll_deg: float | None = None
    pitch_deg: float | None = None
    yaw_deg: float | None = None
    gimbal_pitch_deg: float | None = None
    gimbal_roll_deg: float | None = None
    gimbal_yaw_deg: float | None = None
    lrf_dist_m: float | None = None
    baro_pressure_hpa: float | None = None
    mag_x_mg: float | None = None
    mag_y_mg: float | None = None
    mag_z_mg: float | None = None
    satellites: int | None = Field(default=None, ge=0)
    hdop: float | None = Field(default=None, ge=0.0)
    vdop: float | None = Field(default=None, ge=0.0)
    battery_pct: float | None = Field(default=None, ge=0.0, le=100.0)
    extra: dict[str, Any] = Field(default_factory=dict)


class TelemetryBatchIn(BaseModel):
    session_id: str
    records: list[TelemetryPointIn] = Field(min_length=1, max_length=1000)


class TelemetryPointOut(TelemetryPointIn):
    model_config = ConfigDict(from_attributes=True)
    session_id: str


class TelemetryBatchResult(BaseModel):
    session_id: str
    received: int
    inserted: int
    skipped_duplicates: int


class DetectionEventIn(BaseModel):
    id: str | None = Field(default=None, max_length=36)
    session_id: str | None = None
    uav_id: str | None = None
    detected_at: datetime | None = None
    event_type: str = Field(min_length=1, max_length=64)
    confidence: float = Field(ge=0.0, le=1.0)
    lat: float | None = Field(default=None, ge=-90.0, le=90.0)
    lon: float | None = Field(default=None, ge=-180.0, le=180.0)
    alt_m: float | None = None
    bbox: dict[str, Any] | None = None
    snapshot_uri: str | None = None
    metadata: dict[str, Any] = Field(default_factory=dict)


class DetectionEventOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    session_id: str | None = None
    uav_id: str | None = None
    detected_at: datetime
    event_type: str
    confidence: float
    lat: float | None = None
    lon: float | None = None
    alt_m: float | None = None
    bbox: dict[str, Any] | None = None
    snapshot_uri: str | None = None
    metadata: dict[str, Any] = Field(default_factory=dict, validation_alias="metadata_json")


class SyncOperationIn(BaseModel):
    idempotency_key: str = Field(min_length=4, max_length=128)
    entity_type: SyncEntityType
    entity_id: str = Field(min_length=1, max_length=36)
    operation: Literal["upsert", "delete"] = "upsert"
    client_version: int = Field(default=1, ge=1)
    payload: dict[str, Any] = Field(default_factory=dict)


class SyncPushRequest(BaseModel):
    client_id: str = Field(min_length=1, max_length=64)
    operations: list[SyncOperationIn] = Field(min_length=1, max_length=200)


class SyncOperationResult(BaseModel):
    idempotency_key: str
    entity_type: str
    entity_id: str
    state: Literal["synced", "skipped", "conflict", "failed"]
    error: str = ""


class SyncPushResponse(BaseModel):
    client_id: str
    processed: int
    synced: int
    skipped: int
    conflicts: int
    failed: int
    results: list[SyncOperationResult]


class SyncStatusOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    client_id: str
    entity_type: str
    entity_id: str
    idempotency_key: str
    client_version: int
    sync_state: str
    last_error: str
    synced_at: datetime
