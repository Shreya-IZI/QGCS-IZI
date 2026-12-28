"""Mission and waypoint CRUD endpoints."""

from __future__ import annotations

from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.models import Mission, MissionWaypoint, User
from app.schemas import MissionCreate, MissionOut, MissionStatus
from app.security import get_current_user, get_db, require_roles

router = APIRouter(prefix="/api/v1/missions", tags=["missions"])


@router.get("", response_model=list[MissionOut])
def list_missions(
    status_filter: MissionStatus | None = Query(default=None, alias="status"),
    limit: int = Query(default=100, ge=1, le=500),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[MissionOut]:
    """List missions scoped by role (operators see their own; admins/analysts see all)."""
    stmt = (
        select(Mission)
        .options(selectinload(Mission.waypoints))
        .order_by(Mission.updated_at.desc())
        .limit(limit)
    )
    if user.role_name == "operator":
        stmt = stmt.where(Mission.owner_id == user.id)
    if status_filter is not None:
        stmt = stmt.where(Mission.status == status_filter)
    missions = db.scalars(stmt).all()
    return [MissionOut.model_validate(mission) for mission in missions]


@router.get("/{mission_id}", response_model=MissionOut)
def get_mission(
    mission_id: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> MissionOut:
    """Fetch a single mission with its ordered waypoints."""
    mission = db.scalar(
        select(Mission).options(selectinload(Mission.waypoints)).where(Mission.id == mission_id)
    )
    if mission is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Mission not found.")
    if user.role_name == "operator" and mission.owner_id != user.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not authorized to view this mission.")
    return MissionOut.model_validate(mission)


@router.post("", response_model=MissionOut, status_code=status.HTTP_201_CREATED)
def create_mission(
    payload: MissionCreate,
    user: User = Depends(require_roles("admin", "operator")),
    db: Session = Depends(get_db),
) -> MissionOut:
    """Create a mission plan with ordered waypoints."""
    mission_kwargs: dict = {
        "owner_id": user.id,
        "uav_id": payload.uav_id,
        "name": payload.name.strip(),
        "description": payload.description,
        "status": payload.status,
        "client_id": payload.client_id,
        "client_version": payload.client_version,
        "client_updated_at": payload.client_updated_at,
        "completed_at": datetime.now(timezone.utc) if payload.status == "completed" else None,
        "metadata_json": payload.metadata,
    }
    if payload.id:
        mission_kwargs["id"] = payload.id

    mission = Mission(**mission_kwargs)
    for wp in sorted(payload.waypoints, key=lambda item: item.seq):
        mission.waypoints.append(
            MissionWaypoint(
                seq=wp.seq,
                command=wp.command,
                lat=wp.lat,
                lon=wp.lon,
                alt_m=wp.alt_m,
                params=wp.params,
            )
        )

    db.add(mission)
    db.commit()
    db.refresh(mission)
    return MissionOut.model_validate(mission)


@router.delete("/{mission_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_mission(
    mission_id: str,
    user: User = Depends(require_roles("admin", "operator")),
    db: Session = Depends(get_db),
) -> None:
    """Delete a mission and cascade-delete its waypoints."""
    mission = db.get(Mission, mission_id)
    if mission is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Mission not found.")
    if user.role_name != "admin" and mission.owner_id != user.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Not authorized to delete this mission.")
    db.delete(mission)
    db.commit()
