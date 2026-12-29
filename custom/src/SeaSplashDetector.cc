#include "SeaSplashDetector.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QSettings>
#include <QtCore/QStandardPaths>
#include <QtCore/QTimeZone>
#include <QtGui/QImage>
#include <QtGui/QPainter>
#include <QtGui/QPen>
#include <queue>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <tuple>

#include "AppSettings.h"
#include "CompanyCsvLogger.h"
#include "CompanyPayloadInterface.h"
#include "LensCalibration.h"
#include "MAVLinkLib.h"
#include "MAVLinkProtocol.h"
#include "MultiVehicleManager.h"
#include "QGCLoggingCategory.h"
#include "SettingsManager.h"
#include "SplashDataset.h"
#include "Vehicle.h"
#include "VehicleLinkManager.h"
#include "VideoManager.h"
#include "VisionLinkLocalDb.h"

QGC_LOGGING_CATEGORY(SeaSplashDetectorLog, "custom.seasplash")

Q_APPLICATION_STATIC(SeaSplashDetector, _seaSplashDetectorInstance);

namespace {
constexpr double kDegToRad = 3.14159265358979323846 / 180.0;
constexpr double kRadToDeg = 180.0 / 3.14159265358979323846;

// A splash lasts 2-3 s; sun glints and breaking wavelets are usually gone sooner than this
constexpr qint64 kConfirmMs = 800;
constexpr int kConfirmHits = 5;
constexpr qint64 kMaxCandidateGapMs = 250;

constexpr qint64 kPoseWindowMs = 500;
constexpr double kMaxRangeM = 3000.0;
constexpr qint64 kMinReportGapMs = 2500;
constexpr qint64 kSameSplashMs = 10000;
constexpr double kSameSplashDistance = 0.14;  ///< In fractions of the picture
constexpr double kNominalHfovDeg = 67.4;  ///< Same wide-angle default as the telemetry CSV
constexpr auto kDaylightSideKey = "SeaSplash/daylightSide";

qint64 droneTimeMs()
{
    const CompanyCsvLogger* const logger = CompanyCsvLogger::instance();
    return logger ? logger->currentDroneTimeMs() : QDateTime::currentMSecsSinceEpoch();
}

/// Average brightness and the share of black pixels of an area given in fractions of the picture
struct AreaBrightness
{
    double average = 0.0;
    double blackShare = 0.0;
};

AreaBrightness measureBrightness(const QImage& gray, const QRectF& area)
{
    constexpr int kBlackLuma = 32;  // Video black is 16 in limited range, plus compression noise
    const int x0 = static_cast<int>(area.left() * gray.width());
    const int x1 = static_cast<int>(area.right() * gray.width());
    const int y0 = static_cast<int>(area.top() * gray.height());
    const int y1 = static_cast<int>(area.bottom() * gray.height());
    qint64 sum = 0;
    int black = 0;
    for (int y = y0; y < y1; ++y) {
        const uchar* const row = gray.constScanLine(y);
        for (int x = x0; x < x1; ++x) {
            sum += row[x];
            black += (row[x] < kBlackLuma) ? 1 : 0;
        }
    }
    const double count = std::max(1, (x1 - x0) * (y1 - y0));
    return {static_cast<double>(sum) / count, black / count};
}

/// True if half of a split frame shows a complete picture of the frame's own shape, with black bars above and below
bool hasCompletePicture(const QImage& frame, double left)
{
    const QImage gray = frame.scaled(320, 180, Qt::IgnoreAspectRatio, Qt::FastTransformation)
                            .convertToFormat(QImage::Format_Grayscale8);
    // Strips on both sides of the edges expected at 1/4 and 3/4 of the height
    constexpr double kWidth = 0.46;
    left += 0.02;
    constexpr double kMinBlackShare = 0.95;
    constexpr double kMinContrast = 12.0;
    for (const auto& [bar, picture] :
         {std::pair(QRectF(left, 0.0, kWidth, 0.235), QRectF(left, 0.265, kWidth, 0.06)),
          std::pair(QRectF(left, 0.765, kWidth, 0.235), QRectF(left, 0.675, kWidth, 0.06))}) {
        const AreaBrightness barBrightness = measureBrightness(gray, bar);
        if (barBrightness.blackShare < kMinBlackShare ||
            measureBrightness(gray, picture).average < barBrightness.average + kMinContrast) {
            return false;
        }
    }
    return true;
}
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
    _videoWatchdog.setInterval(1000);
    (void) connect(&_videoWatchdog, &QTimer::timeout, this, &SeaSplashDetector::_checkVideoAlive);

    if (MultiVehicleManager *mvm = MultiVehicleManager::instance()) {
        connect(mvm, &MultiVehicleManager::activeVehicleChanged,
                this, &SeaSplashDetector::_onActiveVehicleChanged);
        if (mvm->activeVehicle() && !mvm->activeVehicle()->isOfflineEditingVehicle()) {
            _vehicle = mvm->activeVehicle();
        }
    }
    _daylightSide = static_cast<DaylightSide>(std::clamp(QSettings().value(kDaylightSideKey).toInt(), 0, 2));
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
        _videoWatchdog.stop();
        _setStatus(tr("Sea Splash Watch: OFF"));
    } else {
        _videoWatchdog.start();
        _checkVideoAlive();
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

void SeaSplashDetector::setDaylightSide(DaylightSide side)
{
    if (_daylightSide == side) {
        return;
    }
    _daylightSide = side;
    QSettings().setValue(kDaylightSideKey, static_cast<int>(side));
    emit daylightSideChanged();
}

bool SeaSplashDetector::_updatePictureArea(const QImage& frame)
{
    const CompanyPayloadInterface* const payload = CompanyPayloadInterface::instance();
    PictureArea area;
    area.split = payload && !payload->isSimulation() && payload->cameraView() == QStringLiteral("DUAL");
    if (area.split) {
        area.side = _daylightSide;
        area.frameSize = frame.size();
        area.wholePicture = false;
    }
    const bool sameLayout = area.split == _area.split && area.side == _area.side && area.frameSize == _area.frameSize;
    // Once found, the picture keeps its place; at dusk the black bars could no longer be told from the sea
    if (sameLayout && (_area.wholePicture || area.side == DaylightSide::Unknown)) {
        return false;
    }
    if (area.split && area.side != DaylightSide::Unknown) {
        const double left = (area.side == DaylightSide::Left) ? 0.0 : 0.5;
        area.wholePicture = !frame.isNull() && hasCompletePicture(frame, left);
        area.rect = area.wholePicture ? QRectF(left, 0.25, 0.5, 0.5) : QRectF(left, 0.0, 0.5, 1.0);
    }
    const bool changed = !sameLayout || area.wholePicture != _area.wholePicture;
    _area = area;
    return changed;
}

QString SeaSplashDetector::_watchingText() const
{
    if (_area.wholePicture) {
        return _smallSplashFinder.seaTooRough()
                   ? tr("Sea Splash Watch: ACTIVE — rough sea, only large splashes are reported")
                   : tr("Sea Splash Watch: ACTIVE — Scanning sea surface");
    }
    return (_area.side == DaylightSide::Unknown)
               ? tr("Sea Splash Watch: ACTIVE — no locations until you choose the daylight side")
               : tr("Sea Splash Watch: ACTIVE — no locations, daylight picture not recognised in the split view");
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
    (void) _updatePictureArea(_videoSink ? _videoSink->videoFrame().toImage() : QImage());
    const QRectF& area = _area.rect;
    const QRectF box(area.x() + std::max(0.0, cx - 0.055) * area.width(),
                     area.y() + std::max(0.0, cy - 0.065) * area.height(), 0.11 * area.width(), 0.13 * area.height());
    _recordSplashEvent(QImage(), box, 0.0, tr("test"), true);
}

void SeaSplashDetector::_onActiveVehicleChanged(Vehicle *vehicle)
{
    _vehicle = (vehicle && !vehicle->isOfflineEditingVehicle()) ? vehicle : nullptr;
}

void SeaSplashDetector::_checkVideoAlive()
{
    constexpr qint64 kVideoTimeoutMs = 2000;
    if ((_sampleClock.elapsed() - _lastProcessedMs) > kVideoTimeoutMs) {
        _resetBackground();
        _setStatus(tr("Sea Splash Watch: NO VIDEO — not watching"));
    }
}

void SeaSplashDetector::_resetBackground()
{
    std::fill(_bgLuma.begin(), _bgLuma.end(), 0.0f);
    _bgInitialized = false;
    _warmupFrames = 0;
    _smallSplashFinder.reset();
    _resetCandidate();
}

void SeaSplashDetector::_resetCandidate()
{
    _candidateHits = 0;
    _candidateReported = false;
}

SeaSplashDetector::CameraFov SeaSplashDetector::_cameraFov() const
{
    const CompanyPayloadInterface *const payload = CompanyPayloadInterface::instance();
    if (payload && !payload->isSimulation() && payload->cameraConnected() && payload->fov() > 0.1f) {
        return {static_cast<double>(payload->fov()), true};
    }
    if (const VideoManager *const vm = VideoManager::instance(); vm && vm->hfov() > 1.0) {
        return {vm->hfov(), true};
    }
    return {kNominalHfovDeg, false};
}

double SeaSplashDetector::_heightAboveSeaM() const
{
    if (!_vehicle) {
        return 0.0;
    }
    const double altAmsl = _vehicle->altitudeAMSL()->rawValue().toDouble();
    return (altAmsl > 1.0) ? altAmsl : _vehicle->altitudeRelative()->rawValue().toDouble();
}

bool SeaSplashDetector::_cameraMoving(qint64 nowMs)
{
    if (!_vehicle) {
        return false;
    }
    const double hfovDeg = _cameraFov().hfovDeg;
    const CompanyCsvLogger *const csv = CompanyCsvLogger::instance();
    const bool haveGimbal = csv && csv->hasLiveGimbalAttitude();
    const CameraPose pose{
        nowMs,
        haveGimbal ? csv->lastGimbalPitch() : 0.0,
        haveGimbal ? csv->lastGimbalYaw() : _vehicle->heading()->rawValue().toDouble(),
        hfovDeg,
    };
    if (!std::isfinite(pose.pitchDeg) || !std::isfinite(pose.azimuthDeg)) {
        return false;
    }
    _poseHistory.push_back(pose);
    while (nowMs - _poseHistory.front().ms > kPoseWindowMs) {
        _poseHistory.pop_front();
    }

    // Zoomed in, the same turn shifts the picture further
    const double maxTurnDeg = std::clamp(hfovDeg * 0.035, 0.6, 1.5);
    for (const CameraPose &earlier : _poseHistory) {
        if (std::abs(pose.pitchDeg - earlier.pitchDeg) > maxTurnDeg
            || std::abs(std::remainder(pose.azimuthDeg - earlier.azimuthDeg, 360.0)) > maxTurnDeg
            || std::abs(pose.hfovDeg - earlier.hfovDeg) > 0.03 * earlier.hfovDeg) {
            return true;
        }
    }

    // Flying shifts the picture by speed / visible width; allow about 5% of the picture per second
    const double speedMs = std::hypot(_vehicle->groundSpeed()->rawValue().toDouble(), _vehicle->climbRate()->rawValue().toDouble());
    const double visibleWidthM = 2.0 * _heightAboveSeaM() * std::tan(0.5 * hfovDeg * kDegToRad);
    return std::isfinite(speedMs) && speedMs > std::clamp(0.05 * visibleWidthM, 0.7, 5.0);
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
        _setStatus(_enabled ? _watchingText() : tr("Sea Splash Watch: OFF"));
    }

    if (!_enabled || !frame.isValid()) {
        return;
    }

    // Throttle analysis to ~10 Hz (100 ms) so UI stays completely smooth
    if ((nowMs - _lastProcessedMs) < 100) {
        return;
    }
    _lastProcessedMs = nowMs;

    if (_cameraMoving(nowMs)) {
        _resetBackground();
        _setStatus(tr("Sea Splash Watch: PAUSED — camera or drone moving"));
        return;
    }

    const QImage fullImg = frame.toImage();
    if (fullImg.isNull()) {
        return;
    }

    if (_updatePictureArea(fullImg)) {
        _resetBackground();
    }
    const QRectF pixelArea(_area.rect.x() * fullImg.width(), _area.rect.y() * fullImg.height(),
                           _area.rect.width() * fullImg.width(), _area.rect.height() * fullImg.height());
    const QImage examined = _area.split ? fullImg.copy(pixelArea.toRect()) : fullImg;
    const QImage small = examined.scaled(kGridW, kGridH, Qt::IgnoreAspectRatio, Qt::FastTransformation)
                             .convertToFormat(QImage::Format_RGB888);

    // Sensitivity thresholds: (deltaLuma, minFoamLuma, maxSat, minBlobPixels)
    const float deltaThresh = (_sensitivity == 2) ? 28.0f : (_sensitivity == 1 ? 38.0f : 50.0f);
    const int minFoamLuma   = (_sensitivity == 2) ? 140   : (_sensitivity == 1 ? 155   : 170);
    const int maxFoamSat    = (_sensitivity == 2) ? 75    : (_sensitivity == 1 ? 65    : 55);
    const int minBlobPx     = (_sensitivity == 2) ? 10    : (_sensitivity == 1 ? 16    : 24);
    const int maxBlobPx     = (kGridW * kGridH) / 3; // Ignore full-frame exposure jumps

    // The coarse grid below misses splashes seen from high up or far away
    const int minSmallPx = (_sensitivity == 2) ? 5 : (_sensitivity == 1 ? 8 : 14);
    _smallSplashFinder.setThresholds({static_cast<int>(deltaThresh), minFoamLuma, maxFoamSat, minSmallPx});
    const std::optional<QRectF> smallSplash = _smallSplashFinder.process(examined, nowMs);
    if (_warmupFrames >= 8 && !_splashActive) {
        _setStatus(_watchingText());
    }
    if (smallSplash) {
        constexpr double kSmallSplashConfidence = 0.5;  // Its shape is too small to judge
        // Leaves room around it, so that the box does not cover the splash; equal on all sides to keep the centre
        const QPointF centre = smallSplash->center();
        const double halfWidth = std::min({0.5 * smallSplash->width() + 0.02, centre.x(), 1.0 - centre.x()});
        const double halfHeight = std::min({0.5 * smallSplash->height() + 0.03, centre.y(), 1.0 - centre.y()});
        const QRectF box(centre.x() - halfWidth, centre.y() - halfHeight, 2.0 * halfWidth, 2.0 * halfHeight);
        (void) _confirmSplash(Search::Small, fullImg, box, *smallSplash, kSmallSplashConfidence,
                              QStringLiteral("small"), nowMs);
    }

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
        _setStatus(tr("Sea Splash Watch: Learning the sea background..."));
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
            _setStatus(_watchingText());
        }
        return;
    }

    // Foam flickers, so a short gap does not end a candidate
    if (_candidateHits > 0 && (nowMs - _candidateLastSeenMs) > kMaxCandidateGapMs) {
        _resetCandidate();
    }
    if (maskCount < minBlobPx || maskCount > maxBlobPx) {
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
        return;
    }

    const double normX = (0.5 * (bestMinX + bestMaxX)) / static_cast<double>(kGridW);
    const double normY = (0.5 * (bestMinY + bestMaxY)) / static_cast<double>(kGridH);

    // The patch has to stay in the same region; a patch that stays on is reported only once
    if (_candidateHits > 0 && std::hypot(normX - _candNormX, normY - _candNormY) < 0.14) {
        ++_candidateHits;
    } else {
        _resetCandidate();
        _candidateHits = 1;
        _candidateStartMs = nowMs;
    }
    _candidateLastSeenMs = nowMs;
    _candNormX = normX;
    _candNormY = normY;

    if (!_candidateReported && _candidateHits >= kConfirmHits && (nowMs - _candidateStartMs) >= kConfirmMs &&
        (nowMs - _lastConfirmedMs) >= kMinReportGapMs) {
        _candidateReported = true;
        const double pad = 0.02;
        const double bx = std::max(0.0, static_cast<double>(bestMinX) / kGridW - pad);
        const double by = std::max(0.0, static_cast<double>(bestMinY) / kGridH - pad);
        const double bw = std::min(1.0 - bx, static_cast<double>(bestMaxX - bestMinX + 1) / kGridW + 2.0 * pad);
        const double bh = std::min(1.0 - by, static_cast<double>(bestMaxY - bestMinY + 1) / kGridH + 2.0 * pad);

        // Score: seen in every sample (steady) and one solid patch rather than scattered foam lines (compact)
        const double steady = std::min(1.0, _candidateHits / (static_cast<double>(nowMs - _candidateStartMs) / 100.0));
        const double compact = static_cast<double>(bestCount) / ((bestMaxX - bestMinX + 1) * (bestMaxY - bestMinY + 1));
        const double confidence = 0.5 * steady + 0.5 * std::min(1.0, compact / 0.7);
        const double pictureShare = static_cast<double>(bestCount) / (kGridW * kGridH);
        const QString size = (pictureShare < 0.005)
                                 ? QStringLiteral("small")
                                 : ((pictureShare < 0.02) ? QStringLiteral("medium") : QStringLiteral("large"));
        const QRectF splash(static_cast<double>(bestMinX) / kGridW, static_cast<double>(bestMinY) / kGridH,
                            static_cast<double>(bestMaxX - bestMinX + 1) / kGridW,
                            static_cast<double>(bestMaxY - bestMinY + 1) / kGridH);
        (void) _confirmSplash(Search::Large, fullImg, QRectF(bx, by, bw, bh), splash, confidence, size, nowMs);
    }
}

bool SeaSplashDetector::_confirmSplash(Search search, const QImage& frame, const QRectF& box, const QRectF& splash,
                                       double confidence, const QString& size, qint64 nowMs)
{
    const qint64 sinceLastMs = nowMs - _lastConfirmedMs;
    const QPointF offset = box.center() - _lastConfirmedPos;
    if (sinceLastMs < kMinReportGapMs || (search != _lastConfirmedSearch && sinceLastMs < kSameSplashMs &&
                                          std::hypot(offset.x(), offset.y()) < kSameSplashDistance)) {
        return false;
    }
    _lastConfirmedMs = nowMs;
    _lastConfirmedPos = box.center();
    _lastConfirmedSearch = search;
    const QRectF& area = _area.rect;
    const QRectF frameBox(area.x() + box.x() * area.width(), area.y() + box.y() * area.height(),
                          box.width() * area.width(), box.height() * area.height());
    _recordSplashEvent(frame, frameBox, confidence, size, false);
    _addToDataset(frame, splash, confidence);
    return true;
}

void SeaSplashDetector::_addToDataset(const QImage& frame, const QRectF& splash, double confidence)
{
    const QRectF& area = _area.rect;
    const QImage picture = frame.copy(QRectF(area.x() * frame.width(), area.y() * frame.height(),
                                             area.width() * frame.width(), area.height() * frame.height())
                                          .toRect());
    const QDateTime time = QDateTime::fromMSecsSinceEpoch(droneTimeMs(), QTimeZone::UTC);
    const QString name = QStringLiteral("SPLASH_") + time.toString(QStringLiteral("yyyyMMdd_HHmmss_zzz"));
    QVariantMap details{
        {QStringLiteral("event"), name},
        {QStringLiteral("source"), QStringLiteral("app")},
        {QStringLiteral("time_utc"), time.toString(Qt::ISODateWithMs)},
        {QStringLiteral("size"), _latestSplash.value(QStringLiteral("size"))},
        {QStringLiteral("confidence"), QString::number(confidence, 'f', 2)},
    };
    if (_latestSplash.value(QStringLiteral("hasGeo")).toBool()) {
        for (const auto& [column, key, decimals] :
             {std::tuple("latitude", "latitude", 7), std::tuple("longitude", "longitude", 7),
              std::tuple("distance_m", "distanceM", 1)}) {
            details.insert(QLatin1String(column),
                           QString::number(_latestSplash.value(QLatin1String(key)).toDouble(), 'f', decimals));
        }
        details.insert(
            QStringLiteral("location_approximate"),
            _latestSplash.value(QStringLiteral("approximate")).toBool() ? QStringLiteral("yes") : QStringLiteral("no"));
    }
    if (_vehicle) {
        details.insert(QStringLiteral("drone_altitude_m"),
                       QString::number(_vehicle->altitudeRelative()->rawValue().toDouble(), 'f', 1));
    }
    const QString folder = SettingsManager::instance()->appSettings()->savePath()->rawValue().toString() +
                           QStringLiteral("/Sea Splash Detector");
    if (!SplashDataset::add(folder, name, picture, splash, details)) {
        qCWarning(SeaSplashDetectorLog) << "Could not save the splash in" << folder;
        _setStatus(tr("%1 (not saved in the AI dataset)").arg(_statusText));
    }
}

SeaSplashDetector::GeoResult SeaSplashDetector::_geolocateNormalizedPixel(double normX, double normY, double areaW,
                                                                          double areaH) const
{
    GeoResult res;
    if (!_area.wholePicture) {
        return res;
    }
    if (!_vehicle || !_vehicle->coordinate().isValid()) {
        return res;
    }
    const QGeoCoordinate droneCoord = _vehicle->coordinate();
    if (std::abs(droneCoord.latitude()) < 1e-6 && std::abs(droneCoord.longitude()) < 1e-6) {
        return res;
    }

    // Without real camera angles any position would be a guess
    const CompanyCsvLogger *const csv = CompanyCsvLogger::instance();
    const double heightM = _heightAboveSeaM();
    if (!csv || !csv->hasLiveGimbalAttitude() || !(heightM >= 2.0)) {
        return res;
    }
    const double cameraDownRad = -csv->lastGimbalPitch() * kDegToRad;

    const CameraFov fov = _cameraFov();
    const double aspect = (areaW > 0.0 && areaH > 0.0) ? (areaH / areaW) : (9.0 / 16.0);
    const QPointF offset = LensCalibration::instance()->offsetAt(
        std::clamp(normX, 0.0, 1.0), std::clamp(normY, 0.0, 1.0), aspect, fov.hfovDeg, fov.reported);

    // Ray through the pixel, tilted by the camera angle; stays correct when looking almost straight down
    const double right = offset.x();
    const double below = offset.y();
    const double forward = std::cos(cameraDownRad) - below * std::sin(cameraDownRad);
    const double down = std::sin(cameraDownRad) + below * std::cos(cameraDownRad);
    const double rayDownRad = std::atan2(down, std::hypot(forward, right));

    // Close to the horizon a tiny angle error moves the point by kilometres
    constexpr double kMinRayDownDeg = 3.0;
    if (!(rayDownRad * kRadToDeg >= kMinRayDownDeg)) {
        return res;
    }
    const double groundDistM = heightM / std::tan(rayDownRad);
    if (groundDistM > kMaxRangeM) {
        return res;
    }
    const double rayAzimuthDeg = std::fmod(csv->lastGimbalYaw() + std::atan2(right, forward) * kRadToDeg + 720.0, 360.0);

    const QGeoCoordinate projected = droneCoord.atDistanceAndAzimuth(groundDistM, rayAzimuthDeg);
    res.valid = projected.isValid();
    res.approximate = !fov.reported;
    res.coord = QGeoCoordinate(projected.latitude(), projected.longitude(), 0.0);
    res.groundDistM = groundDistM;
    res.rayAzimuthDeg = rayAzimuthDeg;
    res.rayPitchDownDeg = rayDownRad * kRadToDeg;
    return res;
}

QString SeaSplashDetector::_saveAnnotatedEvidence(const QImage &frameImg, const QRectF &boxNorm,
                                                  const GeoResult &geo, qint64 utcMs, const QString &utcStr) const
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
    // Outside the box, so that they do not cover a small splash
    constexpr double kTickPx = 12.0;
    painter.drawLine(QPointF(pxBox.left() - kTickPx, ctr.y()), QPointF(pxBox.left(), ctr.y()));
    painter.drawLine(QPointF(pxBox.right(), ctr.y()), QPointF(pxBox.right() + kTickPx, ctr.y()));
    painter.drawLine(QPointF(ctr.x(), pxBox.top() - kTickPx), QPointF(ctr.x(), pxBox.top()));
    painter.drawLine(QPointF(ctr.x(), pxBox.bottom()), QPointF(ctr.x(), pxBox.bottom() + kTickPx));

    const QString label = geo.valid
        ? QStringLiteral("SPLASH  %1, %2  (%3 m%5)  %4")
            .arg(geo.coord.latitude(), 0, 'f', 6)
            .arg(geo.coord.longitude(), 0, 'f', 6)
            .arg(geo.groundDistM, 0, 'f', 0)
            .arg(utcStr, geo.approximate ? QStringLiteral(" approx.") : QString())
        : QStringLiteral("SPLASH - LOCATION UNKNOWN  %1").arg(utcStr);

    painter.fillRect(QRectF(12, 12, std::min<double>(annotated.width() - 24, 520), 30), QColor(15, 23, 42, 210));
    painter.setPen(Qt::white);
    painter.drawText(QPointF(20, 32), label);
    painter.end();

    const QString stamp = QDateTime::fromMSecsSinceEpoch(utcMs, QTimeZone::UTC).toString(QStringLiteral("yyyyMMdd_HHmmss_zzz"));
    const QString filePath = QDir(splashDir).absoluteFilePath(QStringLiteral("SPLASH_%1.jpg").arg(stamp));
    if (annotated.save(filePath, "JPG", 92)) {
        return filePath;
    }
    return {};
}

void SeaSplashDetector::_recordSplashEvent(const QImage &frameImg, const QRectF &boxNorm, double confidence, const QString &size, bool simulated)
{
    const qint64 utcMs = droneTimeMs();
    const QString utcStr = QDateTime::fromMSecsSinceEpoch(utcMs, QTimeZone::UTC)
                               .toString(QStringLiteral("HH:mm:ss.zzz 'UTC'"));

    const QPointF center = boxNorm.center();
    const int fw = frameImg.isNull() ? 1920 : frameImg.width();
    const int fh = frameImg.isNull() ? 1080 : frameImg.height();
    const QRectF& area = _area.rect;
    const GeoResult geo =
        _geolocateNormalizedPixel((center.x() - area.x()) / area.width(), (center.y() - area.y()) / area.height(),
                                  fw * area.width(), fh * area.height());

    const QString evidencePath = _saveAnnotatedEvidence(frameImg, boxNorm, geo, utcMs, utcStr);

    QVariantMap evt;
    evt[QStringLiteral("id")] = _splashEvents.size() + 1;
    evt[QStringLiteral("timestampUtc")] = utcStr;
    evt[QStringLiteral("hasGeo")] = geo.valid;
    evt[QStringLiteral("latitude")] = geo.valid ? geo.coord.latitude() : 0.0;
    evt[QStringLiteral("longitude")] = geo.valid ? geo.coord.longitude() : 0.0;
    evt[QStringLiteral("distanceM")] = geo.groundDistM;
    evt[QStringLiteral("azimuthDeg")] = geo.rayAzimuthDeg;
    evt[QStringLiteral("approximate")] = geo.approximate;
    evt[QStringLiteral("size")] = size;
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

    const QString prefix = simulated ? tr("TEST SPLASH") : tr("SPLASH DETECTED");
    if (geo.valid) {
        _setStatus(tr("%1: %2, %3 (%4 m)")
            .arg(prefix)
            .arg(geo.coord.latitude(), 0, 'f', 6)
            .arg(geo.coord.longitude(), 0, 'f', 6)
            .arg(geo.groundDistM, 0, 'f', 0));
    } else {
        _setStatus(tr("%1 at %2 — location unknown").arg(prefix, utcStr));
    }

    // A test stays on screen only: nothing goes to the drone, the logs or the cloud
    if (!simulated) {
        _logSplashEvent(geo, evidencePath, confidence, size, utcMs, utcStr);
    }

    emit splashEventsChanged();
    emit detectionChanged();
    if (geo.valid && !simulated) {
        emit splashDetected(geo.coord.latitude(), geo.coord.longitude(), geo.groundDistM, utcStr);
    }
}

void SeaSplashDetector::_logSplashEvent(const GeoResult& geo, const QString& evidencePath, double confidence,
                                        const QString& size, qint64 utcMs, const QString& utcStr)
{
    // Forward splash coordinates & trigger event over MAVLink so it is recorded in .tlog and onboard .bin
    _forwardSplashToVehicle(geo, utcStr);

    // Log directly to GCS telemetry CSV & snapshots metadata
    if (CompanyCsvLogger *logger = CompanyCsvLogger::instance()) {
        const double unavailable = std::nan("");
        const bool haveGimbal = logger->hasLiveGimbalAttitude();
        const CameraFov fov = _cameraFov();
        logger->logSnapshotEvent(
            evidencePath.isEmpty() ? QStringLiteral("SPLASH_EVENT") : QFileInfo(evidencePath).fileName(),
            geo.valid ? geo.coord.latitude() : 0.0,
            geo.valid ? geo.coord.longitude() : 0.0,
            _vehicle ? _vehicle->altitudeAMSL()->rawValue().toDouble() : unavailable,
            _vehicle ? _vehicle->altitudeRelative()->rawValue().toDouble() : unavailable,
            _vehicle ? _vehicle->pitch()->rawValue().toDouble() : unavailable,
            _vehicle ? _vehicle->roll()->rawValue().toDouble() : unavailable,
            _vehicle ? _vehicle->heading()->rawValue().toDouble() : unavailable,
            haveGimbal ? logger->lastGimbalPitch() : unavailable,
            haveGimbal ? logger->lastGimbalRoll() : unavailable,
            haveGimbal ? logger->lastGimbalYaw() : unavailable,
            fov.reported ? fov.hfovDeg : 0.0,
            utcMs
        );
    }

    QVariantMap report{
        {QStringLiteral("detectedAt"),
         QDateTime::fromMSecsSinceEpoch(utcMs, QTimeZone::UTC).toString(Qt::ISODateWithMs)},
        {QStringLiteral("size"), size},
        {QStringLiteral("droneName"), _vehicle ? QStringLiteral("UAS #%1").arg(_vehicle->id()) : QString()},
        {QStringLiteral("photoPath"), evidencePath},
    };
    if (geo.valid) {
        report.insert(QStringLiteral("lat"), geo.coord.latitude());
        report.insert(QStringLiteral("lng"), geo.coord.longitude());
        report.insert(QStringLiteral("distanceM"), geo.groundDistM);
        report.insert(QStringLiteral("approximate"), geo.approximate);
    }
    emit splashRecorded(report);

    // Persist AI detection event locally in SQLite and queue for VisionLink cloud sync
    if (VisionLinkLocalDb *localDb = VisionLinkLocalDb::instance()) {
        if (localDb->ready()) {
            QVariantMap meta;
            meta.insert(QStringLiteral("size"), size);
            meta.insert(QStringLiteral("location_approximate"), geo.approximate);
            meta.insert(QStringLiteral("utc"), utcStr);
            meta.insert(QStringLiteral("ground_dist_m"), geo.groundDistM);
            if (_vehicle) {
                meta.insert(QStringLiteral("vehicle_label"), QStringLiteral("UAS #%1").arg(_vehicle->id()));
            }
            localDb->recordDetectionEvent(
                QString(),
                QString(),
                QString(),
                QStringLiteral("sea_splash"),
                confidence,
                geo.valid ? geo.coord.latitude() : 999.0,
                geo.valid ? geo.coord.longitude() : 999.0,
                (_vehicle && _vehicle->altitudeRelative()) ? _vehicle->altitudeRelative()->rawValue().toDouble() : 0.0,
                evidencePath,
                meta
            );
        }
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
