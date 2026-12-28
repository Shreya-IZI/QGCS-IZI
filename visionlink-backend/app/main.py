"""FastAPI application factory for IZI VisionLink."""

from __future__ import annotations

from collections.abc import AsyncGenerator
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy import text
from sqlalchemy.orm import Session

from app.config import Settings, settings as default_settings
from app.database import Base, create_db_engine, make_session_factory
from app.models import DEFAULT_ROLES, RolePermission
from app.routers import auth, detections, missions, sessions, sync, telemetry, uavs


def seed_default_roles(db: Session) -> None:
    """Ensure baseline RBAC roles exist."""
    for role_data in DEFAULT_ROLES:
        if db.get(RolePermission, role_data["role_name"]) is None:
            db.add(RolePermission(**role_data))
    db.commit()


def create_app(app_settings: Settings | None = None) -> FastAPI:
    """Build and configure the FastAPI application."""
    cfg = app_settings or default_settings
    engine = create_db_engine(cfg.database_url)
    session_factory = make_session_factory(engine)

    @asynccontextmanager
    async def lifespan(_app: FastAPI) -> AsyncGenerator[None, None]:
        Base.metadata.create_all(bind=engine)
        cfg.storage_path.mkdir(parents=True, exist_ok=True)
        with session_factory() as db:
            seed_default_roles(db)
        yield
        engine.dispose()

    app = FastAPI(
        title="IZI VisionLink API",
        version="0.1.0",
        description="Hybrid SQLite + PostgreSQL/TimescaleDB backend for Custom QGroundControl.",
        lifespan=lifespan,
    )
    app.state.settings = cfg
    app.state.engine = engine
    app.state.session_factory = session_factory

    app.add_middleware(
        CORSMiddleware,
        allow_origins=cfg.cors_origin_list,
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
    )

    app.include_router(auth.router)
    app.include_router(uavs.router)
    app.include_router(missions.router)
    app.include_router(sessions.router)
    app.include_router(telemetry.router)
    app.include_router(detections.router)
    app.include_router(sync.router)

    @app.get("/health", tags=["health"])
    def health_check() -> dict[str, str]:
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
        return {
            "status": "ok",
            "service": "izi-visionlink-api",
            "database_dialect": engine.dialect.name,
        }

    return app


app = create_app()
