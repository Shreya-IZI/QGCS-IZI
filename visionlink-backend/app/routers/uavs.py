"""UAV fleet registry endpoints."""

from __future__ import annotations

from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import UavRegistry, User
from app.schemas import UavCreate, UavOut, UavUpdate
from app.security import get_current_user, get_db, require_roles

router = APIRouter(prefix="/api/v1/uavs", tags=["uavs"])


@router.get("", response_model=list[UavOut])
def list_uavs(
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[UavOut]:
    """List UAVs visible to the authenticated user."""
    stmt = select(UavRegistry).order_by(UavRegistry.updated_at.desc())
    if user.role_name == "operator":
        stmt = stmt.where(UavRegistry.owner_id == user.id)
    uavs = db.scalars(stmt).all()
    return [UavOut.model_validate(uav) for uav in uavs]


@router.post("", response_model=UavOut, status_code=status.HTTP_201_CREATED)
def create_uav(
    payload: UavCreate,
    user: User = Depends(require_roles("admin", "operator")),
    db: Session = Depends(get_db),
) -> UavOut:
    """Register a new UAV airframe."""
    existing = db.scalar(select(UavRegistry).where(UavRegistry.serial_number == payload.serial_number.strip()))
    if existing is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="A UAV with that serial number already exists.",
        )

    uav = UavRegistry(
        serial_number=payload.serial_number.strip(),
        callsign=payload.callsign.strip(),
        model=payload.model.strip(),
        firmware=payload.firmware,
        owner_id=user.id,
        status=payload.status,
        battery_pct=payload.battery_pct,
        last_seen_at=datetime.now(timezone.utc),
        metadata_json=payload.metadata,
    )
    db.add(uav)
    db.commit()
    db.refresh(uav)
    return UavOut.model_validate(uav)


@router.patch("/{uav_id}", response_model=UavOut)
def update_uav(
    uav_id: str,
    payload: UavUpdate,
    user: User = Depends(require_roles("admin", "operator")),
    db: Session = Depends(get_db),
) -> UavOut:
    """Update UAV status, telemetry snapshot, or metadata."""
    uav = db.get(UavRegistry, uav_id)
    if uav is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="UAV not found.")
    if user.role_name != "admin" and uav.owner_id != user.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not authorized to modify this UAV.")

    updates = payload.model_dump(exclude_unset=True)
    if "metadata" in updates:
        uav.metadata_json = updates.pop("metadata")
    for field_name, value in updates.items():
        setattr(uav, field_name, value)
    uav.last_seen_at = datetime.now(timezone.utc)

    db.commit()
    db.refresh(uav)
    return UavOut.model_validate(uav)


@router.delete("/{uav_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_uav(
    uav_id: str,
    user: User = Depends(require_roles("admin", "operator")),
    db: Session = Depends(get_db),
) -> None:
    """Delete a registered UAV."""
    uav = db.get(UavRegistry, uav_id)
    if uav is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="UAV not found.")
    if user.role_name != "admin" and uav.owner_id != user.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not authorized to delete this UAV.")
    db.delete(uav)
    db.commit()
