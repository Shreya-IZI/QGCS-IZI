#pragma once

#include <QtCore/QByteArray>
#include <QtCore/QFileInfo>
#include <QtCore/QJsonArray>
#include <QtCore/QJsonObject>
#include <QtCore/QObject>
#include <QtCore/QSet>
#include <QtCore/QString>
#include <QtCore/QStringList>
#include <QtCore/QTimer>
#include <QtCore/QVariantList>
#include <QtCore/QVariantMap>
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
    Q_PROPERTY(bool onboardLogDownloading READ onboardLogDownloading WRITE setOnboardLogDownloading NOTIFY
                   onboardLogDownloadingChanged)
    Q_PROPERTY(QString autoSyncStatus READ autoSyncStatus NOTIFY autoSyncStatusChanged)

public:
    explicit FleetSyncManager(QObject *parent = nullptr);

    [[nodiscard]] QString apiBaseUrl() const { return _apiBaseUrl; }
    [[nodiscard]] bool busy() const { return _busy; }
    [[nodiscard]] QString errorMessage() const { return _errorMessage; }
    [[nodiscard]] QVariantList logs() const { return _logs; }
    [[nodiscard]] int pendingAutoUploads() const { return static_cast<int>(_uploadQueue.size()); }

    [[nodiscard]] bool onboardLogDownloading() const { return _onboardLogDownloading; }

    /// While set, onboard logs are left out of syncLocalDirectories().
    void setOnboardLogDownloading(bool downloading);
    [[nodiscard]] QString autoSyncStatus() const { return _autoSyncStatus; }

    Q_INVOKABLE void fetchLogs(const QString &accessToken);
    Q_INVOKABLE void uploadLogFile(const QString &accessToken, const QString &localFilePath);
    Q_INVOKABLE void downloadLogFile(const QString &accessToken, const QString &logId, const QString &fileName);
    /// Remembers who is signed in from now on, so that each log is only auto-uploaded to the pilot who recorded it.
    Q_INVOKABLE void setCurrentPilot(const QString &userId, const QString &accessToken);
    Q_INVOKABLE void syncLocalDirectories(const QString &accessToken,
                                          const QStringList &directories,
                                          const QString &excludeFilePath = QString());
    Q_INVOKABLE void publishLiveTelemetry(const QString &accessToken, const QVariantMap &payload);
    Q_INVOKABLE void publishFlightPlan(const QString &accessToken,
                                       const QString &planName,
                                       const QVariantList &waypoints);

    /// Reports a flown mission as started. Reports are kept on disk until the server confirms them.
    /// @param droneClockOffsetMs Drone GPS time minus this computer's time, used to match the drone's logs to the mission
    Q_INVOKABLE void startMission(const QString &planName, const QVariantList &waypoints, qint64 droneClockOffsetMs);
    /// Corrects the mission being flown once it has been read back from the vehicle.
    Q_INVOKABLE void updateMission(const QString& planName, const QVariantList& waypoints);
    Q_INVOKABLE void completeMission();

public slots:
    /// Reports a detected splash with its photo. Reports are kept on disk until the server confirms them.
    void reportSplash(const QVariantMap& splash);

signals:
    void busyChanged();
    void errorMessageChanged();
    void logsChanged();
    void pendingAutoUploadsChanged();
    void autoSyncStatusChanged();
    void onboardLogDownloadingChanged();
    /// A log could not be sent because the server was unreachable; syncLocalDirectories() tries it again.
    void uploadRetryDue();
    void uploadCompleted(bool success, const QString &message);
    void downloadCompleted(bool success, const QString &message);

private:
    void _setBusy(bool busy);
    void _setErrorMessage(const QString &message);
    void _setAutoSyncStatus(const QString &status);
    void _enqueueMissingLocalLogs();
    void _processNextQueuedUpload();
    void _queueActiveMission();
    void _savePendingMissions() const;
    void _sendPendingMissions();
    void _sendPendingSplashes();
    [[nodiscard]] bool _belongsToCurrentPilot(const QFileInfo &fileInfo) const;
    [[nodiscard]] QString _messageFromReply(const QByteArray &body, const QString &fallback) const;

    QNetworkAccessManager _networkAccessManager;
    QString _apiBaseUrl;
    QString _errorMessage;
    QString _autoSyncStatus;
    QString _currentPilotId;
    QString _currentPilotToken;
    QString _activeMissionOwner;
    QJsonObject _activeMission;
    QJsonArray _pendingMissions;
    QTimer _missionRetryTimer;
    bool _missionInFlight = false;
    QJsonArray _pendingSplashes;
    QTimer _splashRetryTimer;
    QTimer _uploadRetryTimer;
    bool _splashInFlight = false;
    QString _syncAccessToken;
    QStringList _syncDirectories;
    QString _syncExcludePath;
    QStringList _uploadQueue;
    QSet<QString> _attemptedFiles;
    QVariantList _logs;
    QVariantList _deletedLogs;  ///< In the server's Deleted Items, so not uploaded again
    bool _busy = false;
    bool _pendingAutoSyncAfterFetch = false;
    bool _uploadingFromQueue = false;
    bool _onboardLogDownloading = false;
    bool _telemetryInFlight = false;
};
