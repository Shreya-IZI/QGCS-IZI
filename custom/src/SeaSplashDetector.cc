#include "SeaSplashDetector.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <queue>

#include <QtCore/QApplicationStatic>
#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QStandardPaths>
#include <QtCore/QTimeZone>
#include <QtGui/QImage>
#include <QtGui/QPainter>
#include <QtGui/QPen>

#include "AppSettings.h"
#include "CompanyCsvLogger.h"
#include "CompanyPayloadInterface.h"
#include "Gimbal.h"
#include "GimbalController.h"
#include "MAVLinkLib.h"
#include "MAVLinkProtocol.h"
#include "MultiVehicleManager.h"
#include "QGCLoggingCategory.h"
#include "SettingsManager.h"
#include "Vehicle.h"
#include "VehicleLinkManager.h"
#include "VideoManager.h"

QGC_LOGGING_CATEGORY(SeaSplashDetectorLog, "custom.seasplash")

Q_APPLICATION_STATIC(SeaSplashDetector, _seaSplashDetectorInstance);

namespace {
constexpr double kDegToRad = 3.14159265358979323846 / 180.0;
constexpr double kRadToDeg = 180.0 / 3.14159265358979323846;
} // namespace

SeaSplashDetector *SeaSplashDetector::instance()
{
    return _seaSplashDetectorInstance();
}

SeaSplashDetector::SeaSplashDetector(QObject *parent)
    : QObject(parent)
    , _bgLuma(kGridW * kGridH, 0.0f)
{
    _sampleClock.start();

    if (MultiVehicleManager *mvm = MultiVehicleManager::instance()) {
        connect(mvm, &MultiVehicleManager::activeVehicleChanged,
                this, &SeaSplashDetector::_onActiveVehicleChanged);
        if (mvm->activeVehicle() && !mvm->activeVehicle()->isOfflineEditingVehicle()) {
            _vehicle = mvm->activeVehicle();
        }
    }
    _statusText = tr("Sea Splash Watch: OFF");
}

SeaSplashDetector::~SeaSplashDetector() = default;

void SeaSplashDetector::setVideoSink(QVideoSink *sink)
{
    if (_videoSink == sink) {
        return;
    }
    if (_videoSink) {
        disconnect(_videoSink, nullptr, this, nullptr);
    }
    _videoSink = sink;
    if (_videoSink) {
        connect(_videoSink, &QVideoSink::videoFrameChanged,
                this, &SeaSplashDetector::_onVideoFrameChanged);
    }
    _resetBackground();
    emit videoSinkChanged();
}

void SeaSplashDetector::setEnabled(bool enabled)
{
    if (_enabled == enabled) {
        return;
    }
    _enabled = enabled;
    _resetBackground();
    if (!_enabled) {
        _splashActive = false;
        _activeBoxNorm = QRectF();
        emit detectionChanged();
        _setStatus(tr("Sea Splash Watch: OFF"));
    } else {
        _setStatus(tr("Sea Splash Watch: ARMED (Calibrating sea background...)"));
    }
    emit enabledChanged();
}

void SeaSplashDetector::setSensitivity(int level)
{
    const int clamped = std::clamp(level, 0, 2);
    if (_sensitivity == clamped) {
        return;
    }
    _sensitivity = clamped;
    emit configChanged();
}

void SeaSplashDetector::clearSplashEvents()
{
    _splashEvents.clear();
    _latestSplash.clear();
    _splashActive = false;
    _activeBoxNorm = QRectF();
    emit splashEventsChanged();
    emit detectionChanged();
}

void SeaSplashDetector::dismissActiveAlert()
{
    if (_splashActive) {
        _splashActive = false;
        _activeBoxNorm = QRectF();
        emit detectionChanged();
    }
}

void SeaSplashDetector::simulateSplashEvent(double normX, double normY)
{
    const double cx = std::clamp(normX, 0.1, 0.9);
    const double cy = std::clamp(normY, 0.1, 0.9);
    const QRectF box(std::max(0.0, cx - 0.055), std::max(0.0, cy - 0.065), 0.11, 0.13);
    _recordSplashEvent(QImage(), box, 0.94, true);
}

void SeaSplashDetector::_onActiveVehicleChanged(Vehicle *vehicle)
{
    _vehicle = (vehicle && !vehicle->isOfflineEditingVehicle()) ? vehicle : nullptr;
}

void SeaSplashDetector::_resetBackground()
{
    std::fill(_bgLuma.begin(), _bgLuma.end(), 0.0f);
    _bgInitialized = false;
    _warmupFrames = 0;
    _consecutiveHits = 0;
    _haveLastGimbal = false;
}

void SeaSplashDetector::_setStatus(const QString &text)
{
    if (_statusText != text) {
        _statusText = text;
        emit statusTextChanged();
    }
}

void SeaSplashDetector::_onVideoFrameChanged(const QVideoFrame &frame)
{
    const qint64 nowMs = _sampleClock.elapsed();

    // Auto-clear transient bounding box overlay after 5 seconds
    if (_splashActive && _activeBoxExpireMs > 0 && nowMs > _activeBoxExpireMs) {
        _splashActive = false;
        _activeBoxNorm = QRectF();
        emit detectionChanged();
    }

    if (!_enabled || !frame.isValid()) {
        return;
    }

    // Throttle analysis to ~10 Hz (100 ms) so UI stays completely smooth
    if ((nowMs - _lastProcessedMs) < 100) {
        return;
    }
    _lastProcessedMs = nowMs;

    // Suppress false detections while gimbal is actively slewing/panning
    float curPitch = -30.0f;
    float curYaw = 0.0f;
    if (CompanyPayloadInterface *payload = CompanyPayloadInterface::instance()) {
        curPitch = payload->pitch();
        curYaw = payload->yaw();
    } else if (_vehicle && _vehicle->gimbalController() && _vehicle->gimbalController()->activeGimbal()) {
        Gimbal *g = _vehicle->gimbalController()->activeGimbal();
        if (g->absolutePitch()) curPitch = static_cast<float>(g->absolutePitch()->rawValue().toDouble());
        if (g->yawLock() && g->absoluteYaw()) curYaw = static_cast<float>(g->absoluteYaw()->rawValue().toDouble());
        else if (g->bodyYaw()) curYaw = static_cast<float>(g->bodyYaw()->rawValue().toDouble());
    }
    if (_haveLastGimbal) {
        if (std::abs(curPitch - _lastGimbalPitch) > 1.5f || std::abs(curYaw - _lastGimbalYaw) > 1.8f) {
            _lastGimbalPitch = curPitch;
            _lastGimbalYaw = curYaw;
            _resetBackground();
            _setStatus(tr("Sea Splash Watch: Gimbal moving — recalibrating..."));
            return;
        }
    }
    _lastGimbalPitch = curPitch;
    _lastGimbalYaw = curYaw;
    _haveLastGimbal = true;

    const QImage fullImg = frame.toImage();
    if (fullImg.isNull()) {
        return;
    }

    const QImage small = fullImg.scaled(kGridW, kGridH, Qt::IgnoreAspectRatio, Qt::FastTransformation)
                             .convertToFormat(QImage::Format_RGB888);

    // Sensitivity thresholds: (deltaLuma, minFoamLuma, maxSat, minBlobPixels)
    const float deltaThresh = (_sensitivity == 2) ? 28.0f : (_sensitivity == 1 ? 38.0f : 50.0f);
    const int minFoamLuma   = (_sensitivity == 2) ? 140   : (_sensitivity == 1 ? 155   : 170);
    const int maxFoamSat    = (_sensitivity == 2) ? 75    : (_sensitivity == 1 ? 65    : 55);
    const int minBlobPx     = (_sensitivity == 2) ? 10    : (_sensitivity == 1 ? 16    : 24);
    const int maxBlobPx     = (kGridW * kGridH) / 3; // Ignore full-frame exposure jumps

    if (!_bgInitialized) {
        for (int y = 0; y < kGridH; ++y) {
            const uchar *row = small.constScanLine(y);
            for (int x = 0; x < kGridW; ++x) {
                const int r = row[x * 3];
                const int g = row[x * 3 + 1];
                const int b = row[x * 3 + 2];
                _bgLuma[y * kGridW + x] = 0.299f * r + 0.587f * g + 0.114f * b;
            }
        }
        _bgInitialized = true;
        _warmupFrames = 1;
        return;
    }

    std::vector<uint8_t> mask(kGridW * kGridH, 0);
    int maskCount = 0;
    constexpr float kAlpha = 0.04f; // ~2.5s rolling sea background

    for (int y = 0; y < kGridH; ++y) {
        const uchar *row = small.constScanLine(y);
        for (int x = 0; x < kGridW; ++x) {
            const int idx = y * kGridW + x;
            const int r = row[x * 3];
            const int g = row[x * 3 + 1];
            const int b = row[x * 3 + 2];
            const float luma = 0.299f * r + 0.587f * g + 0.114f * b;
            const int sat = std::max({r, g, b}) - std::min({r, g, b});

            const float diff = luma - _bgLuma[idx];
            if (_warmupFrames >= 8 && diff >= deltaThresh && luma >= minFoamLuma && sat <= maxFoamSat) {
                mask[idx] = 1;
                ++maskCount;
            }
            // Slowly adapt background (slower on candidate splash pixels so splash stays visible for 2-3s)
            const float alpha = mask[idx] ? (kAlpha * 0.15f) : kAlpha;
            _bgLuma[idx] = (1.0f - alpha) * _bgLuma[idx] + alpha * luma;
        }
    }

    if (_warmupFrames < 8) {
        ++_warmupFrames;
        if (_warmupFrames == 8) {
            _setStatus(tr("Sea Splash Watch: ACTIVE — Scanning sea surface"));
        }
        return;
    }

    if (maskCount < minBlobPx || maskCount > maxBlobPx) {
        _consecutiveHits = 0;
        return;
    }

    // 4-connected component labeling to find largest coherent splash plume
    std::vector<uint8_t> visited(kGridW * kGridH, 0);
    int bestCount = 0;
    int bestMinX = 0, bestMaxX = 0, bestMinY = 0, bestMaxY = 0;

    for (int y = 0; y < kGridH; ++y) {
        for (int x = 0; x < kGridW; ++x) {
            const int startIdx = y * kGridW + x;
            if (!mask[startIdx] || visited[startIdx]) {
                continue;
            }
            int cnt = 0;
            int minX = x, maxX = x, minY = y, maxY = y;
            std::queue<int> q;
            q.push(startIdx);
            visited[startIdx] = 1;

            while (!q.empty()) {
                const int cur = q.front();
                q.pop();
                const int cx = cur % kGridW;
                const int cy = cur / kGridW;
                ++cnt;
                minX = std::min(minX, cx);
                maxX = std::max(maxX, cx);
                minY = std::min(minY, cy);
                maxY = std::max(maxY, cy);

                static constexpr int dx[4] = {1, -1, 0, 0};
                static constexpr int dy[4] = {0, 0, 1, -1};
                for (int k = 0; k < 4; ++k) {
                    const int nx = cx + dx[k];
                    const int ny = cy + dy[k];
                    if (nx >= 0 && nx < kGridW && ny >= 0 && ny < kGridH) {
                        const int nIdx = ny * kGridW + nx;
                        if (mask[nIdx] && !visited[nIdx]) {
                            visited[nIdx] = 1;
                            q.push(nIdx);
                        }
                    }
                }
            }

            if (cnt > bestCount) {
                bestCount = cnt;
                bestMinX = minX;
                bestMaxX = maxX;
                bestMinY = minY;
                bestMaxY = maxY;
            }
        }
    }

    if (bestCount < minBlobPx || bestCount > maxBlobPx) {
        _consecutiveHits = 0;
        return;
    }

    const double normX = (0.5 * (bestMinX + bestMaxX)) / static_cast<double>(kGridW);
    const double normY = (0.5 * (bestMinY + bestMaxY)) / static_cast<double>(kGridH);

    // Require 3 consecutive samples (~0.3s) in the same region to confirm a real 2-3s splash
    if (_consecutiveHits > 0 && std::hypot(normX - _candNormX, normY - _candNormY) < 0.14) {
        ++_consecutiveHits;
    } else {
        _consecutiveHits = 1;
    }
    _candNormX = normX;
    _candNormY = normY;

    if (_consecutiveHits >= 3 && (nowMs - _lastConfirmedMs) >= 2500) {
        _lastConfirmedMs = nowMs;
        _consecutiveHits = 0;
        const double pad = 0.02;
        const double bx = std::max(0.0, static_cast<double>(bestMinX) / kGridW - pad);
        const double by = std::max(0.0, static_cast<double>(bestMinY) / kGridH - pad);
        const double bw = std::min(1.0 - bx, static_cast<double>(bestMaxX - bestMinX + 1) / kGridW + 2.0 * pad);
        const double bh = std::min(1.0 - by, static_cast<double>(bestMaxY - bestMinY + 1) / kGridH + 2.0 * pad);
        const double conf = std::clamp(0.65 + (static_cast<double>(bestCount) / 180.0) * 0.34, 0.65, 0.99);
        _recordSplashEvent(fullImg, QRectF(bx, by, bw, bh), conf, false);
    }
}

SeaSplashDetector::GeoResult SeaSplashDetector::_geolocateNormalizedPixel(double normX, double normY, int frameW, int frameH) const
{
    GeoResult res;
    if (!_vehicle || !_vehicle->coordinate().isValid()) {
        return res;
    }
    const QGeoCoordinate droneCoord = _vehicle->coordinate();
    if (std::abs(droneCoord.latitude()) < 1e-6 && std::abs(droneCoord.longitude()) < 1e-6) {
        return res;
    }

    // Drone heading & altitude above sea
    const double headingDeg = _vehicle->heading() ? _vehicle->heading()->rawValue().toDouble() : 0.0;
    const double altAmsl = _vehicle->altitudeAMSL() ? _vehicle->altitudeAMSL()->rawValue().toDouble() : 0.0;
    const double altRel  = _vehicle->altitudeRelative() ? _vehicle->altitudeRelative()->rawValue().toDouble() : 0.0;
    const double heightAboveSeaM = (altAmsl > 1.0) ? altAmsl : std::max(2.0, altRel);

    // Gimbal pitch & yaw
    double gimbalPitchDeg = -30.0;
    double gimbalYawOffsetDeg = 0.0;
    bool yawIsWorld = false;

    if (CompanyPayloadInterface *payload = CompanyPayloadInterface::instance()) {
        if (std::isfinite(payload->pitch())) {
            gimbalPitchDeg = payload->pitch();
        }
        if (std::isfinite(payload->yaw())) {
            gimbalYawOffsetDeg = payload->yaw();
        }
    } else if (_vehicle->gimbalController() && _vehicle->gimbalController()->activeGimbal()) {
        Gimbal *g = _vehicle->gimbalController()->activeGimbal();
        if (g->absolutePitch() && !std::isnan(g->absolutePitch()->rawValue().toDouble())) {
            gimbalPitchDeg = g->absolutePitch()->rawValue().toDouble();
        }
        if (g->yawLock() && g->absoluteYaw() && !std::isnan(g->absoluteYaw()->rawValue().toDouble())) {
            gimbalYawOffsetDeg = g->absoluteYaw()->rawValue().toDouble();
            yawIsWorld = true;
        } else if (g->bodyYaw() && !std::isnan(g->bodyYaw()->rawValue().toDouble())) {
            gimbalYawOffsetDeg = g->bodyYaw()->rawValue().toDouble();
        }
    }

    // Camera FOV
    double hfovDeg = 45.0;
    if (VideoManager *vm = VideoManager::instance(); vm && vm->hfov() > 1.0) {
        hfovDeg = vm->hfov();
    }
    const double aspect = (frameW > 0 && frameH > 0) ? (static_cast<double>(frameH) / frameW) : (9.0 / 16.0);
    const double tanHalfH = std::tan((hfovDeg * 0.5) * kDegToRad);
    const double tanHalfV = tanHalfH * aspect;

    // Off-center pixel ray offsets (u in [-0.5, +0.5], v in [-0.5, +0.5]; +v is downward)
    const double u = std::clamp(normX, 0.0, 1.0) - 0.5;
    const double v = std::clamp(normY, 0.0, 1.0) - 0.5;
    const double dYawDeg   = std::atan(2.0 * u * tanHalfH) * kRadToDeg;
    const double dPitchDeg = std::atan(2.0 * v * tanHalfV) * kRadToDeg;

    const double baseAzimuth = yawIsWorld ? gimbalYawOffsetDeg : (headingDeg + gimbalYawOffsetDeg);
    const double rayAzimuthDeg = std::fmod(std::fmod(baseAzimuth + dYawDeg, 360.0) + 360.0, 360.0);

    // Depression angle below horizon (positive = looking down at sea)
    const double baseDownDeg = (gimbalPitchDeg < -1.0) ? std::abs(gimbalPitchDeg) : 25.0;
    const double rayDownDeg = std::clamp(baseDownDeg + dPitchDeg, 3.0, 89.5);
    const double groundDistM = std::min(3000.0, std::max(1.0, heightAboveSeaM / std::tan(rayDownDeg * kDegToRad)));

    const QGeoCoordinate projected = droneCoord.atDistanceAndAzimuth(groundDistM, rayAzimuthDeg);
    res.valid = projected.isValid();
    res.coord = QGeoCoordinate(projected.latitude(), projected.longitude(), 0.0);
    res.groundDistM = groundDistM;
    res.rayAzimuthDeg = rayAzimuthDeg;
    res.rayPitchDownDeg = rayDownDeg;
    return res;
}

QString SeaSplashDetector::_saveAnnotatedEvidence(const QImage &frameImg, const QRectF &boxNorm,
                                                  const GeoResult &geo, const QString &utcStr) const
{
    if (frameImg.isNull()) {
        return {};
    }
    QString baseDir;
    if (SettingsManager *sm = SettingsManager::instance(); sm && sm->appSettings()) {
        baseDir = sm->appSettings()->photoSavePath();
    }
    if (baseDir.isEmpty()) {
        baseDir = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation) + QStringLiteral("/QGroundControl/Photo");
    }
    const QString splashDir = QDir(baseDir).absoluteFilePath(QStringLiteral("Splashes"));
    QDir().mkpath(splashDir);

    QImage annotated = frameImg.convertToFormat(QImage::Format_RGB888);
    QPainter painter(&annotated);
    painter.setRenderHint(QPainter::Antialiasing, true);

    const QRectF pxBox(boxNorm.x() * annotated.width(), boxNorm.y() * annotated.height(),
                       boxNorm.width() * annotated.width(), boxNorm.height() * annotated.height());
    painter.setPen(QPen(QColor(239, 68, 68), 3));
    painter.drawRect(pxBox);

    const QPointF ctr = pxBox.center();
    painter.drawLine(QPointF(ctr.x() - 12, ctr.y()), QPointF(ctr.x() + 12, ctr.y()));
    painter.drawLine(QPointF(ctr.x(), ctr.y() - 12), QPointF(ctr.x(), ctr.y() + 12));

    const QString label = geo.valid
        ? QStringLiteral("SPLASH  %1, %2  (%3 m)  %4")
            .arg(geo.coord.latitude(), 0, 'f', 6)
            .arg(geo.coord.longitude(), 0, 'f', 6)
            .arg(geo.groundDistM, 0, 'f', 0)
            .arg(utcStr)
        : QStringLiteral("SPLASH DETECTED  %1").arg(utcStr);

    painter.fillRect(QRectF(12, 12, std::min<double>(annotated.width() - 24, 520), 30), QColor(15, 23, 42, 210));
    painter.setPen(Qt::white);
    painter.drawText(QPointF(20, 32), label);
    painter.end();

    const QString stamp = QDateTime::currentDateTimeUtc().toString(QStringLiteral("yyyyMMdd_HHmmss_zzz"));
    const QString filePath = QDir(splashDir).absoluteFilePath(QStringLiteral("SPLASH_%1.jpg").arg(stamp));
    if (annotated.save(filePath, "JPG", 92)) {
        return filePath;
    }
    return {};
}

void SeaSplashDetector::_recordSplashEvent(const QImage &frameImg, const QRectF &boxNorm, double confidence, bool simulated)
{
    const qint64 utcMs = CompanyCsvLogger::instance()
        ? CompanyCsvLogger::instance()->currentDroneTimeMs()
        : QDateTime::currentDateTimeUtc().toMSecsSinceEpoch();
    const QString utcStr = QDateTime::fromMSecsSinceEpoch(utcMs, QTimeZone::UTC)
                               .toString(QStringLiteral("HH:mm:ss.zzz 'UTC'"));

    const QPointF center = boxNorm.center();
    const int fw = frameImg.isNull() ? 1920 : frameImg.width();
    const int fh = frameImg.isNull() ? 1080 : frameImg.height();
    const GeoResult geo = _geolocateNormalizedPixel(center.x(), center.y(), fw, fh);

    const QString evidencePath = _saveAnnotatedEvidence(frameImg, boxNorm, geo, utcStr);

    QVariantMap evt;
    evt[QStringLiteral("id")] = _splashEvents.size() + 1;
    evt[QStringLiteral("timestampUtc")] = utcStr;
    evt[QStringLiteral("hasGeo")] = geo.valid;
    evt[QStringLiteral("latitude")] = geo.valid ? geo.coord.latitude() : 0.0;
    evt[QStringLiteral("longitude")] = geo.valid ? geo.coord.longitude() : 0.0;
    evt[QStringLiteral("distanceM")] = geo.groundDistM;
    evt[QStringLiteral("azimuthDeg")] = geo.rayAzimuthDeg;
    evt[QStringLiteral("confidencePct")] = static_cast<int>(std::round(confidence * 100.0));
    evt[QStringLiteral("simulated")] = simulated;
    evt[QStringLiteral("evidencePath")] = evidencePath;

    _splashEvents.prepend(evt);
    if (_splashEvents.size() > 30) {
        _splashEvents.removeLast();
    }

    _latestSplash = evt;
    _activeBoxNorm = boxNorm;
    _splashActive = true;
    _activeBoxExpireMs = _sampleClock.elapsed() + 5000;

    if (geo.valid) {
        _setStatus(tr("SPLASH DETECTED: %1, %2 (%3 m)")
            .arg(geo.coord.latitude(), 0, 'f', 6)
            .arg(geo.coord.longitude(), 0, 'f', 6)
            .arg(geo.groundDistM, 0, 'f', 0));
    } else {
        _setStatus(tr("SPLASH DETECTED at %1 (Connect GPS vehicle for Lat/Lon)").arg(utcStr));
    }

    // Forward splash coordinates & trigger event over MAVLink so it is recorded in .tlog and onboard .bin
    _forwardSplashToVehicle(geo, utcStr);

    // Log directly to GCS telemetry CSV & snapshots metadata
    if (CompanyCsvLogger *logger = CompanyCsvLogger::instance()) {
        logger->logSnapshotEvent(
            evidencePath.isEmpty() ? QStringLiteral("SPLASH_EVENT") : QFileInfo(evidencePath).fileName(),
            geo.valid ? geo.coord.latitude() : 0.0,
            geo.valid ? geo.coord.longitude() : 0.0,
            0.0,
            0.0,
            (_vehicle && _vehicle->pitch()) ? _vehicle->pitch()->rawValue().toDouble() : 0.0,
            (_vehicle && _vehicle->roll()) ? _vehicle->roll()->rawValue().toDouble() : 0.0,
            (_vehicle && _vehicle->heading()) ? _vehicle->heading()->rawValue().toDouble() : 0.0,
            _lastGimbalPitch,
            0.0,
            _lastGimbalYaw,
            (VideoManager::instance() && VideoManager::instance()->hfov() > 1.0) ? VideoManager::instance()->hfov() : 45.0
        );
    }

    emit splashEventsChanged();
    emit detectionChanged();
    if (geo.valid) {
        emit splashDetected(geo.coord.latitude(), geo.coord.longitude(), geo.groundDistM, utcStr);
    }
}

void SeaSplashDetector::_forwardSplashToVehicle(const GeoResult &geo, const QString &utcStr) const
{
    if (!_vehicle || _vehicle->isOfflineEditingVehicle()) {
        return;
    }

    // 1. Trigger MAV_CMD_DO_DIGICAM_CONTROL so ArduPilot logs a CAM/TRIG event directly in onboard .bin
    _vehicle->sendMavCommand(
        MAV_COMP_ID_AUTOPILOT1,
        MAV_CMD_DO_DIGICAM_CONTROL,
        false,
        0.0f, 0.0f, 0.0f, 0.0f, 1.0f);

    // 2. Send STATUSTEXT + NAMED_VALUE_FLOAT (SPL_LAT, SPL_LON, SPL_DST) over primary link (.tlog + FC MAVLink bus)
    VehicleLinkManager *vlm = _vehicle->vehicleLinkManager();
    if (!vlm) {
        return;
    }
    SharedLinkInterfacePtr link = vlm->primaryLink().lock();
    if (!link) {
        return;
    }

    const uint8_t sysId = static_cast<uint8_t>(MAVLinkProtocol::instance()->getSystemId());
    const uint8_t compId = static_cast<uint8_t>(MAVLinkProtocol::instance()->getComponentId());
    const uint8_t chan = link->mavlinkChannel();
    const uint32_t bootMs = static_cast<uint32_t>(_sampleClock.elapsed());

    // STATUSTEXT: "SPLASH 12.34567,80.12345 142m"
    mavlink_statustext_t st{};
    st.severity = MAV_SEVERITY_WARNING;
    const QByteArray msgBytes = geo.valid
        ? QStringLiteral("SPLASH %1,%2 %3m")
              .arg(geo.coord.latitude(), 0, 'f', 5)
              .arg(geo.coord.longitude(), 0, 'f', 5)
              .arg(geo.groundDistM, 0, 'f', 0)
              .toLatin1()
        : QStringLiteral("SPLASH %1").arg(utcStr).toLatin1();
    std::memcpy(st.text, msgBytes.constData(), std::min<size_t>(msgBytes.size(), sizeof(st.text) - 1));
    mavlink_message_t stMsg{};
    mavlink_msg_statustext_encode_chan(sysId, compId, chan, &stMsg, &st);
    _vehicle->sendMessageOnLinkThreadSafe(link.get(), stMsg);

    // NAMED_VALUE_FLOAT: SPL_LAT, SPL_LON, SPL_DST
    if (geo.valid) {
        auto sendNamedFloat = [&](const char *name, float val) {
            mavlink_named_value_float_t nvf{};
            nvf.time_boot_ms = bootMs;
            nvf.value = val;
            std::strncpy(nvf.name, name, sizeof(nvf.name) - 1);
            mavlink_message_t msg{};
            mavlink_msg_named_value_float_encode_chan(sysId, compId, chan, &msg, &nvf);
            _vehicle->sendMessageOnLinkThreadSafe(link.get(), msg);
        };
        sendNamedFloat("SPL_LAT", static_cast<float>(geo.coord.latitude()));
        sendNamedFloat("SPL_LON", static_cast<float>(geo.coord.longitude()));
        sendNamedFloat("SPL_DST", static_cast<float>(geo.groundDistM));
    }
}
