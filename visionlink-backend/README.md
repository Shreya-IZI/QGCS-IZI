# IZI VisionLink Backend (Option 3: Hybrid Database Architecture)

FastAPI backend paired with **PostgreSQL + TimescaleDB** (central cloud database) and **SQLite** (local offline GCS database in `QGCS-IZI`).

> Note: This service sits alongside the existing Node.js/MongoDB `backend/` directory so the current running application and admin panel remain unaffected during migration.

## Layout

- `db/postgres/001_init.sql` — Central PostgreSQL 16 + TimescaleDB schema (`roles_permissions`, `users`, `uav_registry`, `missions`, `mission_waypoints`, `flight_sessions`, `telemetry_records` hypertable, `ai_detection_events`, `sync_status`).
- `db/sqlite/001_init.sql` — Local offline SQLite schema with WAL mode, `telemetry_spool`, and transactional `sync_queue` outbox.
- `app/` — Python FastAPI application (JWT + RBAC, UAV registry, missions, flight sessions + disk/object storage uploads, batched telemetry ingestion, AI detection events, idempotent offline batch sync).
- `docker-compose.yml` — Local TimescaleDB + FastAPI stack.
- `Dockerfile` — Cloud Run / container deployment image.
- `tests/test_api.py` — End-to-end API tests (runs against isolated SQLite temp DB).

## Quick Start (Local SQLite Mode)

```bash
cd visionlink-backend
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env
uvicorn app.main:app --reload --port 8000
```

## Quick Start (PostgreSQL + TimescaleDB via Docker)

```bash
cd visionlink-backend
docker compose up --build
```

## Tests

```bash
cd visionlink-backend
pytest -v
```
