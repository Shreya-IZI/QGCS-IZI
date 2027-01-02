#include "ChangeDetector.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QTimeZone>
#include <QtGui/QImage>
#include <QtGui/QPainter>

#include <algorithm>

#include "AppSettings.h"
#include "CompanyCsvLogger.h"
#include "CompanyPayloadInterface.h"
#include "MultiVehicleManager.h"
#include "QGCLoggingCategory.h"
#include "SettingsManager.h"
#include "Vehicle.h"
#include "VideoFrameImage.h"

QGC_LOGGING_CATEGORY(ChangeDetectorLog, "custom.changedetector")

Q_APPLICATION_STATIC(ChangeDetector, _changeDetectorInstance);

namespace {
constexpr qint64 kSampleMs = 100;
constexpr qint64 kVideoTimeoutMs = 2000;
constexpr qint64 kMinPhotoGapMs = 1000;

Vehicle* activeVehicle()
{
    Vehicle* const vehicle = MultiVehicleManager::instance()->activeVehicle();
    return (vehicle && !vehicle->isOfflineEditingVehicle()) ? vehicle : nullptr;
}

double heightAboveGroundM(Vehicle* vehicle)
{
    return vehicle ? vehicle->altitudeRelative()->rawValue().toDouble() : 0.0;
}
}  // namespace

ChangeDetector* ChangeDetector::instance()
{
    return _changeDetectorInstance();
}

ChangeDetector::ChangeDetector(QObject* parent) : QObject(parent), _statusText(tr("Not watching"))
{
    _clock.start();
    _videoWatchdog.setInterval(1000);
    (void) connect(&_videoWatchdog, &QTimer::timeout, this, &ChangeDetector::_checkVideoAlive);
}

ChangeDetector::~ChangeDetector() = default;

void ChangeDetector::setVideoSink(QVideoSink* sink)
{
    if (_videoSink == sink) {
        return;
    }
    if (_videoSink) {
        (void) disconnect(_videoSink, nullptr, this, nullptr);
    }
    _videoSink = sink;
    if (_videoSink) {
        (void) connect(_videoSink, &QVideoSink::videoFrameChanged, this, &ChangeDetector::_onVideoFrameChanged);
    }
    _reset();
    emit videoSinkChanged();
}

void ChangeDetector::setEnabled(bool enabled)
{
    if (_enabled == enabled) {
        return;
    }
    _enabled = enabled;
    _reset();
    if (_enabled) {
        _videoWatchdog.start();
        _checkVideoAlive();
    } else {
        _videoWatchdog.stop();
        _setStatus(tr("Not watching"));
    }
    emit enabledChanged();
}

void ChangeDetector::setSensitivity(int level)
{
    const int clamped = std::clamp(level, 0, 2);
    if (_sensitivity == clamped) {
        return;
    }
    _sensitivity = clamped;
    _finder.setSensitivity(clamped);
    emit sensitivityChanged();
}

void ChangeDetector::_checkVideoAlive()
{
    if ((_clock.elapsed() - _lastProcessedMs) > kVideoTimeoutMs) {
        _reset();
        _setStatus(tr("No video - not watching"));
    }
}

void ChangeDetector::_onVideoFrameChanged(const QVideoFrame& frame)
{
    const qint64 nowMs = _clock.elapsed();
    if (!_enabled || !frame.isValid() || ((nowMs - _lastProcessedMs) < kSampleMs)) {
        return;
    }
    _lastProcessedMs = nowMs;

    Vehicle* const vehicle = activeVehicle();
    if (_motionWatch.moving(vehicle, heightAboveGroundM(vehicle), nowMs)) {
        _reset();
        _setStatus(tr("Paused - camera or drone moving"));
        return;
    }

    const QImage picture = imageOfLiveFrame(frame);
    if (picture.isNull()) {
        return;
    }
    if (const QString view = _viewKey(); (view != _shownView) || (picture.size() != _pictureSize)) {
        _shownView = view;
        _pictureSize = picture.size();
        _reset();
    }

    const ChangeFinder::Result result = _finder.process(picture, nowMs);
    _setBoxes(result.boxes);
    switch (_finder.state()) {
        case ChangeFinder::State::Learning:
            _setStatus(tr("Learning the scene..."));
            break;
        case ChangeFinder::State::TooBusy:
            _setStatus(tr("Too much is moving to pick out a change"));
            break;
        case ChangeFinder::State::Watching:
            _setStatus(tr("Watching for changes"));
            break;
    }

    _unrecorded = (_unrecorded || (result.newChanges > 0)) && !result.boxes.isEmpty();
    if (_unrecorded && ((nowMs - _lastRecordedMs) >= kMinPhotoGapMs)) {
        _unrecorded = false;
        _lastRecordedMs = nowMs;
        // The finder keeps its tracks in order of appearance
        _record(picture, result.boxes.last());
    }
}

void ChangeDetector::_reset()
{
    _finder.reset();
    _unrecorded = false;
    _setBoxes({});
}

void ChangeDetector::_setBoxes(const QList<QRectF>& boxes)
{
    if (_boxRects == boxes) {
        return;
    }
    _boxRects = boxes;
    _boxes.clear();
    for (const QRectF& box : boxes) {
        _boxes.append(box);
    }
    emit boxesChanged();
}

void ChangeDetector::_setStatus(const QString& text)
{
    if (_statusText != text) {
        _statusText = text;
        emit statusTextChanged();
    }
}

void ChangeDetector::_record(const QImage& picture, const QRectF& box)
{
    const qint64 utcMs = CompanyCsvLogger::instance()->currentDroneTimeMs();
    const QString time =
        QDateTime::fromMSecsSinceEpoch(utcMs, QTimeZone::UTC).toString(QStringLiteral("yyyy-MM-dd HH:mm:ss 'UTC'"));

    CameraGeometry::Location location;
    if (_singlePicture()) {
        Vehicle* const vehicle = activeVehicle();
        location = CameraGeometry::locate(vehicle, heightAboveGroundM(vehicle), box.center().x(), box.center().y(),
                                          picture.width(), picture.height());
    }
    const QString place = location.valid ? QStringLiteral("~%1, %2 (%3 m)")
                                               .arg(location.coord.latitude(), 0, 'f', 6)
                                               .arg(location.coord.longitude(), 0, 'f', 6)
                                               .arg(location.groundDistM, 0, 'f', 0)
                                         : QStringLiteral("LOCATION UNKNOWN");
    const QString photo = _savePhoto(picture, _boxRects, QStringLiteral("CHANGE  %1  %2").arg(place, time), utcMs);
    if (photo.isEmpty()) {
        qCWarning(ChangeDetectorLog) << "Could not save the photo of a change";
    }

    _latestChange = {
        {QStringLiteral("timestampUtc"), time},
        {QStringLiteral("hasGeo"), location.valid},
        {QStringLiteral("latitude"), location.valid ? location.coord.latitude() : 0.0},
        {QStringLiteral("longitude"), location.valid ? location.coord.longitude() : 0.0},
        {QStringLiteral("distanceM"), location.groundDistM},
        {QStringLiteral("photoPath"), photo},
    };
    emit latestChangeChanged();
    emit changeDetected(_latestChange);
}

QString ChangeDetector::_savePhoto(const QImage& picture, const QList<QRectF>& boxes, const QString& label,
                                   qint64 utcMs)
{
    const QDir folder(SettingsManager::instance()->appSettings()->photoSavePath() + QStringLiteral("/Changes"));
    if (!folder.mkpath(QStringLiteral("."))) {
        return {};
    }

    QImage photo = picture.convertToFormat(QImage::Format_RGB888);
    QPainter painter(&photo);
    painter.setPen(QPen(QColor(245, 158, 11), 3));
    for (const QRectF& box : boxes) {
        constexpr double kMarginPx = 6.0;  // Keeps the line off a small object
        painter.drawRect(QRectF(box.x() * photo.width(), box.y() * photo.height(), box.width() * photo.width(),
                                box.height() * photo.height())
                             .adjusted(-kMarginPx, -kMarginPx, kMarginPx, kMarginPx));
    }
    const QRect textArea = painter.fontMetrics().boundingRect(label).translated(20, 32);
    painter.fillRect(textArea.adjusted(-8, -6, 8, 6), QColor(15, 23, 42, 210));
    painter.setPen(Qt::white);
    painter.drawText(QPoint(20, 32), label);
    painter.end();

    const QString stamp =
        QDateTime::fromMSecsSinceEpoch(utcMs, QTimeZone::UTC).toString(QStringLiteral("yyyyMMdd_HHmmss_zzz"));
    const QString path = folder.absoluteFilePath(QStringLiteral("CHANGE_%1.jpg").arg(stamp));
    return photo.save(path, "JPG", 92) ? path : QString();
}

QString ChangeDetector::_viewKey()
{
    const CompanyPayloadInterface* const payload = CompanyPayloadInterface::instance();
    return payload ? payload->cameraView() + QLatin1Char('/') + payload->thermalPalette() : QString();
}

bool ChangeDetector::_singlePicture()
{
    const CompanyPayloadInterface* const payload = CompanyPayloadInterface::instance();
    if (!payload || payload->isSimulation()) {
        return true;
    }
    return (payload->cameraView() == QStringLiteral("EO")) || (payload->cameraView() == QStringLiteral("IR"));
}
