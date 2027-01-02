#include "MappingController.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QSettings>
#include <QtCore/QTextStream>
#include <QtCore/QTimeZone>
#include <QtCore/QtMath>

#include <algorithm>
#include <cmath>

#include "CameraGeometry.h"
#include "CompanyCsvLogger.h"
#include "CompanyPayloadInterface.h"
#include "CrewStation.h"
#include "Gimbal.h"
#include "GimbalController.h"
#include "ImageAcquisitionManager.h"
#include "MultiVehicleManager.h"
#include "QGCLoggingCategory.h"
#include "QGCQGeoCoordinate.h"
#include "QmlObjectListModel.h"
#include "Vehicle.h"
#include "VehicleGPSFactGroup.h"
#include "VehicleLinkManager.h"

QGC_LOGGING_CATEGORY(MappingLog, "Company.Mapping")

Q_APPLICATION_STATIC(MappingController, _mappingControllerInstance);

namespace {
constexpr int kTickMs = 100;
constexpr qint64 kAimTimeoutMs = 20000;
constexpr qint64 kNoPointHintMs = 30000;
constexpr double kAimedDeg = 3.0;
constexpr double kMovedDeg = 6.0;
constexpr double kMinHeightM = 3.0;
constexpr qint64 kTellWhyNotMs = 15000;
constexpr double kFlyingMps = 2.0;
constexpr double kPictureAspect = 9.0 / 16.0;
constexpr int kGps3dFix = 3;
constexpr const char* kSettingsGroup = "Company_Mapping";

CompanyPayloadInterface* realPayload()
{
    CompanyPayloadInterface* const payload = CompanyPayloadInterface::instance();
    return payload && !payload->isSimulation() ? payload : nullptr;
}

MappingController::Status readStatus()
{
    MappingController::Status status;
    status.cameraAllowed = CrewStation::instance()->cameraAllowed();
    const CompanyPayloadInterface* const payload = realPayload();
    status.payloadCamera = payload && payload->cameraConnected();
    status.gimbal = status.payloadCamera;
    if (status.payloadCamera && payload->isStabilized()) {
        status.tiltDeg = payload->pitch();
    }
    if (const CameraGeometry::Fov fov = CameraGeometry::currentFov(); fov.reported) {
        status.hfovDeg = fov.hfovDeg;
    }

    Vehicle* const vehicle = MultiVehicleManager::instance()->activeVehicle();
    if (!vehicle) {
        return status;
    }
    status.drone = true;
    status.droneLinkLost = vehicle->vehicleLinkManager()->communicationLost();
    status.armed = vehicle->armed();
    status.missionFlying = status.armed && vehicle->flightMode() == vehicle->missionFlightMode();
    if (Gimbal* const gimbal = vehicle->gimbalController() ? vehicle->gimbalController()->activeGimbal() : nullptr) {
        status.gimbal = true;
        status.tiltDeg = gimbal->absolutePitch()->rawValue().toDouble();
    }
    if (status.droneLinkLost) {
        return status;
    }
    const auto* const gps = qobject_cast<const VehicleGPSFactGroup*>(vehicle->gpsFactGroup());
    if (gps && const_cast<VehicleGPSFactGroup*>(gps)->lock()->rawValue().toInt() >= kGps3dFix) {
        status.position = vehicle->coordinate();
        if (status.position.isValid()) {
            status.position.setAltitude(vehicle->altitudeAMSL()->rawValue().toDouble());
        }
    }
    status.heightM = vehicle->altitudeRelative()->rawValue().toDouble();
    status.speedMps = vehicle->groundSpeed()->rawValue().toDouble();
    return status;
}

void pointDown()
{
    Vehicle* const vehicle = MultiVehicleManager::instance()->activeVehicle();
    if (vehicle && vehicle->gimbalController() && vehicle->gimbalController()->activeGimbal()) {
        vehicle->gimbalController()->sendPitchBodyYaw(-90.0f, 0.0f, false);
    } else if (CompanyPayloadInterface* const payload = realPayload()) {
        payload->setPitchYaw(-90.0f, 0.0f);
    }
}

void stopDroneTrigger()
{
    if (Vehicle* const vehicle = MultiVehicleManager::instance()->activeVehicle()) {
        vehicle->sendMavCommand(MAV_COMP_ID_AUTOPILOT1, MAV_CMD_DO_SET_CAM_TRIGG_DIST, false, 0.0f, 0.0f, 0.0f);
    }
}
}  // namespace

MappingController* MappingController::instance()
{
    return _mappingControllerInstance();
}

MappingController::MappingController(QObject* parent)
    : QObject(parent), _readStatus(readStatus), _pointDown(pointDown), _stopDroneTrigger(stopDroneTrigger)
{
    _takePhoto = [](const QGeoCoordinate& position, bool droneLog) {
        return ImageAcquisitionManager::instance()->capturePhoto(position, droneLog);
    };

    QSettings settings;
    settings.beginGroup(kSettingsGroup);
    _mode = static_cast<Mode>(std::clamp(settings.value("mode", 0).toInt(), 0, 2));
    setOverlapPct(settings.value("overlapPct", _overlapPct).toInt());
    setIntervalSec(settings.value("intervalSec", _intervalSec).toDouble());
    setCameraPauseSec(settings.value("cameraPauseSec", _cameraPauseSec).toDouble());

    _timer.setInterval(kTickMs);
    (void) connect(&_timer, &QTimer::timeout, this, &MappingController::_tick);
    MultiVehicleManager* const vehicles = MultiVehicleManager::instance();
    (void) connect(vehicles, &MultiVehicleManager::activeVehicleChanged, this,
                   &MappingController::_onActiveVehicleChanged);
    _onActiveVehicleChanged(vehicles->activeVehicle());
    if (CompanyPayloadInterface* const payload = CompanyPayloadInterface::instance()) {
        (void) connect(payload, &CompanyPayloadInterface::photoResult, this, &MappingController::_onPhotoResult);
    }
}

MappingController::~MappingController() = default;

void MappingController::_onActiveVehicleChanged(Vehicle* vehicle)
{
    if (_vehicle == vehicle) {
        return;
    }
    if (_vehicle) {
        (void) disconnect(_vehicle->cameraTriggerPoints(), nullptr, this, nullptr);
        // Another drone is another job. Losing the drone only pauses.
        if (vehicle && active()) {
            stop();
        }
    }
    _vehicle = vehicle;
    if (_vehicle) {
        (void) connect(_vehicle->cameraTriggerPoints(), &QAbstractItemModel::rowsInserted, this,
                       &MappingController::_onDronePhotoPoint);
    }
}

void MappingController::_saveSettings() const
{
    QSettings settings;
    settings.beginGroup(kSettingsGroup);
    settings.setValue("mode", static_cast<int>(_mode));
    settings.setValue("overlapPct", _overlapPct);
    settings.setValue("intervalSec", _intervalSec);
    settings.setValue("cameraPauseSec", _cameraPauseSec);
}

void MappingController::setWithMission(bool enabled)
{
    if (enabled == _withMission) {
        return;
    }
    _withMission = enabled;
    _doneThisFlight = false;
    _toldWhyNot = false;
    _missionWithoutPhotos.invalidate();
    if (enabled) {
        _timer.start();
    } else {
        _finish();
        _timer.stop();
    }
    refresh();
    emit changed();
}

void MappingController::_followMission()
{
    if (!_status.drone || _status.droneLinkLost) {
        return;
    }
    if (!_status.armed) {
        _doneThisFlight = false;
        _toldWhyNot = false;
        _missionWithoutPhotos.invalidate();
        if (_startedByMission) {
            _finish();
        }
        return;
    }
    // Not before takeoff, when the camera may have no room to turn down
    if (active() || _doneThisFlight || !_status.missionFlying || !(_status.heightM >= kMinHeightM)) {
        return;
    }
    if (const QString reason = start(); reason.isEmpty()) {
        _startedByMission = true;
    } else if (!_missionWithoutPhotos.isValid()) {
        _missionWithoutPhotos.start();
    } else if (!_toldWhyNot && _missionWithoutPhotos.elapsed() > kTellWhyNotMs) {
        _toldWhyNot = true;
        emit notice(tr("No mapping photos: %1").arg(reason), true);
    }
}

void MappingController::setMode(Mode mode)
{
    if (active() || mode == _mode) {
        return;
    }
    _mode = mode;
    _saveSettings();
    emit changed();
}

void MappingController::setOverlapPct(int percent)
{
    const int clamped = std::clamp(percent, 0, 95);
    if (clamped != _overlapPct) {
        _overlapPct = clamped;
        _saveSettings();
        emit changed();
    }
}

void MappingController::setIntervalSec(double seconds)
{
    const double clamped = std::isfinite(seconds) ? std::clamp(seconds, 0.5, 3600.0) : _intervalSec;
    if (clamped != _intervalSec) {
        _intervalSec = clamped;
        _saveSettings();
        emit changed();
    }
}

void MappingController::setCameraPauseSec(double seconds)
{
    const double clamped = std::isfinite(seconds) ? std::clamp(seconds, 0.5, 60.0) : _cameraPauseSec;
    if (clamped != _cameraPauseSec) {
        _cameraPauseSec = clamped;
        _saveSettings();
        emit changed();
    }
}

double MappingController::spacingM() const
{
    if (!std::isfinite(_status.hfovDeg) || !std::isfinite(_status.heightM) || _status.heightM < kMinHeightM) {
        return qQNaN();
    }
    // The short side of the picture lies along the flight direction
    const double lengthM = 2.0 * _status.heightM * std::tan(qDegreesToRadians(_status.hfovDeg / 2.0)) * kPictureAspect;
    return lengthM * (1.0 - (_overlapPct / 100.0));
}

double MappingController::maxSpeedMps() const
{
    return spacingM() / _cameraPauseSec;
}

double MappingController::nextPhotoM() const
{
    if (_state != State::Running || _mode != Mode::Distance || !_lastPhotoPosition.isValid() ||
        !_status.position.isValid()) {
        return qQNaN();
    }
    return std::max(0.0, spacingM() - _lastPhotoPosition.distanceTo(_status.position));
}

bool MappingController::tooFast() const
{
    return _mode == Mode::Distance && _status.speedMps > maxSpeedMps();
}

QString MappingController::cameraName() const
{
    if (_status.payloadCamera || (active() && _usesPayloadCamera)) {
        return tr("Payload camera");
    }
    return _status.drone ? tr("Drone's own camera (payload camera not connected)") : tr("No camera");
}

QString MappingController::message() const
{
    if (_state == State::Aiming) {
        return tr("Pointing the camera down…");
    }
    if (_state == State::Paused) {
        return _reason;
    }
    if (_state != State::Running) {
        return {};
    }
    if (tooFast()) {
        return tr("Too fast: photos will be missed. Slow down.");
    }
    if (_mode == Mode::Survey && _photoCount + _missedCount == 0) {
        return _flyingWithoutPoint.isValid() && _flyingWithoutPoint.elapsed() > kNoPointHintMs
                   ? tr("The drone reports no photo points. Check its camera trigger, or map by distance.")
                   : tr("Waiting for the first photo point of the mission");
    }
    return {};
}

void MappingController::refresh()
{
    if (!active()) {
        _status = _readStatus();
        emit changed();
    }
}

QString MappingController::start()
{
    if (active()) {
        return {};
    }
    _status = _readStatus();
    if (!_status.cameraAllowed) {
        return tr("The other station has the camera");
    }
    if (!_status.payloadCamera && !_status.drone) {
        return tr("No camera connected");
    }
    _usesPayloadCamera = _status.payloadCamera;
    if (const QString reason = _pauseReason(); !reason.isEmpty() && !_cameraMoved) {
        return reason;
    }

    ImageAcquisitionManager* const images = ImageAcquisitionManager::instance();
    images->stopAutoTrigger();
    images->setMappingActive(true);
    // A folder of its own, so the photos on the camera can be matched to the list by their order
    const QString stamp = QDateTime::currentDateTimeUtc().toString(QStringLiteral("yyyyMMdd_HHmmss"));
    (void) images->createMission(QStringLiteral("Mapping_%1").arg(stamp));
    _listPath = images->activeMissionPath().isEmpty()
                    ? QString()
                    : QDir(images->activeMissionPath()).absoluteFilePath(QStringLiteral("camera_photos.csv"));

    _photoCount = 0;
    _missedCount = 0;
    _photoNumber = 0;
    _unconfirmed.reset();
    _lastPhotoPosition = {};
    _sincePhoto.invalidate();
    _flyingWithoutPoint.invalidate();
    _timer.start();
    _startedByMission = false;
    if (_status.gimbal) {
        _aim();
    } else {
        _setState(State::Running);
        emit notice(tr("Mapping started. This camera cannot be pointed from here: make sure it looks straight down."),
                    true);
    }
    return {};
}

void MappingController::stop()
{
    if (active()) {
        _doneThisFlight = true;
        _finish();
    }
}

void MappingController::_finish()
{
    if (!active()) {
        return;
    }
    if (!_withMission) {
        _timer.stop();
    }
    _startedByMission = false;
    if (_mode == Mode::Survey) {
        _stopDroneTrigger();
    }
    _writeRow(QStringLiteral("not confirmed"));
    ImageAcquisitionManager::instance()->setMappingActive(false);
    _setState(State::Idle);
    emit notice(tr("Mapping stopped: %1 photos, %2 missed").arg(_photoCount).arg(_missedCount), false);
}

void MappingController::aimDown()
{
    if (active() && _status.cameraAllowed) {
        _aim();
    }
}

void MappingController::_aim()
{
    _pointDown();
    _sinceAim.start();
    _setState(State::Aiming);
}

void MappingController::takePhoto()
{
    _status = _readStatus();
    if (!_status.cameraAllowed) {
        CrewStation::instance()->notifyCameraBlocked();
        return;
    }
    if (!_status.payloadCamera && !_status.drone) {
        emit notice(tr("No camera connected"), true);
        return;
    }
    if (active()) {
        if (_sincePhoto.isValid() && _sincePhoto.elapsed() < _cameraPauseSec * 1000.0) {
            emit notice(tr("The camera is still busy with the last photo"), true);
            return;
        }
        _capture(_status.position);
    } else {
        (void) _takePhoto(_status.position, true);
        emit notice(tr("Photo taken"), false);
    }
}

bool MappingController::_cameraReady() const
{
    return !_sincePhoto.isValid() || _sincePhoto.elapsed() >= _cameraPauseSec * 1000.0;
}

void MappingController::_setState(State state, const QString& reason)
{
    if (state == State::Paused && (_state != state || _reason != reason)) {
        emit notice(tr("Mapping paused: %1").arg(reason), true);
    } else if (state == State::Running && _state != state) {
        // Start again with a photo here, however far the drone went meanwhile
        _lastPhotoPosition = {};
        if (_state == State::Paused) {
            emit notice(tr("Mapping continues"), false);
        }
    }
    _state = state;
    _reason = reason;
    emit changed();
}

QString MappingController::_pauseReason()
{
    _cameraMoved = false;
    if (_usesPayloadCamera && !_status.payloadCamera) {
        return tr("Camera not connected");
    }
    if (_mode != Mode::Time) {
        if (!_status.drone || _status.droneLinkLost) {
            return tr("No connection to the drone");
        }
        if (!_status.position.isValid()) {
            return tr("No GPS position");
        }
    }
    if (_startedByMission && !_status.missionFlying) {
        return tr("The mission is not being flown");
    }
    if (_mode == Mode::Distance) {
        if (!std::isfinite(_status.hfovDeg)) {
            return tr("The camera does not report its field of view. Use time instead.");
        }
        if (!std::isfinite(spacingM())) {
            return tr("Too low to work out the spacing");
        }
    }
    if (_status.gimbal) {
        if (!std::isfinite(_status.tiltDeg)) {
            _cameraMoved = true;
            return tr("The camera angle is not known");
        }
        if (std::abs(_status.tiltDeg - kDownDeg) > kMovedDeg) {
            _cameraMoved = true;
            return tr("The camera is not pointing down");
        }
    }
    return {};
}

void MappingController::_tick()
{
    _status = _readStatus();
    if (_withMission) {
        _followMission();
    }
    if (!active()) {
        emit changed();
        return;
    }
    if (!_status.cameraAllowed) {
        stop();
        return;
    }
    const QString reason = _pauseReason();
    if (_state == State::Aiming) {
        const bool aimed = !_status.gimbal || std::abs(_status.tiltDeg - kDownDeg) <= kAimedDeg;
        if (!reason.isEmpty() && !_cameraMoved) {
            _setState(State::Paused, reason);
        } else if (aimed) {
            _setState(State::Running);
        } else if (_sinceAim.elapsed() > kAimTimeoutMs) {
            _setState(State::Paused, tr("The camera did not reach straight down"));
        }
    } else if (!reason.isEmpty()) {
        if (_state != State::Paused || (_reason != reason && !_cameraMoved)) {
            _setState(State::Paused, reason);
        }
    } else if (_state == State::Paused) {
        _setState(State::Running);
    }

    if (_state == State::Running) {
        if (_mode == Mode::Distance) {
            _followDistance();
        } else if (_mode == Mode::Time) {
            if (!_sincePhoto.isValid() || _sincePhoto.elapsed() >= std::max(_intervalSec, _cameraPauseSec) * 1000.0) {
                _capture(_status.position);
            }
        } else if (_status.speedMps < kFlyingMps) {
            _flyingWithoutPoint.invalidate();
        } else if (!_flyingWithoutPoint.isValid()) {
            _flyingWithoutPoint.start();
        }
    }
    emit changed();
}

void MappingController::_followDistance()
{
    if (!_cameraReady()) {
        return;
    }
    if (_lastPhotoPosition.isValid()) {
        const double spacings = _lastPhotoPosition.distanceTo(_status.position) / spacingM();
        if (spacings < 1.0) {
            return;
        }
        // Points passed while the camera was busy
        _missedCount += std::max(0, qRound(spacings) - 1);
    }
    _capture(_status.position);
}

void MappingController::_onDronePhotoPoint(const QModelIndex& parent, int first, int last)
{
    Q_UNUSED(parent);
    if (_mode != Mode::Survey || !active() || !_vehicle) {
        return;
    }
    for (int i = first; i <= last; ++i) {
        const auto* const point = _vehicle->cameraTriggerPoints()->value<QGCQGeoCoordinate*>(i);
        _photoPoint(point ? point->coordinate() : _status.position);
    }
}

void MappingController::_photoPoint(const QGeoCoordinate& position)
{
    if (_state == State::Running && _cameraReady()) {
        _capture(position);
    } else {
        ++_missedCount;
        emit changed();
    }
}

void MappingController::_capture(const QGeoCoordinate& position)
{
    _writeRow(QStringLiteral("not confirmed"));
    _sincePhoto.start();
    _lastPhotoPosition = position;
    ++_photoCount;
    PhotoRow row{.number = ++_photoNumber,
                 .utcMs = CompanyCsvLogger::instance()->snapshotTimeMs(),
                 .position = position,
                 .heightM = _status.heightM,
                 .tiltDeg = _status.tiltDeg,
                 .pcFile = {}};
    // In a survey the drone has already recorded the point; asking it again would make it report yet another one
    row.pcFile = _takePhoto(position, _mode != Mode::Survey);
    _unconfirmed = row;
    if (!_usesPayloadCamera) {
        _writeRow(QStringLiteral("left to the drone"));
    }
    emit changed();
}

void MappingController::_onPhotoResult(bool taken)
{
    if (!_unconfirmed) {
        return;
    }
    if (!taken) {
        --_photoCount;
        ++_missedCount;
    }
    _writeRow(taken ? QStringLiteral("taken") : QStringLiteral("NOT TAKEN"));
    emit changed();
}

void MappingController::_writeRow(const QString& result)
{
    if (!_unconfirmed) {
        return;
    }
    const PhotoRow row = *_unconfirmed;
    _unconfirmed.reset();
    if (_listPath.isEmpty()) {
        return;
    }
    QFile file(_listPath);
    const bool exists = file.exists();
    if (!file.open(QIODevice::WriteOnly | QIODevice::Append | QIODevice::Text)) {
        qCWarning(MappingLog) << "Cannot write" << _listPath << file.errorString();
        return;
    }
    const auto number = [](double value, int decimals) {
        return std::isfinite(value) ? QString::number(value, 'f', decimals) : QStringLiteral("N/A");
    };
    const bool located = row.position.isValid();
    QTextStream out(&file);
    if (!exists) {
        out << "Number,TimestampUTC,Latitude_deg,Longitude_deg,Altitude_m,Height_m,Tilt_deg,Result,PcCopy\n";
    }
    out << row.number << ','
        << QDateTime::fromMSecsSinceEpoch(row.utcMs, QTimeZone::UTC).toString(QStringLiteral("yyyy-MM-ddTHH:mm:ss.zzzZ"))
        << ',' << number(located ? row.position.latitude() : qQNaN(), 7) << ','
        << number(located ? row.position.longitude() : qQNaN(), 7) << ','
        << number(located ? row.position.altitude() : qQNaN(), 1) << ',' << number(row.heightM, 1) << ','
        << number(row.tiltDeg, 1) << ',' << result << ',' << (row.pcFile.isEmpty() ? QStringLiteral("none") : row.pcFile)
        << '\n';
}
