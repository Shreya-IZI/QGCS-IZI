#include "FleetSyncManager.h"

#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QFileInfo>
#include <QtCore/QJsonArray>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QLoggingCategory>
#include <QtCore/QRegularExpression>
#include <QtCore/QSaveFile>
#include <QtCore/QSettings>
#include <QtCore/QStandardPaths>
#include <QtCore/QUrl>
#include <QtCore/QUuid>
#include <QtCore/QtEndian>
#include <QtNetwork/QHttpMultiPart>
#include <QtNetwork/QNetworkReply>
#include <QtNetwork/QNetworkRequest>

Q_LOGGING_CATEGORY(FleetSyncManagerLog, "custom.fleetsync")

namespace {

// The server applies the limit set by the administrator, which can be up to this size
constexpr qint64 MAX_LOG_FILE_SIZE = 2048LL * 1024 * 1024;
constexpr int NETWORK_TRANSFER_TIMEOUT_MS = 300000;
constexpr int MAX_PILOT_HISTORY = 1000;
constexpr int MAX_PENDING_MISSIONS = 500;
constexpr int MAX_PENDING_SPLASHES = 500;
constexpr qint64 MAX_SPLASH_PHOTO_SIZE = 15LL * 1024 * 1024;
constexpr int REPORT_RETRY_INTERVAL_MS = 30000;
constexpr int UPLOAD_RETRY_DELAY_MS = 60000;
constexpr quint64 MIN_TLOG_TIMESTAMP_US = 1500000000000000ULL;
constexpr quint64 MAX_TLOG_TIMESTAMP_US = 2200000000000000ULL;

const QString PILOT_HISTORY_KEY = QStringLiteral("FleetSync/pilotHistory");

bool isTelemetryLog(const QFileInfo &fileInfo)
{
    const QString suffix = fileInfo.suffix().toLower();
    return suffix == QStringLiteral("tlog") || suffix == QStringLiteral("csv");
}

/// Time of the first record in a .tlog or IZI telemetry .csv. Invalid if the file has no records.
QDateTime telemetryStartTime(const QFileInfo &fileInfo)
{
    QFile file(fileInfo.absoluteFilePath());
    if (!file.open(QIODevice::ReadOnly)) {
        return QDateTime();
    }

    if (fileInfo.suffix().compare(QStringLiteral("csv"), Qt::CaseInsensitive) == 0) {
        if (!file.readLine().startsWith("Timestamp,Event,")) {
            return QDateTime();
        }
        const QByteArray firstRow = file.readLine();
        return QDateTime::fromString(QString::fromLatin1(firstRow.left(firstRow.indexOf(','))), Qt::ISODateWithMs);
    }

    // Each record is an 8-byte big-endian microsecond timestamp followed by a MAVLink frame
    const QByteArray head = file.read(4096);
    for (qsizetype i = 0; i + 9 <= head.size(); ++i) {
        const quint8 magic = static_cast<quint8>(head.at(i + 8));
        if (magic != 0xFD && magic != 0xFE) {
            continue;
        }
        const quint64 timestampUs = qFromBigEndian<quint64>(head.constData() + i);
        if (timestampUs > MIN_TLOG_TIMESTAMP_US && timestampUs < MAX_TLOG_TIMESTAMP_US) {
            return QDateTime::fromMSecsSinceEpoch(static_cast<qint64>(timestampUs / 1000));
        }
    }
    return QDateTime();
}

/// Onboard log downloads carry the flight time in the file name, e.g. log_1_2026-12-9-10-11-12.bin
QDateTime onboardLogTime(const QFileInfo &fileInfo)
{
    static const QRegularExpression kDatePattern(
        QStringLiteral("(\\d{4}-\\d{1,2}-\\d{1,2}-\\d{2}-\\d{2}-\\d{2})"));
    const QRegularExpressionMatch match = kDatePattern.match(fileInfo.fileName());
    const QDateTime named = QDateTime::fromString(match.captured(1), QStringLiteral("yyyy-M-d-hh-mm-ss"));
    return named.isValid() ? named : fileInfo.lastModified();
}

QString pendingReportsPath(const QString& fileName)
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + u'/' + fileName;
}

QString pendingMissionsPath()
{
    return pendingReportsPath(QStringLiteral("fleet_pending_missions.json"));
}

QString pendingSplashesPath()
{
    return pendingReportsPath(QStringLiteral("fleet_pending_splashes.json"));
}

QJsonArray loadPendingReports(const QString& path)
{
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).array() : QJsonArray();
}

void savePendingReports(const QString& path, const QJsonArray& reports)
{
    (void) QDir().mkpath(QFileInfo(path).absolutePath());
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly) || file.write(QJsonDocument(reports).toJson(QJsonDocument::Compact)) < 0 ||
        !file.commit()) {
        qCWarning(FleetSyncManagerLog) << "Could not store pending reports:" << file.errorString();
    }
}

/// The first report that belongs to the pilot. Not an object if there is none.
QJsonValue firstPendingReport(const QJsonArray& reports, const QString& pilotId)
{
    for (const QJsonValue& pending : reports) {
        if (pending.toObject().value(QStringLiteral("owner")).toString() == pilotId) {
            return pending;
        }
    }
    return QJsonValue();
}

QString remoteLogKey(const QString &fileName, qint64 size)
{
    return QStringLiteral("%1/%2").arg(size).arg(fileName);
}

}

FleetSyncManager::FleetSyncManager(QObject *parent)
    : QObject(parent)
{
    QString baseUrl = qEnvironmentVariable("QGC_FLEET_API_URL", QStringLiteral("http://127.0.0.1:5001/api")).trimmed();
    while (baseUrl.endsWith(u'/')) {
        baseUrl.chop(1);
    }

    const QUrl parsedUrl(baseUrl);
    const QString scheme = parsedUrl.scheme().toLower();
    const QString host = parsedUrl.host().toLower();
    const bool isLoopback = host == QStringLiteral("localhost")
                         || host == QStringLiteral("127.0.0.1")
                         || host == QStringLiteral("::1");
    if (!parsedUrl.isValid() || (scheme != QStringLiteral("https") && !(scheme == QStringLiteral("http") && isLoopback))) {
        _setErrorMessage(QStringLiteral("QGC_FLEET_API_URL must use HTTPS, except for a loopback development server."));
        return;
    }

    _apiBaseUrl = baseUrl;

    _pendingMissions = loadPendingReports(pendingMissionsPath());
    _missionRetryTimer.setInterval(REPORT_RETRY_INTERVAL_MS);
    (void) connect(&_missionRetryTimer, &QTimer::timeout, this, &FleetSyncManager::_sendPendingMissions);

    _pendingSplashes = loadPendingReports(pendingSplashesPath());
    _splashRetryTimer.setInterval(REPORT_RETRY_INTERVAL_MS);
    (void) connect(&_splashRetryTimer, &QTimer::timeout, this, &FleetSyncManager::_sendPendingSplashes);

    _uploadRetryTimer.setSingleShot(true);
    _uploadRetryTimer.setInterval(UPLOAD_RETRY_DELAY_MS);
    (void) connect(&_uploadRetryTimer, &QTimer::timeout, this, &FleetSyncManager::uploadRetryDue);
}

void FleetSyncManager::_setBusy(bool busy)
{
    if (_busy != busy) {
        _busy = busy;
        emit busyChanged();
    }
}

void FleetSyncManager::_setErrorMessage(const QString &message)
{
    if (_errorMessage != message) {
        _errorMessage = message;
        emit errorMessageChanged();
    }
}

QString FleetSyncManager::_messageFromReply(const QByteArray &body, const QString &fallback) const
{
    const QJsonDocument document = QJsonDocument::fromJson(body);
    if (document.isObject()) {
        const QString message = document.object().value(QStringLiteral("message")).toString().trimmed();
        if (!message.isEmpty()) {
            return message;
        }
    }
    return fallback;
}

void FleetSyncManager::fetchLogs(const QString &accessToken)
{
    if (_apiBaseUrl.isEmpty()) {
        return;
    }
    if (accessToken.isEmpty()) {
        return;
    }
    if (_busy) {
        return;
    }

    _setBusy(true);
    _setErrorMessage(QString());
    QNetworkRequest request(QUrl(_apiBaseUrl + QStringLiteral("/fleet/logs")));
    request.setRawHeader("Authorization", QByteArrayLiteral("Bearer ") + accessToken.toUtf8());
    request.setTransferTimeout(NETWORK_TRANSFER_TIMEOUT_MS);
    QNetworkReply *reply = _networkAccessManager.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        const QByteArray body = reply->readAll();
        const int statusCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (reply->error() != QNetworkReply::NoError || statusCode < 200 || statusCode >= 300) {
            _setErrorMessage(_messageFromReply(body, QStringLiteral("Could not load Fleet flight logs.")));
        } else {
            const QJsonDocument document = QJsonDocument::fromJson(body);
            if (!document.isObject() || !document.object().value(QStringLiteral("logs")).isArray()) {
                _setErrorMessage(QStringLiteral("The Fleet API returned an invalid log list."));
            } else {
                QVariantList logs;
                const QJsonArray logArray = document.object().value(QStringLiteral("logs")).toArray();
                for (const QJsonValue &value : logArray) {
                    if (value.isObject()) {
                        logs.append(value.toObject().toVariantMap());
                    }
                }
                _logs = logs;
                _deletedLogs = document.object().value(QStringLiteral("deletedLogs")).toArray().toVariantList();
                emit logsChanged();
                _setErrorMessage(QString());
            }
        }
        _setBusy(false);
        reply->deleteLater();
        if (_pendingAutoSyncAfterFetch) {
            _pendingAutoSyncAfterFetch = false;
            _enqueueMissingLocalLogs();
        }
    });
}

void FleetSyncManager::uploadLogFile(const QString &accessToken, const QString &localFilePath)
{
    if (_apiBaseUrl.isEmpty()) {
        emit uploadCompleted(false, _errorMessage);
        return;
    }
    if (accessToken.isEmpty()) {
        emit uploadCompleted(false, QStringLiteral("Sign in before uploading a flight log."));
        return;
    }
    if (_busy) {
        emit uploadCompleted(false, QStringLiteral("Another Fleet request is still in progress."));
        return;
    }

    const QUrl pathUrl(localFilePath);
    const QString filePath = pathUrl.isLocalFile() ? pathUrl.toLocalFile() : localFilePath;
    const QFileInfo fileInfo(filePath);
    const QString suffix = fileInfo.suffix().toLower();
    if (!fileInfo.exists() || !fileInfo.isFile()) {
        emit uploadCompleted(false, QStringLiteral("The selected flight log could not be opened."));
        return;
    }
    if (fileInfo.size() <= 0 || fileInfo.size() > MAX_LOG_FILE_SIZE) {
        emit uploadCompleted(false, QStringLiteral("Flight log files must be between 1 byte and 2 GB."));
        return;
    }
    if (suffix != QStringLiteral("tlog") && suffix != QStringLiteral("ulg") && suffix != QStringLiteral("bin")
        && suffix != QStringLiteral("csv")) {
        emit uploadCompleted(false, QStringLiteral("Choose a .tlog, .ulg, .bin, or .csv flight log."));
        return;
    }

    auto *multiPart = new QHttpMultiPart(QHttpMultiPart::FormDataType);
    auto *file = new QFile(fileInfo.absoluteFilePath(), multiPart);
    if (!file->open(QIODevice::ReadOnly)) {
        delete multiPart;
        emit uploadCompleted(false, QStringLiteral("The selected flight log could not be read."));
        return;
    }

    const QDateTime recordedAt = isTelemetryLog(fileInfo) ? telemetryStartTime(fileInfo) : onboardLogTime(fileInfo);
    if (recordedAt.isValid()) {
        QHttpPart recordedPart;
        recordedPart.setHeader(QNetworkRequest::ContentDispositionHeader, QStringLiteral("form-data; name=\"recordedAt\""));
        recordedPart.setBody(recordedAt.toUTC().toString(Qt::ISODateWithMs).toLatin1());
        multiPart->append(recordedPart);
    }

    QString safeFileName = fileInfo.fileName();
    safeFileName.replace(u'"', u'_');
    safeFileName.replace(u'\\', u'_');
    safeFileName.replace(u'/', u'_');
    QHttpPart filePart;
    filePart.setHeader(QNetworkRequest::ContentDispositionHeader,
                       QStringLiteral("form-data; name=\"file\"; filename=\"%1\"").arg(safeFileName));
    filePart.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/octet-stream"));
    filePart.setBodyDevice(file);
    multiPart->append(filePart);

    QNetworkRequest request(QUrl(_apiBaseUrl + QStringLiteral("/fleet/logs")));
    request.setRawHeader("Authorization", QByteArrayLiteral("Bearer ") + accessToken.toUtf8());
    request.setTransferTimeout(NETWORK_TRANSFER_TIMEOUT_MS);
    _setBusy(true);
    _setErrorMessage(QString());
    QNetworkReply *reply = _networkAccessManager.post(request, multiPart);
    multiPart->setParent(reply);
    connect(reply, &QNetworkReply::finished, this,
            [this, reply, accessToken, safeFileName, uploadedPath = fileInfo.absoluteFilePath()]() {
                const QByteArray body = reply->readAll();
                const int statusCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
                const bool success = reply->error() == QNetworkReply::NoError && statusCode >= 200 && statusCode < 300;
                const QString message =
                    success ? QStringLiteral("%1 uploaded to Fleet.").arg(safeFileName)
                            : _messageFromReply(body, QStringLiteral("Could not upload the flight log."));
                const bool wasFromQueue = _uploadingFromQueue;
                const bool serverUnreachable = statusCode == 0 || statusCode >= 500;
                if (wasFromQueue && !success && serverUnreachable) {
                    _attemptedFiles.remove(uploadedPath);
                    _uploadRetryTimer.start();
                }
                _uploadingFromQueue = false;
                _setErrorMessage(success ? QString() : message);
                _setBusy(false);
                emit uploadCompleted(success, message);
                reply->deleteLater();
                if (!_uploadQueue.isEmpty()) {
                    _processNextQueuedUpload();
                } else if (success) {
                    if (wasFromQueue) {
                        _setAutoSyncStatus(QStringLiteral("Cloud synced"));
                    }
                    fetchLogs(accessToken);
                } else if (wasFromQueue) {
                    _setAutoSyncStatus(QStringLiteral("Sync completed with errors"));
                }
            });
}

void FleetSyncManager::syncLocalDirectories(const QString &accessToken,
                                            const QStringList &directories,
                                            const QString &excludeFilePath)
{
    if (_apiBaseUrl.isEmpty() || accessToken.isEmpty() || directories.isEmpty()) {
        return;
    }

    _syncAccessToken = accessToken;
    _syncDirectories = directories;
    _syncExcludePath = excludeFilePath.isEmpty() ? QString() : QFileInfo(excludeFilePath).absoluteFilePath();

    if (_busy) {
        _pendingAutoSyncAfterFetch = true;
        return;
    }

    _pendingAutoSyncAfterFetch = true;
    _setAutoSyncStatus(QStringLiteral("Checking cloud logs..."));
    fetchLogs(accessToken);
}

void FleetSyncManager::setOnboardLogDownloading(bool downloading)
{
    if (_onboardLogDownloading != downloading) {
        _onboardLogDownloading = downloading;
        emit onboardLogDownloadingChanged();
    }
}

void FleetSyncManager::_setAutoSyncStatus(const QString &status)
{
    if (_autoSyncStatus != status) {
        _autoSyncStatus = status;
        emit autoSyncStatusChanged();
    }
}

void FleetSyncManager::setCurrentPilot(const QString &userId, const QString &accessToken)
{
    _currentPilotId = userId;
    _currentPilotToken = accessToken;
    _sendPendingMissions();
    _sendPendingSplashes();

    // Entries are "<ms since epoch> <user id>", with an empty id while nobody is signed in
    QSettings settings;
    QStringList history = settings.value(PILOT_HISTORY_KEY).toStringList();
    if (!history.isEmpty() && history.constLast().section(u' ', 1) == userId) {
        return;
    }
    history.append(QStringLiteral("%1 %2").arg(QDateTime::currentMSecsSinceEpoch()).arg(userId));
    if (history.size() > MAX_PILOT_HISTORY) {
        history = history.sliced(history.size() - MAX_PILOT_HISTORY);
    }
    settings.setValue(PILOT_HISTORY_KEY, history);
}

void FleetSyncManager::startMission(const QString &planName, const QVariantList &waypoints, qint64 droneClockOffsetMs)
{
    _activeMission = QJsonObject();
    if (_currentPilotId.isEmpty()) {
        return;
    }

    _activeMission = QJsonObject{
        {QStringLiteral("missionId"), QUuid::createUuid().toString(QUuid::WithoutBraces)},
        {QStringLiteral("name"), planName},
        {QStringLiteral("status"), QStringLiteral("in_progress")},
        {QStringLiteral("startedAt"), QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs)},
        {QStringLiteral("waypoints"), QJsonArray::fromVariantList(waypoints)},
        {QStringLiteral("droneClockOffsetMs"), droneClockOffsetMs},
    };
    _activeMissionOwner = _currentPilotId;
    // Without waypoints the report waits for updateMission()
    if (!waypoints.isEmpty()) {
        _queueActiveMission();
    }
}

void FleetSyncManager::updateMission(const QString& planName, const QVariantList& waypoints)
{
    const QJsonArray updated = QJsonArray::fromVariantList(waypoints);
    if (_activeMission.isEmpty() || updated.isEmpty() ||
        _activeMission.value(QStringLiteral("waypoints")).toArray() == updated) {
        return;
    }
    _activeMission[QStringLiteral("name")] = planName;
    _activeMission[QStringLiteral("waypoints")] = updated;
    _queueActiveMission();
}

void FleetSyncManager::completeMission()
{
    if (_activeMission.isEmpty()) {
        return;
    }
    if (_activeMission.value(QStringLiteral("waypoints")).toArray().isEmpty()) {
        qCWarning(FleetSyncManagerLog) << "Mission flown without any known waypoints; not reported";
        _activeMission = QJsonObject();
        return;
    }
    _activeMission[QStringLiteral("status")] = QStringLiteral("completed");
    _activeMission[QStringLiteral("completedAt")] = QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs);
    _queueActiveMission();
    _activeMission = QJsonObject();
}

void FleetSyncManager::_queueActiveMission()
{
    const QString missionId = _activeMission.value(QStringLiteral("missionId")).toString();
    for (qsizetype i = _pendingMissions.size() - 1; i >= 0; --i) {
        const QJsonObject report = _pendingMissions.at(i).toObject().value(QStringLiteral("report")).toObject();
        if (report.value(QStringLiteral("missionId")).toString() == missionId) {
            _pendingMissions.removeAt(i);
        }
    }
    _pendingMissions.append(QJsonObject{
        {QStringLiteral("owner"), _activeMissionOwner},
        {QStringLiteral("report"), _activeMission},
    });
    while (_pendingMissions.size() > MAX_PENDING_MISSIONS) {
        _pendingMissions.removeFirst();
    }
    _savePendingMissions();
    _sendPendingMissions();
}

void FleetSyncManager::_savePendingMissions() const
{
    savePendingReports(pendingMissionsPath(), _pendingMissions);
}

void FleetSyncManager::_sendPendingMissions()
{
    if (_missionInFlight || _apiBaseUrl.isEmpty() || _currentPilotId.isEmpty() || _currentPilotToken.isEmpty()) {
        return;
    }
    const QJsonValue entry = firstPendingReport(_pendingMissions, _currentPilotId);
    if (!entry.isObject()) {
        _missionRetryTimer.stop();
        return;
    }

    _missionInFlight = true;
    _missionRetryTimer.start();
    QNetworkRequest request(QUrl(_apiBaseUrl + QStringLiteral("/fleet/plan")));
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    request.setRawHeader("Authorization", QByteArrayLiteral("Bearer ") + _currentPilotToken.toUtf8());
    request.setTransferTimeout(10000);
    const QByteArray body = QJsonDocument(entry.toObject().value(QStringLiteral("report")).toObject()).toJson(QJsonDocument::Compact);
    QNetworkReply *reply = _networkAccessManager.post(request, body);
    connect(reply, &QNetworkReply::finished, this, [this, reply, entry]() {
        reply->deleteLater();
        _missionInFlight = false;
        const int statusCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const bool stored = reply->error() == QNetworkReply::NoError && statusCode >= 200 && statusCode < 300;
        // Retrying cannot help a report the server calls invalid
        const bool invalid = statusCode == 400;
        if (!stored && !invalid) {
            return;
        }
        if (invalid) {
            qCWarning(FleetSyncManagerLog) << "Mission report rejected:" << reply->readAll();
        }
        // A newer report for the same mission may have replaced this one while it was being sent
        for (qsizetype i = 0; i < _pendingMissions.size(); ++i) {
            if (_pendingMissions.at(i) == entry) {
                _pendingMissions.removeAt(i);
                _savePendingMissions();
                break;
            }
        }
        _sendPendingMissions();
    });
}

void FleetSyncManager::reportSplash(const QVariantMap& splash)
{
    if (_currentPilotId.isEmpty()) {
        return;
    }
    QJsonObject report = QJsonObject::fromVariantMap(splash);
    report.insert(QStringLiteral("detectionId"), QUuid::createUuid().toString(QUuid::WithoutBraces));
    _pendingSplashes.append(QJsonObject{
        {QStringLiteral("owner"), _currentPilotId},
        {QStringLiteral("report"), report},
    });
    while (_pendingSplashes.size() > MAX_PENDING_SPLASHES) {
        _pendingSplashes.removeFirst();
    }
    savePendingReports(pendingSplashesPath(), _pendingSplashes);
    _sendPendingSplashes();
}

void FleetSyncManager::_sendPendingSplashes()
{
    if (_splashInFlight || _apiBaseUrl.isEmpty() || _currentPilotId.isEmpty() || _currentPilotToken.isEmpty()) {
        return;
    }
    const QJsonValue entry = firstPendingReport(_pendingSplashes, _currentPilotId);
    if (!entry.isObject()) {
        _splashRetryTimer.stop();
        return;
    }

    const QJsonObject report = entry.toObject().value(QStringLiteral("report")).toObject();
    auto* multiPart = new QHttpMultiPart(QHttpMultiPart::FormDataType);
    for (auto field = report.constBegin(); field != report.constEnd(); ++field) {
        if (field.key() == QStringLiteral("photoPath")) {
            continue;
        }
        QHttpPart part;
        part.setHeader(QNetworkRequest::ContentDispositionHeader,
                       QStringLiteral("form-data; name=\"%1\"").arg(field.key()));
        part.setBody(field.value().toVariant().toString().toUtf8());
        multiPart->append(part);
    }

    // The detection is still reported if its photo is missing or too large
    auto* photo = new QFile(report.value(QStringLiteral("photoPath")).toString(), multiPart);
    if (photo->exists() && photo->size() <= MAX_SPLASH_PHOTO_SIZE && photo->open(QIODevice::ReadOnly)) {
        QHttpPart part;
        part.setHeader(QNetworkRequest::ContentDispositionHeader,
                       QStringLiteral("form-data; name=\"photo\"; filename=\"splash.jpg\""));
        part.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("image/jpeg"));
        part.setBodyDevice(photo);
        multiPart->append(part);
    }

    _splashInFlight = true;
    _splashRetryTimer.start();
    QNetworkRequest request(QUrl(_apiBaseUrl + QStringLiteral("/fleet/splashes")));
    request.setRawHeader("Authorization", QByteArrayLiteral("Bearer ") + _currentPilotToken.toUtf8());
    request.setTransferTimeout(NETWORK_TRANSFER_TIMEOUT_MS);
    QNetworkReply* reply = _networkAccessManager.post(request, multiPart);
    multiPart->setParent(reply);
    connect(reply, &QNetworkReply::finished, this, [this, reply, entry]() {
        reply->deleteLater();
        _splashInFlight = false;
        const int statusCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const bool stored = reply->error() == QNetworkReply::NoError && statusCode >= 200 && statusCode < 300;
        // Retrying cannot help a report the server calls invalid
        const bool invalid = statusCode == 400;
        if (!stored && !invalid) {
            return;
        }
        if (invalid) {
            qCWarning(FleetSyncManagerLog) << "Splash report rejected:" << reply->readAll();
        }
        for (qsizetype i = 0; i < _pendingSplashes.size(); ++i) {
            if (_pendingSplashes.at(i) == entry) {
                _pendingSplashes.removeAt(i);
                savePendingReports(pendingSplashesPath(), _pendingSplashes);
                break;
            }
        }
        _sendPendingSplashes();
    });
}

bool FleetSyncManager::_belongsToCurrentPilot(const QFileInfo &fileInfo) const
{
    // The pilot of an onboard log is not known, so it belongs to whoever downloaded it
    const QDateTime time = isTelemetryLog(fileInfo) ? telemetryStartTime(fileInfo) : fileInfo.lastModified();
    if (!time.isValid() || _currentPilotId.isEmpty()) {
        return false;
    }

    const qint64 timeMs = time.toMSecsSinceEpoch();
    const QStringList history = QSettings().value(PILOT_HISTORY_KEY).toStringList();
    for (auto entry = history.crbegin(); entry != history.crend(); ++entry) {
        if (entry->section(u' ', 0, 0).toLongLong() <= timeMs) {
            return entry->section(u' ', 1) == _currentPilotId;
        }
    }
    return false;
}

void FleetSyncManager::_enqueueMissingLocalLogs()
{
    if (_syncAccessToken.isEmpty()) {
        return;
    }

    QSet<QString> remoteLogs;
    for (const QVariant& v : _logs + _deletedLogs) {
        const QVariantMap log = v.toMap();
        remoteLogs.insert(remoteLogKey(log.value(QStringLiteral("originalName")).toString(),
                                       log.value(QStringLiteral("size")).toLongLong()));
    }

    static const QStringList kFilters = {
        QStringLiteral("*.tlog"), QStringLiteral("*.TLOG"),
        QStringLiteral("*.ulg"),  QStringLiteral("*.ULG"),
        QStringLiteral("*.bin"),  QStringLiteral("*.BIN"),
        QStringLiteral("*.csv"),  QStringLiteral("*.CSV")
    };

    for (const QString &dirPath : _syncDirectories) {
        if (dirPath.isEmpty()) {
            continue;
        }
        const QDir dir(dirPath);
        if (!dir.exists()) {
            continue;
        }
        const QFileInfoList files = dir.entryInfoList(kFilters, QDir::Files | QDir::Readable, QDir::Time);
        for (const QFileInfo &fi : files) {
            const QString absPath = fi.absoluteFilePath();
            if (!_syncExcludePath.isEmpty() && absPath == _syncExcludePath) {
                continue;
            }
            if (fi.size() <= 0 || fi.size() > MAX_LOG_FILE_SIZE) {
                continue;
            }
            // An unfinished download already has its final name and size
            if (_onboardLogDownloading && !isTelemetryLog(fi)) {
                continue;
            }
            if (remoteLogs.contains(remoteLogKey(fi.fileName(), fi.size())) || _attemptedFiles.contains(absPath)
                || _uploadQueue.contains(absPath)) {
                continue;
            }
            if (!_belongsToCurrentPilot(fi)) {
                continue;
            }
            _uploadQueue.append(absPath);
        }
    }

    emit pendingAutoUploadsChanged();

    if (_uploadQueue.isEmpty()) {
        _setAutoSyncStatus(QStringLiteral("Cloud synced"));
        return;
    }

    if (!_busy) {
        _processNextQueuedUpload();
    }
}

void FleetSyncManager::_processNextQueuedUpload()
{
    if (_busy || _uploadQueue.isEmpty() || _syncAccessToken.isEmpty()) {
        return;
    }

    const QString nextFile = _uploadQueue.takeFirst();
    _attemptedFiles.insert(nextFile);
    emit pendingAutoUploadsChanged();

    const int remaining = static_cast<int>(_uploadQueue.size()) + 1;
    _setAutoSyncStatus(QStringLiteral("Uploading %1 log(s) to cloud...").arg(remaining));
    _uploadingFromQueue = true;
    uploadLogFile(_syncAccessToken, nextFile);
}

void FleetSyncManager::downloadLogFile(const QString &accessToken, const QString &logId, const QString &fileName)
{
    if (_apiBaseUrl.isEmpty()) {
        emit downloadCompleted(false, _errorMessage);
        return;
    }
    if (accessToken.isEmpty() || logId.isEmpty()) {
        emit downloadCompleted(false, QStringLiteral("Sign in to download this flight log."));
        return;
    }
    if (!QRegularExpression(QStringLiteral("^[a-fA-F0-9]{24}$")).match(logId).hasMatch()) {
        emit downloadCompleted(false, QStringLiteral("The selected flight log has an invalid ID."));
        return;
    }
    if (_busy) {
        emit downloadCompleted(false, QStringLiteral("Another Fleet request is still in progress."));
        return;
    }

    QString safeFileName = QFileInfo(fileName).fileName();
    safeFileName.replace(u'\\', u'_');
    safeFileName.replace(u'/', u'_');
    if (safeFileName.isEmpty()) {
        safeFileName = QStringLiteral("flight-log-%1.bin").arg(logId);
    }

    QString downloadDirectory = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
    if (downloadDirectory.isEmpty()) {
        downloadDirectory = QDir::homePath();
    }
    if (!QDir().mkpath(downloadDirectory)) {
        emit downloadCompleted(false, QStringLiteral("Could not create the Downloads folder."));
        return;
    }
    const QString basePath = QDir(downloadDirectory).filePath(safeFileName);
    QString outputPath = basePath;
    for (int suffix = 1; QFileInfo::exists(outputPath); ++suffix) {
        const QFileInfo originalInfo(basePath);
        const QString numberedName = QStringLiteral("%1 (%2).%3")
                                         .arg(originalInfo.completeBaseName())
                                         .arg(suffix)
                                         .arg(originalInfo.suffix());
        outputPath = QDir(downloadDirectory).filePath(numberedName);
    }
    auto *outputFile = new QSaveFile(outputPath, this);
    if (!outputFile->open(QIODevice::WriteOnly)) {
        delete outputFile;
        emit downloadCompleted(false, QStringLiteral("Could not save the flight log to the Downloads folder."));
        return;
    }

    QNetworkRequest request(QUrl(_apiBaseUrl + QStringLiteral("/fleet/logs/%1/download").arg(logId)));
    request.setRawHeader("Authorization", QByteArrayLiteral("Bearer ") + accessToken.toUtf8());
    request.setTransferTimeout(NETWORK_TRANSFER_TIMEOUT_MS);
    _setBusy(true);
    _setErrorMessage(QString());
    QNetworkReply *reply = _networkAccessManager.get(request);
    auto *errorBody = new QByteArray;
    connect(reply, &QNetworkReply::readyRead, this, [this, reply, outputFile, errorBody]() {
        const QByteArray data = reply->readAll();
        const int statusCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (statusCode >= 400) {
            errorBody->append(data);
        } else if (outputFile->write(data) != data.size()) {
            _setErrorMessage(QStringLiteral("Could not write the downloaded flight log to disk."));
            reply->abort();
        }
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply, outputFile, errorBody, outputPath]() {
        const QByteArray remaining = reply->readAll();
        const int statusCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (statusCode >= 400) {
            errorBody->append(remaining);
        } else if (!remaining.isEmpty() && outputFile->write(remaining) != remaining.size()) {
            _setErrorMessage(QStringLiteral("Could not write the downloaded flight log to disk."));
        }

        const bool success = reply->error() == QNetworkReply::NoError && statusCode >= 200 && statusCode < 300
                          && _errorMessage.isEmpty();
        if (success && outputFile->commit()) {
            emit downloadCompleted(true, QStringLiteral("Flight log saved to %1.").arg(outputPath));
        } else {
            outputFile->cancelWriting();
            if (_errorMessage.isEmpty()) {
                _setErrorMessage(_messageFromReply(*errorBody, QStringLiteral("Could not download the flight log.")));
            }
            emit downloadCompleted(false, _errorMessage);
        }
        _setBusy(false);
        outputFile->deleteLater();
        delete errorBody;
        reply->deleteLater();
    });
}

void FleetSyncManager::publishLiveTelemetry(const QString &accessToken, const QVariantMap &payload)
{
    if (_apiBaseUrl.isEmpty() || accessToken.isEmpty() || _telemetryInFlight) {
        return;
    }

    _telemetryInFlight = true;
    QNetworkRequest request(QUrl(_apiBaseUrl + QStringLiteral("/fleet/telemetry")));
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    request.setRawHeader("Authorization", QByteArrayLiteral("Bearer ") + accessToken.toUtf8());
    request.setTransferTimeout(4000);

    const QByteArray body = QJsonDocument(QJsonObject::fromVariantMap(payload)).toJson(QJsonDocument::Compact);
    QNetworkReply *reply = _networkAccessManager.post(request, body);
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        _telemetryInFlight = false;
        reply->deleteLater();
    });
}

void FleetSyncManager::publishFlightPlan(const QString &accessToken,
                                         const QString &planName,
                                         const QVariantList &waypoints)
{
    if (_apiBaseUrl.isEmpty() || accessToken.isEmpty() || waypoints.isEmpty()) {
        return;
    }

    QJsonObject payload;
    payload.insert(QStringLiteral("name"), planName.trimmed().isEmpty() ? QStringLiteral("Saved Mission Plan") : planName.trimmed());
    payload.insert(QStringLiteral("waypoints"), QJsonArray::fromVariantList(waypoints));

    QNetworkRequest request(QUrl(_apiBaseUrl + QStringLiteral("/fleet/plan")));
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    request.setRawHeader("Authorization", QByteArrayLiteral("Bearer ") + accessToken.toUtf8());
    request.setTransferTimeout(10000);

    const QByteArray body = QJsonDocument(payload).toJson(QJsonDocument::Compact);
    QNetworkReply *reply = _networkAccessManager.post(request, body);
    connect(reply, &QNetworkReply::finished, this, [reply]() {
        reply->deleteLater();
    });
}
