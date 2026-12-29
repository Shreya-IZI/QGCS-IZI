#include "ImageAcquisitionManager.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QFileInfo>
#include <QtCore/QJsonArray>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QRegularExpression>
#include <QtCore/QStandardPaths>
#include <QtCore/QTextStream>
#include <QtCore/QTimeZone>
#include <QtCore/QUrl>
#include <QtGui/QDesktopServices>
#include <QtGui/QImage>
#include <QtGui/QQuaternion>
#include <QtMultimedia/QVideoFrame>
#include <QtMultimedia/QVideoSink>

#include <algorithm>
#include <cmath>
#include <cstring>

#include "AppSettings.h"
#include "CompanyCsvLogger.h"
#include "CompanyPayloadInterface.h"
#include "ExifParser.h"
#include "ExifUtility.h"
#include "GeoTagData.h"
#include "MultiVehicleManager.h"
#include "QGCLoggingCategory.h"
#include "QGCQGeoCoordinate.h"
#include "QmlObjectListModel.h"
#include "SeaSplashDetector.h"
#include "SettingsManager.h"
#include "Vehicle.h"
#include "VideoManager.h"

QGC_LOGGING_CATEGORY(ImageAcquisitionLog, "custom.imageacquisition")

Q_APPLICATION_STATIC(ImageAcquisitionManager, _imageAcquisitionManagerInstance);

namespace {
constexpr double kEarthRadiusM = 6371000.0;
constexpr double kDegToRad = 3.14159265358979323846 / 180.0;

QString normalizeLocalPath(const QString &pathOrUrl)
{
    if (pathOrUrl.startsWith(QStringLiteral("file://"), Qt::CaseInsensitive)) {
        return QUrl(pathOrUrl).toLocalFile();
    }
    return pathOrUrl;
}
} // namespace

ImageAcquisitionManager *ImageAcquisitionManager::instance()
{
    return _imageAcquisitionManagerInstance();
}

ImageAcquisitionManager::ImageAcquisitionManager(QObject *parent)
    : QObject(parent)
{
    _intervalTimer.setSingleShot(false);
    connect(&_intervalTimer, &QTimer::timeout, this, &ImageAcquisitionManager::_onTimeTriggerTimeout);

    if (MultiVehicleManager *mvm = MultiVehicleManager::instance()) {
        connect(mvm, &MultiVehicleManager::activeVehicleChanged,
                this, &ImageAcquisitionManager::_onActiveVehicleChanged);
        if (mvm->activeVehicle()) {
            _connectVehicle(mvm->activeVehicle());
        }
    }

    if (VideoManager *vm = VideoManager::instance()) {
        connect(vm, &VideoManager::imageFileChanged,
                this, &ImageAcquisitionManager::_onVideoImageFileChanged);
    }

    if (CompanyPayloadInterface *payload = CompanyPayloadInterface::instance()) {
        connect(payload, &CompanyPayloadInterface::snapshotCaptured,
                this, &ImageAcquisitionManager::_onVideoImageFileChanged);
    }

    (void) connect(SeaSplashDetector::instance(), &SeaSplashDetector::videoSinkChanged, this,
                   &ImageAcquisitionManager::_onVideoSinkChanged);
    _onVideoSinkChanged();

    refreshMissions();
    if (!_missions.isEmpty()) {
        const QVariantMap first = _missions.first().toMap();
        selectMission(first.value(QStringLiteral("path")).toString());
    }
}

ImageAcquisitionManager::~ImageAcquisitionManager()
{
    stopAutoTrigger();
    _disconnectVehicle();
}

QString ImageAcquisitionManager::missionsRootPath() const
{
    QString baseDir;
    if (SettingsManager *sm = SettingsManager::instance(); sm && sm->appSettings()) {
        baseDir = sm->appSettings()->photoSavePath();
    }
    if (baseDir.isEmpty()) {
        baseDir = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation)
            + QStringLiteral("/QGroundControl/Photo");
    }
    const QString root = QDir(baseDir).absoluteFilePath(QStringLiteral("Missions"));
    QDir().mkpath(root);
    return root;
}

void ImageAcquisitionManager::setTriggerMode(int mode)
{
    const int clamped = std::clamp(mode, static_cast<int>(TriggerDistance), static_cast<int>(TriggerManual));
    if (_triggerMode == clamped) {
        return;
    }
    _triggerMode = clamped;
    emit triggerConfigChanged();
    if (_autoTriggerActive) {
        stopAutoTrigger();
        startAutoTrigger();
    }
}

void ImageAcquisitionManager::setTriggerDistanceM(double meters)
{
    const double clamped = std::clamp(meters, 1.0, 500.0);
    if (qFuzzyCompare(_triggerDistanceM, clamped)) {
        return;
    }
    _triggerDistanceM = clamped;
    emit triggerConfigChanged();
}

void ImageAcquisitionManager::setTriggerIntervalSec(double seconds)
{
    const double clamped = std::clamp(seconds, 0.5, 60.0);
    if (qFuzzyCompare(_triggerIntervalSec, clamped)) {
        return;
    }
    _triggerIntervalSec = clamped;
    if (_autoTriggerActive && _triggerMode == TriggerTime) {
        _intervalTimer.setInterval(static_cast<int>(std::round(_triggerIntervalSec * 1000.0)));
    }
    emit triggerConfigChanged();
}

void ImageAcquisitionManager::setAutoGeotagEnabled(bool enabled)
{
    if (_autoGeotagEnabled == enabled) {
        return;
    }
    _autoGeotagEnabled = enabled;
    emit triggerConfigChanged();
}

void ImageAcquisitionManager::setAutoValidateEnabled(bool enabled)
{
    if (_autoValidateEnabled == enabled) {
        return;
    }
    _autoValidateEnabled = enabled;
    emit triggerConfigChanged();
}

void ImageAcquisitionManager::startAutoTrigger()
{
    _ensureActiveMission();
    _autoTriggerActive = true;
    _sessionShotCount = 0;
    _distanceSinceShotM = 0.0;
    _lastShotCoord = (_vehicle && _vehicle->coordinate().isValid()) ? _vehicle->coordinate() : QGeoCoordinate();

    if (_triggerMode == TriggerTime) {
        _intervalTimer.start(static_cast<int>(std::round(_triggerIntervalSec * 1000.0)));
        _sendVehicleTriggerStart();
        _setStatus(tr("Auto-trigger active: every %1 s").arg(_triggerIntervalSec, 0, 'f', 1));
    } else if (_triggerMode == TriggerDistance) {
        _intervalTimer.stop();
        _sendVehicleTriggerStart();
        _setStatus(tr("Auto-trigger active: every %1 m").arg(_triggerDistanceM, 0, 'f', 1));
    } else {
        _intervalTimer.stop();
        _setStatus(tr("Manual capture mode ready in %1").arg(_activeMissionName));
    }

    emit triggerStateChanged();
}

void ImageAcquisitionManager::stopAutoTrigger()
{
    if (!_autoTriggerActive && !_intervalTimer.isActive()) {
        return;
    }
    _intervalTimer.stop();
    _autoTriggerActive = false;
    _distanceSinceShotM = 0.0;
    _sendVehicleTriggerStop();
    _setStatus(tr("Auto-trigger stopped (%1 shots captured this session)").arg(_sessionShotCount));
    emit triggerStateChanged();
}

void ImageAcquisitionManager::triggerSingleShot()
{
    _ensureActiveMission();
    _executeCapture();
}

QString ImageAcquisitionManager::createMission(const QString &missionName)
{
    const QString cleanName = _sanitizeFolderName(missionName.trimmed().isEmpty()
        ? QStringLiteral("Survey_Mission")
        : missionName.trimmed());
    const QString stamp = QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd_HHmmss"));
    const QString folderName = QStringLiteral("%1_%2").arg(stamp, cleanName);
    const QString fullPath = QDir(missionsRootPath()).absoluteFilePath(folderName);

    QDir().mkpath(fullPath);

    _activeMissionName = folderName;
    _activeMissionPath = fullPath;
    _missionImages.clear();
    _qualitySummary.clear();
    _saveMissionManifest();
    refreshMissions();
    _loadMissionImages();

    _setStatus(tr("Created mission folder: %1").arg(folderName));
    emit activeMissionChanged();
    return fullPath;
}

void ImageAcquisitionManager::selectMission(const QString &missionFolderPath)
{
    const QString local = normalizeLocalPath(missionFolderPath).trimmed();
    QDir dir(local);
    if (local.isEmpty() || !dir.exists()) {
        return;
    }
    _activeMissionPath = dir.absolutePath();
    _activeMissionName = dir.dirName();
    emit activeMissionChanged();
    _loadMissionImages();
}

void ImageAcquisitionManager::refreshMissions()
{
    _missions.clear();
    QDir rootDir(missionsRootPath());
    const QFileInfoList subdirs = rootDir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Time);
    const QStringList imgFilters = { QStringLiteral("*.jpg"), QStringLiteral("*.jpeg"), QStringLiteral("*.png") };

    for (const QFileInfo &fi : subdirs) {
        QDir mDir(fi.absoluteFilePath());
        const QFileInfoList imgs = mDir.entryInfoList(imgFilters, QDir::Files);
        QVariantMap item;
        item[QStringLiteral("name")] = fi.fileName();
        item[QStringLiteral("path")] = fi.absoluteFilePath();
        item[QStringLiteral("imageCount")] = imgs.size();
        item[QStringLiteral("modifiedStr")] = fi.lastModified().toString(QStringLiteral("yyyy-MM-dd HH:mm"));
        item[QStringLiteral("hasGeotagCsv")] = QFile::exists(mDir.absoluteFilePath(QStringLiteral("geotags.csv")));
        _missions.append(item);
    }

    emit missionsChanged();
}

int ImageAcquisitionManager::importImagesToActiveMission(const QStringList &fileUrls)
{
    if (fileUrls.isEmpty()) {
        return 0;
    }
    _ensureActiveMission();
    int imported = 0;

    for (const QString &raw : fileUrls) {
        const QString srcPath = normalizeLocalPath(raw).trimmed();
        const QFileInfo fi(srcPath);
        if (!fi.exists() || !fi.isFile()) {
            continue;
        }
        const QString ext = fi.suffix().toLower();
        if (ext != QStringLiteral("jpg") && ext != QStringLiteral("jpeg") && ext != QStringLiteral("png")) {
            continue;
        }
        const QString destPath = _nextSequentialImagePath(_activeMissionPath, ext);
        if (QFile::copy(srcPath, destPath)) {
            ++imported;
        }
    }

    if (imported > 0) {
        refreshMissions();
        _loadMissionImages();
        _saveMissionManifest();
        _setStatus(tr("Imported %1 image(s) into %2").arg(imported).arg(_activeMissionName));
    }
    return imported;
}

void ImageAcquisitionManager::openMissionFolder(const QString &folderPath)
{
    const QString target = folderPath.trimmed().isEmpty()
        ? (_activeMissionPath.isEmpty() ? missionsRootPath() : _activeMissionPath)
        : normalizeLocalPath(folderPath);
    QDir().mkpath(target);
    QDesktopServices::openUrl(QUrl::fromLocalFile(target));
}

int ImageAcquisitionManager::geotagActiveMission()
{
    if (_activeMissionPath.isEmpty()) {
        _setStatus(tr("Select or create a mission folder first."));
        return 0;
    }

    QGeoCoordinate coord;
    if (_vehicle && _vehicle->coordinate().isValid()) {
        coord = _vehicle->coordinate();
    } else {
        _setStatus(tr("Connect a vehicle with GPS fix to batch-geotag untagged images, or use Diagnostics → GeoTag Images for ULog tagging."));
        return 0;
    }

    const qint64 utcMs = CompanyCsvLogger::instance()
        ? CompanyCsvLogger::instance()->currentDroneTimeMs()
        : QDateTime::currentDateTimeUtc().toMSecsSinceEpoch();

    QDir dir(_activeMissionPath);
    const QFileInfoList imgs = dir.entryInfoList(
        QStringList() << QStringLiteral("*.jpg") << QStringLiteral("*.jpeg"),
        QDir::Files, QDir::Name);

    int tagged = 0;
    uint32_t seq = 1;
    for (const QFileInfo &fi : imgs) {
        if (!_hasExifGps(fi.absoluteFilePath())) {
            if (_writeExifGps(fi.absoluteFilePath(), coord, utcMs, seq)) {
                ++tagged;
            }
        }
        ++seq;
    }

    _loadMissionImages();
    _saveMissionManifest();
    _setStatus(tagged > 0
        ? tr("Embedded EXIF GPS geotags into %1 image(s).").arg(tagged)
        : tr("All JPEG images in this mission already contain EXIF GPS tags."));
    return tagged;
}

bool ImageAcquisitionManager::geotagImage(const QString &filePath, const QGeoCoordinate &coord, qint64 captureUtcMs)
{
    if (!_writeExifGps(filePath, coord, captureUtcMs, 1) || !_writeExifCaptureTime(filePath, captureUtcMs)) {
        qCWarning(ImageAcquisitionLog) << "Failed to geotag image:" << filePath;
        return false;
    }
    return true;
}

void ImageAcquisitionManager::validateActiveMission()
{
    if (_activeMissionPath.isEmpty()) {
        _setStatus(tr("Select or create a mission folder first."));
        return;
    }
    _loadMissionImages();
    _saveMissionManifest();
    _setStatus(tr("Validated %1 image(s): %2 passed, %3 warnings, %4 failed.")
        .arg(_qualitySummary.value(QStringLiteral("total")).toInt())
        .arg(_qualitySummary.value(QStringLiteral("passed")).toInt())
        .arg(_qualitySummary.value(QStringLiteral("warnings")).toInt())
        .arg(_qualitySummary.value(QStringLiteral("failed")).toInt()));
}

bool ImageAcquisitionManager::exportMissionGeotagCsv(const QString &destPath) const
{
    if (_activeMissionPath.isEmpty()) {
        return false;
    }
    const QString outPath = destPath.trimmed().isEmpty()
        ? QDir(_activeMissionPath).absoluteFilePath(QStringLiteral("geotags.csv"))
        : normalizeLocalPath(destPath);

    QFile file(outPath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Text | QIODevice::Truncate)) {
        return false;
    }

    QTextStream out(&file);
    out << "Filename,TimestampUTC,Latitude_deg,Longitude_deg,Altitude_m,Width_px,Height_px,Sharpness,Brightness,Geotagged,QualityStatus,Notes\n";
    for (const QVariant &v : _missionImages) {
        const QVariantMap img = v.toMap();
        out << img.value(QStringLiteral("fileName")).toString() << ","
            << img.value(QStringLiteral("timestampUtc")).toString() << ","
            << (img.value(QStringLiteral("geotagged")).toBool() ? QString::number(img.value(QStringLiteral("latitude")).toDouble(), 'f', 6) : QStringLiteral("N/A")) << ","
            << (img.value(QStringLiteral("geotagged")).toBool() ? QString::number(img.value(QStringLiteral("longitude")).toDouble(), 'f', 6) : QStringLiteral("N/A")) << ","
            << (img.value(QStringLiteral("geotagged")).toBool() ? QString::number(img.value(QStringLiteral("altitude")).toDouble(), 'f', 1) : QStringLiteral("N/A")) << ","
            << img.value(QStringLiteral("width")).toInt() << ","
            << img.value(QStringLiteral("height")).toInt() << ","
            << QString::number(img.value(QStringLiteral("sharpness")).toDouble(), 'f', 1) << ","
            << QString::number(img.value(QStringLiteral("brightness")).toDouble(), 'f', 1) << ","
            << (img.value(QStringLiteral("geotagged")).toBool() ? "YES" : "NO") << ","
            << img.value(QStringLiteral("status")).toString() << ","
            << "\"" << img.value(QStringLiteral("reason")).toString() << "\"\n";
    }
    file.close();
    return true;
}

void ImageAcquisitionManager::_onActiveVehicleChanged(Vehicle *vehicle)
{
    _disconnectVehicle();
    if (vehicle && !vehicle->isOfflineEditingVehicle()) {
        _connectVehicle(vehicle);
    }
}

void ImageAcquisitionManager::_connectVehicle(Vehicle *vehicle)
{
    if (!vehicle) {
        return;
    }
    _vehicle = vehicle;
    connect(_vehicle, &Vehicle::coordinateChanged,
            this, &ImageAcquisitionManager::_onVehicleCoordinateChanged);
    (void) connect(_vehicle->cameraTriggerPoints(), &QAbstractItemModel::rowsInserted, this,
                   &ImageAcquisitionManager::_onDronePhotoReported);
}

void ImageAcquisitionManager::_disconnectVehicle()
{
    if (_vehicle) {
        disconnect(_vehicle, nullptr, this, nullptr);
        (void) disconnect(_vehicle->cameraTriggerPoints(), nullptr, this, nullptr);
        _vehicle = nullptr;
    }
}

void ImageAcquisitionManager::_onVehicleCoordinateChanged()
{
    if (!_autoTriggerActive || _triggerMode != TriggerDistance || !_vehicle) {
        return;
    }
    const QGeoCoordinate cur = _vehicle->coordinate();
    if (!cur.isValid() || (std::abs(cur.latitude()) < 1e-6 && std::abs(cur.longitude()) < 1e-6)) {
        return;
    }
    if (!_lastShotCoord.isValid()) {
        _lastShotCoord = cur;
        _executeCapture();
        return;
    }

    const double dist = _haversineMeters(_lastShotCoord.latitude(), _lastShotCoord.longitude(),
                                         cur.latitude(), cur.longitude());
    _distanceSinceShotM = dist;
    if (dist >= _triggerDistanceM) {
        _lastShotCoord = cur;
        _distanceSinceShotM = 0.0;
        _executeCapture();
    }
    emit triggerStateChanged();
}

void ImageAcquisitionManager::_onTimeTriggerTimeout()
{
    if (!_autoTriggerActive || _triggerMode != TriggerTime) {
        return;
    }
    _executeCapture();
}

void ImageAcquisitionManager::_sendVehicleTriggerStart()
{
    if (!_vehicle || _vehicle->isOfflineEditingVehicle()) {
        return;
    }
    if (_triggerMode == TriggerDistance) {
        _vehicle->sendMavCommand(
            MAV_COMP_ID_AUTOPILOT1,
            MAV_CMD_DO_SET_CAM_TRIGG_DIST,
            false,
            static_cast<float>(_triggerDistanceM),
            0.0f,
            1.0f);
    } else if (_triggerMode == TriggerTime) {
        _vehicle->sendMavCommand(
            MAV_COMP_ID_AUTOPILOT1,
            MAV_CMD_IMAGE_START_CAPTURE,
            false,
            0.0f,
            static_cast<float>(_triggerIntervalSec),
            0.0f);
    }
}

void ImageAcquisitionManager::_sendVehicleTriggerStop()
{
    if (!_vehicle || _vehicle->isOfflineEditingVehicle()) {
        return;
    }
    if (_triggerMode == TriggerDistance) {
        _vehicle->sendMavCommand(
            MAV_COMP_ID_AUTOPILOT1,
            MAV_CMD_DO_SET_CAM_TRIGG_DIST,
            false,
            0.0f,
            0.0f,
            0.0f);
    } else if (_triggerMode == TriggerTime) {
        _vehicle->sendMavCommand(
            MAV_COMP_ID_AUTOPILOT1,
            MAV_CMD_IMAGE_STOP_CAPTURE,
            false,
            0.0f);
    }
}

void ImageAcquisitionManager::_executeCapture()
{
    CompanyPayloadInterface* payload = CompanyPayloadInterface::instance();
    CompanyCsvLogger* csv = CompanyCsvLogger::instance();
    const qint64 utcMs = csv->snapshotTimeMs();
    const QString savedFile = _saveVideoFrame(_vehiclePosition(), utcMs);
    bool triggered = !savedFile.isEmpty();
    // A connected camera logs the photo itself; otherwise the PC copy is the only one
    if (triggered && (!payload || !payload->cameraConnected())) {
        csv->logVehicleSnapshot(savedFile, utcMs);
    }
    if (payload) {
        payload->triggerSnapshot();
        triggered = true;
    }
    if (_vehicle && !_vehicle->isOfflineEditingVehicle()) {
        _vehicle->triggerSimpleCamera();
        triggered = true;
    }

    if (triggered) {
        ++_sessionShotCount;
        _setStatus(savedFile.isEmpty() ? tr("Shot #%1 not saved on this PC: no live video").arg(_sessionShotCount)
                                       : tr("Captured shot #%1 in %2").arg(_sessionShotCount).arg(_activeMissionName));
        emit triggerStateChanged();
    } else {
        _setStatus(tr("No active camera stream or vehicle connected to capture."));
    }
}

void ImageAcquisitionManager::_onVideoImageFileChanged(const QString &imageFile)
{
    if (imageFile.isEmpty() || !QFile::exists(imageFile)) {
        return;
    }
    _ensureActiveMission();

    const QFileInfo srcInfo(imageFile);
    const QString ext = srcInfo.suffix().isEmpty() ? QStringLiteral("jpg") : srcInfo.suffix().toLower();
    const QString destPath = _nextSequentialImagePath(_activeMissionPath, ext);

    if (!QFile::copy(imageFile, destPath)) {
        qCWarning(ImageAcquisitionLog) << "Failed to organize captured image into mission folder:" << destPath;
        return;
    }

    _registerMissionImage(destPath, _vehiclePosition(), CompanyCsvLogger::instance()->snapshotTimeMs());
}

void ImageAcquisitionManager::_onVideoSinkChanged()
{
    if (_videoSink) {
        (void) disconnect(_videoSink, nullptr, this, nullptr);
    }
    _videoFrameAge.invalidate();
    _videoSink = SeaSplashDetector::instance()->videoSink();
    if (_videoSink) {
        (void) connect(_videoSink, &QVideoSink::videoFrameChanged, this, [this]() { _videoFrameAge.start(); });
    }
}

void ImageAcquisitionManager::_onDronePhotoReported(const QModelIndex& parent, int first, int last)
{
    Q_UNUSED(parent);
    // Photos requested from this app are already saved; this handles the ones a survey mission takes by itself.
    // They must not be logged as snapshots, because that asks the drone for yet another photo.
    const bool autoTriggering = _autoTriggerActive && (_triggerMode != TriggerManual);
    CompanyCsvLogger* csv = CompanyCsvLogger::instance();
    if (!_vehicle || autoTriggering || csv->snapshotTakenRecently()) {
        return;
    }
    const auto* point = _vehicle->cameraTriggerPoints()->value<QGCQGeoCoordinate*>(last);
    const QGeoCoordinate coord = point ? point->coordinate() : _vehiclePosition();
    const QString savedFile = _saveVideoFrame(coord, csv->currentDroneTimeMs());
    if (savedFile.isEmpty()) {
        _setStatus(tr("The drone took a photo that is not saved on this PC: no live video"));
        return;
    }
    _sessionShotCount += (last - first) + 1;
    _setStatus(tr("Drone photo saved as %1 in %2").arg(savedFile, _activeMissionName));
    emit triggerStateChanged();
}

QString ImageAcquisitionManager::_saveVideoFrame(const QGeoCoordinate& coord, qint64 utcMs)
{
    // The sink keeps its last frame after the stream stops
    constexpr qint64 kLiveFrameMs = 2000;
    if (!_videoSink || !_videoFrameAge.isValid() || (_videoFrameAge.elapsed() > kLiveFrameMs)) {
        return QString();
    }
    const QImage image = _videoSink->videoFrame().toImage();
    if (image.isNull()) {
        qCWarning(ImageAcquisitionLog) << "Live video frame could not be read";
        return QString();
    }
    _ensureActiveMission();
    const QString filePath = _nextSequentialImagePath(_activeMissionPath, QStringLiteral("jpg"));
    if (!image.save(filePath, "JPG", 92)) {
        qCWarning(ImageAcquisitionLog) << "Failed to save photo:" << filePath;
        return QString();
    }
    _registerMissionImage(filePath, coord, utcMs);
    return QFileInfo(filePath).fileName();
}

QGeoCoordinate ImageAcquisitionManager::_vehiclePosition() const
{
    if (!_vehicle) {
        return QGeoCoordinate();
    }
    QGeoCoordinate coord = _vehicle->coordinate();
    if (coord.isValid() && _vehicle->altitudeAMSL()) {
        coord.setAltitude(_vehicle->altitudeAMSL()->rawValue().toDouble());
    }
    return coord;
}

void ImageAcquisitionManager::_registerMissionImage(const QString& filePath, const QGeoCoordinate& coord, qint64 utcMs)
{
    const QString ext = QFileInfo(filePath).suffix().toLower();
    if (_autoGeotagEnabled && coord.isValid() && (ext == QStringLiteral("jpg") || ext == QStringLiteral("jpeg"))) {
        (void) geotagImage(filePath, coord, utcMs);
    }

    const QVariantMap quality = _analyzeImageQuality(filePath);
    _appendGeotagCsvRow(_activeMissionPath, QFileInfo(filePath).fileName(), coord, utcMs,
                        _autoValidateEnabled ? quality : QVariantMap());

    // Only the new image is examined; re-reading the whole folder for every shot would stall the UI on a long survey
    _missionImages.prepend(quality);
    _updateQualitySummary();
    refreshMissions();
    _saveMissionManifest();
}

void ImageAcquisitionManager::_ensureActiveMission()
{
    if (_activeMissionPath.isEmpty() || !QDir(_activeMissionPath).exists()) {
        createMission(QStringLiteral("Survey_Mission"));
    }
}

void ImageAcquisitionManager::_setStatus(const QString &msg)
{
    if (_statusMessage != msg) {
        _statusMessage = msg;
        emit statusMessageChanged();
    }
}

bool ImageAcquisitionManager::_hasExifGps(const QString &filePath, double *latOut, double *lonOut, double *altOut) const
{
    QFile file(filePath);
    if (!file.open(QIODevice::ReadOnly)) {
        return false;
    }
    const QByteArray buf = file.readAll();
    file.close();

    ExifData *data = ExifUtility::loadFromBuffer(buf);
    if (!data) {
        return false;
    }

    ExifEntry *latEntry = exif_content_get_entry(data->ifd[EXIF_IFD_GPS], static_cast<ExifTag>(EXIF_TAG_GPS_LATITUDE));
    ExifEntry *lonEntry = exif_content_get_entry(data->ifd[EXIF_IFD_GPS], static_cast<ExifTag>(EXIF_TAG_GPS_LONGITUDE));
    ExifEntry *latRef = exif_content_get_entry(data->ifd[EXIF_IFD_GPS], static_cast<ExifTag>(EXIF_TAG_GPS_LATITUDE_REF));
    ExifEntry *lonRef = exif_content_get_entry(data->ifd[EXIF_IFD_GPS], static_cast<ExifTag>(EXIF_TAG_GPS_LONGITUDE_REF));
    ExifEntry *altEntry = exif_content_get_entry(data->ifd[EXIF_IFD_GPS], static_cast<ExifTag>(EXIF_TAG_GPS_ALTITUDE));

    const bool hasGps = (latEntry != nullptr && lonEntry != nullptr && latEntry->components >= 3 && lonEntry->components >= 3);
    if (hasGps && (latOut || lonOut || altOut)) {
        const ExifByteOrder order = exif_data_get_byte_order(data);
        auto dmsToDeg = [&](ExifEntry *e) -> double {
            const ExifRational d = exif_get_rational(e->data, order);
            const ExifRational m = exif_get_rational(e->data + 8, order);
            const ExifRational s = exif_get_rational(e->data + 16, order);
            const double deg = (d.denominator != 0) ? (static_cast<double>(d.numerator) / d.denominator) : 0.0;
            const double min = (m.denominator != 0) ? (static_cast<double>(m.numerator) / m.denominator) : 0.0;
            const double sec = (s.denominator != 0) ? (static_cast<double>(s.numerator) / s.denominator) : 0.0;
            return deg + (min / 60.0) + (sec / 3600.0);
        };
        double lat = dmsToDeg(latEntry);
        double lon = dmsToDeg(lonEntry);
        if (latRef && latRef->size > 0 && latRef->data[0] == 'S') lat = -lat;
        if (lonRef && lonRef->size > 0 && lonRef->data[0] == 'W') lon = -lon;
        double alt = 0.0;
        if (altEntry && altEntry->size >= 8) {
            const ExifRational a = exif_get_rational(altEntry->data, order);
            if (a.denominator != 0) {
                alt = static_cast<double>(a.numerator) / a.denominator;
            }
        }
        if (latOut) *latOut = lat;
        if (lonOut) *lonOut = lon;
        if (altOut) *altOut = alt;
    }

    exif_data_unref(data);
    return hasGps;
}

bool ImageAcquisitionManager::_writeExifCaptureTime(const QString &filePath, qint64 captureUtcMs) const
{
    QFile file(filePath);
    if (!file.open(QIODevice::ReadOnly)) {
        return false;
    }
    QByteArray buf = file.readAll();
    file.close();

    ExifData *data = ExifUtility::loadFromBuffer(buf);
    if (!data) {
        return false;
    }

    const QDateTime utc = QDateTime::fromMSecsSinceEpoch(captureUtcMs, QTimeZone::UTC);
    const auto writeAscii = [data](ExifIfd ifd, ExifTag tag, const QByteArray &text) {
        const size_t size = static_cast<size_t>(text.size()) + 1;
        ExifEntry *entry = ExifUtility::createTag(data, ifd, tag, EXIF_FORMAT_ASCII, size);
        if (entry && entry->data) {
            std::memcpy(entry->data, text.constData(), size);
        }
    };

    bool ok = ExifUtility::writeDateTimeOriginal(data, utc);
    writeAscii(EXIF_IFD_EXIF, EXIF_TAG_SUB_SEC_TIME_ORIGINAL, utc.toString(QStringLiteral("zzz")).toLatin1());
    // GPS date and time are defined as UTC, unlike DateTimeOriginal which carries no time zone
    writeAscii(EXIF_IFD_GPS, static_cast<ExifTag>(EXIF_TAG_GPS_DATE_STAMP),
               utc.toString(QStringLiteral("yyyy:MM:dd")).toLatin1());
    ExifEntry *timeEntry = ExifUtility::createTag(data, EXIF_IFD_GPS, static_cast<ExifTag>(EXIF_TAG_GPS_TIME_STAMP),
                                                  EXIF_FORMAT_RATIONAL, 3);
    if (timeEntry && timeEntry->data) {
        const ExifByteOrder order = exif_data_get_byte_order(data);
        const QTime time = utc.time();
        const ExifRational hours{static_cast<ExifLong>(time.hour()), 1};
        const ExifRational minutes{static_cast<ExifLong>(time.minute()), 1};
        const ExifRational seconds{static_cast<ExifLong>((time.second() * 1000) + time.msec()), 1000};
        exif_set_rational(timeEntry->data, order, hours);
        exif_set_rational(timeEntry->data + 8, order, minutes);
        exif_set_rational(timeEntry->data + 16, order, seconds);
    }

    ok = ok && ExifUtility::saveToBuffer(data, buf);
    exif_data_unref(data);
    if (!ok || !file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        return false;
    }
    const bool written = (file.write(buf) == buf.size());
    file.close();
    return written;
}

bool ImageAcquisitionManager::_writeExifGps(const QString &filePath, const QGeoCoordinate &coord, qint64 utcMs, uint32_t seqNum) const
{
    if (!coord.isValid()) {
        return false;
    }
    QFile file(filePath);
    if (!file.open(QIODevice::ReadOnly)) {
        return false;
    }
    QByteArray buf = file.readAll();
    file.close();

    GeoTagData tag;
    tag.timestamp = utcMs / 1000;
    tag.timestampUTC = utcMs / 1000;
    tag.imageSequence = seqNum;
    tag.coordinate = coord;
    tag.captureResult = GeoTagData::CaptureResult::Success;

    if (!ExifParser::write(buf, tag)) {
        return false;
    }

    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        return false;
    }
    file.write(buf);
    file.close();
    return true;
}

QVariantMap ImageAcquisitionManager::_analyzeImageQuality(const QString &filePath) const
{
    QVariantMap out;
    const QFileInfo fi(filePath);
    out[QStringLiteral("fileName")] = fi.fileName();
    out[QStringLiteral("filePath")] = fi.absoluteFilePath();
    out[QStringLiteral("fileUrl")] = QUrl::fromLocalFile(fi.absoluteFilePath()).toString();
    out[QStringLiteral("sizeBytes")] = fi.size();
    out[QStringLiteral("timestampUtc")] = fi.lastModified().toUTC().toString(QStringLiteral("yyyy-MM-ddTHH:mm:ssZ"));

    double lat = 0.0, lon = 0.0, alt = 0.0;
    const bool geotagged = _hasExifGps(filePath, &lat, &lon, &alt);
    out[QStringLiteral("geotagged")] = geotagged;
    out[QStringLiteral("latitude")] = lat;
    out[QStringLiteral("longitude")] = lon;
    out[QStringLiteral("altitude")] = alt;

    QImage img(filePath);
    if (img.isNull()) {
        out[QStringLiteral("width")] = 0;
        out[QStringLiteral("height")] = 0;
        out[QStringLiteral("sharpness")] = 0.0;
        out[QStringLiteral("brightness")] = 0.0;
        out[QStringLiteral("status")] = QStringLiteral("FAIL");
        out[QStringLiteral("reason")] = tr("Unreadable / corrupt image file");
        return out;
    }

    out[QStringLiteral("width")] = img.width();
    out[QStringLiteral("height")] = img.height();

    // Downsample to <= 320px wide grayscale for fast, consistent Laplacian sharpness & exposure check
    const QImage gray = img.scaledToWidth(std::min(320, img.width()), Qt::FastTransformation)
                           .convertToFormat(QImage::Format_Grayscale8);
    const int w = gray.width();
    const int h = gray.height();

    double sumLum = 0.0;
    int darkClipped = 0;
    int brightClipped = 0;
    const int totalPx = std::max(1, w * h);

    for (int y = 0; y < h; ++y) {
        const uchar *line = gray.constScanLine(y);
        for (int x = 0; x < w; ++x) {
            const int v = line[x];
            sumLum += v;
            if (v <= 8) ++darkClipped;
            else if (v >= 247) ++brightClipped;
        }
    }
    const double meanBrightness = sumLum / totalPx;
    const double clippedPct = (static_cast<double>(darkClipped + brightClipped) / totalPx) * 100.0;

    // 3x3 Laplacian variance for sharpness / blur detection
    double lapSum = 0.0;
    double lapSqSum = 0.0;
    int lapCount = 0;
    for (int y = 1; y < h - 1; ++y) {
        const uchar *prev = gray.constScanLine(y - 1);
        const uchar *curr = gray.constScanLine(y);
        const uchar *next = gray.constScanLine(y + 1);
        for (int x = 1; x < w - 1; ++x) {
            const double lap = -prev[x - 1] - prev[x] - prev[x + 1]
                               - curr[x - 1] + 8.0 * curr[x] - curr[x + 1]
                               - next[x - 1] - next[x] - next[x + 1];
            lapSum += lap;
            lapSqSum += lap * lap;
            ++lapCount;
        }
    }
    double sharpness = 0.0;
    if (lapCount > 0) {
        const double meanLap = lapSum / lapCount;
        sharpness = std::max(0.0, (lapSqSum / lapCount) - (meanLap * meanLap));
    }

    out[QStringLiteral("sharpness")] = sharpness;
    out[QStringLiteral("brightness")] = meanBrightness;
    out[QStringLiteral("clippedPct")] = clippedPct;

    QStringList issues;
    bool hardFail = false;
    if (img.width() < 640 || img.height() < 480) {
        issues.append(tr("Low resolution (%1×%2)").arg(img.width()).arg(img.height()));
        hardFail = true;
    }
    if (sharpness < 45.0) {
        issues.append(tr("Blurry (score %1)").arg(sharpness, 0, 'f', 0));
        hardFail = true;
    } else if (sharpness < 110.0) {
        issues.append(tr("Slightly soft focus"));
    }
    if (meanBrightness < 38.0) {
        issues.append(tr("Underexposed"));
        hardFail = true;
    } else if (meanBrightness > 220.0) {
        issues.append(tr("Overexposed"));
        hardFail = true;
    } else if (clippedPct > 25.0) {
        issues.append(tr("High contrast clipping (%1%)").arg(clippedPct, 0, 'f', 0));
    }
    if (!geotagged) {
        issues.append(tr("Missing EXIF GPS"));
    }

    if (hardFail) {
        out[QStringLiteral("status")] = QStringLiteral("FAIL");
    } else if (!issues.isEmpty()) {
        out[QStringLiteral("status")] = QStringLiteral("WARN");
    } else {
        out[QStringLiteral("status")] = QStringLiteral("PASS");
    }
    out[QStringLiteral("reason")] = issues.isEmpty() ? tr("Sharp • Good exposure • Geotagged") : issues.join(QStringLiteral(" • "));
    return out;
}

void ImageAcquisitionManager::_appendGeotagCsvRow(const QString &missionDir, const QString &fileName,
                                                  const QGeoCoordinate &coord, qint64 utcMs,
                                                  const QVariantMap &quality) const
{
    const QString csvPath = QDir(missionDir).absoluteFilePath(QStringLiteral("geotags.csv"));
    const bool exists = QFile::exists(csvPath);
    QFile file(csvPath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Append | QIODevice::Text)) {
        return;
    }
    QTextStream out(&file);
    if (!exists) {
        out << "Filename,TimestampUTC,Latitude_deg,Longitude_deg,Altitude_m,Sharpness,Brightness,QualityStatus,Notes\n";
    }
    const QString iso = QDateTime::fromMSecsSinceEpoch(utcMs, QTimeZone::UTC)
                            .toString(QStringLiteral("yyyy-MM-ddTHH:mm:ss.zzzZ"));
    out << fileName << ","
        << iso << ","
        << (coord.isValid() ? QString::number(coord.latitude(), 'f', 6) : QStringLiteral("N/A")) << ","
        << (coord.isValid() ? QString::number(coord.longitude(), 'f', 6) : QStringLiteral("N/A")) << ","
        << (coord.isValid() ? QString::number(coord.altitude(), 'f', 1) : QStringLiteral("N/A")) << ","
        << QString::number(quality.value(QStringLiteral("sharpness")).toDouble(), 'f', 1) << ","
        << QString::number(quality.value(QStringLiteral("brightness")).toDouble(), 'f', 1) << ","
        << quality.value(QStringLiteral("status"), QStringLiteral("UNCHECKED")).toString() << ","
        << "\"" << quality.value(QStringLiteral("reason")).toString() << "\"\n";
    file.close();
}

void ImageAcquisitionManager::_loadMissionImages()
{
    _missionImages.clear();
    if (!_activeMissionPath.isEmpty()) {
        const QFileInfoList files =
            QDir(_activeMissionPath)
                .entryInfoList(QStringList()
                                   << QStringLiteral("*.jpg") << QStringLiteral("*.jpeg") << QStringLiteral("*.png"),
                               QDir::Files, QDir::Time);
        for (const QFileInfo& fi : files) {
            _missionImages.append(_analyzeImageQuality(fi.absoluteFilePath()));
        }
    }
    _updateQualitySummary();
}

void ImageAcquisitionManager::_updateQualitySummary()
{
    int passed = 0;
    int warnings = 0;
    int failed = 0;
    int geotagged = 0;
    for (const QVariant& image : std::as_const(_missionImages)) {
        const QVariantMap q = image.toMap();
        const QString st = q.value(QStringLiteral("status")).toString();
        if (st == QStringLiteral("PASS"))
            ++passed;
        else if (st == QStringLiteral("WARN"))
            ++warnings;
        else
            ++failed;
        if (q.value(QStringLiteral("geotagged")).toBool())
            ++geotagged;
    }
    const qsizetype total = _missionImages.size();

    _qualitySummary.clear();
    _qualitySummary[QStringLiteral("total")] = total;
    _qualitySummary[QStringLiteral("passed")] = passed;
    _qualitySummary[QStringLiteral("warnings")] = warnings;
    _qualitySummary[QStringLiteral("failed")] = failed;
    _qualitySummary[QStringLiteral("geotagged")] = geotagged;
    _qualitySummary[QStringLiteral("geotaggedPct")] = (total > 0) ? std::round((static_cast<double>(geotagged) / total) * 100.0) : 0;

    emit missionImagesChanged();
}

void ImageAcquisitionManager::_saveMissionManifest() const
{
    if (_activeMissionPath.isEmpty()) {
        return;
    }
    QJsonObject root;
    root[QStringLiteral("missionName")] = _activeMissionName;
    root[QStringLiteral("updatedUtc")] = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
    root[QStringLiteral("triggerMode")] = _triggerMode;
    root[QStringLiteral("triggerDistanceM")] = _triggerDistanceM;
    root[QStringLiteral("triggerIntervalSec")] = _triggerIntervalSec;
    root[QStringLiteral("summary")] = QJsonObject::fromVariantMap(_qualitySummary);

    QJsonArray arr;
    for (const QVariant &v : _missionImages) {
        arr.append(QJsonObject::fromVariantMap(v.toMap()));
    }
    root[QStringLiteral("images")] = arr;

    QFile f(QDir(_activeMissionPath).absoluteFilePath(QStringLiteral("manifest.json")));
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        f.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
        f.close();
    }
}

QString ImageAcquisitionManager::_nextSequentialImagePath(const QString &missionDir, const QString &ext) const
{
    QDir dir(missionDir);
    int idx = 1;
    while (true) {
        const QString candidate = dir.absoluteFilePath(
            QStringLiteral("IMG_%1.%2").arg(idx, 4, 10, QLatin1Char('0')).arg(ext));
        if (!QFile::exists(candidate)) {
            return candidate;
        }
        ++idx;
    }
}

QString ImageAcquisitionManager::_sanitizeFolderName(const QString &name)
{
    QString clean = name;
    clean.replace(QRegularExpression(QStringLiteral("[^A-Za-z0-9_\\-]")), QStringLiteral("_"));
    clean.replace(QRegularExpression(QStringLiteral("_+")), QStringLiteral("_"));
    if (clean.isEmpty()) {
        return QStringLiteral("Survey_Mission");
    }
    return clean.left(48);
}

double ImageAcquisitionManager::_haversineMeters(double lat1, double lon1, double lat2, double lon2)
{
    const double dLat = (lat2 - lat1) * kDegToRad;
    const double dLon = (lon2 - lon1) * kDegToRad;
    const double a = std::sin(dLat * 0.5) * std::sin(dLat * 0.5)
                   + std::cos(lat1 * kDegToRad) * std::cos(lat2 * kDegToRad)
                   * std::sin(dLon * 0.5) * std::sin(dLon * 0.5);
    const double c = 2.0 * std::atan2(std::sqrt(a), std::sqrt(std::max(0.0, 1.0 - a)));
    return kEarthRadiusM * c;
}
