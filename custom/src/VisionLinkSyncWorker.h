#pragma once

#include <QtCore/QLoggingCategory>
#include <QtCore/QObject>
#include <QtCore/QString>
#include <QtCore/QTimer>
#include <QtNetwork/QNetworkAccessManager>

Q_DECLARE_LOGGING_CATEGORY(VisionLinkSyncWorkerLog)

/// Background synchronization worker for IZI VisionLink.
/// Periodically flushes `VisionLinkLocalDb` outbox operations to `/api/v1/sync/push`
/// and spooled high-frequency telemetry batches to `/api/v1/telemetry/batch`.
/// Keeps rows queued on network failure and retries automatically when connectivity returns.
class VisionLinkSyncWorker : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString apiBaseUrl   READ apiBaseUrl   WRITE setApiBaseUrl   NOTIFY apiBaseUrlChanged)
    Q_PROPERTY(QString clientId     READ clientId                           CONSTANT)
    Q_PROPERTY(bool    enabled      READ enabled      WRITE setEnabled      NOTIFY enabledChanged)
    Q_PROPERTY(bool    busy         READ busy                               NOTIFY busyChanged)
    Q_PROPERTY(bool    hasToken     READ hasToken                           NOTIFY tokenChanged)
    Q_PROPERTY(QString statusText   READ statusText                         NOTIFY statusChanged)
    Q_PROPERTY(QString lastSyncUtc  READ lastSyncUtc                        NOTIFY statusChanged)
    Q_PROPERTY(QString lastError    READ lastError                          NOTIFY statusChanged)

public:
    explicit VisionLinkSyncWorker(QObject *parent = nullptr);
    ~VisionLinkSyncWorker() override = default;

    static VisionLinkSyncWorker *instance();

    [[nodiscard]] QString apiBaseUrl() const { return _apiBaseUrl; }
    [[nodiscard]] QString clientId() const { return _clientId; }
    [[nodiscard]] bool    enabled() const { return _enabled; }
    [[nodiscard]] bool    busy() const { return _busy; }
    [[nodiscard]] bool    hasToken() const { return !_accessToken.isEmpty(); }
    [[nodiscard]] QString statusText() const { return _statusText; }
    [[nodiscard]] QString lastSyncUtc() const { return _lastSyncUtc; }
    [[nodiscard]] QString lastError() const { return _lastError; }

    void setApiBaseUrl(const QString &url);
    void setEnabled(bool enabled);

    Q_INVOKABLE void setAccessToken(const QString &token);
    Q_INVOKABLE void clearAccessToken();
    Q_INVOKABLE void login(const QString &identifier, const QString &password);
    Q_INVOKABLE void syncNow();
    Q_INVOKABLE void start();
    Q_INVOKABLE void stop();

signals:
    void apiBaseUrlChanged(const QString &url);
    void enabledChanged(bool enabled);
    void busyChanged(bool busy);
    void tokenChanged();
    void statusChanged();
    void loginCompleted(bool success, const QString &message);

private:
    void _setBusy(bool busy);
    void _setStatus(const QString &status, const QString &error = QString());
    [[nodiscard]] bool _isAllowedByOfflinePolicy() const;
    void _flushOutboxBatch();
    void _flushTelemetryBatch();

    QNetworkAccessManager _nam;
    QTimer _timer;
    QString _apiBaseUrl;
    QString _clientId;
    QString _accessToken;
    QString _statusText;
    QString _lastSyncUtc;
    QString _lastError;
    bool _enabled = true;
    bool _busy = false;
};
