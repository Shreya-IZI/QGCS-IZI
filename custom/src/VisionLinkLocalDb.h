#pragma once

#include <QtCore/QLoggingCategory>
#include <QtCore/QObject>
#include <QtCore/QString>
#include <QtCore/QVariantList>
#include <QtCore/QVariantMap>

Q_DECLARE_LOGGING_CATEGORY(VisionLinkLocalDbLog)

/// Local SQLite offline database manager for IZI VisionLink.
/// Mirrors the PostgreSQL/TimescaleDB schema subset (`visionlink-backend/db/sqlite/001_init.sql`)
/// and maintains a transactional `sync_queue` outbox for offline-first operation without
/// modifying core QGroundControl flight-control or MAVLink modules.
class VisionLinkLocalDb : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool    ready                 READ ready                 NOTIFY readyChanged)
    Q_PROPERTY(QString databasePath          READ databasePath          NOTIFY databasePathChanged)
    Q_PROPERTY(int     pendingSyncCount      READ pendingSyncCount      NOTIFY pendingCountsChanged)
    Q_PROPERTY(int     pendingTelemetryCount READ pendingTelemetryCount NOTIFY pendingCountsChanged)
    Q_PROPERTY(QString lastError             READ lastError             NOTIFY lastErrorChanged)

public:
    explicit VisionLinkLocalDb(QObject *parent = nullptr);
    ~VisionLinkLocalDb() override = default;

    static VisionLinkLocalDb *instance();

    [[nodiscard]] bool    ready() const { return _ready; }
    [[nodiscard]] QString databasePath() const { return _databasePath; }
    [[nodiscard]] int     pendingSyncCount() const { return _pendingSyncCount; }
    [[nodiscard]] int     pendingTelemetryCount() const { return _pendingTelemetryCount; }
    [[nodiscard]] QString lastError() const { return _lastError; }

    Q_INVOKABLE bool init(const QString &overridePath = QString());

    Q_INVOKABLE QString upsertMission(const QString &missionId,
                                      const QString &ownerId,
                                      const QString &name,
                                      const QString &status,
                                      const QVariantList &waypoints,
                                      const QString &uavId = QString(),
                                      const QString &description = QString());

    Q_INVOKABLE QVariantList listMissions(const QString &ownerId = QString()) const;

    Q_INVOKABLE QString recordFlightSession(const QString &sessionId,
                                            const QString &pilotId,
                                            const QString &missionId,
                                            const QString &uavId,
                                            const QString &status,
                                            const QString &localLogPath = QString(),
                                            const QString &logFormat = QString(),
                                            qint64 logSizeBytes = 0);

    Q_INVOKABLE bool enqueueSyncOperation(const QString &entityType,
                                          const QString &entityId,
                                          const QString &operation,
                                          const QVariantMap &payload,
                                          int clientVersion = 1);

    Q_INVOKABLE QVariantList pendingSyncOperations(int limit = 50) const;
    Q_INVOKABLE bool markSyncResult(const QString &idempotencyKey,
                                    const QString &status,
                                    const QString &error = QString());

    Q_INVOKABLE bool appendTelemetrySample(const QString &sessionId, const QVariantMap &sample);
    Q_INVOKABLE QVariantMap pendingTelemetryBatch(int limit = 200) const;
    Q_INVOKABLE bool markTelemetryUploaded(const QString &sessionId, const QVariantList &seqs);

    Q_INVOKABLE QString recordDetectionEvent(const QString &detectionId,
                                             const QString &sessionId,
                                             const QString &uavId,
                                             const QString &eventType,
                                             double confidence,
                                             double lat,
                                             double lon,
                                             double altM = 0.0,
                                             const QString &localSnapshotPath = QString(),
                                             const QVariantMap &metadata = QVariantMap());

    Q_INVOKABLE void refreshPendingCounts();

signals:
    void readyChanged(bool ready);
    void databasePathChanged(const QString &path);
    void pendingCountsChanged();
    void lastErrorChanged(const QString &error);

private:
    bool _applySchema();
    void _setLastError(const QString &error);
    [[nodiscard]] QString _defaultDatabasePath() const;
    [[nodiscard]] bool _enqueueOutboxInternal(const QString &connectionName,
                                              const QString &entityType,
                                              const QString &entityId,
                                              const QString &operation,
                                              const QVariantMap &payload,
                                              int clientVersion);

    QString _databasePath;
    QString _lastError;
    int _pendingSyncCount = 0;
    int _pendingTelemetryCount = 0;
    bool _ready = false;
};
