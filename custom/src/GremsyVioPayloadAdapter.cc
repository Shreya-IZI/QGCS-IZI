#include "GremsyVioPayloadAdapter.h"

#include <QtCore/QDateTime>
#include <QtCore/QSettings>
#include <QtCore/QtMath>
#include <QtCore/QUrl>
#include <QtNetwork/QHostAddress>
#include <QtPositioning/QGeoCoordinate>

#include <algorithm>
#include <cmath>
#include <limits>

#include "CompanyCsvLogger.h"
#include "CompanyNetworkSettings.h"
#include "Fact.h"
#include "GremsyVioLink.h"
#include "MAVLinkProtocol.h"
#include "MultiVehicleManager.h"
#include "SettingsManager.h"
#include "Vehicle.h"
#include "VehicleLinkManager.h"
#include "VideoSettings.h"

namespace {

constexpr const char *VioSettingsGroup = "Company_GremsyVio";
constexpr const char *KeyEnabled = "enabled";
// Optional camera-IP override; when empty the camera IP follows the host of the RTSP URL the operator entered
constexpr const char *KeyHostOverride = "hostOverride";
constexpr const char *KeyVideoUrlMigrated = "videoUrlMigrated";
constexpr const char *KeyPort = "port";
constexpr const char *KeyLocalPort = "localPort";
constexpr const char *KeyView = "view";
constexpr const char *KeyPalette = "palette";
constexpr const char *KeyRecordSource = "recordSource";

// Fallback only, used when neither an override nor an RTSP URL host is available
constexpr const char *DefaultHost = "192.168.168.119";

// Video URLs written automatically by older builds; replaced once so the operator's own URL is used
constexpr const char *LegacyAutoVideoUrls[] = {
    "rtsp://192.168.144.108:554/stream=0",
    "rtsp://192.168.144.108:555/stream=2",
    "rtsp://192.168.144.240:8554/payload",
};

// Gremsy VIO camera parameters (Gremsy PayloadSdk v3, libs/payload-define/vio_sdk.h)
constexpr const char *ParamViewSource = "C_SOURCE";
constexpr const char *ParamIrPalette = "C_T_PALETTE";
constexpr const char *ParamRecordSource = "C_V_REC";

// Payload parameter index streamed by the VIO management component (PayloadSdk payloadParams[])
constexpr int PayloadParamLrfRange = 2;

constexpr int LrfStaleMs = 2000;

// The VIO gimbal ignores GIMBAL_DEVICE_SET_ATTITUDE and the DO_MOUNT_CONTROL angle mode. It only moves on
// DO_MOUNT_CONTROL with Gremsy's speed input mode in param7, measured at about 0.22 deg/s per unit.
constexpr float GremsyInputModeSpeed = 2.0f;
constexpr float GremsySpeedDegPerUnit = 0.22f;
constexpr float GremsySpeedMaxUnits = 100.0f;

constexpr int GimbalControlIntervalMs = 100;
constexpr int GimbalStopRepeats = 3;
// Angle targets are reached in a closed loop on MOUNT_ORIENTATION feedback
constexpr float GimbalLoopGain = 4.0f;
constexpr float GimbalTargetToleranceDeg = 1.0f;
constexpr float GimbalDeadbandDeg = 0.5f;
constexpr qint64 GimbalTargetTimeoutMs = 20000;

} // namespace

GremsyVioPayloadAdapter::GremsyVioPayloadAdapter(QObject *parent)
    : CompanyPayloadInterface(parent)
    , _link(new GremsyVioLink(this))
{
    _clock.start();

    QSettings settings;
    settings.beginGroup(QString::fromLatin1(VioSettingsGroup));
    const QString storedOverride = settings.value(QString::fromLatin1(KeyHostOverride)).toString().trimmed();
    // Older builds saved whatever was typed, e.g. a full RTSP URL, which can never be used as a socket address
    _hostOverride = _ipFromInput(storedOverride);
    _host = _hostOverride.isEmpty() ? QString::fromLatin1(DefaultHost) : _hostOverride;
    _port = settings.value(QString::fromLatin1(KeyPort), 14566).toInt();
    _localPort = settings.value(QString::fromLatin1(KeyLocalPort), 14565).toInt();
    _cameraView = settings.value(QString::fromLatin1(KeyView), QStringLiteral("EO")).toString();
    _thermalPalette = settings.value(QString::fromLatin1(KeyPalette), QStringLiteral("WHITE_HOT")).toString();
    _cameraRecordSource = settings.value(QString::fromLatin1(KeyRecordSource), QStringLiteral("BOTH")).toString();
    settings.endGroup();

    if (_viewToSource(_cameraView) < 0) {
        _cameraView = QStringLiteral("EO");
    }
    if (_paletteToId(_thermalPalette) < 0) {
        _thermalPalette = QStringLiteral("WHITE_HOT");
    }
    if (_recordSourceToId(_cameraRecordSource) < 0) {
        _cameraRecordSource = QStringLiteral("BOTH");
    }
    if (_hostOverride != storedOverride) {
        qCDebug(CompanyPayloadLog) << "Replaced stored camera IP override" << storedOverride << "with" << _hostOverride;
        _saveSettings();
    }

    (void) connect(_link, &GremsyVioLink::connectedChanged, this, &GremsyVioPayloadAdapter::_onConnectedChanged);
    (void) connect(_link, &GremsyVioLink::messageReceived, this, &GremsyVioPayloadAdapter::_onMessageReceived);
    (void) connect(_link, &GremsyVioLink::paramResult, this, &GremsyVioPayloadAdapter::_onParamResult);
    (void) connect(_link, &GremsyVioLink::commandResult, this, &GremsyVioPayloadAdapter::_onCommandResult);

    _gimbalControlTimer.setInterval(GimbalControlIntervalMs);
    (void) connect(&_gimbalControlTimer, &QTimer::timeout, this, &GremsyVioPayloadAdapter::_onGimbalControlTimer);

    _statusTimer.setInterval(1000);
    (void) connect(&_statusTimer, &QTimer::timeout, this, &GremsyVioPayloadAdapter::_onStatusTimer);

    qCDebug(CompanyPayloadLog) << "GremsyVioPayloadAdapter created. host:" << _host << "port:" << _port;
}

GremsyVioPayloadAdapter::~GremsyVioPayloadAdapter()
{
    _statusTimer.stop();
    _gimbalControlTimer.stop();
}

void GremsyVioPayloadAdapter::start()
{
    if (_started) {
        return;
    }
    _started = true;
    _migrateVideoUrlOnce();

    VideoSettings *videoSettings = _videoSettings();
    if (videoSettings) {
        (void) connect(videoSettings->rtspUrl(), &Fact::rawValueChanged, this, &GremsyVioPayloadAdapter::_refreshHost);
    }
    _host = _effectiveHost();
    emit linkSettingsChanged();

    MultiVehicleManager *multiVehicleManager = MultiVehicleManager::instance();
    if (multiVehicleManager) {
        (void) connect(multiVehicleManager, &MultiVehicleManager::activeVehicleChanged, this,
                       &GremsyVioPayloadAdapter::_onActiveVehicleChanged);
        _onActiveVehicleChanged(multiVehicleManager->activeVehicle());
    }

    _openLink();
    _statusTimer.start();
}

void GremsyVioPayloadAdapter::_onActiveVehicleChanged(Vehicle *vehicle)
{
    (void) disconnect(_vehicleCommLostConnection);
    if (vehicle && vehicle->vehicleLinkManager()) {
        _vehicleCommLostConnection =
            connect(vehicle->vehicleLinkManager(), &VehicleLinkManager::communicationLostChanged, this,
                    &GremsyVioPayloadAdapter::_onVehicleCommunicationLostChanged);
    }

    const bool vehicleLost = _hadVehicle && !vehicle;
    _hadVehicle = (vehicle != nullptr);
    if (vehicleLost) {
        _resetGimbalOnVehicleLoss();
    }
}

void GremsyVioPayloadAdapter::_onVehicleCommunicationLostChanged(bool communicationLost)
{
    if (communicationLost) {
        _resetGimbalOnVehicleLoss();
    }
}

void GremsyVioPayloadAdapter::_resetGimbalOnVehicleLoss()
{
    if (!cameraConnected()) {
        return;
    }
    qCInfo(CompanyPayloadLog) << "Drone link lost - resetting gimbal";
    resetGimbal();
}

bool GremsyVioPayloadAdapter::enabledInSettings()
{
    QSettings settings;
    settings.beginGroup(QString::fromLatin1(VioSettingsGroup));
    return settings.value(QString::fromLatin1(KeyEnabled), true).toBool();
}

void GremsyVioPayloadAdapter::setEnabledInSettings(bool enabled)
{
    QSettings settings;
    settings.beginGroup(QString::fromLatin1(VioSettingsGroup));
    settings.setValue(QString::fromLatin1(KeyEnabled), enabled);
}

QString GremsyVioPayloadAdapter::videoUrlForHost(const QString &host)
{
    return QStringLiteral("rtsp://%1:8554/payload").arg(host);
}

QString GremsyVioPayloadAdapter::videoUrl() const
{
    VideoSettings *videoSettings = _videoSettings();
    return videoSettings ? videoSettings->rtspUrl()->rawValue().toString() : QString();
}

void GremsyVioPayloadAdapter::setVioHost(const QString &host)
{
    // An empty value clears the override so the camera IP follows the RTSP URL again
    const QString trimmed = host.trimmed();
    const QString ip = _ipFromInput(trimmed);
    if (!trimmed.isEmpty() && ip.isEmpty()) {
        _hostError = tr("Invalid camera IP \"%1\" - enter an address such as 192.168.168.240").arg(trimmed);
        emit linkSettingsChanged();
        return;
    }

    const bool hadError = !_hostError.isEmpty();
    _hostError.clear();
    if (ip == _hostOverride) {
        if (hadError) {
            emit linkSettingsChanged();
        }
        return;
    }
    _hostOverride = ip;
    _saveSettings();
    _refreshHost();
}

void GremsyVioPayloadAdapter::setVioPort(int port)
{
    if ((port < 1) || (port > 65535) || (port == _port)) {
        return;
    }
    _port = port;
    _saveSettings();
    emit linkSettingsChanged();
    if (_started) {
        _openLink();
    }
}

void GremsyVioPayloadAdapter::setVioLocalPort(int port)
{
    if ((port < 0) || (port > 65535) || (port == _localPort)) {
        return;
    }
    _localPort = port;
    _saveSettings();
    emit linkSettingsChanged();
    if (_started) {
        _openLink();
    }
}

QString GremsyVioPayloadAdapter::gimbalStatus() const
{
    if (!cameraConnected()) {
        return QStringLiteral("VIO LINK LOST");
    }
    return _hasAttitude ? QStringLiteral("VIO GIMBAL") : QStringLiteral("VIO CONNECTED");
}

void GremsyVioPayloadAdapter::setPitch(float pitchDeg)
{
    _sendGimbalAngles(pitchDeg, std::numeric_limits<float>::quiet_NaN());
}

void GremsyVioPayloadAdapter::setYaw(float yawDeg)
{
    _sendGimbalAngles(std::numeric_limits<float>::quiet_NaN(), yawDeg);
}

void GremsyVioPayloadAdapter::setRoll(float rollDeg)
{
    // Roll is held level by the gimbal's own stabilisation
    Q_UNUSED(rollDeg);
}

void GremsyVioPayloadAdapter::setPitchYaw(float pitchDeg, float yawDeg)
{
    _sendGimbalAngles(pitchDeg, yawDeg);
}

void GremsyVioPayloadAdapter::center()
{
    _sendGimbalAngles(0.0f, 0.0f);
}

void GremsyVioPayloadAdapter::setGimbalRate(float pitchRateDegS, float yawRateDegS)
{
    if (!cameraConnected()) {
        _setError(tr("Camera not connected - gimbal unavailable"));
        return;
    }

    _hasGimbalTarget = false;
    const float pitchRate = std::isfinite(pitchRateDegS) ? pitchRateDegS : 0.0f;
    const float yawRate = std::isfinite(yawRateDegS) ? yawRateDegS : 0.0f;
    _setGimbalSpeed(pitchRate / GremsySpeedDegPerUnit, yawRate / GremsySpeedDegPerUnit);
}

void GremsyVioPayloadAdapter::resetGimbal()
{
    _sendGimbalAngles(0.0f, 0.0f);
}

void GremsyVioPayloadAdapter::_sendGimbalAngles(float pitchDeg, float yawDeg)
{
    if (!cameraConnected()) {
        _setError(tr("Camera not connected - gimbal unavailable"));
        return;
    }
    _setError(QString());

    _gimbalTargetPitch = std::clamp(std::isfinite(pitchDeg) ? pitchDeg : _pitch, _gimbalPitchMin, _gimbalPitchMax);
    // Targets stay within ±180 of the unwound yaw origin so the gimbal always turns back toward its cable centre
    _gimbalTargetYaw = std::isfinite(yawDeg) ? std::remainder(yawDeg, 360.0f) : _yawRaw;
    _gimbalTargetDeadlineMs = _clock.elapsed() + GimbalTargetTimeoutMs;
    _hasGimbalTarget = true;
    if (!_gimbalControlTimer.isActive()) {
        _gimbalControlTimer.start();
    }
    _onGimbalControlTimer();
}

void GremsyVioPayloadAdapter::_setGimbalSpeed(float pitchUnits, float yawUnits)
{
    _gimbalPitchSpeed = std::clamp(pitchUnits, -GremsySpeedMaxUnits, GremsySpeedMaxUnits);
    _gimbalYawSpeed = std::clamp(yawUnits, -GremsySpeedMaxUnits, GremsySpeedMaxUnits);
    // The stop that follows is repeated a few times; a single lost datagram must not leave the gimbal slewing
    _gimbalStopRepeats = GimbalStopRepeats;

    _link->sendGimbalCommand(MAV_CMD_DO_MOUNT_CONTROL, _gimbalPitchSpeed, 0.0f, _gimbalYawSpeed, 0, 0, 0,
                             GremsyInputModeSpeed);
    if (!_gimbalControlTimer.isActive()) {
        _gimbalControlTimer.start();
    }
}

void GremsyVioPayloadAdapter::_onGimbalControlTimer()
{
    if (!cameraConnected()) {
        _hasGimbalTarget = false;
        _gimbalPitchSpeed = 0.0f;
        _gimbalYawSpeed = 0.0f;
        _gimbalStopRepeats = 0;
        _gimbalControlTimer.stop();
        return;
    }

    if (_hasGimbalTarget) {
        if (!_hasAttitude) {
            if (_clock.elapsed() > _gimbalTargetDeadlineMs) {
                _hasGimbalTarget = false;
                _setError(tr("Gimbal attitude unavailable - cannot move to position"));
            }
            return;
        }
        const float pitchError = _gimbalTargetPitch - _pitch;
        const float yawError = _gimbalTargetYaw - _yawRaw;
        const bool settled = (std::abs(pitchError) < GimbalTargetToleranceDeg) &&
                             (std::abs(yawError) < GimbalTargetToleranceDeg);
        if (settled || (_clock.elapsed() > _gimbalTargetDeadlineMs)) {
            _hasGimbalTarget = false;
            _setGimbalSpeed(0.0f, 0.0f);
            return;
        }
        // Proportional speed toward the target; axes already within half a degree are held still
        const float pitchUnits = (std::abs(pitchError) < GimbalDeadbandDeg) ? 0.0f : GimbalLoopGain * pitchError;
        const float yawUnits = (std::abs(yawError) < GimbalDeadbandDeg) ? 0.0f : GimbalLoopGain * yawError;
        _setGimbalSpeed(pitchUnits, yawUnits);
        return;
    }

    if ((_gimbalPitchSpeed != 0.0f) || (_gimbalYawSpeed != 0.0f)) {
        _link->sendGimbalCommand(MAV_CMD_DO_MOUNT_CONTROL, _gimbalPitchSpeed, 0.0f, _gimbalYawSpeed, 0, 0, 0,
                                 GremsyInputModeSpeed);
        return;
    }
    if (_gimbalStopRepeats > 0) {
        --_gimbalStopRepeats;
        _link->sendGimbalCommand(MAV_CMD_DO_MOUNT_CONTROL, 0.0f, 0.0f, 0.0f, 0, 0, 0, GremsyInputModeSpeed);
        return;
    }
    _gimbalControlTimer.stop();
}

QString GremsyVioPayloadAdapter::activeSensor() const
{
    return ((_cameraView == QStringLiteral("IR")) || (_cameraView == QStringLiteral("PIP_IR"))) ? QStringLiteral("IR")
                                                                                              : QStringLiteral("EO");
}

float GremsyVioPayloadAdapter::zoom() const
{
    const float widest = (activeSensor() == QStringLiteral("IR")) ? _widestHfovIr : _widestHfovEo;
    if ((widest <= 0.1f) || (_hfov <= 0.1f)) {
        return 1.0f;
    }
    return std::max(1.0f, widest / _hfov);
}

void GremsyVioPayloadAdapter::setZoom(float zoomFactor)
{
    // The camera zooms in steps; move one step toward the requested factor
    const float current = zoom();
    if (zoomFactor > current) {
        stepZoom(1);
    } else if (zoomFactor < current) {
        stepZoom(-1);
    }
}

void GremsyVioPayloadAdapter::stepZoom(int direction)
{
    if (direction == 0) {
        return;
    }
    if (!cameraConnected()) {
        _setError(tr("Camera not connected - zoom unavailable"));
        return;
    }
    // Not retried: a lost ACK for an executed step would otherwise zoom twice
    _link->sendCameraCommand(MAV_CMD_SET_CAMERA_ZOOM, ZOOM_TYPE_STEP, (direction > 0) ? 1.0f : -1.0f, 0, 0, 0, 0, 0,
                             false);
    const float cameraId = (activeSensor() == QStringLiteral("IR")) ? 1.0f : 0.0f;
    _link->sendCameraCommand(MAV_CMD_REQUEST_MESSAGE, MAVLINK_MSG_ID_CAMERA_FOV_STATUS, cameraId, 0, 0, 0, 0, 0, false);
}

void GremsyVioPayloadAdapter::setFocus(float focusValue)
{
    Q_UNUSED(focusValue);
}

void GremsyVioPayloadAdapter::triggerSnapshot()
{
    if (!cameraConnected()) {
        _setError(tr("Camera not connected - photo saved on PC only"));
        return;
    }

    // Saved on the VIO SD card; the PC copy is the screen grab taken by CameraView
    _link->sendCameraCommand(MAV_CMD_IMAGE_START_CAPTURE, 0, 0, 1, 0);
    _isCapturingPhoto = true;
    emit photoCaptureChanged();

    CompanyCsvLogger *csv = CompanyCsvLogger::instance();
    if (!csv) {
        return;
    }

    double lat = 0.0;
    double lon = 0.0;
    double amsl = 0.0;
    double rel = 0.0;
    double vPitch = 0.0;
    double vRoll = 0.0;
    double vYaw = 0.0;
    MultiVehicleManager *mvm = MultiVehicleManager::instance();
    Vehicle *vehicle = mvm ? mvm->activeVehicle() : nullptr;
    if (vehicle) {
        const QGeoCoordinate coord = vehicle->coordinate();
        if (coord.isValid()) {
            lat = coord.latitude();
            lon = coord.longitude();
        }
        if (vehicle->altitudeAMSL()) amsl = vehicle->altitudeAMSL()->rawValue().toDouble();
        if (vehicle->altitudeRelative()) rel = vehicle->altitudeRelative()->rawValue().toDouble();
        if (vehicle->pitch()) vPitch = vehicle->pitch()->rawValue().toDouble();
        if (vehicle->roll()) vRoll = vehicle->roll()->rawValue().toDouble();
        if (vehicle->heading()) vYaw = vehicle->heading()->rawValue().toDouble();
    }

    const QString name = QStringLiteral("VIO_SD_IMG_%1").arg(QDateTime::currentDateTimeUtc().toString(QStringLiteral("yyyyMMdd_hhmmss_zzz")));
    const double gPitch = _hasAttitude ? _pitch : std::nan("");
    const double gRoll = _hasAttitude ? _roll : std::nan("");
    const double gYaw = _hasAttitude ? _yaw : std::nan("");
    const double hfov = (_hfov > 0.1f) ? _hfov : std::nan("");
    csv->logSnapshotEvent(name, lat, lon, amsl, rel, vPitch, vRoll, vYaw, gPitch, gRoll, gYaw, hfov);
}

void GremsyVioPayloadAdapter::startRecording()
{
    if (!cameraConnected()) {
        _setError(tr("Camera not connected - recording on PC only"));
        return;
    }
    _link->setCameraParam(QString::fromLatin1(ParamRecordSource), static_cast<uint32_t>(_recordSourceToId(_cameraRecordSource)));
    // param2 = CAMERA_CAPTURE_STATUS rate (Hz) while recording
    _link->sendCameraCommand(MAV_CMD_VIDEO_START_CAPTURE, 0, 1);
}

void GremsyVioPayloadAdapter::stopRecording()
{
    if (!cameraConnected()) {
        _setRecording(false);
        return;
    }
    _link->sendCameraCommand(MAV_CMD_VIDEO_STOP_CAPTURE, 0);
}

void GremsyVioPayloadAdapter::setThermalPalette(const QString &palette)
{
    const int paletteId = _paletteToId(palette);
    if (paletteId < 0) {
        qCWarning(CompanyPayloadLog) << "Unknown IR palette" << palette;
        return;
    }
    if (_thermalPalette != palette) {
        _thermalPalette = palette;
        _saveSettings();
        emit thermalPaletteChanged();
    }
    if (cameraConnected()) {
        _link->setCameraParam(QString::fromLatin1(ParamIrPalette), static_cast<uint32_t>(paletteId));
    }
}

void GremsyVioPayloadAdapter::setCameraView(const QString &view)
{
    const int source = _viewToSource(view);
    if (source < 0) {
        qCWarning(CompanyPayloadLog) << "Unknown camera view" << view;
        return;
    }
    if (_cameraView != view) {
        CompanyPayloadInterface::setCameraView(view);
        _saveSettings();
        emit activeSensorChanged();
        emit zoomChanged();
    }
    if (cameraConnected()) {
        _link->setCameraParam(QString::fromLatin1(ParamViewSource), static_cast<uint32_t>(source));
    }
}

bool GremsyVioPayloadAdapter::cameraConnected() const
{
    return _link && _link->connected();
}

void GremsyVioPayloadAdapter::setCameraRecordSource(const QString &source)
{
    if (_recordSourceToId(source) < 0) {
        qCWarning(CompanyPayloadLog) << "Unknown record source" << source;
        return;
    }
    if (_cameraRecordSource != source) {
        CompanyPayloadInterface::setCameraRecordSource(source);
        _saveSettings();
    }
}

bool GremsyVioPayloadAdapter::lrfValid() const
{
    return (_lrfUpdatedMs >= 0) && ((_clock.elapsed() - _lrfUpdatedMs) < LrfStaleMs) && (_lrfDistance > 0.01f);
}

void GremsyVioPayloadAdapter::_onConnectedChanged(bool connected)
{
    qCDebug(CompanyPayloadLog) << "VIO link" << (connected ? "connected" : "lost");
    if (connected) {
        _setError(QString());
        // The gimbal keeps slewing on its last speed command; halt any slew left running while the link was down
        _hasGimbalTarget = false;
        _setGimbalSpeed(0.0f, 0.0f);
        _applyCameraState();
    } else {
        _hasAttitude = false;
        _hasMountOrientation = false;
        _onGimbalControlTimer();
        emit statusChanged();
    }
    emit cameraConnectedChanged();
    emit thermalStatusChanged();
    emit streamStatusChanged();
}

void GremsyVioPayloadAdapter::_applyCameraState()
{
    // Re-apply the operator's selection: the camera may have rebooted or been changed from another tool
    _link->setCameraParam(QString::fromLatin1(ParamViewSource), static_cast<uint32_t>(_viewToSource(_cameraView)));
    _link->setCameraParam(QString::fromLatin1(ParamIrPalette), static_cast<uint32_t>(_paletteToId(_thermalPalette)));

    // Ask the payload to stream LRF range at 10 Hz (PayloadSdk setParamRate: interval in microseconds)
    _link->sendPayloadCommand(MAV_CMD_SET_MESSAGE_INTERVAL, PayloadParamLrfRange, 100 * 1000, 0, 0, 0, 0, 1, false);
    _link->sendCameraCommand(MAV_CMD_REQUEST_MESSAGE, MAVLINK_MSG_ID_CAMERA_CAPTURE_STATUS, 0, 0, 0, 0, 0, 0, false);
    // Mechanical pitch limits for clamping angle targets
    _link->sendGimbalCommand(MAV_CMD_REQUEST_MESSAGE, MAVLINK_MSG_ID_GIMBAL_DEVICE_INFORMATION);
}

void GremsyVioPayloadAdapter::_onStatusTimer()
{
    if (_lrfUpdatedMs >= 0) {
        // Lets bindings re-evaluate lrfValid() once readings go stale
        emit lrfDistanceChanged();
    }
    if (!cameraConnected()) {
        return;
    }

    const float cameraId = (activeSensor() == QStringLiteral("IR")) ? 1.0f : 0.0f;
    _link->sendCameraCommand(MAV_CMD_REQUEST_MESSAGE, MAVLINK_MSG_ID_CAMERA_FOV_STATUS, cameraId, 0, 0, 0, 0, 0, false);
    if (_isRecording) {
        _link->sendCameraCommand(MAV_CMD_REQUEST_MESSAGE, MAVLINK_MSG_ID_CAMERA_CAPTURE_STATUS, 0, 0, 0, 0, 0, 0, false);
    }
}

void GremsyVioPayloadAdapter::_onMessageReceived(const mavlink_message_t &message)
{
    switch (message.msgid) {
    case MAVLINK_MSG_ID_MOUNT_ORIENTATION: {
        mavlink_mount_orientation_t orientation{};
        mavlink_msg_mount_orientation_decode(&message, &orientation);
        _hasMountOrientation = true;
        _handleGimbalAttitude(orientation.pitch, orientation.roll, orientation.yaw);
        break;
    }
    case MAVLINK_MSG_ID_GIMBAL_DEVICE_INFORMATION: {
        mavlink_gimbal_device_information_t info{};
        mavlink_msg_gimbal_device_information_decode(&message, &info);
        if (std::isfinite(info.pitch_min) && std::isfinite(info.pitch_max) && (info.pitch_min < info.pitch_max)) {
            _gimbalPitchMin = qRadiansToDegrees(info.pitch_min);
            _gimbalPitchMax = qRadiansToDegrees(info.pitch_max);
            qCDebug(CompanyPayloadLog) << "Gimbal pitch limits" << _gimbalPitchMin << _gimbalPitchMax;
        }
        break;
    }
    case MAVLINK_MSG_ID_GIMBAL_DEVICE_ATTITUDE_STATUS: {
        if (_hasMountOrientation) {
            break;
        }
        mavlink_gimbal_device_attitude_status_t status{};
        mavlink_msg_gimbal_device_attitude_status_decode(&message, &status);
        const float w = status.q[0];
        const float x = status.q[1];
        const float y = status.q[2];
        const float z = status.q[3];
        const float rollRad = std::atan2(2.0f * (w * x + y * z), 1.0f - 2.0f * (x * x + y * y));
        const float pitchRad = std::asin(std::clamp(2.0f * (w * y - z * x), -1.0f, 1.0f));
        const float yawRad = std::atan2(2.0f * (w * z + x * y), 1.0f - 2.0f * (y * y + z * z));
        _handleGimbalAttitude(qRadiansToDegrees(pitchRad), qRadiansToDegrees(rollRad), qRadiansToDegrees(yawRad));
        break;
    }
    case MAVLINK_MSG_ID_DISTANCE_SENSOR: {
        mavlink_distance_sensor_t distance{};
        mavlink_msg_distance_sensor_decode(&message, &distance);
        _handleLrfMeters(static_cast<float>(distance.current_distance) / 100.0f);
        break;
    }
    case MAVLINK_MSG_ID_PARAM_VALUE: {
        if (message.compid != GremsyVioLink::PayloadComponentId) {
            break;
        }
        mavlink_param_value_t value{};
        mavlink_msg_param_value_decode(&message, &value);
        if (value.param_index == PayloadParamLrfRange) {
            _handleLrfMeters(value.param_value);
        }
        break;
    }
    case MAVLINK_MSG_ID_DEBUG: {
        if (message.compid != GremsyVioLink::PayloadComponentId) {
            break;
        }
        mavlink_debug_t value{};
        mavlink_msg_debug_decode(&message, &value);
        if (value.ind == PayloadParamLrfRange) {
            _handleLrfMeters(value.value);
        }
        break;
    }
    case MAVLINK_MSG_ID_CAMERA_FOV_STATUS: {
        mavlink_camera_fov_status_t fovStatus{};
        mavlink_msg_camera_fov_status_decode(&message, &fovStatus);
        if (!std::isfinite(fovStatus.hfov) || (fovStatus.hfov <= 0.1f)) {
            break;
        }
        float &widest = (activeSensor() == QStringLiteral("IR")) ? _widestHfovIr : _widestHfovEo;
        const float previousZoom = zoom();
        widest = std::max(widest, fovStatus.hfov);
        if (std::abs(fovStatus.hfov - _hfov) > 0.01f) {
            _hfov = fovStatus.hfov;
            emit fovChanged();
        }
        if (std::abs(zoom() - previousZoom) > 0.01f) {
            emit zoomChanged();
        }
        break;
    }
    case MAVLINK_MSG_ID_CAMERA_CAPTURE_STATUS: {
        mavlink_camera_capture_status_t capture{};
        mavlink_msg_camera_capture_status_decode(&message, &capture);
        _setRecording(capture.video_status == 1);
        break;
    }
    default:
        break;
    }
}

void GremsyVioPayloadAdapter::_onParamResult(const QString &paramId, bool accepted)
{
    if (!accepted) {
        _setError(tr("Camera did not accept %1").arg(paramId));
    }
}

void GremsyVioPayloadAdapter::_onCommandResult(uint16_t command, bool accepted)
{
    switch (command) {
    case MAV_CMD_VIDEO_START_CAPTURE:
        if (accepted) {
            _setRecording(true);
        } else {
            _setError(tr("Camera did not start recording - PC recording continues"));
        }
        break;
    case MAV_CMD_VIDEO_STOP_CAPTURE:
        if (accepted) {
            _setRecording(false);
        } else {
            _setError(tr("Camera did not stop recording"));
        }
        break;
    case MAV_CMD_IMAGE_START_CAPTURE:
        _isCapturingPhoto = false;
        emit photoCaptureChanged();
        if (!accepted) {
            _setError(tr("Camera did not take the photo - PC copy saved"));
        }
        break;
    default:
        break;
    }
}

void GremsyVioPayloadAdapter::_openLink()
{
    _link->open(_host, static_cast<quint16>(_port), static_cast<quint16>(_localPort));
}

VideoSettings *GremsyVioPayloadAdapter::_videoSettings()
{
    SettingsManager *settingsManager = SettingsManager::instance();
    return settingsManager ? settingsManager->videoSettings() : nullptr;
}

QString GremsyVioPayloadAdapter::_effectiveHost() const
{
    if (!_hostOverride.isEmpty()) {
        return _hostOverride;
    }
    const QString urlHost = QUrl(videoUrl().trimmed()).host();
    return urlHost.isEmpty() ? QString::fromLatin1(DefaultHost) : urlHost;
}

QString GremsyVioPayloadAdapter::_ipFromInput(const QString &input)
{
    // Accepts a bare IPv4 address, "ip:port" or a URL such as rtsp://ip:8554/payload; returns "" otherwise
    QString candidate = input.trimmed();
    if (candidate.contains(QStringLiteral("://"))) {
        candidate = QUrl(candidate).host();
    } else if (candidate.count(QLatin1Char(':')) == 1) {
        candidate = candidate.section(QLatin1Char(':'), 0, 0);
    }

    const QHostAddress address(candidate);
    return (address.protocol() == QAbstractSocket::IPv4Protocol) ? address.toString() : QString();
}

void GremsyVioPayloadAdapter::_refreshHost()
{
    const QString host = _effectiveHost();
    const bool hostChanged = (host != _host);
    _host = host;
    emit linkSettingsChanged();
    if (_started && hostChanged) {
        _openLink();
    }
}

void GremsyVioPayloadAdapter::_migrateVideoUrlOnce()
{
    QSettings settings;
    settings.beginGroup(QString::fromLatin1(VioSettingsGroup));
    if (settings.value(QString::fromLatin1(KeyVideoUrlMigrated), false).toBool()) {
        return;
    }
    settings.setValue(QString::fromLatin1(KeyVideoUrlMigrated), true);

    VideoSettings *videoSettings = _videoSettings();
    if (!videoSettings) {
        return;
    }

    const auto isLegacy = [](const QString &url) {
        for (const char *legacy : LegacyAutoVideoUrls) {
            if (url == QLatin1String(legacy)) {
                return true;
            }
        }
        return false;
    };

    const QString current = videoSettings->rtspUrl()->rawValue().toString().trimmed();
    if (!current.isEmpty() && !isLegacy(current)) {
        return;
    }

    // Prefer the EO URL the operator already configured for this camera
    QString replacement;
    CompanyNetworkSettings *network = CompanyNetworkSettings::instance();
    if (network) {
        const QString eoUrl = network->eoVideoUrl().trimmed();
        if (!eoUrl.isEmpty() && !isLegacy(eoUrl)) {
            replacement = eoUrl;
        }
    }
    if (replacement.isEmpty()) {
        replacement = videoUrlForHost(QString::fromLatin1(DefaultHost));
    }

    qCDebug(CompanyPayloadLog) << "Replacing auto-generated video URL" << current << "with" << replacement;
    videoSettings->rtspUrl()->setRawValue(replacement);
}

void GremsyVioPayloadAdapter::_saveSettings() const
{
    QSettings settings;
    settings.beginGroup(QString::fromLatin1(VioSettingsGroup));
    settings.setValue(QString::fromLatin1(KeyHostOverride), _hostOverride);
    settings.setValue(QString::fromLatin1(KeyPort), _port);
    settings.setValue(QString::fromLatin1(KeyLocalPort), _localPort);
    settings.setValue(QString::fromLatin1(KeyView), _cameraView);
    settings.setValue(QString::fromLatin1(KeyPalette), _thermalPalette);
    settings.setValue(QString::fromLatin1(KeyRecordSource), _cameraRecordSource);
}

void GremsyVioPayloadAdapter::_setError(const QString &error)
{
    if (_lastError != error) {
        _lastError = error;
        if (!error.isEmpty()) {
            qCWarning(CompanyPayloadLog) << error;
        }
        emit lastErrorChanged();
    }
}

void GremsyVioPayloadAdapter::_setRecording(bool recording)
{
    if (_isRecording == recording) {
        return;
    }
    _isRecording = recording;
    emit recordingChanged();

    CompanyCsvLogger *csv = CompanyCsvLogger::instance();
    if (recording) {
        _recordStartMs = QDateTime::currentMSecsSinceEpoch();
        _recordName = QStringLiteral("VIO_SD_REC_%1").arg(QDateTime::currentDateTimeUtc().toString(QStringLiteral("yyyyMMdd_hhmmss")));
        if (csv) {
            csv->logRecordStartEvent(_recordName);
        }
    } else if (csv && !_recordName.isEmpty()) {
        const int durationSec = static_cast<int>((QDateTime::currentMSecsSinceEpoch() - _recordStartMs) / 1000);
        csv->logRecordStopEvent(_recordName, durationSec);
        _recordName.clear();
    }
}

void GremsyVioPayloadAdapter::_handleGimbalAttitude(float pitchDeg, float rollDeg, float yawDeg)
{
    if (!std::isfinite(pitchDeg) || !std::isfinite(rollDeg) || !std::isfinite(yawDeg)) {
        return;
    }
    _pitch = pitchDeg;
    _roll = rollDeg;
    _yawRaw = yawDeg;
    _yaw = std::remainder(yawDeg, 360.0f);
    if (!_hasAttitude) {
        _hasAttitude = true;
        emit statusChanged();
    }
    emit attitudeChanged();
    _forwardGimbalAttitudeToVehicle(pitchDeg, rollDeg, yawDeg);
}

void GremsyVioPayloadAdapter::_forwardGimbalAttitudeToVehicle(float pitchDeg, float rollDeg, float yawDeg)
{
    const qint64 nowMs = _clock.elapsed();
    if ((_lastGimbalForwardMs >= 0) && ((nowMs - _lastGimbalForwardMs) < 100)) {
        return; // Rate-limit forwarding to 10 Hz
    }

    MultiVehicleManager *mvm = MultiVehicleManager::instance();
    Vehicle *vehicle = mvm ? mvm->activeVehicle() : nullptr;
    if (!vehicle || !vehicle->vehicleLinkManager()) {
        return;
    }

    SharedLinkInterfacePtr sharedLink = vehicle->vehicleLinkManager()->primaryLink().lock();
    if (!sharedLink) {
        return;
    }

    _lastGimbalForwardMs = nowMs;

    const float rollRad = qDegreesToRadians(rollDeg);
    const float pitchRad = qDegreesToRadians(pitchDeg);
    const float yawRad = qDegreesToRadians(yawDeg);
    const float cr = std::cos(rollRad * 0.5f);
    const float sr = std::sin(rollRad * 0.5f);
    const float cp = std::cos(pitchRad * 0.5f);
    const float sp = std::sin(pitchRad * 0.5f);
    const float cy = std::cos(yawRad * 0.5f);
    const float sy = std::sin(yawRad * 0.5f);
    const float q[4] = {
        cr * cp * cy + sr * sp * sy,
        sr * cp * cy - cr * sp * sy,
        cr * sp * cy + sr * cp * sy,
        cr * cp * sy - sr * sp * cy,
    };

    mavlink_message_t msg{};
    mavlink_msg_gimbal_device_attitude_status_pack_chan(
        MAVLinkProtocol::instance()->getSystemId(),
        MAV_COMP_ID_GIMBAL,
        sharedLink->mavlinkChannel(),
        &msg,
        static_cast<uint8_t>(vehicle->id()),
        MAV_COMP_ID_AUTOPILOT1,
        static_cast<uint32_t>(nowMs),
        0,
        q,
        0.0f, 0.0f, 0.0f,
        0,
        0.0f, 0.0f,
        0);

    vehicle->sendMessageOnLinkThreadSafe(sharedLink.get(), msg);
}

void GremsyVioPayloadAdapter::_handleLrfMeters(float meters)
{
    if (!std::isfinite(meters) || (meters < 0.0f)) {
        return;
    }
    _lrfDistance = meters;
    _lrfUpdatedMs = _clock.elapsed();
    emit lrfDistanceChanged();
}

int GremsyVioPayloadAdapter::_viewToSource(const QString &view)
{
    // C_SOURCE: 0 EO/IR (EO main + IR inset), 1 EO, 2 IR, 3 IR/EO (IR main + EO inset), 6 side-by-side
    if (view == QStringLiteral("EO")) return 1;
    if (view == QStringLiteral("IR")) return 2;
    if (view == QStringLiteral("DUAL")) return 6;
    if (view == QStringLiteral("PIP")) return 0;
    if (view == QStringLiteral("PIP_IR")) return 3;
    return -1;
}

int GremsyVioPayloadAdapter::_paletteToId(const QString &palette)
{
    // C_T_PALETTE values for the G1 (the F1 uses different names for the same indices)
    if (palette == QStringLiteral("WHITE_HOT")) return 0;
    if (palette == QStringLiteral("BLACK_HOT")) return 9;
    if (palette == QStringLiteral("THERMAL")) return 2; // IronRed (placeholder until the colour palette is confirmed)
    return -1;
}

int GremsyVioPayloadAdapter::_recordSourceToId(const QString &source)
{
    // C_V_REC: 0 both, 1 EO, 2 IR, 5 with OSD
    if (source == QStringLiteral("BOTH")) return 0;
    if (source == QStringLiteral("EO")) return 1;
    if (source == QStringLiteral("IR")) return 2;
    if (source == QStringLiteral("OSD")) return 5;
    return -1;
}
