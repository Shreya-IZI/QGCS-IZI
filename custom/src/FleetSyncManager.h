#pragma once

#include <QtCore/QByteArray>
#include <QtCore/QObject>
#include <QtCore/QSet>
#include <QtCore/QString>
#include <QtCore/QStringList>
#include <QtCore/QVariantList>
#include <QtNetwork/QNetworkAccessManager>
#include <QtQmlIntegration/QtQmlIntegration>

class FleetSyncManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString apiBaseUrl READ apiBaseUrl CONSTANT)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString errorMessage READ errorMessage NOTIFY errorMessageChanged)
    Q_PROPERTY(QVariantList logs READ logs NOTIFY logsChanged)
    Q_PROPERTY(int pendingAutoUploads READ pendingAutoUploads NOTIFY pendingAutoUploadsChanged)
    Q_PROPERTY(QString autoSyncStatus READ autoSyncStatus NOTIFY autoSyncStatusChanged)

public:
    explicit FleetSyncManager(QObject *parent = nullptr);

    [[nodiscard]] QString apiBaseUrl() const { return _apiBaseUrl; }
    [[nodiscard]] bool busy() const { return _busy; }
    [[nodiscard]] QString errorMessage() const { return _errorMessage; }
    [[nodiscard]] QVariantList logs() const { return _logs; }
    [[nodiscard]] int pendingAutoUploads() const { return static_cast<int>(_uploadQueue.size()); }
    [[nodiscard]] QString autoSyncStatus() const { return _autoSyncStatus; }

    Q_INVOKABLE void fetchLogs(const QString &accessToken);
    Q_INVOKABLE void uploadLogFile(const QString &accessToken, const QString &localFilePath);
    Q_INVOKABLE void downloadLogFile(const QString &accessToken, const QString &logId, const QString &fileName);
    Q_INVOKABLE void syncLocalDirectories(const QString &accessToken,
                                          const QStringList &directories,
                                          const QString &excludeFilePath = QString());
    Q_INVOKABLE void publishLiveTelemetry(const QString &accessToken, const QVariantMap &payload);
    Q_INVOKABLE void publishFlightPlan(const QString &accessToken,
                                       const QString &planName,
                                       const QVariantList &waypoints);

signals:
    void busyChanged();
    void errorMessageChanged();
    void logsChanged();
    void pendingAutoUploadsChanged();
    void autoSyncStatusChanged();
    void uploadCompleted(bool success, const QString &message);
    void downloadCompleted(bool success, const QString &message);

private:
    void _setBusy(bool busy);
    void _setErrorMessage(const QString &message);
    void _setAutoSyncStatus(const QString &status);
    void _enqueueMissingLocalLogs();
    void _processNextQueuedUpload();
    [[nodiscard]] QString _messageFromReply(const QByteArray &body, const QString &fallback) const;

    QNetworkAccessManager _networkAccessManager;
    QString _apiBaseUrl;
    QString _errorMessage;
    QString _autoSyncStatus;
    QString _syncAccessToken;
    QStringList _syncDirectories;
    QString _syncExcludePath;
    QStringList _uploadQueue;
    QSet<QString> _attemptedFiles;
    QVariantList _logs;
    bool _busy = false;
    bool _pendingAutoSyncAfterFetch = false;
    bool _uploadingFromQueue = false;
    bool _telemetryInFlight = false;
};
