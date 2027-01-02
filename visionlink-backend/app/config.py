"""Configuration settings for the IZI VisionLink FastAPI backend."""

from __future__ import annotations

from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Environment-driven application configuration."""

    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    database_url: str = "sqlite:///./data/visionlink_local.db"
    jwt_secret: str = "dev-only-change-this-secret-to-at-least-32-chars"
    jwt_algorithm: str = "HS256"
    jwt_expire_minutes: int = 720
    storage_dir: str = "./data/storage"
    max_log_upload_mb: int = 512
    max_telemetry_batch_size: int = 1000
    cors_origins: str = "http://localhost:5173,http://127.0.0.1:5173"

    @property
    def cors_origin_list(self) -> list[str]:
        """Parse comma-separated CORS origins."""
        return [origin.strip() for origin in self.cors_origins.split(",") if origin.strip()]

    @property
    def storage_path(self) -> Path:
        """Resolve and return the local object-storage root path."""
        return Path(self.storage_dir).resolve()


settings = Settings()
