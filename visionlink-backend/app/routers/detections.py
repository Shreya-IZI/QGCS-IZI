"""AI detection event endpoints (e.g., sea splash / target detection)."""

from __future__ import annotations

from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import AiDetectionEvent, FlightSession, User
from app.schemas import DetectionEventIn, DetectionEventOut
from app.security import get_current_user, get_db, require_roles

router = APIRouter(prefix="/api/v1/detections", tags=["detections"])


@router.get("", response_model=list[DetectionEventOut])
def list_detections(
    session_id: str | None = Query(default=None),
    event_type: str | None = Query(default=None),
    limit: int = Query(default=200, ge=1, le=1000),
    _user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[DetectionEventOut]:
    """List AI detection events with optional filtering."""
    stmt = select(AiDetectionEvent).order_by(AiDetectionEvent.detected_at.desc()).limit(limit)
    if session_id is not None:
        stmt = stmt.where(AiDetectionEvent.session_id == session_id)
    if event_type is not None:
        stmt = stmt.where(AiDetectionEvent.event_type == event_type)
    events = db.scalars(stmt).all()
    return [DetectionEventOut.model_validate(ev) for ev in events]


@router.post("", response_model=DetectionEventOut, status_code=status.HTTP_201_CREATED)
def create_detection(
    payload: DetectionEventIn,
    user: User = Depends(require_roles("admin", "operator")),
    db: Session = Depends(get_db),
) -> DetectionEventOut:
    """Record a geolocated AI detection event."""
    if payload.session_id is not None:
        session_obj = db.get(FlightSession, payload.session_id)
        if session_obj is None:
            raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Flight session not found.")
        if user.role_name != "admin" and session_obj.pilot_id != user.id:
            raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not authorized for this session.")

    kwargs: dict = {
        "session_id": payload.session_id,
        "uav_id": payload.uav_id,
        "detected_at": payload.detected_at or datetime.now(timezone.utc),
        "event_type": payload.event_type.strip(),
        "confidence": payload.confidence,
        "lat": payload.lat,
        "lon": payload.lon,
        "alt_m": payload.alt_m,
        "bbox": payload.bbox,
        "snapshot_uri": payload.snapshot_uri,
        "metadata_json": payload.metadata,
    }
    if payload.id:
        kwargs["id"] = payload.id

    event = AiDetectionEvent(**kwargs)
    db.add(event)
    db.commit()
    db.refresh(event)
    return DetectionEventOut.model_validate(event)
