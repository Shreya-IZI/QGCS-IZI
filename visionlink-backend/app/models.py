"""SQLAlchemy ORM models for IZI VisionLink (PostgreSQL+TimescaleDB & SQLite)."""

from __future__ import annotations

import uuid
from datetime import datetime, timezone
from typing import Any

from sqlalchemy import (
    BigInteger,
    DateTime,
    Float,
    ForeignKey,
    Index,
    Integer,
    JSON,
    String,
    Text,
    UniqueConstraint,
    Uuid,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base

# Use native JSONB on PostgreSQL and standard JSON on SQLite.
JsonDoc = JSON().with_variant(JSONB(), "postgresql")


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _new_uuid() -> str:
    return str(uuid.uuid4())


class RolePermission(Base):
    """Role definitions and granted permission scopes."""

    __tablename__ = "roles_permissions"

    role_name: Mapped[str] = mapped_column(String(32), primary_key=True)
    display_name: Mapped[str] = mapped_column(String(64), nullable=False)
    permissions: Mapped[list[str]] = mapped_column(JsonDoc, nullable=False, default=list)
    description: Mapped[str] = mapped_column(Text, nullable=False, default="")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, default=_utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow)


class User(Base):
    """Registered operator, analyst, viewer, or administrator account."""

    __tablename__ = "users"

    id: Mapped[str] = mapped_column(Uuid(as_uuid=False), primary_key=True, default=_new_uuid)
    username: Mapped[str] = mapped_column(String(64), unique=True, nullable=False, index=True)
    email: Mapped[str] = mapped_column(String(255), unique=True, nullable=False, index=True)
    password_hash: Mapped[str] = mapped_column(Text, nullable=False)
    role_name: Mapped[str] = mapped_column(
        String(32),
        ForeignKey("roles_permissions.role_name", onupdate="CASCADE"),
        nullable=False,
        default="operator",
    )
    status: Mapped[str] = mapped_column(String(20), nullable=False, default="active")
    full_name: Mapped[str] = mapped_column(String(120), nullable=False, default="")
    last_login_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, default=_utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow)

    role: Mapped[RolePermission] = relationship("RolePermission")


class UavRegistry(Base):
    """Central registry of UAV airframes and their latest known status."""

    __tablename__ = "uav_registry"

    id: Mapped[str] = mapped_column(Uuid(as_uuid=False), primary_key=True, default=_new_uuid)
    serial_number: Mapped[str] = mapped_column(String(64), unique=True, nullable=False, index=True)
    callsign: Mapped[str] = mapped_column(String(64), nullable=False)
    model: Mapped[str] = mapped_column(String(64), nullable=False, default="Multirotor")
    firmware: Mapped[str] = mapped_column(String(32), nullable=False, default="ArduPilot")
    owner_id: Mapped[str | None] = mapped_column(Uuid(as_uuid=False), ForeignKey("users.id", ondelete="SET NULL"), nullable=True, index=True)
    status: Mapped[str] = mapped_column(String(20), nullable=False, default="offline")
    battery_pct: Mapped[float | None] = mapped_column(Float, nullable=True)
    last_lat: Mapped[float | None] = mapped_column(Float, nullable=True)
    last_lon: Mapped[float | None] = mapped_column(Float, nullable=True)
    last_alt_m: Mapped[float | None] = mapped_column(Float, nullable=True)
    last_seen_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    metadata_json: Mapped[dict[str, Any]] = mapped_column("metadata", JsonDoc, nullable=False, default=dict)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, default=_utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow)


class Mission(Base):
    """Mission plan metadata; waypoints live in mission_waypoints."""

    __tablename__ = "missions"

    id: Mapped[str] = mapped_column(Uuid(as_uuid=False), primary_key=True, default=_new_uuid)
    owner_id: Mapped[str] = mapped_column(Uuid(as_uuid=False), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    uav_id: Mapped[str | None] = mapped_column(Uuid(as_uuid=False), ForeignKey("uav_registry.id", ondelete="SET NULL"), nullable=True, index=True)
    name: Mapped[str] = mapped_column(String(140), nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False, default="")
    status: Mapped[str] = mapped_column(String(24), nullable=False, default="planned")
    client_id: Mapped[str | None] = mapped_column(String(64), nullable=True)
    client_version: Mapped[int] = mapped_column(Integer, nullable=False, default=1)
    client_updated_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    metadata_json: Mapped[dict[str, Any]] = mapped_column("metadata", JsonDoc, nullable=False, default=dict)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, default=_utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow)

    waypoints: Mapped[list[MissionWaypoint]] = relationship(
        "MissionWaypoint",
        back_populates="mission",
        cascade="all, delete-orphan",
        order_by="MissionWaypoint.seq",
    )


class MissionWaypoint(Base):
    """Ordered waypoint belonging to a mission."""

    __tablename__ = "mission_waypoints"
    __table_args__ = (UniqueConstraint("mission_id", "seq", name="uq_mission_waypoint_seq"),)

    id: Mapped[str] = mapped_column(Uuid(as_uuid=False), primary_key=True, default=_new_uuid)
    mission_id: Mapped[str] = mapped_column(Uuid(as_uuid=False), ForeignKey("missions.id", ondelete="CASCADE"), nullable=False, index=True)
    seq: Mapped[int] = mapped_column(Integer, nullable=False)
    command: Mapped[str] = mapped_column(String(40), nullable=False, default="WAYPOINT")
    lat: Mapped[float] = mapped_column(Float, nullable=False)
    lon: Mapped[float] = mapped_column(Float, nullable=False)
    alt_m: Mapped[float] = mapped_column(Float, nullable=False, default=0.0)
    params: Mapped[dict[str, Any]] = mapped_column(JsonDoc, nullable=False, default=dict)

    mission: Mapped[Mission] = relationship("Mission", back_populates="waypoints")


class FlightSession(Base):
    """Flight execution metadata referencing object/file storage for logs and video."""

    __tablename__ = "flight_sessions"

    id: Mapped[str] = mapped_column(Uuid(as_uuid=False), primary_key=True, default=_new_uuid)
    mission_id: Mapped[str | None] = mapped_column(Uuid(as_uuid=False), ForeignKey("missions.id", ondelete="SET NULL"), nullable=True, index=True)
    uav_id: Mapped[str | None] = mapped_column(Uuid(as_uuid=False), ForeignKey("uav_registry.id", ondelete="SET NULL"), nullable=True, index=True)
    pilot_id: Mapped[str] = mapped_column(Uuid(as_uuid=False), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    status: Mapped[str] = mapped_column(String(24), nullable=False, default="active")
    started_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, default=_utcnow)
    ended_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    duration_s: Mapped[float | None] = mapped_column(Float, nullable=True)
    max_alt_m: Mapped[float | None] = mapped_column(Float, nullable=True)
    distance_m: Mapped[float | None] = mapped_column(Float, nullable=True)
    log_storage_uri: Mapped[str | None] = mapped_column(Text, nullable=True)
    log_format: Mapped[str | None] = mapped_column(String(16), nullable=True)
    log_size_bytes: Mapped[int | None] = mapped_column(BigInteger, nullable=True)
    log_sha256: Mapped[str | None] = mapped_column(String(64), nullable=True)
    video_storage_uri: Mapped[str | None] = mapped_column(Text, nullable=True)
    summary: Mapped[dict[str, Any]] = mapped_column(JsonDoc, nullable=False, default=dict)
    client_id: Mapped[str | None] = mapped_column(String(64), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, default=_utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, default=_utcnow, onupdate=_utcnow)


class TelemetryRecord(Base):
    """High-frequency time-series telemetry (TimescaleDB hypertable in PostgreSQL)."""

    __tablename__ = "telemetry_records"
    __table_args__ = (
        Index("idx_telemetry_session_time", "session_id", "recorded_at"),
        Index("idx_telemetry_uav_time", "uav_id", "recorded_at"),
    )

    recorded_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), primary_key=True)
    session_id: Mapped[str] = mapped_column(
        Uuid(as_uuid=False),
        ForeignKey("flight_sessions.id", ondelete="CASCADE"),
        primary_key=True,
    )
    seq: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    uav_id: Mapped[str | None] = mapped_column(Uuid(as_uuid=False), ForeignKey("uav_registry.id", ondelete="SET NULL"), nullable=True)
    lat: Mapped[float | None] = mapped_column(Float, nullable=True)
    lon: Mapped[float | None] = mapped_column(Float, nullable=True)
    alt_amsl_m: Mapped[float | None] = mapped_column(Float, nullable=True)
    alt_rel_m: Mapped[float | None] = mapped_column(Float, nullable=True)
    ground_speed_mps: Mapped[float | None] = mapped_column(Float, nullable=True)
    climb_rate_mps: Mapped[float | None] = mapped_column(Float, nullable=True)
    roll_deg: Mapped[float | None] = mapped_column(Float, nullable=True)
    pitch_deg: Mapped[float | None] = mapped_column(Float, nullable=True)
    yaw_deg: Mapped[float | None] = mapped_column(Float, nullable=True)
    gimbal_pitch_deg: Mapped[float | None] = mapped_column(Float, nullable=True)
    gimbal_roll_deg: Mapped[float | None] = mapped_column(Float, nullable=True)
    gimbal_yaw_deg: Mapped[float | None] = mapped_column(Float, nullable=True)
    lrf_dist_m: Mapped[float | None] = mapped_column(Float, nullable=True)
    baro_pressure_hpa: Mapped[float | None] = mapped_column(Float, nullable=True)
    mag_x_mg: Mapped[float | None] = mapped_column(Float, nullable=True)
    mag_y_mg: Mapped[float | None] = mapped_column(Float, nullable=True)
    mag_z_mg: Mapped[float | None] = mapped_column(Float, nullable=True)
    satellites: Mapped[int | None] = mapped_column(Integer, nullable=True)
    hdop: Mapped[float | None] = mapped_column(Float, nullable=True)
    vdop: Mapped[float | None] = mapped_column(Float, nullable=True)
    battery_pct: Mapped[float | None] = mapped_column(Float, nullable=True)
    extra: Mapped[dict[str, Any]] = mapped_column(JsonDoc, nullable=False, default=dict)


class AiDetectionEvent(Base):
    """AI detection event (e.g., sea splash or object detection) with geolocation."""

    __tablename__ = "ai_detection_events"

    id: Mapped[str] = mapped_column(Uuid(as_uuid=False), primary_key=True, default=_new_uuid)
    session_id: Mapped[str | None] = mapped_column(Uuid(as_uuid=False), ForeignKey("flight_sessions.id", ondelete="SET NULL"), nullable=True, index=True)
    uav_id: Mapped[str | None] = mapped_column(Uuid(as_uuid=False), ForeignKey("uav_registry.id", ondelete="SET NULL"), nullable=True, index=True)
    detected_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, default=_utcnow)
    event_type: Mapped[str] = mapped_column(String(64), nullable=False, index=True)
    confidence: Mapped[float] = mapped_column(Float, nullable=False)
    lat: Mapped[float | None] = mapped_column(Float, nullable=True)
    lon: Mapped[float | None] = mapped_column(Float, nullable=True)
    alt_m: Mapped[float | None] = mapped_column(Float, nullable=True)
    bbox: Mapped[dict[str, Any] | None] = mapped_column(JsonDoc, nullable=True)
    snapshot_uri: Mapped[str | None] = mapped_column(Text, nullable=True)
    metadata_json: Mapped[dict[str, Any]] = mapped_column("metadata", JsonDoc, nullable=False, default=dict)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, default=_utcnow)


class SyncStatus(Base):
    """Tracks idempotent offline-to-cloud synchronization per client and entity."""

    __tablename__ = "sync_status"
    __table_args__ = (
        UniqueConstraint("client_id", "entity_type", "entity_id", name="uq_sync_client_entity"),
        UniqueConstraint("idempotency_key", name="uq_sync_idempotency_key"),
    )

    id: Mapped[str] = mapped_column(Uuid(as_uuid=False), primary_key=True, default=_new_uuid)
    client_id: Mapped[str] = mapped_column(String(64), nullable=False, index=True)
    user_id: Mapped[str | None] = mapped_column(Uuid(as_uuid=False), ForeignKey("users.id", ondelete="CASCADE"), nullable=True, index=True)
    entity_type: Mapped[str] = mapped_column(String(40), nullable=False)
    entity_id: Mapped[str] = mapped_column(Uuid(as_uuid=False), nullable=False)
    idempotency_key: Mapped[str] = mapped_column(String(128), nullable=False)
    client_version: Mapped[int] = mapped_column(Integer, nullable=False, default=1)
    sync_state: Mapped[str] = mapped_column(String(20), nullable=False, default="synced")
    last_error: Mapped[str] = mapped_column(Text, nullable=False, default="")
    synced_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, default=_utcnow)


DEFAULT_ROLES: list[dict[str, Any]] = [
    {
        "role_name": "admin",
        "display_name": "Administrator",
        "description": "Full fleet and system administration access",
        "permissions": [
            "users:read", "users:write",
            "uavs:read", "uavs:write",
            "missions:read", "missions:write",
            "sessions:read", "sessions:write",
            "telemetry:read", "telemetry:write",
            "detections:read", "detections:write",
            "sync:read", "sync:write",
            "reports:read",
        ],
    },
    {
        "role_name": "operator",
        "display_name": "Operator",
        "description": "UAV pilot and mission planning operator",
        "permissions": [
            "uavs:read", "uavs:write",
            "missions:read", "missions:write",
            "sessions:read", "sessions:write",
            "telemetry:read", "telemetry:write",
            "detections:read", "detections:write",
            "sync:read", "sync:write",
        ],
    },
    {
        "role_name": "analyst",
        "display_name": "Analyst",
        "description": "Read-only access to missions, telemetry, detections, and reports",
        "permissions": [
            "uavs:read", "missions:read", "sessions:read",
            "telemetry:read", "detections:read", "reports:read",
        ],
    },
    {
        "role_name": "viewer",
        "display_name": "Viewer",
        "description": "Basic dashboard viewer",
        "permissions": ["uavs:read", "missions:read", "sessions:read", "detections:read"],
    },
]
