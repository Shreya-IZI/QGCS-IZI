#include "FleetSyncManager.h"

#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QFileInfo>
#include <QtCore/QJsonArray>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QRegularExpression>
#include <QtCore/QSaveFile>
#include <QtCore/QStandardPaths>
#include <QtCore/QUrl>
#include <QtNetwork/QHttpMultiPart>
#include <QtNetwork/QNetworkReply>
#include <QtNetwork/QNetworkRequest>

namespace {

constexpr qint64 MAX_LOG_FILE_SIZE = 500LL * 1024 * 1024;
constexpr int NETWORK_TRANSFER_TIMEOUT_MS = 300000;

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
        emit uploadCompleted(false, QStringLiteral("Flight log files must be between 1 byte and 500 MB."));
        return;
    }
    if (suffix != QStringLiteral("tlog") && suffix != QStringLiteral("ulg") && suffix != QStringLiteral("bin")) {
        emit uploadCompleted(false, QStringLiteral("Choose a .tlog, .ulg, or .bin flight log."));
        return;
    }

    auto *multiPart = new QHttpMultiPart(QHttpMultiPart::FormDataType);
    auto *file = new QFile(fileInfo.absoluteFilePath(), multiPart);
    if (!file->open(QIODevice::ReadOnly)) {
        delete multiPart;
        emit uploadCompleted(false, QStringLiteral("The selected flight log could not be read."));
        return;
    }

    // Estimate duration for .tlog files from first/last 8-byte big-endian microsecond timestamps
    double estimatedDurationSec = -1.0;
    if (suffix == QStringLiteral("tlog") && fileInfo.size() >= 18) {
        auto readTsAt = [](const QByteArray &buf, qsizetype offset) -> quint64 {
            const auto *u = reinterpret_cast<const quint8 *>(buf.constData() + offset);
            return (static_cast<quint64>(u[0]) << 56) | (static_cast<quint64>(u[1]) << 48)
                 | (static_cast<quint64>(u[2]) << 40) | (static_cast<quint64>(u[3]) << 32)
                 | (static_cast<quint64>(u[4]) << 24) | (static_cast<quint64>(u[5]) << 16)
                 | (static_cast<quint64>(u[6]) << 8)  | static_cast<quint64>(u[7]);
        };
        const QByteArray head = file->read(4096);
        quint64 firstTs = 0;
        for (qsizetype i = 0; i + 9 <= head.size(); ++i) {
            const uint8_t magic = static_cast<uint8_t>(head.at(i + 8));
            if (magic == 0xFD || magic == 0xFE) {
                const quint64 ts = readTsAt(head, i);
                if (ts > 1500000000000000ULL && ts < 2200000000000000ULL) {
                    firstTs = ts;
                    break;
                }
            }
        }
        if (firstTs > 0) {
            const qint64 tailStart = std::max<qint64>(0, fileInfo.size() - 65536);
            file->seek(tailStart);
            const QByteArray tail = file->readAll();
            quint64 lastTs = firstTs;
            for (qsizetype i = tail.size() - 9; i >= 0; --i) {
                const uint8_t magic = static_cast<uint8_t>(tail.at(i + 8));
                if (magic == 0xFD || magic == 0xFE) {
                    const quint64 ts = readTsAt(tail, i);
                    if (ts >= firstTs && (ts - firstTs) <= 43200000000ULL) {
                        lastTs = ts;
                        break;
                    }
                }
            }
            estimatedDurationSec = static_cast<double>(lastTs - firstTs) * 1e-6;
        }
        file->seek(0);
    }

    if (estimatedDurationSec >= 0.0) {
        QHttpPart durPart;
        durPart.setHeader(QNetworkRequest::ContentDispositionHeader, QStringLiteral("form-data; name=\"durationSeconds\""));
        durPart.setBody(QByteArray::number(estimatedDurationSec, 'f', 1));
        multiPart->append(durPart);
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
    connect(reply, &QNetworkReply::finished, this, [this, reply, accessToken, safeFileName]() {
        const QByteArray body = reply->readAll();
        const int statusCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const bool success = reply->error() == QNetworkReply::NoError && statusCode >= 200 && statusCode < 300;
        const QString message = success
            ? QStringLiteral("%1 uploaded to Fleet.").arg(safeFileName)
            : _messageFromReply(body, QStringLiteral("Could not upload the flight log."));
        const bool wasFromQueue = _uploadingFromQueue;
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

void FleetSyncManager::_setAutoSyncStatus(const QString &status)
{
    if (_autoSyncStatus != status) {
        _autoSyncStatus = status;
        emit autoSyncStatusChanged();
    }
}

void FleetSyncManager::_enqueueMissingLocalLogs()
{
    if (_syncAccessToken.isEmpty()) {
        return;
    }

    QSet<QString> remoteNames;
    for (const QVariant &v : _logs) {
        const QString name = v.toMap().value(QStringLiteral("originalName")).toString();
        if (!name.isEmpty()) {
            remoteNames.insert(name);
        }
    }

    static const QStringList kFilters = {
        QStringLiteral("*.tlog"), QStringLiteral("*.TLOG"),
        QStringLiteral("*.ulg"),  QStringLiteral("*.ULG"),
        QStringLiteral("*.bin"),  QStringLiteral("*.BIN")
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
            if (remoteNames.contains(fi.fileName()) || _attemptedFiles.contains(absPath) || _uploadQueue.contains(absPath)) {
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
