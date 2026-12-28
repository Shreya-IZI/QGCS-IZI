#include "VisionLinkSyncWorker.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QDateTime>
#include <QtCore/QJsonArray>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QSettings>
#include <QtCore/QUrl>
#include <QtCore/QUuid>
#include <QtNetwork/QNetworkReply>
#include <QtNetwork/QNetworkRequest>

#include "CompanyNetworkSettings.h"
#include "QGCLoggingCategory.h"
#include "VisionLinkLocalDb.h"

QGC_LOGGING_CATEGORY(VisionLinkSyncWorkerLog, "Company.VisionLinkSyncWorker")

Q_APPLICATION_STATIC(VisionLinkSyncWorker, _visionLinkSyncWorkerInstance);

namespace {

constexpr int SYNC_INTERVAL_MS = 10000;
constexpr int OUTBOX_BATCH_SIZE = 50;
constexpr int TELEMETRY_BATCH_SIZE = 200;

bool isLoopbackHost(const QString &urlText)
{
    const QString host = QUrl(urlText).host().toLower();
    return host == QStringLiteral("127.0.0.1") || host == QStringLiteral("localhost") || host == QStringLiteral("::1");
}

} // namespace

VisionLinkSyncWorker *VisionLinkSyncWorker::instance()
{
    return _visionLinkSyncWorkerInstance();
}

VisionLinkSyncWorker::VisionLinkSyncWorker(QObject *parent)
    : QObject(parent)
{
    QSettings settings;
    settings.beginGroup(QStringLiteral("VisionLink"));
    _apiBaseUrl = settings.value(QStringLiteral("apiBaseUrl"), QStringLiteral("http://127.0.0.1:8000")).toString().trimmed();
    while (_apiBaseUrl.endsWith(QLatin1Char('/'))) {
        _apiBaseUrl.chop(1);
    }
    _clientId = settings.value(QStringLiteral("clientId")).toString().trimmed();
    if (_clientId.isEmpty()) {
        _clientId = QStringLiteral("izigcs-%1").arg(QUuid::createUuid().toString(QUuid::Id128).left(12));
        settings.setValue(QStringLiteral("clientId"), _clientId);
    }
    _enabled = settings.value(QStringLiteral("syncEnabled"), true).toBool();
    settings.endGroup();

    _timer.setInterval(SYNC_INTERVAL_MS);
    connect(&_timer, &QTimer::timeout, this, &VisionLinkSyncWorker::syncNow);

    _statusText = tr("Idle");
}

void VisionLinkSyncWorker::setApiBaseUrl(const QString &url)
{
    QString normalized = url.trimmed();
    while (normalized.endsWith(QLatin1Char('/'))) {
        normalized.chop(1);
    }
    if (normalized.isEmpty() || _apiBaseUrl == normalized) {
        return;
    }
    _apiBaseUrl = normalized;
    QSettings settings;
    settings.beginGroup(QStringLiteral("VisionLink"));
    settings.setValue(QStringLiteral("apiBaseUrl"), _apiBaseUrl);
    settings.endGroup();
    emit apiBaseUrlChanged(_apiBaseUrl);
}

void VisionLinkSyncWorker::setEnabled(bool enabled)
{
    if (_enabled == enabled) {
        return;
    }
    _enabled = enabled;
    QSettings settings;
    settings.beginGroup(QStringLiteral("VisionLink"));
    settings.setValue(QStringLiteral("syncEnabled"), _enabled);
    settings.endGroup();
    emit enabledChanged(_enabled);
    if (_enabled) {
        start();
    } else {
        stop();
    }
}

void VisionLinkSyncWorker::setAccessToken(const QString &token)
{
    const QString trimmed = token.trimmed();
    if (_accessToken != trimmed) {
        _accessToken = trimmed;
        emit tokenChanged();
        if (!_accessToken.isEmpty() && _enabled) {
            syncNow();
        }
    }
}

void VisionLinkSyncWorker::clearAccessToken()
{
    if (!_accessToken.isEmpty()) {
        _accessToken.clear();
        emit tokenChanged();
    }
}

void VisionLinkSyncWorker::start()
{
    if (_enabled && !_timer.isActive()) {
        _timer.start();
        qCDebug(VisionLinkSyncWorkerLog) << "Started VisionLinkSyncWorker polling:" << _apiBaseUrl;
    }
}

void VisionLinkSyncWorker::stop()
{
    if (_timer.isActive()) {
        _timer.stop();
        qCDebug(VisionLinkSyncWorkerLog) << "Stopped VisionLinkSyncWorker";
    }
}

void VisionLinkSyncWorker::_setBusy(bool busy)
{
    if (_busy != busy) {
        _busy = busy;
        emit busyChanged(_busy);
    }
}

void VisionLinkSyncWorker::_setStatus(const QString &status, const QString &error)
{
    _statusText = status;
    _lastError = error;
    emit statusChanged();
}

bool VisionLinkSyncWorker::_isAllowedByOfflinePolicy() const
{
    if (isLoopbackHost(_apiBaseUrl)) {
        return true;
    }
    CompanyNetworkSettings *net = CompanyNetworkSettings::instance();
    if (net && net->offlineOnlyMode()) {
        return false;
    }
    return true;
}

void VisionLinkSyncWorker::login(const QString &identifier, const QString &password)
{
    if (identifier.trimmed().isEmpty() || password.isEmpty()) {
        emit loginCompleted(false, tr("Username/email and password are required."));
        return;
    }
    if (!_isAllowedByOfflinePolicy()) {
        emit loginCompleted(false, tr("Strict offline-only mode is enabled."));
        return;
    }

    QJsonObject body;
    body.insert(QStringLiteral("identifier"), identifier.trimmed());
    body.insert(QStringLiteral("password"), password);

    QNetworkRequest req(QUrl(_apiBaseUrl + QStringLiteral("/api/v1/auth/login")));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    req.setTransferTimeout(10000);

    QNetworkReply *reply = _nam.post(req, QJsonDocument(body).toJson(QJsonDocument::Compact));
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        const QByteArray raw = reply->readAll();
        const int httpStatus = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QNetworkReply::NetworkError netErr = reply->error();
        const QString errStr = reply->errorString();
        reply->deleteLater();

        if (netErr != QNetworkReply::NoError || httpStatus < 200 || httpStatus >= 300) {
            emit loginCompleted(false, errStr);
            return;
        }
        const QJsonDocument doc = QJsonDocument::fromJson(raw);
        const QString token = doc.object().value(QStringLiteral("access_token")).toString();
        if (token.isEmpty()) {
            emit loginCompleted(false, tr("Server response missing access_token."));
            return;
        }
        setAccessToken(token);
        emit loginCompleted(true, tr("Signed in to VisionLink API."));
    });
}

void VisionLinkSyncWorker::syncNow()
{
    if (!_enabled || _busy) {
        return;
    }
    VisionLinkLocalDb *localDb = VisionLinkLocalDb::instance();
    if (!localDb || !localDb->ready()) {
        return;
    }
    if (_accessToken.isEmpty()) {
        _setStatus(tr("Waiting for VisionLink sign-in"));
        return;
    }
    if (!_isAllowedByOfflinePolicy()) {
        _setStatus(tr("Paused (Strict offline-only mode)"));
        return;
    }

    localDb->refreshPendingCounts();
    if (localDb->pendingSyncCount() > 0) {
        _flushOutboxBatch();
    } else if (localDb->pendingTelemetryCount() > 0) {
        _flushTelemetryBatch();
    }
}

void VisionLinkSyncWorker::_flushOutboxBatch()
{
    VisionLinkLocalDb *localDb = VisionLinkLocalDb::instance();
    if (!localDb) {
        return;
    }
    const QVariantList ops = localDb->pendingSyncOperations(OUTBOX_BATCH_SIZE);
    if (ops.isEmpty()) {
        _flushTelemetryBatch();
        return;
    }

    QJsonArray opArray;
    for (const QVariant &itemVar : ops) {
        const QVariantMap item = itemVar.toMap();
        QJsonObject obj;
        obj.insert(QStringLiteral("idempotency_key"), item.value(QStringLiteral("idempotency_key")).toString());
        obj.insert(QStringLiteral("entity_type"), item.value(QStringLiteral("entity_type")).toString());
        obj.insert(QStringLiteral("entity_id"), item.value(QStringLiteral("entity_id")).toString());
        obj.insert(QStringLiteral("operation"), item.value(QStringLiteral("operation")).toString());
        obj.insert(QStringLiteral("client_version"), item.value(QStringLiteral("client_version")).toInt());
        obj.insert(QStringLiteral("payload"), QJsonObject::fromVariantMap(item.value(QStringLiteral("payload")).toMap()));
        opArray.append(obj);
    }

    QJsonObject body;
    body.insert(QStringLiteral("client_id"), _clientId);
    body.insert(QStringLiteral("operations"), opArray);

    QNetworkRequest req(QUrl(_apiBaseUrl + QStringLiteral("/api/v1/sync/push")));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    req.setRawHeader("Authorization", QByteArrayLiteral("Bearer ") + _accessToken.toUtf8());
    req.setTransferTimeout(15000);

    _setBusy(true);
    _setStatus(tr("Syncing %1 queued item(s)…").arg(opArray.size()));

    QNetworkReply *reply = _nam.post(req, QJsonDocument(body).toJson(QJsonDocument::Compact));
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        const QByteArray raw = reply->readAll();
        const int httpStatus = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QNetworkReply::NetworkError netErr = reply->error();
        const QString errStr = reply->errorString();
        reply->deleteLater();
        _setBusy(false);

        if (netErr != QNetworkReply::NoError || httpStatus < 200 || httpStatus >= 300) {
            _setStatus(tr("Offline — queued for retry"), errStr);
            qCWarning(VisionLinkSyncWorkerLog) << "Sync push failed:" << httpStatus << errStr;
            return;
        }

        VisionLinkLocalDb *db = VisionLinkLocalDb::instance();
        const QJsonArray results = QJsonDocument::fromJson(raw).object().value(QStringLiteral("results")).toArray();
        if (db) {
            for (const QJsonValue &val : results) {
                const QJsonObject res = val.toObject();
                const QString key = res.value(QStringLiteral("idempotency_key")).toString();
                const QString rawState = res.value(QStringLiteral("state")).toString();
                const QString normalizedState = (rawState == QStringLiteral("skipped")) ? QStringLiteral("synced") : rawState;
                db->markSyncResult(key, normalizedState, res.value(QStringLiteral("error")).toString());
            }
        }

        _lastSyncUtc = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
        _setStatus(tr("Synced %1 item(s)").arg(results.size()));

        if (db && db->pendingTelemetryCount() > 0) {
            _flushTelemetryBatch();
        }
    });
}

void VisionLinkSyncWorker::_flushTelemetryBatch()
{
    VisionLinkLocalDb *localDb = VisionLinkLocalDb::instance();
    if (!localDb) {
        return;
    }
    const QVariantMap batch = localDb->pendingTelemetryBatch(TELEMETRY_BATCH_SIZE);
    if (batch.isEmpty()) {
        return;
    }

    const QString sessionId = batch.value(QStringLiteral("session_id")).toString();
    const QVariantList seqs = batch.value(QStringLiteral("seqs")).toList();
    const QVariantList records = batch.value(QStringLiteral("records")).toList();
    if (sessionId.isEmpty() || records.isEmpty()) {
        return;
    }

    QJsonObject body;
    body.insert(QStringLiteral("session_id"), sessionId);
    body.insert(QStringLiteral("records"), QJsonArray::fromVariantList(records));

    QNetworkRequest req(QUrl(_apiBaseUrl + QStringLiteral("/api/v1/telemetry/batch")));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    req.setRawHeader("Authorization", QByteArrayLiteral("Bearer ") + _accessToken.toUtf8());
    req.setTransferTimeout(15000);

    _setBusy(true);
    _setStatus(tr("Uploading %1 telemetry sample(s)…").arg(records.size()));

    QNetworkReply *reply = _nam.post(req, QJsonDocument(body).toJson(QJsonDocument::Compact));
    connect(reply, &QNetworkReply::finished, this, [this, reply, sessionId, seqs]() {
        const int httpStatus = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QNetworkReply::NetworkError netErr = reply->error();
        const QString errStr = reply->errorString();
        reply->deleteLater();
        _setBusy(false);

        if (netErr != QNetworkReply::NoError || httpStatus < 200 || httpStatus >= 300) {
            _setStatus(tr("Telemetry queued — retry pending"), errStr);
            qCWarning(VisionLinkSyncWorkerLog) << "Telemetry upload failed:" << httpStatus << errStr;
            return;
        }

        if (VisionLinkLocalDb *db = VisionLinkLocalDb::instance()) {
            db->markTelemetryUploaded(sessionId, seqs);
        }
        _lastSyncUtc = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
        _setStatus(tr("Uploaded %1 telemetry sample(s)").arg(seqs.size()));
    });
}
