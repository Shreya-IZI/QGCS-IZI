#include "GremsyVioPayloadAdapter.h"

#include <QtCore/QCoreApplication>
#include <QtCore/QDateTime>
#include <QtCore/QSettings>
#include <QtCore/QtMath>
#include <QtCore/QUrl>
#include <QtNetwork/QHostAddress>
#include <QtPositioning/QGeoCoordinate>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <iterator>
#include <limits>

#include "CompanyCsvLogger.h"
#include "CrewStation.h"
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
constexpr const char* ParamThermalZoom = "C_T_ZOOM";  ///< 0 is 1x, 7 is 8x
constexpr int ThermalZoomMax = 8;
constexpr const char* ParamTrackMode = "TRACK_MODE";
constexpr const char* ParamLaserMode = "LRF_MODE";
/// Measurements per second of each LRF_MODE; the last one is off
constexpr int LaserRatesHz[] = {1, 4, 10, 0};
constexpr int LaserOffRepeats = 3;

// Payload parameter index streamed by the VIO management component (PayloadSdk payloadParams[])
constexpr int PayloadParamLrfRange = 2;
constexpr int PayloadParamTrackStatus = 7;

// Gremsy gSDK: bits of SYS_STATUS.errors_count1 (state) and errors_count2 (faults)
constexpr uint16_t GremsySensorError = 0x0004;
constexpr uint16_t GremsyMotorsOn = 0x0010;
constexpr uint16_t GremsyMotorsStarting = 0x0020;
constexpr uint16_t GremsyAutoTuning = 0x0040;
constexpr uint16_t GremsySearchingHome = 0x0100;
constexpr uint16_t GremsySettingHome = 0x0200;
constexpr uint16_t GremsySensorCalibration = 0x0400;
constexpr uint16_t GremsyMotorPhaseError = 0x4000;
constexpr uint16_t GremsyMotorAngleError = 0x8000;
constexpr uint16_t GremsyImuFault = 0x0001;
constexpr uint16_t GremsyTiltMotorFault = 0x0002;
constexpr uint16_t GremsyRollMotorFault = 0x0004;
constexpr uint16_t GremsyPanMotorFault = 0x0008;
constexpr uint16_t GremsyMotorFaults = GremsyTiltMotorFault | GremsyRollMotorFault | GremsyPanMotorFault;
/// Set when the gimbal has a MAVLink bootloader; not a fault
constexpr uint16_t GremsyBootloaderPresent = 0x8000;

constexpr qint64 GimbalHealthStaleMs = 5000;

// Gremsy PayloadSdk: object tracking through MAV_CMD_USER_4 to the payload component
constexpr float TrackerCommandGroup = 4.0f;
constexpr float TrackerSetMode = 0.0f;
constexpr float TrackerSetPosition = 1.0f;
constexpr float TrackerStop = 0.0f;
constexpr float TrackerActive = 1.0f;
constexpr uint32_t TrackModeFollowObject = 0;
constexpr int TrackerStatusIdle = 0;
constexpr int TrackerStatusTracked = 1;
constexpr int TrackerStatusLost = 2;
/// The tracker works on a 1920 x 1080 frame whatever the stream size
constexpr float TrackerFrameWidth = 1920.0f;
constexpr float TrackerFrameHeight = 1080.0f;
constexpr float TrackerBoxSize = 128.0f;
constexpr int TrackerStatusIntervalMs = 200;
/// Reports from before the start may still be on their way
constexpr qint64 TrackerSettleMs = 1000;
constexpr qint64 TrackerRetryMs = 2000;
constexpr int TrackerMaxAttempts = 3;

// camera_device_id in the CAMERA_FOV_STATUS of the VIO G1
constexpr uint8_t FovDeviceEo = 1;
constexpr uint8_t FovDeviceIr = 2;

// The camera zooms in steps of unknown size, so a field of view is approached step by step
constexpr int ZoomStepIntervalMs = 400;
constexpr int ZoomMaxSteps = 60;
constexpr float ZoomToleranceShare = 0.04f;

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
// Holding a compass direction
constexpr float HoldTrimGain = 0.1f;  ///< Per control tick and degree
constexpr float HoldTrimMaxErrorDeg = 15.0f;
constexpr float HoldRestUnits = 2.0f;
/// How far past straight behind the gimbal goes before it turns round the other way. Without this it would swing
/// all the way round again and again when the direction is almost exactly behind the drone.
constexpr float HoldOverlapDeg = 15.0f;
constexpr qint64 HoldAttitudeStaleMs = 1000;

float activeVehicleHeading()
{
    Vehicle* const vehicle = MultiVehicleManager::instance()->activeVehicle();
    if (!vehicle || vehicle->vehicleLinkManager()->communicationLost()) {
        return std::numeric_limits<float>::quiet_NaN();
    }
    return vehicle->heading()->rawValue().toFloat();
}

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
    _droneHeading = activeVehicleHeading;
    (void) connect(&_gimbalControlTimer, &QTimer::timeout, this, &GremsyVioPayloadAdapter::_onGimbalControlTimer);

    _zoomTimer.setInterval(ZoomStepIntervalMs);
    (void) connect(&_zoomTimer, &QTimer::timeout, this, &GremsyVioPayloadAdapter::_requestFov);

    _statusTimer.setInterval(1000);
    (void) connect(&_statusTimer, &QTimer::timeout, this, &GremsyVioPayloadAdapter::_onStatusTimer);

    qCDebug(CompanyPayloadLog) << "GremsyVioPayloadAdapter created. host:" << _host << "port:" << _port;
}

GremsyVioPayloadAdapter::~GremsyVioPayloadAdapter()
{
    _statusTimer.stop();
    _gimbalControlTimer.stop();
    _releaseLaser();
    if (cameraConnected()) {
        // Nobody would be left to stop the camera from following
        stopTracking();
    }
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

    CrewStation* const crew = CrewStation::instance();
    (void) connect(crew, &CrewStation::cameraControlEnding, this, &GremsyVioPayloadAdapter::_onControlEnding);
    (void) connect(crew, &CrewStation::cameraControlGained, this, &GremsyVioPayloadAdapter::_onControlGained);
    (void) connect(crew, &CrewStation::cameraStateReceived, this, &GremsyVioPayloadAdapter::_adoptCameraState);

    // The plugin that owns this is destroyed too late to send anything
    (void) connect(QCoreApplication::instance(), &QCoreApplication::aboutToQuit, this,
                   &GremsyVioPayloadAdapter::_releaseLaser);

    _openLink();
    _statusTimer.start();
}

bool GremsyVioPayloadAdapter::_mayControl()
{
    if (CrewStation::instance()->cameraAllowed()) {
        return true;
    }
    CrewStation::instance()->notifyCameraBlocked();
    return false;
}

void GremsyVioPayloadAdapter::_onControlEnding()
{
    _releaseLaser();
    _link->dropPending();
    _stopZoomToFov();
    _setHeldDirection(std::numeric_limits<float>::quiet_NaN());
    _hasGimbalTarget = false;
    if (!cameraConnected()) {
        return;
    }
    stopTracking();
    // Repeated at once, as nothing can be sent afterwards and a lost stop would leave the gimbal slewing
    for (int i = 0; i < GimbalStopRepeats; ++i) {
        _setGimbalSpeed(0.0f, 0.0f);
    }
    _gimbalStopRepeats = 0;
    _gimbalControlTimer.stop();
}

void GremsyVioPayloadAdapter::_onControlGained()
{
    if (!cameraConnected()) {
        return;
    }
    // The other station may have dropped out in the middle of a movement
    _link->sendPayloadCommand(MAV_CMD_USER_4, TrackerCommandGroup, 0, TrackerSetMode, TrackerStop);
    _setGimbalSpeed(0.0f, 0.0f);
}

void GremsyVioPayloadAdapter::_adoptCameraState(const QString& view, const QString& palette)
{
    if (_viewToSource(view) >= 0 && _cameraView != view) {
        CompanyPayloadInterface::setCameraView(view);
        _thermalFollowsZoom = false;
        emit activeSensorChanged();
        emit fovChanged();
        emit zoomChanged();
    }
    if (_paletteToId(palette) >= 0 && _thermalPalette != palette) {
        _thermalPalette = palette;
        emit thermalPaletteChanged();
    }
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
    if (!cameraConnected() || !CrewStation::instance()->cameraAllowed()) {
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

bool GremsyVioPayloadAdapter::_isFresh(qint64 updatedMs) const
{
    return (updatedMs >= 0) && ((_clock.elapsed() - updatedMs) < GimbalHealthStaleMs);
}

bool GremsyVioPayloadAdapter::_motorsOff() const
{
    return _isFresh(_gremsyStatusMs) && !(_gremsyStatus & GremsyMotorsOn);
}

QString GremsyVioPayloadAdapter::gimbalMode() const
{
    if (_motorsOff()) {
        return tr("Free (motors off)");
    }
    if (!_isFresh(_gimbalFlagsMs)) {
        return QString();
    }
    if (_gimbalFlags & GIMBAL_DEVICE_FLAGS_RETRACT) {
        return tr("Retracted");
    }
    return (_gimbalFlags & GIMBAL_DEVICE_FLAGS_YAW_LOCK) ? tr("Lock") : tr("Follow");
}

QString GremsyVioPayloadAdapter::gimbalActivity() const
{
    if (_motorsOff()) {
        return tr("Inactive");
    }
    if (_gimbalFlagsMs < 0) {
        return QString();
    }
    return _isFresh(_gimbalFlagsMs) ? tr("Active") : tr("Inactive");
}

QString GremsyVioPayloadAdapter::gimbalStabilization() const
{
    if (_motorsOff()) {
        return tr("Off");
    }
    if (!_isFresh(_gimbalFlagsMs)) {
        return QString();
    }
    constexpr uint16_t levelAxes = GIMBAL_DEVICE_FLAGS_ROLL_LOCK | GIMBAL_DEVICE_FLAGS_PITCH_LOCK;
    const bool retracted = _gimbalFlags & GIMBAL_DEVICE_FLAGS_RETRACT;
    return (!retracted && (_gimbalFlags & levelAxes)) ? tr("On") : tr("Off");
}

QStringList GremsyVioPayloadAdapter::_gimbalFaults() const
{
    QStringList faults;
    if (_isFresh(_gimbalFlagsMs)) {
        if (_gimbalFailureFlags & GIMBAL_DEVICE_ERROR_FLAGS_ENCODER_ERROR) {
            faults += tr("Encoder");
        }
        if (_gimbalFailureFlags & GIMBAL_DEVICE_ERROR_FLAGS_POWER_ERROR) {
            faults += tr("Power");
        }
        if (_gimbalFailureFlags & GIMBAL_DEVICE_ERROR_FLAGS_MOTOR_ERROR) {
            faults += tr("Motor");
        }
        if (_gimbalFailureFlags & GIMBAL_DEVICE_ERROR_FLAGS_SOFTWARE_ERROR) {
            faults += tr("Software");
        }
        if (_gimbalFailureFlags & GIMBAL_DEVICE_ERROR_FLAGS_COMMS_ERROR) {
            faults += tr("Communication");
        }
    }
    if (_isFresh(_gremsyStatusMs)) {
        if ((_gremsyStatus & GremsySensorError) || (_gremsyErrors & GremsyImuFault)) {
            faults += tr("Sensor");
        }
        if ((_gremsyStatus & (GremsyMotorPhaseError | GremsyMotorAngleError)) || (_gremsyErrors & GremsyMotorFaults)) {
            faults += tr("Motor");
        }
        if (faults.isEmpty() && _gremsyErrors) {
            faults += tr("Controller");
        }
    }
    (void) faults.removeDuplicates();
    return faults;
}

bool GremsyVioPayloadAdapter::gimbalFault() const
{
    return !_gimbalFaults().isEmpty();
}

QString GremsyVioPayloadAdapter::gimbalError() const
{
    const bool hasFlags = _isFresh(_gimbalFlagsMs);
    const bool hasStatus = _isFresh(_gremsyStatusMs);
    if (!hasFlags && !hasStatus) {
        return QString();
    }

    const QStringList faults = _gimbalFaults();
    if (!faults.isEmpty()) {
        QStringList codes;
        if (hasFlags && _gimbalFailureFlags) {
            codes += QStringLiteral("0x%1").arg(_gimbalFailureFlags, 0, 16);
        }
        if (hasStatus && _gremsyErrors) {
            codes += QStringLiteral("G-0x%1").arg(_gremsyErrors, 0, 16);
        }
        if (codes.isEmpty()) {
            codes += QStringLiteral("S-0x%1").arg(_gremsyStatus, 0, 16);
        }
        return tr("%1 (%2)").arg(faults.join(QStringLiteral(", ")), codes.join(QStringLiteral(" ")));
    }

    constexpr uint32_t limits = GIMBAL_DEVICE_ERROR_FLAGS_AT_ROLL_LIMIT | GIMBAL_DEVICE_ERROR_FLAGS_AT_PITCH_LIMIT |
                                GIMBAL_DEVICE_ERROR_FLAGS_AT_YAW_LIMIT;
    if (hasFlags && (_gimbalFailureFlags & limits)) {
        return tr("None (at end of travel)");
    }
    return tr("None");
}

QString GremsyVioPayloadAdapter::gimbalTemperature() const
{
    // MAVLink defines 0 as "not measured"
    if (!_isFresh(_gimbalTemperatureMs) || (_gimbalTemperatureCdeg == 0)) {
        return QString();
    }
    return QStringLiteral("%1 °C").arg(_gimbalTemperatureCdeg / 100.0, 0, 'f', 1);
}

QString GremsyVioPayloadAdapter::gimbalMotorStatus() const
{
    if (_isFresh(_gremsyStatusMs)) {
        QStringList axes;
        if (_gremsyErrors & GremsyTiltMotorFault) {
            axes += tr("pitch");
        }
        if (_gremsyErrors & GremsyRollMotorFault) {
            axes += tr("roll");
        }
        if (_gremsyErrors & GremsyPanMotorFault) {
            axes += tr("yaw");
        }
        if (!axes.isEmpty()) {
            return tr("Fault: %1").arg(axes.join(QStringLiteral(", ")));
        }
        if (_gremsyStatus & (GremsyMotorPhaseError | GremsyMotorAngleError)) {
            return tr("Fault");
        }
    }
    if (_isFresh(_gimbalFlagsMs) && (_gimbalFailureFlags & GIMBAL_DEVICE_ERROR_FLAGS_MOTOR_ERROR)) {
        return tr("Fault");
    }
    if (_isFresh(_gremsyStatusMs)) {
        if (_gremsyStatus & GremsyMotorsStarting) {
            return tr("Starting");
        }
        return (_gremsyStatus & GremsyMotorsOn) ? tr("On, no fault") : tr("Off");
    }
    return _isFresh(_gimbalFlagsMs) ? tr("No fault") : QString();
}

QString GremsyVioPayloadAdapter::gimbalTracking() const
{
    switch (_trackPhase) {
        case TrackPhase::Aiming:
            return tr("Aiming");
        case TrackPhase::Starting:
            return tr("Starting");
        case TrackPhase::Tracking:
            return tr("Tracking");
        case TrackPhase::Idle:
            break;
    }
    if (!_isFresh(_trackingMs)) {
        return QString();
    }
    // Gremsy PayloadSdk: (mode << 8) | status
    switch (_trackingStatus & 0xFF) {
        case TrackerStatusIdle:
            return tr("Not tracking");
        case TrackerStatusTracked:
            return tr("Tracking");
        case TrackerStatusLost:
            return tr("Target lost");
        default:
            return tr("Unknown (%1)").arg(_trackingStatus);
    }
}

QString GremsyVioPayloadAdapter::gimbalCalibration() const
{
    const bool hasStatus = _isFresh(_gremsyStatusMs);
    const bool hasFlags = _isFresh(_gimbalFlagsMs);
    if (hasStatus && (_gremsyStatus & GremsyAutoTuning)) {
        return tr("Auto-tuning");
    }
    if (hasStatus && (_gremsyStatus & (GremsySearchingHome | GremsySettingHome))) {
        return tr("Finding home position");
    }
    if ((hasStatus && (_gremsyStatus & GremsySensorCalibration)) ||
        (hasFlags && (_gimbalFailureFlags & GIMBAL_DEVICE_ERROR_FLAGS_CALIBRATION_RUNNING))) {
        return tr("Calibrating");
    }
    return (hasStatus || hasFlags) ? tr("Not running") : QString();
}

void GremsyVioPayloadAdapter::_handleGimbalHealth(const mavlink_message_t& message)
{
    // The drone's autopilot sends the same messages about itself
    if (!GremsyVioLink::isGimbalComponent(message.compid)) {
        return;
    }

    switch (message.msgid) {
        case MAVLINK_MSG_ID_GIMBAL_DEVICE_ATTITUDE_STATUS: {
            mavlink_gimbal_device_attitude_status_t status{};
            mavlink_msg_gimbal_device_attitude_status_decode(&message, &status);
            const bool changed = !_isFresh(_gimbalFlagsMs) || (_gimbalFlags != status.flags) ||
                                 (_gimbalFailureFlags != status.failure_flags);
            _gimbalFlags = status.flags;
            _gimbalFailureFlags = status.failure_flags;
            _gimbalFlagsMs = _clock.elapsed();
            if (changed) {
                emit gimbalHealthChanged();
            }
            break;
        }
        case MAVLINK_MSG_ID_SYS_STATUS: {
            mavlink_sys_status_t status{};
            mavlink_msg_sys_status_decode(&message, &status);
            _gremsyStatus = status.errors_count1;
            _gremsyErrors = status.errors_count2 & ~GremsyBootloaderPresent;
            _gremsyStatusMs = _clock.elapsed();
            emit gimbalHealthChanged();
            break;
        }
        case MAVLINK_MSG_ID_RAW_IMU: {
            mavlink_raw_imu_t imu{};
            mavlink_msg_raw_imu_decode(&message, &imu);
            // Shown through the once-a-second refresh; this arrives many times a second
            _gimbalTemperatureCdeg = imu.temperature;
            _gimbalTemperatureMs = _clock.elapsed();
            break;
        }
        default:
            break;
    }
}

void GremsyVioPayloadAdapter::_handleTrackingStatus(float value)
{
    if (!std::isfinite(value) || (value < 0.0f) || (value > 65535.0f)) {
        return;
    }
    _trackingStatus = static_cast<int>(value);
    _trackingMs = _clock.elapsed();

    const int status = _trackingStatus & 0xFF;
    if (_trackPhase == TrackPhase::Starting) {
        const bool settled = (_trackingMs - _trackStartMs) > TrackerSettleMs;
        if (settled && (status == TrackerStatusTracked)) {
            _setTrackPhase(TrackPhase::Tracking);
        } else if (settled && (status == TrackerStatusLost)) {
            _endTracking(tr("Camera could not lock on - try a clearer target"));
        }
    } else if (_trackPhase == TrackPhase::Tracking) {
        if (status == TrackerStatusLost) {
            _endTracking(tr("Target lost - double-click it again"));
        } else if (status == TrackerStatusIdle) {
            _endTracking(tr("Camera stopped tracking"));
        }
    }
    emit gimbalHealthChanged();
}

QString GremsyVioPayloadAdapter::targetTracking() const
{
    switch (_trackPhase) {
        case TrackPhase::Aiming:
            return QStringLiteral("AIMING");
        case TrackPhase::Starting:
            return QStringLiteral("STARTING");
        case TrackPhase::Tracking:
            return QStringLiteral("TRACKING");
        case TrackPhase::Idle:
            break;
    }
    return QString();
}

void GremsyVioPayloadAdapter::_setTrackPhase(TrackPhase phase)
{
    if (_trackPhase == phase) {
        return;
    }
    _trackPhase = phase;
    emit targetTrackingChanged();
    emit gimbalHealthChanged();
}

bool GremsyVioPayloadAdapter::trackTarget(float pitchDeg, float yawDeg)
{
    if (!_mayControl()) {
        return false;
    }
    // Side by side, the middle of the frame is the seam between the two pictures
    if (!cameraConnected() || !_hasAttitude || (_cameraView == QStringLiteral("DUAL"))) {
        return false;
    }

    _sendGimbalAngles(pitchDeg, yawDeg);
    _link->setCameraParam(QString::fromLatin1(ParamTrackMode), TrackModeFollowObject);
    _setTrackPhase(TrackPhase::Aiming);
    return true;
}

void GremsyVioPayloadAdapter::stopTracking()
{
    const TrackPhase phase = _trackPhase;
    if (phase == TrackPhase::Idle) {
        return;
    }
    _setTrackPhase(TrackPhase::Idle);
    if (phase == TrackPhase::Aiming) {
        _hasGimbalTarget = false;
    } else {
        _link->sendPayloadCommand(MAV_CMD_USER_4, TrackerCommandGroup, 0, TrackerSetMode, TrackerStop);
        _link->sendPayloadCommand(MAV_CMD_SET_MESSAGE_INTERVAL, PayloadParamTrackStatus, 1000 * 1000, 0, 0, 0, 0, 1,
                                  false);
    }
    _setGimbalSpeed(0.0f, 0.0f);
}

void GremsyVioPayloadAdapter::_endTracking(const QString& reason)
{
    stopTracking();
    emit targetTrackingFailed(reason);
}

void GremsyVioPayloadAdapter::_startCameraTracker()
{
    _trackStartMs = _clock.elapsed();
    _trackAttempts++;
    _setTrackPhase(TrackPhase::Starting);
    _link->sendPayloadCommand(MAV_CMD_SET_MESSAGE_INTERVAL, PayloadParamTrackStatus, TrackerStatusIntervalMs * 1000, 0,
                              0, 0, 0, 1, false);
    // Repeated by _checkTrackingStart(), as the pair only works in this order
    _link->sendPayloadCommand(MAV_CMD_USER_4, TrackerCommandGroup, 0, TrackerSetMode, TrackerActive, 0, 0, 0, false);

    // The gimbal settles up to a degree away, which is far from the centre when zoomed in
    float x = TrackerFrameWidth / 2;
    float y = TrackerFrameHeight / 2;
    if (fov() > 0.1f) {
        const float pixelsPerTangent = (TrackerFrameWidth / 2) / std::tan(qDegreesToRadians(fov() / 2));
        const float yawError = qDegreesToRadians(_gimbalTargetYaw - _yawRaw) * std::cos(qDegreesToRadians(_pitch));
        const float pitchError = qDegreesToRadians(_gimbalTargetPitch - _pitch);
        x = std::clamp(x + (pixelsPerTangent * std::tan(yawError)), 0.0f, TrackerFrameWidth);
        y = std::clamp(y - (pixelsPerTangent * std::tan(pitchError)), 0.0f, TrackerFrameHeight);
    }
    _link->sendPayloadCommand(MAV_CMD_USER_4, TrackerCommandGroup, 0, TrackerSetPosition, x, y, TrackerBoxSize,
                              TrackerBoxSize, false);
}

void GremsyVioPayloadAdapter::_checkTrackingStart()
{
    if (_trackPhase == TrackPhase::Tracking) {
        if (!_isFresh(_trackingMs)) {
            _endTracking(tr("Camera stopped reporting the target"));
        }
        return;
    }
    if ((_trackPhase != TrackPhase::Starting) || ((_clock.elapsed() - _trackStartMs) < TrackerRetryMs)) {
        return;
    }
    if (_trackAttempts < TrackerMaxAttempts) {
        _startCameraTracker();
    } else {
        _endTracking(tr("Camera did not confirm tracking"));
    }
}

void GremsyVioPayloadAdapter::_clearGimbalHealth()
{
    _gimbalFlagsMs = -1;
    _gremsyStatusMs = -1;
    _gimbalTemperatureMs = -1;
    _trackingMs = -1;
    emit gimbalHealthChanged();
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
    if (!CrewStation::instance()->cameraAllowed()) {
        // A stop is also sent whenever the camera view loses focus
        if (pitchRateDegS != 0.0f || yawRateDegS != 0.0f) {
            CrewStation::instance()->notifyCameraBlocked();
        }
        return;
    }
    if (!cameraConnected()) {
        _setError(tr("Camera not connected - gimbal unavailable"));
        return;
    }

    const float pitchRate = std::isfinite(pitchRateDegS) ? pitchRateDegS : 0.0f;
    const float yawRate = std::isfinite(yawRateDegS) ? yawRateDegS : 0.0f;
    if ((_trackPhase != TrackPhase::Idle) && (pitchRate == 0.0f) && (yawRate == 0.0f)) {
        // Sent whenever the camera view loses focus; there is no manual move to end
        return;
    }
    if (!std::isnan(_heldDirection)) {
        if ((pitchRate == 0.0f) && (yawRate == 0.0f)) {
            return;
        }
        _setHeldDirection(std::numeric_limits<float>::quiet_NaN());
    }
    stopTracking();
    _hasGimbalTarget = false;
    _setGimbalSpeed(pitchRate / GremsySpeedDegPerUnit, yawRate / GremsySpeedDegPerUnit);
}

void GremsyVioPayloadAdapter::resetGimbal()
{
    _sendGimbalAngles(0.0f, 0.0f);
}

void GremsyVioPayloadAdapter::_sendGimbalAngles(float pitchDeg, float yawDeg)
{
    if (!_mayControl()) {
        return;
    }
    if (!cameraConnected()) {
        _setError(tr("Camera not connected - gimbal unavailable"));
        return;
    }
    _setError(QString());
    stopTracking();
    _setHeldDirection(std::numeric_limits<float>::quiet_NaN());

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

bool GremsyVioPayloadAdapter::holdDirection(float pitchDeg, float directionDeg)
{
    const float heading = _droneHeading();
    if (!std::isfinite(pitchDeg) || !std::isfinite(directionDeg) || !std::isfinite(heading) || !cameraConnected() ||
        !_mayControl()) {
        return false;
    }
    _sendGimbalAngles(pitchDeg, directionDeg - heading);
    const float turns = std::floor(directionDeg / 360.0f);
    _setHeldDirection(directionDeg - (turns * 360.0f));
    return true;
}

void GremsyVioPayloadAdapter::endHold()
{
    if (std::isnan(_heldDirection)) {
        return;
    }
    _setHeldDirection(std::numeric_limits<float>::quiet_NaN());
    _hasGimbalTarget = false;
    if (cameraConnected()) {
        _setGimbalSpeed(0.0f, 0.0f);
    }
}

void GremsyVioPayloadAdapter::_setHeldDirection(float directionDeg)
{
    _holdYawTrim = 0.0f;
    if ((_heldDirection == directionDeg) || (std::isnan(_heldDirection) && std::isnan(directionDeg))) {
        return;
    }
    _heldDirection = directionDeg;
    emit heldDirectionChanged();
}

void GremsyVioPayloadAdapter::_failHold(const QString& reason)
{
    endHold();
    emit directionHoldFailed(reason);
}

void GremsyVioPayloadAdapter::_followHeldDirection()
{
    const float heading = _droneHeading();
    if (!std::isfinite(heading)) {
        _failHold(tr("Direction no longer held: drone heading unknown"));
        return;
    }
    if ((_clock.elapsed() - _attitudeMs) > HoldAttitudeStaleMs) {
        _failHold(tr("Direction no longer held: gimbal does not report its angle"));
        return;
    }

    // The way round that is nearest to the present target, unless it would wind up the cable
    const float target = _gimbalTargetYaw + std::remainder(_heldDirection - heading - _gimbalTargetYaw, 360.0f);
    _gimbalTargetYaw = (std::abs(target) > (180.0f + HoldOverlapDeg)) ? std::remainder(target, 360.0f) : target;

    const float pitchError = _gimbalTargetPitch - _pitch;
    const float yawError = _gimbalTargetYaw - _yawRaw;
    if (std::abs(yawError) < HoldTrimMaxErrorDeg) {
        _holdYawTrim = std::clamp(_holdYawTrim + (HoldTrimGain * yawError), -GremsySpeedMaxUnits, GremsySpeedMaxUnits);
    } else {
        _holdYawTrim = 0.0f;
    }
    const float pitchUnits = (std::abs(pitchError) < GimbalDeadbandDeg) ? 0.0f : GimbalLoopGain * pitchError;
    float yawUnits = (GimbalLoopGain * yawError) + _holdYawTrim;
    if ((std::abs(yawError) < GimbalDeadbandDeg) && (std::abs(yawUnits) < HoldRestUnits)) {
        yawUnits = 0.0f;
    }

    if ((pitchUnits != 0.0f) || (yawUnits != 0.0f) || (_gimbalPitchSpeed != 0.0f) || (_gimbalYawSpeed != 0.0f)) {
        _setGimbalSpeed(pitchUnits, yawUnits);
    } else if (_gimbalStopRepeats > 0) {
        --_gimbalStopRepeats;
        _link->sendGimbalCommand(MAV_CMD_DO_MOUNT_CONTROL, 0.0f, 0.0f, 0.0f, 0, 0, 0, GremsyInputModeSpeed);
    }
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
        if (!std::isnan(_heldDirection)) {
            _setHeldDirection(std::numeric_limits<float>::quiet_NaN());
            emit directionHoldFailed(tr("Direction no longer held: camera not connected"));
        }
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
                _setHeldDirection(std::numeric_limits<float>::quiet_NaN());
                _setTrackPhase(TrackPhase::Idle);
                _setError(tr("Gimbal attitude unavailable - cannot move to position"));
            }
            return;
        }
        if (!std::isnan(_heldDirection)) {
            _followHeldDirection();
            return;
        }
        const float pitchError = _gimbalTargetPitch - _pitch;
        const float yawError = _gimbalTargetYaw - _yawRaw;
        const bool settled = (std::abs(pitchError) < GimbalTargetToleranceDeg) &&
                             (std::abs(yawError) < GimbalTargetToleranceDeg);
        if (settled || (_clock.elapsed() > _gimbalTargetDeadlineMs)) {
            _hasGimbalTarget = false;
            if (!settled && (_trackPhase == TrackPhase::Aiming)) {
                _endTracking(tr("Gimbal could not reach the target"));
                return;
            }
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
    if (_trackPhase == TrackPhase::Aiming) {
        // Only once the last stop is out, or it would halt the camera's own following
        _trackAttempts = 0;
        _startCameraTracker();
    }
}

QString GremsyVioPayloadAdapter::activeSensor() const
{
    return ((_cameraView == QStringLiteral("IR")) || (_cameraView == QStringLiteral("PIP_IR"))) ? QStringLiteral("IR")
                                                                                              : QStringLiteral("EO");
}

float GremsyVioPayloadAdapter::zoom() const
{
    const float widest = (activeSensor() == QStringLiteral("IR")) ? _widestHfovIr : _widestHfovEo;
    const float current = fov();
    if ((widest <= 0.1f) || (current <= 0.1f)) {
        return 1.0f;
    }
    return std::max(1.0f, widest / current);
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
    if (!_mayControl()) {
        return;
    }
    if (direction == 0) {
        return;
    }
    if (!cameraConnected()) {
        _setError(tr("Camera not connected - zoom unavailable"));
        return;
    }
    _stopZoomToFov();
    _sendZoomStep(direction);
}

void GremsyVioPayloadAdapter::_sendZoomStep(int direction)
{
    if ((_cameraView == QStringLiteral("PIP")) && !_thermalFollowsZoom) {
        _thermalFollowsZoom = true;
        _thermalZoom = 0;
    }
    // Not retried: a lost ACK for an executed step would otherwise zoom twice
    _link->sendCameraCommand(MAV_CMD_SET_CAMERA_ZOOM, ZOOM_TYPE_STEP, (direction > 0) ? 1.0f : -1.0f, 0, 0, 0, 0, 0,
                             false);
    _requestFov();
}

void GremsyVioPayloadAdapter::_zoomThermalAlong()
{
    if (!_thermalFollowsZoom || !cameraConnected() || !CrewStation::instance()->cameraAllowed()) {
        return;
    }
    // The thermal camera only has whole steps
    const int factor = std::clamp(qRound(zoom()), 1, ThermalZoomMax);
    if (factor == _thermalZoom) {
        return;
    }
    _thermalZoom = factor;
    _link->setCameraParam(QString::fromLatin1(ParamThermalZoom), static_cast<uint32_t>(factor - 1));
    _link->sendCameraCommand(MAV_CMD_REQUEST_MESSAGE, MAVLINK_MSG_ID_CAMERA_FOV_STATUS, 1.0f, 0, 0, 0, 0, 0, false);
}

void GremsyVioPayloadAdapter::_requestFov()
{
    const float cameraId = (activeSensor() == QStringLiteral("IR")) ? 1.0f : 0.0f;
    _link->sendCameraCommand(MAV_CMD_REQUEST_MESSAGE, MAVLINK_MSG_ID_CAMERA_FOV_STATUS, cameraId, 0, 0, 0, 0, 0, false);
}

bool GremsyVioPayloadAdapter::zoomToFov(float hfovDeg)
{
    if (!_mayControl()) {
        return false;
    }
    _stopZoomToFov();
    if (!cameraConnected() || !std::isfinite(hfovDeg) || (hfovDeg <= 0.1f) || (fov() <= 0.1f)) {
        return false;
    }
    _zoomTargetHfov = hfovDeg;
    _zoomDirection = 0;
    _zoomStepsLeft = ZoomMaxSteps;
    _zoomStepMs = _clock.elapsed() - ZoomStepIntervalMs;
    _zoomTimer.start();
    _continueZoom();
    return true;
}

void GremsyVioPayloadAdapter::_stopZoomToFov()
{
    _zoomTargetHfov = 0.0f;
    _zoomTimer.stop();
}

void GremsyVioPayloadAdapter::_continueZoom()
{
    // A report soon after a step may still describe the view before it
    if ((_zoomTargetHfov <= 0.0f) || ((_clock.elapsed() - _zoomStepMs) < ZoomStepIntervalMs)) {
        return;
    }
    const int direction = (fov() > _zoomTargetHfov) ? 1 : -1;
    const bool reached = std::abs(fov() - _zoomTargetHfov) <= (ZoomToleranceShare * _zoomTargetHfov);
    const bool passed = (_zoomDirection != 0) && (direction != _zoomDirection);
    if (reached || passed || (_zoomStepsLeft == 0)) {
        _stopZoomToFov();
        return;
    }
    _zoomDirection = direction;
    --_zoomStepsLeft;
    _zoomStepMs = _clock.elapsed();
    _sendZoomStep(direction);
}

void GremsyVioPayloadAdapter::setFocus(float focusValue)
{
    Q_UNUSED(focusValue);
}

void GremsyVioPayloadAdapter::triggerSnapshot()
{
    if (!_mayControl()) {
        return;
    }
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

    const QString name = QStringLiteral("VIO_SD_IMG_%1").arg(csv->snapshotFileStamp());
    const double gPitch = _hasAttitude ? _pitch : std::nan("");
    const double gRoll = _hasAttitude ? _roll : std::nan("");
    // The adapter reports yaw relative to the nose; snapshots log the compass direction
    const double gYaw = _hasAttitude ? std::remainder(vYaw + _yaw, 360.0) : std::nan("");
    const double hfov = (fov() > 0.1f) ? fov() : std::nan("");
    csv->logSnapshotEvent(name, lat, lon, amsl, rel, vPitch, vRoll, vYaw, gPitch, gRoll, gYaw, hfov);
}

void GremsyVioPayloadAdapter::startRecording()
{
    if (!_mayControl()) {
        return;
    }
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
    if (!_mayControl()) {
        return;
    }
    if (!cameraConnected()) {
        _setRecording(false);
        return;
    }
    _link->sendCameraCommand(MAV_CMD_VIDEO_STOP_CAPTURE, 0);
}

void GremsyVioPayloadAdapter::setThermalPalette(const QString &palette)
{
    if (!_mayControl()) {
        return;
    }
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
    if (!_mayControl()) {
        return;
    }
    const int source = _viewToSource(view);
    if (source < 0) {
        qCWarning(CompanyPayloadLog) << "Unknown camera view" << view;
        return;
    }
    if (_cameraView != view) {
        if (_trackPhase != TrackPhase::Idle) {
            _endTracking(tr("Tracking stopped - camera view changed"));
        }
        _stopZoomToFov();
        CompanyPayloadInterface::setCameraView(view);
        _thermalFollowsZoom = false;
        _saveSettings();
        emit activeSensorChanged();
        emit fovChanged();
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

void GremsyVioPayloadAdapter::setLaserRate(int rateHz)
{
    if (std::find(std::begin(LaserRatesHz), std::end(LaserRatesHz), rateHz) == std::end(LaserRatesHz)) {
        qCWarning(CompanyPayloadLog) << "Unknown laser rate" << rateHz;
        return;
    }
    if (!_mayControl()) {
        return;
    }
    if (!cameraConnected()) {
        _setError(tr("Camera not connected - laser unavailable"));
        return;
    }
    _setError(QString());
    _laserAnswerStale = _laserPending;
    _laserPending = true;
    _laserRequestedHz = rateHz;
    if (rateHz > 0) {
        _laserTurnedOn = true;
        _laserOffAt.setRemainingTime(_laserLimit);
    }
    _sendLaserRate(rateHz);
    emit laserChanged();
}

void GremsyVioPayloadAdapter::_sendLaserRate(int rateHz)
{
    const int* const rate = std::find(std::begin(LaserRatesHz), std::end(LaserRatesHz), rateHz);
    _link->setCameraParam(QString::fromLatin1(ParamLaserMode),
                          static_cast<uint32_t>(std::distance(std::begin(LaserRatesHz), rate)));
}

void GremsyVioPayloadAdapter::_handleLaserResult(bool accepted)
{
    if (!_laserPending) {
        return;
    }
    if (accepted && _laserAnswerStale) {
        _laserAnswerStale = false;
        _sendLaserRate(_laserRequestedHz);
        return;
    }
    _laserPending = false;
    _laserAnswerStale = false;
    _laserRateHz = accepted ? _laserRequestedHz : -1;
    if (_laserRateHz == 0) {
        _laserTurnedOn = false;
    }
    if (!accepted) {
        _setError(_laserRequestedHz == 0 ? tr("Camera did not confirm - the laser may still be on")
                                         : tr("Camera did not accept the laser setting"));
    }
    emit laserChanged();
}

void GremsyVioPayloadAdapter::_handleLaserReport(uint32_t mode)
{
    // May have been sent before the change that is waiting for its answer
    if (_laserPending) {
        return;
    }
    const int rateHz = (mode < std::size(LaserRatesHz)) ? LaserRatesHz[mode] : -1;
    const bool turnedOn = _laserTurnedOn && (rateHz != 0);
    if (_laserRateHz == rateHz && _laserTurnedOn == turnedOn) {
        return;
    }
    _laserRateHz = rateHz;
    _laserTurnedOn = turnedOn;
    emit laserChanged();
}

int GremsyVioPayloadAdapter::laserSecondsLeft() const
{
    return _laserTurnedOn ? qCeil(_laserOffAt.remainingTime() / 1000.0) : -1;
}

void GremsyVioPayloadAdapter::_checkLaserLimit()
{
    if (!_laserTurnedOn) {
        return;
    }
    // Repeated until the camera confirms it
    if (_laserOffAt.hasExpired() && !_laserPending && CrewStation::instance()->cameraAllowed()) {
        setLaserRate(0);
    } else {
        emit laserChanged();
    }
}

void GremsyVioPayloadAdapter::_releaseLaser()
{
    if (!_laserTurnedOn) {
        return;
    }
    // Repeated at once, as nothing can be sent afterwards
    for (int i = 0; i < LaserOffRepeats; ++i) {
        _sendLaserRate(0);
    }
    _laserPending = false;
    _laserAnswerStale = false;
    _laserRateHz = -1;
    emit laserChanged();
}

void GremsyVioPayloadAdapter::_onConnectedChanged(bool connected)
{
    qCDebug(CompanyPayloadLog) << "VIO link" << (connected ? "connected" : "lost");
    if (connected) {
        _setError(QString());
        // The gimbal keeps slewing on its last speed command; halt any slew left running while the link was down
        _hasGimbalTarget = false;
        const bool controls = CrewStation::instance()->cameraAllowed();
        if (_trackerLeftRunning && controls) {
            _trackerLeftRunning = false;
            _link->sendPayloadCommand(MAV_CMD_USER_4, TrackerCommandGroup, 0, TrackerSetMode, TrackerStop);
        }
        if (controls) {
            _setGimbalSpeed(0.0f, 0.0f);
        }
        _applyCameraState();
    } else {
        _laserRateHz = -1;
        emit laserChanged();
        _stopZoomToFov();
        _thermalFollowsZoom = false;
        _hasAttitude = false;
        _hasMountOrientation = false;
        _clearGimbalHealth();
        if (_trackPhase != TrackPhase::Idle) {
            _trackerLeftRunning = _trackPhase != TrackPhase::Aiming;
            _setTrackPhase(TrackPhase::Idle);
            emit targetTrackingFailed(tr("Camera link lost - tracking stopped"));
        }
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
    if (CrewStation::instance()->cameraAllowed()) {
        _link->setCameraParam(QString::fromLatin1(ParamViewSource), static_cast<uint32_t>(_viewToSource(_cameraView)));
        _link->setCameraParam(QString::fromLatin1(ParamIrPalette),
                              static_cast<uint32_t>(_paletteToId(_thermalPalette)));
    }

    // Ask the payload to stream LRF range at 10 Hz (PayloadSdk setParamRate: interval in microseconds)
    _link->sendPayloadCommand(MAV_CMD_SET_MESSAGE_INTERVAL, PayloadParamLrfRange, 100 * 1000, 0, 0, 0, 0, 1, false);
    _link->sendPayloadCommand(MAV_CMD_SET_MESSAGE_INTERVAL, PayloadParamTrackStatus, 1000 * 1000, 0, 0, 0, 0, 1, false);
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
    emit gimbalHealthChanged();
    if (!cameraConnected()) {
        return;
    }
    _checkTrackingStart();
    _checkLaserLimit();
    _link->requestCameraParam(QString::fromLatin1(ParamLaserMode));

    const float cameraId = (activeSensor() == QStringLiteral("IR")) ? 1.0f : 0.0f;
    _link->sendCameraCommand(MAV_CMD_REQUEST_MESSAGE, MAVLINK_MSG_ID_CAMERA_FOV_STATUS, cameraId, 0, 0, 0, 0, 0, false);
    _link->sendGimbalCommand(MAV_CMD_REQUEST_MESSAGE, MAVLINK_MSG_ID_SYS_STATUS);
    // The other station may have started or stopped the recording
    if (_isRecording || CrewStation::instance()->role() != CrewStation::Role::Combined) {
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
    case MAVLINK_MSG_ID_SYS_STATUS:
    case MAVLINK_MSG_ID_RAW_IMU:
        _handleGimbalHealth(message);
        break;
    case MAVLINK_MSG_ID_GIMBAL_DEVICE_ATTITUDE_STATUS: {
        _handleGimbalHealth(message);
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
    case MAVLINK_MSG_ID_PARAM_EXT_VALUE: {
        mavlink_param_ext_value_t value{};
        mavlink_msg_param_ext_value_decode(&message, &value);
        if (qstrncmp(value.param_id, ParamLaserMode, sizeof(value.param_id)) == 0) {
            uint32_t mode = 0;
            (void) std::memcpy(&mode, value.param_value, sizeof(mode));
            _handleLaserReport(mode);
        }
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
        } else if (value.param_index == PayloadParamTrackStatus) {
            _handleTrackingStatus(value.param_value);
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
        } else if (value.ind == PayloadParamTrackStatus) {
            _handleTrackingStatus(value.value);
        }
        break;
    }
    case MAVLINK_MSG_ID_CAMERA_FOV_STATUS: {
        mavlink_camera_fov_status_t fovStatus{};
        mavlink_msg_camera_fov_status_decode(&message, &fovStatus);
        if (!std::isfinite(fovStatus.hfov) || (fovStatus.hfov <= 0.1f)) {
            break;
        }
        // Either sensor may be reported, not only the one on screen
        bool isIr = activeSensor() == QStringLiteral("IR");
        if (fovStatus.camera_device_id == FovDeviceEo) {
            isIr = false;
        } else if (fovStatus.camera_device_id == FovDeviceIr) {
            isIr = true;
        }
        float& hfov = isIr ? _hfovIr : _hfovEo;
        float& widest = isIr ? _widestHfovIr : _widestHfovEo;
        const float previousZoom = zoom();
        widest = std::max(widest, fovStatus.hfov);
        if (std::abs(fovStatus.hfov - hfov) > 0.01f) {
            hfov = fovStatus.hfov;
            emit fovChanged();
        }
        if (std::abs(zoom() - previousZoom) > 0.01f) {
            emit zoomChanged();
        }
        if (isIr == (activeSensor() == QStringLiteral("IR"))) {
            _zoomThermalAlong();
            _continueZoom();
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
    if (paramId == QString::fromLatin1(ParamLaserMode)) {
        _handleLaserResult(accepted);
        return;
    }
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
        emit photoResult(accepted);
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
    // Still the old camera's link
    _releaseLaser();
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
    _attitudeMs = _clock.elapsed();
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
