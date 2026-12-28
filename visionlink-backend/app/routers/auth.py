"""Authentication and role endpoints."""

from __future__ import annotations

from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Request, status
from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from app.models import RolePermission, User
from app.schemas import LoginRequest, RegisterRequest, RoleOut, TokenResponse, UserOut
from app.security import (
    create_access_token,
    get_current_user,
    get_db,
    hash_password,
    require_roles,
    verify_password,
)

router = APIRouter(prefix="/api/v1/auth", tags=["auth"])


@router.post("/register", response_model=TokenResponse, status_code=status.HTTP_201_CREATED)
def register(payload: RegisterRequest, request: Request, db: Session = Depends(get_db)) -> TokenResponse:
    """Register a new operator account and return a JWT access token."""
    email_norm = payload.email.strip().lower()
    username_norm = payload.username.strip()

    existing = db.scalar(
        select(User).where(
            or_(func.lower(User.email) == email_norm, func.lower(User.username) == username_norm.lower())
        )
    )
    if existing is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An account with that username or email already exists.",
        )

    user = User(
        username=username_norm,
        email=email_norm,
        password_hash=hash_password(payload.password),
        role_name="operator",
        status="active",
        full_name=payload.full_name.strip(),
        last_login_at=datetime.now(timezone.utc),
    )
    db.add(user)
    db.commit()
    db.refresh(user)

    app_settings = request.app.state.settings
    token, expires_in = create_access_token(
        user,
        app_settings.jwt_secret,
        app_settings.jwt_algorithm,
        app_settings.jwt_expire_minutes,
    )
    return TokenResponse(access_token=token, expires_in=expires_in, user=UserOut.model_validate(user))


@router.post("/login", response_model=TokenResponse)
def login(payload: LoginRequest, request: Request, db: Session = Depends(get_db)) -> TokenResponse:
    """Authenticate by username or email and return a signed JWT."""
    identifier = payload.identifier.strip().lower()
    user = db.scalar(
        select(User).where(or_(func.lower(User.email) == identifier, func.lower(User.username) == identifier))
    )
    if user is None or not verify_password(payload.password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid username/email or password.",
        )
    if user.status != "active":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Account is suspended or pending approval.",
        )

    user.last_login_at = datetime.now(timezone.utc)
    db.commit()
    db.refresh(user)

    app_settings = request.app.state.settings
    token, expires_in = create_access_token(
        user,
        app_settings.jwt_secret,
        app_settings.jwt_algorithm,
        app_settings.jwt_expire_minutes,
    )
    return TokenResponse(access_token=token, expires_in=expires_in, user=UserOut.model_validate(user))


@router.get("/me", response_model=UserOut)
def me(user: User = Depends(get_current_user)) -> UserOut:
    """Return the currently authenticated user profile."""
    return UserOut.model_validate(user)


@router.get("/roles", response_model=list[RoleOut])
def list_roles(
    _admin: User = Depends(require_roles("admin")),
    db: Session = Depends(get_db),
) -> list[RoleOut]:
    """List RBAC roles and permission definitions (admin only)."""
    roles = db.scalars(select(RolePermission).order_by(RolePermission.role_name)).all()
    return [RoleOut.model_validate(role) for role in roles]
