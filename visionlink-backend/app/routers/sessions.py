"""Flight session lifecycle and external file/object-storage log upload endpoints."""

from __future__ import annotations

import hashlib
from datetime import datetime, timezone
from pathlib import Path

from fastapi import APIRouter, Depends, File, HTTPException, Query, Request, UploadFile, status
from fastapi.responses import FileResponse
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import FlightSession, User
from app.schemas import SessionCreate, SessionOut, SessionUpdate
from app.security import get_current_user, get_db, require_roles

router = APIRouter(prefix="/api/v1/sessions", tags=["sessions"])

_ALLOWED_LOG_EXTENSIONS = {".bin", ".tlog", ".ulg", ".csv", ".log", ".rtcm3", ".mrk"}


@router.get("", response_model=list[SessionOut])
def list_sessions(
    limit: int = Query(default=100, ge=1, le=500),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[SessionOut]:
    """List flight sessions visible to the caller."""
    stmt = select(FlightSession).order_by(FlightSession.started_at.desc()).limit(limit)
    if user.role_name == "operator":
        stmt = stmt.where(FlightSession.pilot_id == user.id)
    sessions = db.scalars(stmt).all()
    return [SessionOut.model_validate(item) for item in sessions]


@router.post("", response_model=SessionOut, status_code=status.HTTP_201_CREATED)
def create_session(
    payload: SessionCreate,
    user: User = Depends(require_roles("admin", "operator")),
    db: Session = Depends(get_db),
) -> SessionOut:
    """Create a flight session metadata record."""
    kwargs: dict = {
        "mission_id": payload.mission_id,
        "uav_id": payload.uav_id,
        "pilot_id": user.id,
        "status": payload.status,
        "started_at": payload.started_at or datetime.now(timezone.utc),
        "ended_at": payload.ended_at,
        "duration_s": payload.duration_s,
        "max_alt_m": payload.max_alt_m,
        "distance_m": payload.distance_m,
        "summary": payload.summary,
        "client_id": payload.client_id,
    }
    if payload.id:
        kwargs["id"] = payload.id

    session_obj = FlightSession(**kwargs)
    db.add(session_obj)
    db.commit()
    db.refresh(session_obj)
    return SessionOut.model_validate(session_obj)


@router.patch("/{session_id}", response_model=SessionOut)
def update_session(
    session_id: str,
    payload: SessionUpdate,
    user: User = Depends(require_roles("admin", "operator")),
    db: Session = Depends(get_db),
) -> SessionOut:
    """Update flight session summary or completion metadata."""
    session_obj = db.get(FlightSession, session_id)
    if session_obj is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Flight session not found.")
    if user.role_name != "admin" and session_obj.pilot_id != user.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not authorized to modify this session.")

    for field_name, value in payload.model_dump(exclude_unset=True).items():
        setattr(session_obj, field_name, value)
    db.commit()
    db.refresh(session_obj)
    return SessionOut.model_validate(session_obj)


@router.post("/{session_id}/log", response_model=SessionOut)
async def upload_session_log(
    session_id: str,
    request: Request,
    file: UploadFile = File(...),
    user: User = Depends(require_roles("admin", "operator")),
    db: Session = Depends(get_db),
) -> SessionOut:
    """Stream a binary flight log to file/object storage and record URI + SHA-256."""
    session_obj = db.get(FlightSession, session_id)
    if session_obj is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Flight session not found.")
    if user.role_name != "admin" and session_obj.pilot_id != user.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not authorized to upload to this session.")

    orig_name = Path(file.filename or "flight.bin").name
    ext = Path(orig_name).suffix.lower()
    if ext not in _ALLOWED_LOG_EXTENSIONS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Unsupported log extension '{ext}'. Allowed: {sorted(_ALLOWED_LOG_EXTENSIONS)}.",
        )

    app_settings = request.app.state.settings
    max_bytes = app_settings.max_log_upload_mb * 1024 * 1024
    dest_dir = app_settings.storage_path / "sessions" / session_id
    dest_dir.mkdir(parents=True, exist_ok=True)
    dest_path = dest_dir / f"flight_log{ext}"

    hasher = hashlib.sha256()
    total_bytes = 0
    with dest_path.open("wb") as out:
        while chunk := await file.read(1024 * 1024):
            total_bytes += len(chunk)
            if total_bytes > max_bytes:
                out.close()
                dest_path.unlink(missing_ok=True)
                raise HTTPException(
                    status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                    detail=f"Log file exceeds {app_settings.max_log_upload_mb} MB limit.",
                )
            hasher.update(chunk)
            out.write(chunk)

    rel_uri = f"file://sessions/{session_id}/flight_log{ext}"
    session_obj.log_storage_uri = rel_uri
    session_obj.log_format = ext.lstrip(".")
    session_obj.log_size_bytes = total_bytes
    session_obj.log_sha256 = hasher.hexdigest()
    db.commit()
    db.refresh(session_obj)
    return SessionOut.model_validate(session_obj)


@router.get("/{session_id}/log")
def download_session_log(
    session_id: str,
    request: Request,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> FileResponse:
    """Download the stored flight log file for a session."""
    session_obj = db.get(FlightSession, session_id)
    if session_obj is None or not session_obj.log_storage_uri:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Flight log not found.")
    if user.role_name == "operator" and session_obj.pilot_id != user.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not authorized to download this log.")

    if not session_obj.log_storage_uri.startswith("file://"):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Log is stored in external object storage; fetch via signed URL.",
        )
    rel_path = session_obj.log_storage_uri.removeprefix("file://")
    storage_root = request.app.state.settings.storage_path
    resolved = (storage_root / rel_path).resolve()
    if not str(resolved).startswith(str(storage_root)) or not resolved.is_file():
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Stored log file is missing.")
    return FileResponse(path=str(resolved), filename=resolved.name)
