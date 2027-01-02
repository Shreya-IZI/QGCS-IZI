#include "VisionLinkLocalDb.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QFileInfo>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QStandardPaths>
#include <QtCore/QUuid>
#include <QtSql/QSqlDatabase>
#include <QtSql/QSqlError>
#include <QtSql/QSqlQuery>

#include "QGCLoggingCategory.h"
#include "QGCSqlHelper.h"

QGC_LOGGING_CATEGORY(VisionLinkLocalDbLog, "Company.VisionLinkLocalDb")

Q_APPLICATION_STATIC(VisionLinkLocalDb, _visionLinkLocalDbInstance);

namespace {

constexpr int SCHEMA_VERSION = 1;

QString utcNowIso()
{
    return QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs);
}

QString newUuidString()
{
    return QUuid::createUuid().toString(QUuid::WithoutBraces);
}

const QStringList SCHEMA_STATEMENTS = {
    QStringLiteral(
        "CREATE TABLE IF NOT EXISTS app_settings ("
        "  key TEXT PRIMARY KEY,"
        "  value TEXT NOT NULL,"
        "  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))"
        ")"
    ),
    QStringLiteral(
        "CREATE TABLE IF NOT EXISTS local_users ("
        "  id TEXT PRIMARY KEY,"
        "  username TEXT NOT NULL UNIQUE,"
        "  email TEXT NOT NULL UNIQUE,"
        "  role_name TEXT NOT NULL DEFAULT 'operator',"
        "  full_name TEXT NOT NULL DEFAULT '',"
        "  last_login_at TEXT,"
        "  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))"
        ")"
    ),
    QStringLiteral(
        "CREATE TABLE IF NOT EXISTS uav_cache ("
        "  id TEXT PRIMARY KEY,"
        "  serial_number TEXT NOT NULL UNIQUE,"
        "  callsign TEXT NOT NULL,"
        "  model TEXT NOT NULL DEFAULT 'Multirotor',"
        "  firmware TEXT NOT NULL DEFAULT 'ArduPilot',"
        "  owner_id TEXT,"
        "  status TEXT NOT NULL DEFAULT 'offline',"
        "  battery_pct REAL,"
        "  last_lat REAL,"
        "  last_lon REAL,"
        "  last_alt_m REAL,"
        "  last_seen_at TEXT,"
        "  metadata_json TEXT NOT NULL DEFAULT '{}',"
        "  sync_state TEXT NOT NULL DEFAULT 'pending',"
        "  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))"
        ")"
    ),
    QStringLiteral(
        "CREATE TABLE IF NOT EXISTS missions ("
        "  id TEXT PRIMARY KEY,"
        "  owner_id TEXT NOT NULL,"
        "  uav_id TEXT,"
        "  name TEXT NOT NULL,"
        "  description TEXT NOT NULL DEFAULT '',"
        "  status TEXT NOT NULL DEFAULT 'planned',"
        "  client_version INTEGER NOT NULL DEFAULT 1,"
        "  completed_at TEXT,"
        "  metadata_json TEXT NOT NULL DEFAULT '{}',"
        "  sync_state TEXT NOT NULL DEFAULT 'pending',"
        "  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),"
        "  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))"
        ")"
    ),
    QStringLiteral(
        "CREATE INDEX IF NOT EXISTS idx_local_missions_owner_updated "
        "ON missions (owner_id, updated_at DESC)"
    ),
    QStringLiteral(
        "CREATE TABLE IF NOT EXISTS mission_waypoints ("
        "  id TEXT PRIMARY KEY,"
        "  mission_id TEXT NOT NULL REFERENCES missions(id) ON DELETE CASCADE,"
        "  seq INTEGER NOT NULL CHECK (seq >= 1),"
        "  command TEXT NOT NULL DEFAULT 'WAYPOINT',"
        "  lat REAL NOT NULL CHECK (lat >= -90 AND lat <= 90),"
        "  lon REAL NOT NULL CHECK (lon >= -180 AND lon <= 180),"
        "  alt_m REAL NOT NULL DEFAULT 0,"
        "  params_json TEXT NOT NULL DEFAULT '{}',"
        "  UNIQUE (mission_id, seq)"
        ")"
    ),
    QStringLiteral(
        "CREATE TABLE IF NOT EXISTS flight_sessions ("
        "  id TEXT PRIMARY KEY,"
        "  mission_id TEXT REFERENCES missions(id) ON DELETE SET NULL,"
        "  uav_id TEXT,"
        "  pilot_id TEXT NOT NULL,"
        "  status TEXT NOT NULL DEFAULT 'active',"
        "  started_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),"
        "  ended_at TEXT,"
        "  duration_s REAL,"
        "  max_alt_m REAL,"
        "  distance_m REAL,"
        "  local_log_path TEXT,"
        "  log_format TEXT,"
        "  log_size_bytes INTEGER,"
        "  log_sha256 TEXT,"
        "  remote_log_uri TEXT,"
        "  local_video_path TEXT,"
        "  summary_json TEXT NOT NULL DEFAULT '{}',"
        "  sync_state TEXT NOT NULL DEFAULT 'pending',"
        "  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),"
        "  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))"
        ")"
    ),
    QStringLiteral(
        "CREATE TABLE IF NOT EXISTS telemetry_spool ("
        "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
        "  session_id TEXT NOT NULL REFERENCES flight_sessions(id) ON DELETE CASCADE,"
        "  seq INTEGER NOT NULL,"
        "  recorded_at TEXT NOT NULL,"
        "  uav_id TEXT,"
        "  lat REAL, lon REAL, alt_amsl_m REAL, alt_rel_m REAL,"
        "  ground_speed_mps REAL, climb_rate_mps REAL,"
        "  roll_deg REAL, pitch_deg REAL, yaw_deg REAL,"
        "  gimbal_pitch_deg REAL, gimbal_roll_deg REAL, gimbal_yaw_deg REAL,"
        "  lrf_dist_m REAL, baro_pressure_hpa REAL,"
        "  mag_x_mg REAL, mag_y_mg REAL, mag_z_mg REAL,"
        "  satellites INTEGER, hdop REAL, vdop REAL, battery_pct REAL,"
        "  extra_json TEXT NOT NULL DEFAULT '{}',"
        "  uploaded INTEGER NOT NULL DEFAULT 0,"
        "  UNIQUE (session_id, seq)"
        ")"
    ),
    QStringLiteral(
        "CREATE INDEX IF NOT EXISTS idx_local_telemetry_pending "
        "ON telemetry_spool (uploaded, session_id, seq)"
    ),
    QStringLiteral(
        "CREATE TABLE IF NOT EXISTS ai_detection_events ("
        "  id TEXT PRIMARY KEY,"
        "  session_id TEXT REFERENCES flight_sessions(id) ON DELETE SET NULL,"
        "  uav_id TEXT,"
        "  detected_at TEXT NOT NULL,"
        "  event_type TEXT NOT NULL,"
        "  confidence REAL NOT NULL,"
        "  lat REAL, lon REAL, alt_m REAL,"
        "  bbox_json TEXT,"
        "  local_snapshot_path TEXT,"
        "  remote_snapshot_uri TEXT,"
        "  metadata_json TEXT NOT NULL DEFAULT '{}',"
        "  sync_state TEXT NOT NULL DEFAULT 'pending',"
        "  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))"
        ")"
    ),
    QStringLiteral(
        "CREATE TABLE IF NOT EXISTS sync_queue ("
        "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
        "  idempotency_key TEXT NOT NULL UNIQUE,"
        "  entity_type TEXT NOT NULL,"
        "  entity_id TEXT NOT NULL,"
        "  operation TEXT NOT NULL DEFAULT 'upsert',"
        "  payload_json TEXT NOT NULL,"
        "  client_version INTEGER NOT NULL DEFAULT 1,"
        "  status TEXT NOT NULL DEFAULT 'pending',"
        "  retry_count INTEGER NOT NULL DEFAULT 0,"
        "  next_retry_at TEXT,"
        "  last_error TEXT NOT NULL DEFAULT '',"
        "  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),"
        "  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))"
        ")"
    ),
    QStringLiteral(
        "CREATE INDEX IF NOT EXISTS idx_sync_queue_ready "
        "ON sync_queue (status, next_retry_at, id)"
    ),
    QStringLiteral(
        "CREATE TABLE IF NOT EXISTS sync_status ("
        "  entity_type TEXT NOT NULL,"
        "  entity_id TEXT NOT NULL,"
        "  client_version INTEGER NOT NULL DEFAULT 1,"
        "  last_synced_at TEXT,"
        "  sync_state TEXT NOT NULL DEFAULT 'pending',"
        "  last_error TEXT NOT NULL DEFAULT '',"
        "  PRIMARY KEY (entity_type, entity_id)"
        ")"
    ),
};

} // namespace

VisionLinkLocalDb *VisionLinkLocalDb::instance()
{
    return _visionLinkLocalDbInstance();
}

VisionLinkLocalDb::VisionLinkLocalDb(QObject *parent)
    : QObject(parent)
{
}

QString VisionLinkLocalDb::_defaultDatabasePath() const
{
    const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    const QString baseDir = appData.isEmpty() ? QDir::homePath() + QStringLiteral("/.izigcs") : appData;
    return baseDir + QStringLiteral("/visionlink_local.db");
}

void VisionLinkLocalDb::_setLastError(const QString &error)
{
    if (_lastError != error) {
        _lastError = error;
        emit lastErrorChanged(_lastError);
    }
}

bool VisionLinkLocalDb::init(const QString &overridePath)
{
    const QString targetPath = overridePath.trimmed().isEmpty() ? _defaultDatabasePath() : overridePath.trimmed();
    const QDir parentDir(QFileInfo(targetPath).absolutePath());
    if (!parentDir.exists() && !parentDir.mkpath(QStringLiteral("."))) {
        _setLastError(tr("Failed to create VisionLink database directory: %1").arg(parentDir.absolutePath()));
        qCWarning(VisionLinkLocalDbLog) << _lastError;
        return false;
    }

    if (_databasePath != targetPath) {
        _databasePath = targetPath;
        emit databasePathChanged(_databasePath);
    }

    if (!_applySchema()) {
        if (_ready) {
            _ready = false;
            emit readyChanged(_ready);
        }
        return false;
    }

    _setLastError(QString());
    if (!_ready) {
        _ready = true;
        emit readyChanged(_ready);
    }
    refreshPendingCounts();
    qCDebug(VisionLinkLocalDbLog) << "Initialized VisionLink SQLite database at:" << _databasePath;
    return true;
}

bool VisionLinkLocalDb::_applySchema()
{
    QGCSqlHelper::ScopedConnection scoped(_databasePath, false, QStringLiteral("VisionLinkDb"));
    if (!scoped.isValid()) {
        _setLastError(tr("Unable to open SQLite database at %1").arg(_databasePath));
        qCWarning(VisionLinkLocalDbLog) << _lastError;
        return false;
    }

    QSqlDatabase db = scoped.database();
    QGCSqlHelper::applySqlitePragmas(db);

    QGCSqlHelper::Transaction tx(db);
    if (!tx.ok()) {
        _setLastError(tr("Failed to start schema transaction: %1").arg(db.lastError().text()));
        return false;
    }

    QSqlQuery query(db);
    for (const QString &sql : SCHEMA_STATEMENTS) {
        if (!query.exec(sql)) {
            _setLastError(tr("Schema creation failed: %1").arg(query.lastError().text()));
            qCWarning(VisionLinkLocalDbLog) << _lastError << "SQL:" << sql;
            return false;
        }
    }

    if (!QGCSqlHelper::setUserVersion(db, SCHEMA_VERSION)) {
        _setLastError(tr("Failed to update SQLite user_version pragma."));
        return false;
    }

    if (!tx.commit()) {
        _setLastError(tr("Failed to commit schema transaction: %1").arg(db.lastError().text()));
        return false;
    }
    return true;
}

bool VisionLinkLocalDb::_enqueueOutboxInternal(const QString &connectionName,
                                               const QString &entityType,
                                               const QString &entityId,
                                               const QString &operation,
                                               const QVariantMap &payload,
                                               int clientVersion)
{
    QSqlDatabase db = QSqlDatabase::database(connectionName, false);
    if (!db.isOpen()) {
        return false;
    }

    const QString now = utcNowIso();
    const QString idempotencyKey = QStringLiteral("%1:%2:v%3:%4")
                                       .arg(entityType, entityId)
                                       .arg(clientVersion)
                                       .arg(QDateTime::currentMSecsSinceEpoch());
    const QString payloadJson = QString::fromUtf8(
        QJsonDocument(QJsonObject::fromVariantMap(payload)).toJson(QJsonDocument::Compact)
    );

    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "INSERT OR REPLACE INTO sync_queue "
        "(idempotency_key, entity_type, entity_id, operation, payload_json, client_version, status, updated_at) "
        "VALUES (?, ?, ?, ?, ?, ?, 'pending', ?)"
    ));
    q.addBindValue(idempotencyKey);
    q.addBindValue(entityType);
    q.addBindValue(entityId);
    q.addBindValue(operation);
    q.addBindValue(payloadJson);
    q.addBindValue(clientVersion);
    q.addBindValue(now);

    if (!q.exec()) {
        _setLastError(tr("Failed to enqueue sync operation: %1").arg(q.lastError().text()));
        qCWarning(VisionLinkLocalDbLog) << _lastError;
        return false;
    }
    return true;
}

QString VisionLinkLocalDb::upsertMission(const QString &missionId,
                                         const QString &ownerId,
                                         const QString &name,
                                         const QString &status,
                                         const QVariantList &waypoints,
                                         const QString &uavId,
                                         const QString &description)
{
    if (!_ready || ownerId.trimmed().isEmpty() || name.trimmed().isEmpty()) {
        return QString();
    }

    const QString id = missionId.trimmed().isEmpty() ? newUuidString() : missionId.trimmed();
    const QString now = utcNowIso();
    const QString safeStatus = status.trimmed().isEmpty() ? QStringLiteral("planned") : status.trimmed();
    const QString completedAt = (safeStatus == QStringLiteral("completed")) ? now : QString();

    QGCSqlHelper::ScopedConnection scoped(_databasePath, false, QStringLiteral("VisionLinkDb"));
    if (!scoped.isValid()) {
        return QString();
    }

    QSqlDatabase db = scoped.database();
    QGCSqlHelper::applySqlitePragmas(db);
    QGCSqlHelper::Transaction tx(db);
    if (!tx.ok()) {
        return QString();
    }

    int nextVersion = 1;
    {
        QSqlQuery vq(db);
        vq.prepare(QStringLiteral("SELECT client_version FROM missions WHERE id = ?"));
        vq.addBindValue(id);
        if (vq.exec() && vq.next()) {
            nextVersion = vq.value(0).toInt() + 1;
        }
    }

    QSqlQuery mq(db);
    mq.prepare(QStringLiteral(
        "INSERT INTO missions (id, owner_id, uav_id, name, description, status, client_version, completed_at, sync_state, updated_at) "
        "VALUES (?, ?, NULLIF(?, ''), ?, ?, ?, ?, NULLIF(?, ''), 'pending', ?) "
        "ON CONFLICT(id) DO UPDATE SET "
        "  uav_id = excluded.uav_id,"
        "  name = excluded.name,"
        "  description = excluded.description,"
        "  status = excluded.status,"
        "  client_version = excluded.client_version,"
        "  completed_at = COALESCE(excluded.completed_at, missions.completed_at),"
        "  sync_state = 'pending',"
        "  updated_at = excluded.updated_at"
    ));
    mq.addBindValue(id);
    mq.addBindValue(ownerId.trimmed());
    mq.addBindValue(uavId.trimmed());
    mq.addBindValue(name.trimmed());
    mq.addBindValue(description);
    mq.addBindValue(safeStatus);
    mq.addBindValue(nextVersion);
    mq.addBindValue(completedAt);
    mq.addBindValue(now);

    if (!mq.exec()) {
        _setLastError(tr("Failed to upsert mission: %1").arg(mq.lastError().text()));
        qCWarning(VisionLinkLocalDbLog) << _lastError;
        return QString();
    }

    QSqlQuery delWp(db);
    delWp.prepare(QStringLiteral("DELETE FROM mission_waypoints WHERE mission_id = ?"));
    delWp.addBindValue(id);
    if (!delWp.exec()) {
        return QString();
    }

    QVariantList syncWaypoints;
    int seq = 1;
    for (const QVariant &item : waypoints) {
        const QVariantMap wp = item.toMap();
        const double lat = wp.value(QStringLiteral("lat")).toDouble();
        const double lon = wp.contains(QStringLiteral("lon"))
                               ? wp.value(QStringLiteral("lon")).toDouble()
                               : wp.value(QStringLiteral("lng")).toDouble();
        const double alt = wp.contains(QStringLiteral("alt_m"))
                               ? wp.value(QStringLiteral("alt_m")).toDouble()
                               : wp.value(QStringLiteral("alt")).toDouble();
        const QString cmd = wp.value(QStringLiteral("command"), QStringLiteral("WAYPOINT")).toString();
        if (lat < -90.0 || lat > 90.0 || lon < -180.0 || lon > 180.0) {
            continue;
        }

        QSqlQuery wq(db);
        wq.prepare(QStringLiteral(
            "INSERT INTO mission_waypoints (id, mission_id, seq, command, lat, lon, alt_m) "
            "VALUES (?, ?, ?, ?, ?, ?, ?)"
        ));
        wq.addBindValue(newUuidString());
        wq.addBindValue(id);
        wq.addBindValue(seq);
        wq.addBindValue(cmd);
        wq.addBindValue(lat);
        wq.addBindValue(lon);
        wq.addBindValue(alt);
        if (!wq.exec()) {
            return QString();
        }

        QVariantMap swp;
        swp.insert(QStringLiteral("seq"), seq);
        swp.insert(QStringLiteral("command"), cmd);
        swp.insert(QStringLiteral("lat"), lat);
        swp.insert(QStringLiteral("lon"), lon);
        swp.insert(QStringLiteral("alt_m"), alt);
        syncWaypoints.append(swp);
        seq++;
    }

    QVariantMap outboxPayload;
    outboxPayload.insert(QStringLiteral("name"), name.trimmed());
    outboxPayload.insert(QStringLiteral("description"), description);
    outboxPayload.insert(QStringLiteral("status"), safeStatus);
    if (!uavId.trimmed().isEmpty()) {
        outboxPayload.insert(QStringLiteral("uav_id"), uavId.trimmed());
    }
    outboxPayload.insert(QStringLiteral("waypoints"), syncWaypoints);

    if (!_enqueueOutboxInternal(db.connectionName(), QStringLiteral("mission"), id,
                                QStringLiteral("upsert"), outboxPayload, nextVersion)) {
        return QString();
    }

    if (!tx.commit()) {
        return QString();
    }
    refreshPendingCounts();
    return id;
}

QVariantList VisionLinkLocalDb::listMissions(const QString &ownerId) const
{
    QVariantList result;
    if (!_ready) {
        return result;
    }

    QGCSqlHelper::ScopedConnection scoped(_databasePath, true, QStringLiteral("VisionLinkDbRo"));
    if (!scoped.isValid()) {
        return result;
    }

    QSqlQuery q(scoped.database());
    if (ownerId.trimmed().isEmpty()) {
        q.prepare(QStringLiteral(
            "SELECT id, owner_id, uav_id, name, status, client_version, sync_state, updated_at "
            "FROM missions ORDER BY updated_at DESC LIMIT 200"
        ));
    } else {
        q.prepare(QStringLiteral(
            "SELECT id, owner_id, uav_id, name, status, client_version, sync_state, updated_at "
            "FROM missions WHERE owner_id = ? ORDER BY updated_at DESC LIMIT 200"
        ));
        q.addBindValue(ownerId.trimmed());
    }

    if (!q.exec()) {
        return result;
    }

    while (q.next()) {
        QVariantMap row;
        row.insert(QStringLiteral("id"), q.value(0).toString());
        row.insert(QStringLiteral("owner_id"), q.value(1).toString());
        row.insert(QStringLiteral("uav_id"), q.value(2).toString());
        row.insert(QStringLiteral("name"), q.value(3).toString());
        row.insert(QStringLiteral("status"), q.value(4).toString());
        row.insert(QStringLiteral("client_version"), q.value(5).toInt());
        row.insert(QStringLiteral("sync_state"), q.value(6).toString());
        row.insert(QStringLiteral("updated_at"), q.value(7).toString());
        result.append(row);
    }
    return result;
}

QString VisionLinkLocalDb::recordFlightSession(const QString &sessionId,
                                               const QString &pilotId,
                                               const QString &missionId,
                                               const QString &uavId,
                                               const QString &status,
                                               const QString &localLogPath,
                                               const QString &logFormat,
                                               qint64 logSizeBytes)
{
    if (!_ready || pilotId.trimmed().isEmpty()) {
        return QString();
    }

    const QString id = sessionId.trimmed().isEmpty() ? newUuidString() : sessionId.trimmed();
    const QString now = utcNowIso();
    const QString safeStatus = status.trimmed().isEmpty() ? QStringLiteral("active") : status.trimmed();

    QGCSqlHelper::ScopedConnection scoped(_databasePath, false, QStringLiteral("VisionLinkDb"));
    if (!scoped.isValid()) {
        return QString();
    }

    QSqlDatabase db = scoped.database();
    QGCSqlHelper::applySqlitePragmas(db);
    QGCSqlHelper::Transaction tx(db);
    if (!tx.ok()) {
        return QString();
    }

    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "INSERT INTO flight_sessions "
        "(id, mission_id, uav_id, pilot_id, status, local_log_path, log_format, log_size_bytes, sync_state, updated_at) "
        "VALUES (?, NULLIF(?, ''), NULLIF(?, ''), ?, ?, NULLIF(?, ''), NULLIF(?, ''), ?, 'pending', ?) "
        "ON CONFLICT(id) DO UPDATE SET "
        "  status = excluded.status,"
        "  local_log_path = COALESCE(excluded.local_log_path, flight_sessions.local_log_path),"
        "  log_format = COALESCE(excluded.log_format, flight_sessions.log_format),"
        "  log_size_bytes = excluded.log_size_bytes,"
        "  sync_state = 'pending',"
        "  updated_at = excluded.updated_at"
    ));
    q.addBindValue(id);
    q.addBindValue(missionId.trimmed());
    q.addBindValue(uavId.trimmed());
    q.addBindValue(pilotId.trimmed());
    q.addBindValue(safeStatus);
    q.addBindValue(localLogPath.trimmed());
    q.addBindValue(logFormat.trimmed());
    q.addBindValue(logSizeBytes);
    q.addBindValue(now);

    if (!q.exec()) {
        _setLastError(tr("Failed to record flight session: %1").arg(q.lastError().text()));
        return QString();
    }

    QVariantMap outboxPayload;
    if (!missionId.trimmed().isEmpty()) {
        outboxPayload.insert(QStringLiteral("mission_id"), missionId.trimmed());
    }
    if (!uavId.trimmed().isEmpty()) {
        outboxPayload.insert(QStringLiteral("uav_id"), uavId.trimmed());
    }
    outboxPayload.insert(QStringLiteral("status"), safeStatus);

    if (!_enqueueOutboxInternal(db.connectionName(), QStringLiteral("flight_session"), id,
                                QStringLiteral("upsert"), outboxPayload, 1)) {
        return QString();
    }

    if (!tx.commit()) {
        return QString();
    }
    refreshPendingCounts();
    return id;
}

bool VisionLinkLocalDb::enqueueSyncOperation(const QString &entityType,
                                             const QString &entityId,
                                             const QString &operation,
                                             const QVariantMap &payload,
                                             int clientVersion)
{
    if (!_ready || entityType.trimmed().isEmpty() || entityId.trimmed().isEmpty()) {
        return false;
    }

    QGCSqlHelper::ScopedConnection scoped(_databasePath, false, QStringLiteral("VisionLinkDb"));
    if (!scoped.isValid()) {
        return false;
    }
    QSqlDatabase db = scoped.database();
    QGCSqlHelper::applySqlitePragmas(db);
    const bool ok = _enqueueOutboxInternal(db.connectionName(), entityType.trimmed(), entityId.trimmed(),
                                           operation.trimmed(), payload, clientVersion);
    if (ok) {
        refreshPendingCounts();
    }
    return ok;
}

QVariantList VisionLinkLocalDb::pendingSyncOperations(int limit) const
{
    QVariantList out;
    if (!_ready) {
        return out;
    }

    QGCSqlHelper::ScopedConnection scoped(_databasePath, true, QStringLiteral("VisionLinkDbRo"));
    if (!scoped.isValid()) {
        return out;
    }

    QSqlQuery q(scoped.database());
    q.prepare(QStringLiteral(
        "SELECT idempotency_key, entity_type, entity_id, operation, payload_json, client_version, retry_count "
        "FROM sync_queue WHERE status = 'pending' ORDER BY id ASC LIMIT ?"
    ));
    q.addBindValue(qBound(1, limit, 200));

    if (!q.exec()) {
        return out;
    }

    while (q.next()) {
        QVariantMap item;
        item.insert(QStringLiteral("idempotency_key"), q.value(0).toString());
        item.insert(QStringLiteral("entity_type"), q.value(1).toString());
        item.insert(QStringLiteral("entity_id"), q.value(2).toString());
        item.insert(QStringLiteral("operation"), q.value(3).toString());
        const QJsonDocument doc = QJsonDocument::fromJson(q.value(4).toString().toUtf8());
        item.insert(QStringLiteral("payload"), doc.isObject() ? doc.object().toVariantMap() : QVariantMap());
        item.insert(QStringLiteral("client_version"), q.value(5).toInt());
        item.insert(QStringLiteral("retry_count"), q.value(6).toInt());
        out.append(item);
    }
    return out;
}

bool VisionLinkLocalDb::markSyncResult(const QString &idempotencyKey, const QString &status, const QString &error)
{
    if (!_ready || idempotencyKey.trimmed().isEmpty()) {
        return false;
    }

    QGCSqlHelper::ScopedConnection scoped(_databasePath, false, QStringLiteral("VisionLinkDb"));
    if (!scoped.isValid()) {
        return false;
    }

    QSqlDatabase db = scoped.database();
    QGCSqlHelper::applySqlitePragmas(db);
    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "UPDATE sync_queue SET status = ?, last_error = ?, "
        "retry_count = CASE WHEN ? = 'failed' THEN retry_count + 1 ELSE retry_count END, "
        "updated_at = ? WHERE idempotency_key = ?"
    ));
    q.addBindValue(status);
    q.addBindValue(error);
    q.addBindValue(status);
    q.addBindValue(utcNowIso());
    q.addBindValue(idempotencyKey.trimmed());
    const bool ok = q.exec();
    if (ok) {
        refreshPendingCounts();
    }
    return ok;
}

void VisionLinkLocalDb::refreshPendingCounts()
{
    if (!_ready) {
        return;
    }

    QGCSqlHelper::ScopedConnection scoped(_databasePath, true, QStringLiteral("VisionLinkDbRo"));
    if (!scoped.isValid()) {
        return;
    }

    int syncCount = 0;
    int telemetryCount = 0;
    QSqlQuery q(scoped.database());
    if (q.exec(QStringLiteral("SELECT COUNT(*) FROM sync_queue WHERE status = 'pending'")) && q.next()) {
        syncCount = q.value(0).toInt();
    }
    if (q.exec(QStringLiteral("SELECT COUNT(*) FROM telemetry_spool WHERE uploaded = 0")) && q.next()) {
        telemetryCount = q.value(0).toInt();
    }

    if (_pendingSyncCount != syncCount || _pendingTelemetryCount != telemetryCount) {
        _pendingSyncCount = syncCount;
        _pendingTelemetryCount = telemetryCount;
        emit pendingCountsChanged();
    }
}

bool VisionLinkLocalDb::appendTelemetrySample(const QString &sessionId, const QVariantMap &sample)
{
    if (!_ready || sessionId.trimmed().isEmpty()) {
        return false;
    }

    QGCSqlHelper::ScopedConnection scoped(_databasePath, false, QStringLiteral("VisionLinkDb"));
    if (!scoped.isValid()) {
        return false;
    }

    QSqlDatabase db = scoped.database();
    QGCSqlHelper::applySqlitePragmas(db);

    qint64 nextSeq = 1;
    {
        QSqlQuery sq(db);
        sq.prepare(QStringLiteral("SELECT COALESCE(MAX(seq), 0) + 1 FROM telemetry_spool WHERE session_id = ?"));
        sq.addBindValue(sessionId.trimmed());
        if (sq.exec() && sq.next()) {
            nextSeq = sq.value(0).toLongLong();
        }
    }

    const QString recordedAt = sample.contains(QStringLiteral("recorded_at"))
                                   ? sample.value(QStringLiteral("recorded_at")).toString()
                                   : utcNowIso();

    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "INSERT INTO telemetry_spool ("
        "  session_id, seq, recorded_at, uav_id, lat, lon, alt_amsl_m, alt_rel_m,"
        "  ground_speed_mps, climb_rate_mps, roll_deg, pitch_deg, yaw_deg,"
        "  gimbal_pitch_deg, gimbal_roll_deg, gimbal_yaw_deg, lrf_dist_m,"
        "  baro_pressure_hpa, mag_x_mg, mag_y_mg, mag_z_mg,"
        "  satellites, hdop, vdop, battery_pct, uploaded"
        ") VALUES ("
        "  ?, ?, ?, NULLIF(?, ''), ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0"
        ")"
    ));
    q.addBindValue(sessionId.trimmed());
    q.addBindValue(nextSeq);
    q.addBindValue(recordedAt);
    q.addBindValue(sample.value(QStringLiteral("uav_id")).toString().trimmed());
    q.addBindValue(sample.contains(QStringLiteral("lat")) ? sample.value(QStringLiteral("lat")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("lon")) ? sample.value(QStringLiteral("lon")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("alt_amsl_m")) ? sample.value(QStringLiteral("alt_amsl_m")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("alt_rel_m")) ? sample.value(QStringLiteral("alt_rel_m")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("ground_speed_mps")) ? sample.value(QStringLiteral("ground_speed_mps")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("climb_rate_mps")) ? sample.value(QStringLiteral("climb_rate_mps")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("roll_deg")) ? sample.value(QStringLiteral("roll_deg")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("pitch_deg")) ? sample.value(QStringLiteral("pitch_deg")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("yaw_deg")) ? sample.value(QStringLiteral("yaw_deg")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("gimbal_pitch_deg")) ? sample.value(QStringLiteral("gimbal_pitch_deg")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("gimbal_roll_deg")) ? sample.value(QStringLiteral("gimbal_roll_deg")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("gimbal_yaw_deg")) ? sample.value(QStringLiteral("gimbal_yaw_deg")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("lrf_dist_m")) ? sample.value(QStringLiteral("lrf_dist_m")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("baro_pressure_hpa")) ? sample.value(QStringLiteral("baro_pressure_hpa")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("mag_x_mg")) ? sample.value(QStringLiteral("mag_x_mg")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("mag_y_mg")) ? sample.value(QStringLiteral("mag_y_mg")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("mag_z_mg")) ? sample.value(QStringLiteral("mag_z_mg")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("satellites")) ? sample.value(QStringLiteral("satellites")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("hdop")) ? sample.value(QStringLiteral("hdop")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("vdop")) ? sample.value(QStringLiteral("vdop")) : QVariant());
    q.addBindValue(sample.contains(QStringLiteral("battery_pct")) ? sample.value(QStringLiteral("battery_pct")) : QVariant());

    if (!q.exec()) {
        _setLastError(tr("Failed to append telemetry sample: %1").arg(q.lastError().text()));
        qCWarning(VisionLinkLocalDbLog) << _lastError;
        return false;
    }

    _pendingTelemetryCount++;
    emit pendingCountsChanged();
    return true;
}

QVariantMap VisionLinkLocalDb::pendingTelemetryBatch(int limit) const
{
    QVariantMap out;
    if (!_ready) {
        return out;
    }

    QGCSqlHelper::ScopedConnection scoped(_databasePath, true, QStringLiteral("VisionLinkDbRo"));
    if (!scoped.isValid()) {
        return out;
    }

    QSqlQuery headQuery(scoped.database());
    if (!headQuery.exec(QStringLiteral(
            "SELECT session_id FROM telemetry_spool WHERE uploaded = 0 ORDER BY id ASC LIMIT 1"
        )) || !headQuery.next()) {
        return out;
    }
    const QString sessionId = headQuery.value(0).toString();

    QSqlQuery q(scoped.database());
    q.prepare(QStringLiteral(
        "SELECT seq, recorded_at, uav_id, lat, lon, alt_amsl_m, alt_rel_m,"
        "  ground_speed_mps, climb_rate_mps, roll_deg, pitch_deg, yaw_deg,"
        "  gimbal_pitch_deg, gimbal_roll_deg, gimbal_yaw_deg, lrf_dist_m,"
        "  baro_pressure_hpa, mag_x_mg, mag_y_mg, mag_z_mg,"
        "  satellites, hdop, vdop, battery_pct "
        "FROM telemetry_spool WHERE uploaded = 0 AND session_id = ? ORDER BY seq ASC LIMIT ?"
    ));
    q.addBindValue(sessionId);
    q.addBindValue(qBound(1, limit, 1000));
    if (!q.exec()) {
        return out;
    }

    QVariantList seqs;
    QVariantList records;
    while (q.next()) {
        const qint64 seq = q.value(0).toLongLong();
        seqs.append(seq);

        QVariantMap rec;
        rec.insert(QStringLiteral("seq"), seq);
        rec.insert(QStringLiteral("recorded_at"), q.value(1).toString());
        if (!q.isNull(2)) rec.insert(QStringLiteral("uav_id"), q.value(2).toString());
        static const char *const fieldNames[] = {
            "lat", "lon", "alt_amsl_m", "alt_rel_m", "ground_speed_mps", "climb_rate_mps",
            "roll_deg", "pitch_deg", "yaw_deg", "gimbal_pitch_deg", "gimbal_roll_deg",
            "gimbal_yaw_deg", "lrf_dist_m", "baro_pressure_hpa", "mag_x_mg", "mag_y_mg",
            "mag_z_mg", "satellites", "hdop", "vdop", "battery_pct"
        };
        for (int i = 0; i < 21; ++i) {
            const int col = 3 + i;
            if (!q.isNull(col)) {
                rec.insert(QString::fromLatin1(fieldNames[i]), q.value(col));
            }
        }
        records.append(rec);
    }

    if (!records.isEmpty()) {
        out.insert(QStringLiteral("session_id"), sessionId);
        out.insert(QStringLiteral("seqs"), seqs);
        out.insert(QStringLiteral("records"), records);
    }
    return out;
}

bool VisionLinkLocalDb::markTelemetryUploaded(const QString &sessionId, const QVariantList &seqs)
{
    if (!_ready || sessionId.trimmed().isEmpty() || seqs.isEmpty()) {
        return false;
    }

    QGCSqlHelper::ScopedConnection scoped(_databasePath, false, QStringLiteral("VisionLinkDb"));
    if (!scoped.isValid()) {
        return false;
    }

    QSqlDatabase db = scoped.database();
    QGCSqlHelper::applySqlitePragmas(db);
    QGCSqlHelper::Transaction tx(db);
    if (!tx.ok()) {
        return false;
    }

    QSqlQuery q(db);
    q.prepare(QStringLiteral("UPDATE telemetry_spool SET uploaded = 1 WHERE session_id = ? AND seq = ?"));
    for (const QVariant &seqVar : seqs) {
        q.addBindValue(sessionId.trimmed());
        q.addBindValue(seqVar.toLongLong());
        if (!q.exec()) {
            return false;
        }
    }

    if (!tx.commit()) {
        return false;
    }
    refreshPendingCounts();
    return true;
}

QString VisionLinkLocalDb::recordDetectionEvent(const QString &detectionId,
                                                const QString &sessionId,
                                                const QString &uavId,
                                                const QString &eventType,
                                                double confidence,
                                                double lat,
                                                double lon,
                                                double altM,
                                                const QString &localSnapshotPath,
                                                const QVariantMap &metadata)
{
    if (!_ready || eventType.trimmed().isEmpty()) {
        return QString();
    }

    const QString id = detectionId.trimmed().isEmpty() ? newUuidString() : detectionId.trimmed();
    const QString now = utcNowIso();
    const double clampedConf = qBound(0.0, confidence, 1.0);
    const QString metadataJson = QString::fromUtf8(
        QJsonDocument(QJsonObject::fromVariantMap(metadata)).toJson(QJsonDocument::Compact)
    );

    QGCSqlHelper::ScopedConnection scoped(_databasePath, false, QStringLiteral("VisionLinkDb"));
    if (!scoped.isValid()) {
        return QString();
    }

    QSqlDatabase db = scoped.database();
    QGCSqlHelper::applySqlitePragmas(db);
    QGCSqlHelper::Transaction tx(db);
    if (!tx.ok()) {
        return QString();
    }

    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "INSERT OR REPLACE INTO ai_detection_events "
        "(id, session_id, uav_id, detected_at, event_type, confidence, lat, lon, alt_m, local_snapshot_path, metadata_json, sync_state) "
        "VALUES (?, NULLIF(?, ''), NULLIF(?, ''), ?, ?, ?, ?, ?, ?, NULLIF(?, ''), ?, 'pending')"
    ));
    q.addBindValue(id);
    q.addBindValue(sessionId.trimmed());
    q.addBindValue(uavId.trimmed());
    q.addBindValue(now);
    q.addBindValue(eventType.trimmed());
    q.addBindValue(clampedConf);
    q.addBindValue((lat >= -90.0 && lat <= 90.0) ? QVariant(lat) : QVariant());
    q.addBindValue((lon >= -180.0 && lon <= 180.0) ? QVariant(lon) : QVariant());
    q.addBindValue(altM);
    q.addBindValue(localSnapshotPath.trimmed());
    q.addBindValue(metadataJson);

    if (!q.exec()) {
        _setLastError(tr("Failed to record AI detection event: %1").arg(q.lastError().text()));
        qCWarning(VisionLinkLocalDbLog) << _lastError;
        return QString();
    }

    QVariantMap outboxPayload;
    if (!sessionId.trimmed().isEmpty()) outboxPayload.insert(QStringLiteral("session_id"), sessionId.trimmed());
    if (!uavId.trimmed().isEmpty()) outboxPayload.insert(QStringLiteral("uav_id"), uavId.trimmed());
    outboxPayload.insert(QStringLiteral("event_type"), eventType.trimmed());
    outboxPayload.insert(QStringLiteral("confidence"), clampedConf);
    if (lat >= -90.0 && lat <= 90.0) outboxPayload.insert(QStringLiteral("lat"), lat);
    if (lon >= -180.0 && lon <= 180.0) outboxPayload.insert(QStringLiteral("lon"), lon);
    outboxPayload.insert(QStringLiteral("alt_m"), altM);
    outboxPayload.insert(QStringLiteral("metadata"), metadata);

    if (!_enqueueOutboxInternal(db.connectionName(), QStringLiteral("ai_detection"), id,
                                QStringLiteral("upsert"), outboxPayload, 1)) {
        return QString();
    }

    if (!tx.commit()) {
        return QString();
    }
    refreshPendingCounts();
    return id;
}
