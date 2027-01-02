"""End-to-end API tests for IZI VisionLink FastAPI backend (SQLite mode)."""

from __future__ import annotations

import uuid
from datetime import datetime, timezone
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app


@pytest.fixture()
def client(tmp_path: Path):
    db_file = tmp_path / "test_visionlink.db"
    storage_dir = tmp_path / "storage"
    cfg = Settings(
        database_url=f"sqlite:///{db_file}",
        jwt_secret="test-secret-key-at-least-32-characters-long",
        storage_dir=str(storage_dir),
    )
    app = create_app(cfg)
    with TestClient(app) as test_client:
        yield test_client


def _register_and_auth(client: TestClient, username: str = "pilot1", email: str = "pilot1@izi.local") -> dict[str, str]:
    resp = client.post(
        "/api/v1/auth/register",
        json={"username": username, "email": email, "password": "StrongPassword123!"},
    )
    assert resp.status_code == 201, resp.text
    token = resp.json()["access_token"]
    return {"Authorization": f"Bearer {token}"}


def test_health_and_auth_flow(client: TestClient) -> None:
    health = client.get("/health")
    assert health.status_code == 200
    assert health.json()["status"] == "ok"

    assert client.get("/api/v1/uavs").status_code == 401

    headers = _register_and_auth(client)
    me = client.get("/api/v1/auth/me", headers=headers)
    assert me.status_code == 200
    assert me.json()["role_name"] == "operator"

    # Operator cannot access admin-only roles listing
    assert client.get("/api/v1/auth/roles", headers=headers).status_code == 403

    # Login by username works
    login_resp = client.post(
        "/api/v1/auth/login",
        json={"identifier": "pilot1", "password": "StrongPassword123!"},
    )
    assert login_resp.status_code == 200


def test_uav_mission_session_log_and_telemetry_flow(client: TestClient) -> None:
    headers = _register_and_auth(client)

    uav_resp = client.post(
        "/api/v1/uavs",
        headers=headers,
        json={"serial_number": "IZI-SN-001", "callsign": "Hawk-1", "firmware": "ArduPilot"},
    )
    assert uav_resp.status_code == 201, uav_resp.text
    uav_id = uav_resp.json()["id"]

    mission_resp = client.post(
        "/api/v1/missions",
        headers=headers,
        json={
            "uav_id": uav_id,
            "name": "Coastal Survey Alpha",
            "waypoints": [
                {"seq": 1, "command": "TAKEOFF", "lat": 21.45, "lon": 87.03, "alt_m": 30},
                {"seq": 2, "command": "WAYPOINT", "lat": 21.46, "lon": 87.04, "alt_m": 50},
            ],
        },
    )
    assert mission_resp.status_code == 201, mission_resp.text
    mission_id = mission_resp.json()["id"]
    assert len(mission_resp.json()["waypoints"]) == 2

    session_resp = client.post(
        "/api/v1/sessions",
        headers=headers,
        json={"mission_id": mission_id, "uav_id": uav_id, "status": "active"},
    )
    assert session_resp.status_code == 201, session_resp.text
    session_id = session_resp.json()["id"]

    # Upload binary flight log to disk object storage
    log_resp = client.post(
        f"/api/v1/sessions/{session_id}/log",
        headers=headers,
        files={"file": ("test.bin", b"\xa3\x95\x80BINARYLOGDATA", "application/octet-stream")},
    )
    assert log_resp.status_code == 200, log_resp.text
    assert log_resp.json()["log_storage_uri"].startswith("file://sessions/")
    assert log_resp.json()["log_sha256"]

    dl_resp = client.get(f"/api/v1/sessions/{session_id}/log", headers=headers)
    assert dl_resp.status_code == 200
    assert dl_resp.content == b"\xa3\x95\x80BINARYLOGDATA"

    # Ingest telemetry batch and verify duplicate skipping
    ts = datetime.now(timezone.utc).isoformat()
    batch = {
        "session_id": session_id,
        "records": [
            {
                "recorded_at": ts,
                "seq": 1,
                "lat": 21.451,
                "lon": 87.031,
                "alt_rel_m": 32.5,
                "gimbal_pitch_deg": -45.0,
                "lrf_dist_m": 46.2,
                "baro_pressure_hpa": 1012.4,
                "mag_x_mg": 210.0,
                "mag_y_mg": -15.0,
                "mag_z_mg": 390.0,
                "satellites": 14,
                "hdop": 0.8,
                "battery_pct": 88.0,
            }
        ],
    }
    t1 = client.post("/api/v1/telemetry/batch", headers=headers, json=batch)
    assert t1.status_code == 201, t1.text
    assert t1.json()["inserted"] == 1

    t2 = client.post("/api/v1/telemetry/batch", headers=headers, json=batch)
    assert t2.status_code == 201
    assert t2.json()["skipped_duplicates"] == 1

    rows = client.get(f"/api/v1/telemetry/{session_id}", headers=headers)
    assert rows.status_code == 200
    assert len(rows.json()) == 1

    # AI detection event
    det = client.post(
        "/api/v1/detections",
        headers=headers,
        json={
            "session_id": session_id,
            "uav_id": uav_id,
            "event_type": "sea_splash",
            "confidence": 0.91,
            "lat": 21.452,
            "lon": 87.032,
        },
    )
    assert det.status_code == 201, det.text
    assert det.json()["event_type"] == "sea_splash"


def test_offline_sync_idempotency_and_version_conflict(client: TestClient) -> None:
    headers = _register_and_auth(client, username="syncpilot", email="sync@izi.local")
    mission_id = str(uuid.uuid4())
    idem_v1 = f"mission:{mission_id}:v1"

    push_body = {
        "client_id": "gcs-laptop-01",
        "operations": [
            {
                "idempotency_key": idem_v1,
                "entity_type": "mission",
                "entity_id": mission_id,
                "operation": "upsert",
                "client_version": 2,
                "payload": {
                    "name": "Offline Harbor Patrol",
                    "status": "completed",
                    "waypoints": [{"seq": 1, "lat": 21.40, "lon": 87.00, "alt_m": 40}],
                },
            }
        ],
    }

    first = client.post("/api/v1/sync/push", headers=headers, json=push_body)
    assert first.status_code == 200, first.text
    assert first.json()["synced"] == 1

    # Re-sending identical idempotency key is safely skipped
    retry = client.post("/api/v1/sync/push", headers=headers, json=push_body)
    assert retry.status_code == 200
    assert retry.json()["skipped"] == 1

    # Stale client version triggers conflict instead of overwriting newer cloud state
    stale = client.post(
        "/api/v1/sync/push",
        headers=headers,
        json={
            "client_id": "gcs-laptop-02",
            "operations": [
                {
                    "idempotency_key": f"mission:{mission_id}:stale",
                    "entity_type": "mission",
                    "entity_id": mission_id,
                    "operation": "upsert",
                    "client_version": 1,
                    "payload": {"name": "Stale Edit", "waypoints": []},
                }
            ],
        },
    )
    assert stale.status_code == 200
    assert stale.json()["conflicts"] == 1
