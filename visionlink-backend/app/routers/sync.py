"""Offline-to-cloud idempotent batch synchronization endpoints."""

from __future__ import annotations

from datetime import datetime, timezone

from fastapi import APIRouter, Depends, Query
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import (
    AiDetectionEvent,
    FlightSession,
    Mission,
    MissionWaypoint,
    SyncStatus,
    UavRegistry,
    User,
)
from app.schemas import SyncOperationIn, SyncOperationResult, SyncPushRequest, SyncPushResponse, SyncStatusOut
from app.security import get_current_user, get_db, require_roles

router = APIRouter(prefix="/api/v1/sync", tags=["sync"])


def _apply_mission_op(db: Session, user: User, client_id: str, op: SyncOperationIn) -> tuple[str, str]:
    existing = db.get(Mission, op.entity_id)
    if op.operation == "delete":
        if existing is not None:
            if user.role_name != "admin" and existing.owner_id != user.id:
                return "failed", "Not authorized to delete mission."
            db.delete(existing)
        return "synced", ""

    if existing is not None and existing.client_version > op.client_version:
        return "conflict", f"Server version ({existing.client_version}) is newer than client ({op.client_version})."

    name = str(op.payload.get("name") or "Synced Mission")[:140]
    status_val = str(op.payload.get("status") or "planned")
    waypoints = op.payload.get("waypoints") or []

    if existing is None:
        mission = Mission(
            id=op.entity_id,
            owner_id=user.id,
            uav_id=op.payload.get("uav_id"),
            name=name,
            description=str(op.payload.get("description") or ""),
            status=status_val,
            client_id=client_id,
            client_version=op.client_version,
            completed_at=datetime.now(timezone.utc) if status_val == "completed" else None,
            metadata_json=op.payload.get("metadata") or {},
        )
        db.add(mission)
        db.flush()
    else:
        if user.role_name != "admin" and existing.owner_id != user.id:
            return "failed", "Not authorized to update mission."
        existing.name = name
        existing.description = str(op.payload.get("description") or existing.description)
        existing.status = status_val
        existing.client_id = client_id
        existing.client_version = op.client_version
        existing.metadata_json = op.payload.get("metadata") or existing.metadata_json
        if status_val == "completed" and existing.completed_at is None:
            existing.completed_at = datetime.now(timezone.utc)
        existing.waypoints.clear()
        mission = existing
        db.flush()

    for idx, wp in enumerate(waypoints[:1000], start=1):
        lat = float(wp["lat"])
        lon = float(wp["lon"])
        if not (-90.0 <= lat <= 90.0 and -180.0 <= lon <= 180.0):
            return "failed", f"Invalid waypoint coordinate at index {idx}."
        mission.waypoints.append(
            MissionWaypoint(
                seq=int(wp.get("seq") or idx),
                command=str(wp.get("command") or "WAYPOINT")[:40],
                lat=lat,
                lon=lon,
                alt_m=float(wp.get("alt_m") or 0.0),
                params=wp.get("params") or {},
            )
        )
    return "synced", ""


def _apply_session_op(db: Session, user: User, client_id: str, op: SyncOperationIn) -> tuple[str, str]:
    existing = db.get(FlightSession, op.entity_id)
    if op.operation == "delete":
        if existing is not None:
            if user.role_name != "admin" and existing.pilot_id != user.id:
                return "failed", "Not authorized to delete session."
            db.delete(existing)
        return "synced", ""

    if existing is None:
        session_obj = FlightSession(
            id=op.entity_id,
            mission_id=op.payload.get("mission_id"),
            uav_id=op.payload.get("uav_id"),
            pilot_id=user.id,
            status=str(op.payload.get("status") or "completed"),
            duration_s=op.payload.get("duration_s"),
            max_alt_m=op.payload.get("max_alt_m"),
            distance_m=op.payload.get("distance_m"),
            summary=op.payload.get("summary") or {},
            client_id=client_id,
        )
        db.add(session_obj)
    else:
        if user.role_name != "admin" and existing.pilot_id != user.id:
            return "failed", "Not authorized to update session."
        if "status" in op.payload:
            existing.status = str(op.payload["status"])
        if "summary" in op.payload and isinstance(op.payload["summary"], dict):
            existing.summary = op.payload["summary"]
    return "synced", ""


def _apply_detection_op(db: Session, op: SyncOperationIn) -> tuple[str, str]:
    existing = db.get(AiDetectionEvent, op.entity_id)
    if op.operation == "delete":
        if existing is not None:
            db.delete(existing)
        return "synced", ""
    if existing is not None:
        return "synced", ""
    event = AiDetectionEvent(
        id=op.entity_id,
        session_id=op.payload.get("session_id"),
        uav_id=op.payload.get("uav_id"),
        event_type=str(op.payload.get("event_type") or "detection")[:64],
        confidence=float(op.payload.get("confidence") or 0.0),
        lat=op.payload.get("lat"),
        lon=op.payload.get("lon"),
        alt_m=op.payload.get("alt_m"),
        bbox=op.payload.get("bbox"),
        snapshot_uri=op.payload.get("snapshot_uri"),
        metadata_json=op.payload.get("metadata") or {},
    )
    db.add(event)
    return "synced", ""


def _apply_uav_op(db: Session, user: User, op: SyncOperationIn) -> tuple[str, str]:
    existing = db.get(UavRegistry, op.entity_id)
    if op.operation == "delete":
        if existing is not None:
            db.delete(existing)
        return "synced", ""
    serial = str(op.payload.get("serial_number") or "").strip()
    if not serial:
        return "failed", "UAV serial_number is required."
    if existing is None:
        db.add(
            UavRegistry(
                id=op.entity_id,
                serial_number=serial,
                callsign=str(op.payload.get("callsign") or serial)[:64],
                model=str(op.payload.get("model") or "Multirotor")[:64],
                firmware=str(op.payload.get("firmware") or "ArduPilot")[:32],
                owner_id=user.id,
                status=str(op.payload.get("status") or "offline")[:20],
                battery_pct=op.payload.get("battery_pct"),
                metadata_json=op.payload.get("metadata") or {},
            )
        )
    else:
        existing.callsign = str(op.payload.get("callsign") or existing.callsign)[:64]
        existing.status = str(op.payload.get("status") or existing.status)[:20]
    return "synced", ""


@router.post("/push", response_model=SyncPushResponse)
def push_sync_batch(
    payload: SyncPushRequest,
    user: User = Depends(require_roles("admin", "operator")),
    db: Session = Depends(get_db),
) -> SyncPushResponse:
    """Process an offline outbox batch idempotently using idempotency keys."""
    results: list[SyncOperationResult] = []
    counts = {"synced": 0, "skipped": 0, "conflict": 0, "failed": 0}

    for op in payload.operations:
        seen = db.scalar(select(SyncStatus).where(SyncStatus.idempotency_key == op.idempotency_key))
        if seen is not None and seen.sync_state == "synced":
            counts["skipped"] += 1
            results.append(
                SyncOperationResult(
                    idempotency_key=op.idempotency_key,
                    entity_type=op.entity_type,
                    entity_id=op.entity_id,
                    state="skipped",
                )
            )
            continue

        try:
            with db.begin_nested():
                if op.entity_type == "mission":
                    state, error = _apply_mission_op(db, user, payload.client_id, op)
                elif op.entity_type == "flight_session":
                    state, error = _apply_session_op(db, user, payload.client_id, op)
                elif op.entity_type == "ai_detection":
                    state, error = _apply_detection_op(db, op)
                elif op.entity_type == "uav":
                    state, error = _apply_uav_op(db, user, op)
                else:
                    state, error = "failed", f"Use /api/v1/telemetry/batch for entity_type '{op.entity_type}'."

                status_row = db.scalar(
                    select(SyncStatus).where(
                        SyncStatus.client_id == payload.client_id,
                        SyncStatus.entity_type == op.entity_type,
                        SyncStatus.entity_id == op.entity_id,
                    )
                )
                now = datetime.now(timezone.utc)
                if status_row is None:
                    db.add(
                        SyncStatus(
                            client_id=payload.client_id,
                            user_id=user.id,
                            entity_type=op.entity_type,
                            entity_id=op.entity_id,
                            idempotency_key=op.idempotency_key,
                            client_version=op.client_version,
                            sync_state=state,
                            last_error=error,
                            synced_at=now,
                        )
                    )
                else:
                    status_row.idempotency_key = op.idempotency_key
                    status_row.client_version = max(status_row.client_version, op.client_version)
                    status_row.sync_state = state
                    status_row.last_error = error
                    status_row.synced_at = now
        except Exception as exc:  # noqa: BLE001
            state, error = "failed", str(exc)[:300]

        counts[state] += 1
        results.append(
            SyncOperationResult(
                idempotency_key=op.idempotency_key,
                entity_type=op.entity_type,
                entity_id=op.entity_id,
                state=state,  # type: ignore[arg-type]
                error=error,
            )
        )

    db.commit()
    return SyncPushResponse(
        client_id=payload.client_id,
        processed=len(payload.operations),
        synced=counts["synced"],
        skipped=counts["skipped"],
        conflicts=counts["conflict"],
        failed=counts["failed"],
        results=results,
    )


@router.get("/status", response_model=list[SyncStatusOut])
def list_sync_status(
    client_id: str | None = Query(default=None),
    limit: int = Query(default=100, ge=1, le=500),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[SyncStatusOut]:
    """Inspect recent synchronization status rows."""
    stmt = select(SyncStatus).order_by(SyncStatus.synced_at.desc()).limit(limit)
    if user.role_name == "operator":
        stmt = stmt.where(SyncStatus.user_id == user.id)
    if client_id is not None:
        stmt = stmt.where(SyncStatus.client_id == client_id)
    rows = db.scalars(stmt).all()
    return [SyncStatusOut.model_validate(row) for row in rows]
