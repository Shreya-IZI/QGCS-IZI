"""High-frequency batched telemetry ingestion and time-series query endpoints."""

from __future__ import annotations

from datetime import datetime

from fastapi import APIRouter, Depends, HTTPException, Query, Request, status
from sqlalchemy import select
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.dialects.sqlite import insert as sqlite_insert
from sqlalchemy.orm import Session

from app.models import FlightSession, TelemetryRecord, User
from app.schemas import TelemetryBatchIn, TelemetryBatchResult, TelemetryPointOut
from app.security import get_current_user, get_db, require_roles

router = APIRouter(prefix="/api/v1/telemetry", tags=["telemetry"])


@router.post("/batch", response_model=TelemetryBatchResult, status_code=status.HTTP_201_CREATED)
def ingest_telemetry_batch(
    payload: TelemetryBatchIn,
    request: Request,
    user: User = Depends(require_roles("admin", "operator")),
    db: Session = Depends(get_db),
) -> TelemetryBatchResult:
    """Idempotently bulk-insert a batch of telemetry records into time-series storage."""
    app_settings = request.app.state.settings
    if len(payload.records) > app_settings.max_telemetry_batch_size:
        raise HTTPException(
            status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
            detail=f"Batch exceeds max size of {app_settings.max_telemetry_batch_size} records.",
        )

    session_obj = db.get(FlightSession, payload.session_id)
    if session_obj is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Flight session not found.")
    if user.role_name != "admin" and session_obj.pilot_id != user.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not authorized to write to this session.")

    rows = [
        {
            "recorded_at": rec.recorded_at,
            "session_id": payload.session_id,
            "seq": rec.seq,
            "uav_id": rec.uav_id or session_obj.uav_id,
            "lat": rec.lat,
            "lon": rec.lon,
            "alt_amsl_m": rec.alt_amsl_m,
            "alt_rel_m": rec.alt_rel_m,
            "ground_speed_mps": rec.ground_speed_mps,
            "climb_rate_mps": rec.climb_rate_mps,
            "roll_deg": rec.roll_deg,
            "pitch_deg": rec.pitch_deg,
            "yaw_deg": rec.yaw_deg,
            "gimbal_pitch_deg": rec.gimbal_pitch_deg,
            "gimbal_roll_deg": rec.gimbal_roll_deg,
            "gimbal_yaw_deg": rec.gimbal_yaw_deg,
            "lrf_dist_m": rec.lrf_dist_m,
            "baro_pressure_hpa": rec.baro_pressure_hpa,
            "mag_x_mg": rec.mag_x_mg,
            "mag_y_mg": rec.mag_y_mg,
            "mag_z_mg": rec.mag_z_mg,
            "satellites": rec.satellites,
            "hdop": rec.hdop,
            "vdop": rec.vdop,
            "battery_pct": rec.battery_pct,
            "extra": rec.extra,
        }
        for rec in payload.records
    ]

    dialect = db.bind.dialect.name if db.bind is not None else "sqlite"
    if dialect == "postgresql":
        stmt = pg_insert(TelemetryRecord).values(rows).on_conflict_do_nothing(
            index_elements=["recorded_at", "session_id", "seq"]
        )
    else:
        stmt = sqlite_insert(TelemetryRecord).values(rows).on_conflict_do_nothing(
            index_elements=["recorded_at", "session_id", "seq"]
        )

    result = db.execute(stmt)
    db.commit()
    inserted = int(result.rowcount) if result.rowcount is not None and result.rowcount >= 0 else 0
    received = len(rows)
    return TelemetryBatchResult(
        session_id=payload.session_id,
        received=received,
        inserted=inserted,
        skipped_duplicates=max(0, received - inserted),
    )


@router.get("/{session_id}", response_model=list[TelemetryPointOut])
def query_telemetry(
    session_id: str,
    start: datetime | None = Query(default=None),
    end: datetime | None = Query(default=None),
    limit: int = Query(default=500, ge=1, le=5000),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[TelemetryPointOut]:
    """Query time-ordered telemetry records for a flight session."""
    session_obj = db.get(FlightSession, session_id)
    if session_obj is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Flight session not found.")
    if user.role_name == "operator" and session_obj.pilot_id != user.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not authorized to read this session.")

    stmt = (
        select(TelemetryRecord)
        .where(TelemetryRecord.session_id == session_id)
        .order_by(TelemetryRecord.recorded_at.asc(), TelemetryRecord.seq.asc())
        .limit(limit)
    )
    if start is not None:
        stmt = stmt.where(TelemetryRecord.recorded_at >= start)
    if end is not None:
        stmt = stmt.where(TelemetryRecord.recorded_at <= end)

    records = db.scalars(stmt).all()
    return [TelemetryPointOut.model_validate(rec) for rec in records]
