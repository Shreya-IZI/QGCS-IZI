#include "CompanyCsvLogger.h"

#include <algorithm>
#include <cmath>
#include <cstring>

#include <QtCore/QApplicationStatic>
#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QFileInfo>
#include <QtCore/QStandardPaths>
#include <QtCore/QStorageInfo>
#include <QtCore/QUrl>
#include <QtCore/QtMath>
#include <QtGui/QDesktopServices>

#include "AppSettings.h"
#include "BatteryFactGroupListModel.h"
#include "Fact.h"
#include "QmlObjectListModel.h"
#include "MAVLinkProtocol.h"
#include "MavlinkSettings.h"
#include "MultiVehicleManager.h"
#include "CompanyDataOutput.h"
#include "CompanyPayloadInterface.h"
#include "PpkGpsLogger.h"
#ifdef IZI_PRODUCT_TETHERED
#include "SafeTManager.h"
#endif
#include "QGCLoggingCategory.h"
#include "SettingsManager.h"
#include "Vehicle.h"
#include "VehicleGPSFactGroup.h"
#include "VehicleLinkManager.h"
#include "VideoManager.h"

QGC_LOGGING_CATEGORY(CompanyCsvLoggerLog, "Company.CsvLogger")

namespace {

/// Gimbal and laser values older than this are not written as if they were current
constexpr qint64 kLiveMs = 3000;
constexpr int kDroneTimeTimeoutMs = 10000;

bool isLive(const QElapsedTimer& heard)
{
    return heard.isValid() && (heard.elapsed() < kLiveMs);
}

QString numberText(double value, int decimals)
{
    return std::isfinite(value) ? QString::number(value, 'f', decimals) : QStringLiteral("N/A");
}

QString stabilizedText(const CompanyPayloadInterface* payload)
{
    if (!payload || payload->isSimulation() || !payload->cameraConnected()) {
        return QStringLiteral("N/A");
    }
    return payload->isStabilized() ? QStringLiteral("1") : QStringLiteral("0");
}

QString cellText(QString text)
{
    return text.isEmpty() ? QStringLiteral("N/A") : text.replace(u',', u';');
}

}  // namespace

Q_APPLICATION_STATIC(CompanyCsvLogger, _companyCsvLoggerInstance);

CompanyCsvLogger *CompanyCsvLogger::instance()
{
    return _companyCsvLoggerInstance();
}

CompanyCsvLogger::CompanyCsvLogger(QObject *parent)
    : QObject(parent)
{
    connect(&_timer, &QTimer::timeout, this, &CompanyCsvLogger::_onPeriodicTimeout);
    _clockSilenceTimer.setSingleShot(true);
    connect(&_clockSilenceTimer, &QTimer::timeout, this, &CompanyCsvLogger::droneTimeChanged);

    // Track active vehicle changes
    MultiVehicleManager *multiVehicleMgr = MultiVehicleManager::instance();
    if (multiVehicleMgr) {
        connect(multiVehicleMgr, &MultiVehicleManager::activeVehicleChanged,
                this, &CompanyCsvLogger::_onActiveVehicleChanged);
        if (multiVehicleMgr->activeVehicle()) {
            _connectVehicle(multiVehicleMgr->activeVehicle());
        }
    }

    // Connect to VideoManager signals for automated event capture
    VideoManager *videoMgr = VideoManager::instance();
    if (videoMgr) {
        connect(videoMgr, &VideoManager::imageFileChanged,
                this, &CompanyCsvLogger::_onVideoImageFileChanged);
        connect(videoMgr, &VideoManager::recordingChanged,
                this, &CompanyCsvLogger::_onVideoRecordingChanged);
    }

    qCDebug(CompanyCsvLoggerLog) << "CompanyCsvLogger initialized";
}

CompanyCsvLogger::~CompanyCsvLogger()
{
    _closeTelemetryCsv();
    _disconnectVehicle();
}

QString CompanyCsvLogger::logSavePath() const
{
    SettingsManager *sm = SettingsManager::instance();
    if (sm && sm->appSettings()) {
        const QString p = sm->appSettings()->telemetrySavePath();
        QDir d(p);
        if (d.exists() || d.mkpath(QStringLiteral("."))) {
            return p;
        }
    }
    const QString docPath = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation) + QStringLiteral("/QGroundControl/Telemetry");
    QDir dDoc(docPath);
    if (dDoc.exists() || dDoc.mkpath(QStringLiteral("."))) {
        return docPath;
    }
    const QString tempPath = QDir::tempPath() + QStringLiteral("/QGroundControl/Telemetry");
    QDir dTemp(tempPath);
    dTemp.mkpath(QStringLiteral("."));
    return tempPath;
}

double CompanyCsvLogger::lastLrfDistance() const
{
    if (_hasLrfDistance && _lastLrfDistance > 0.01) {
        return _lastLrfDistance;
    }
    if (CompanyPayloadInterface::instance() && CompanyPayloadInterface::instance()->lrfValid()) {
        return CompanyPayloadInterface::instance()->lrfDistance();
    }
    return _lastLrfDistance;
}

bool CompanyCsvLogger::hasLrfDistance() const
{
    if (_hasLrfDistance) {
        return true;
    }
    return (CompanyPayloadInterface::instance() && CompanyPayloadInterface::instance()->lrfValid() && CompanyPayloadInterface::instance()->lrfDistance() > 0.01f);
}

double CompanyCsvLogger::lastGimbalPitch() const
{
    if (_hasGimbalAttitude) {
        return _lastGimbalPitch;
    }
    if (CompanyPayloadInterface::instance()) {
        return CompanyPayloadInterface::instance()->pitch();
    }
    return 0.0;
}

double CompanyCsvLogger::lastGimbalRoll() const
{
    if (_hasGimbalAttitude) {
        return _lastGimbalRoll;
    }
    if (CompanyPayloadInterface::instance()) {
        return CompanyPayloadInterface::instance()->roll();
    }
    return 0.0;
}

double CompanyCsvLogger::lastGimbalYaw() const
{
    const double heading = (_currentVehicle && _currentVehicle->heading())
        ? _currentVehicle->heading()->rawValue().toDouble() : 0.0;
    return std::remainder(lastGimbalBodyYaw() + heading, 360.0);
}

double CompanyCsvLogger::lastGimbalBodyYaw() const
{
    if (_hasGimbalAttitude) {
        if (_lastGimbalYawInBodyFrame) {
            return std::remainder(_lastGimbalYaw, 360.0);
        }
        const double heading = (_currentVehicle && _currentVehicle->heading())
            ? _currentVehicle->heading()->rawValue().toDouble() : 0.0;
        return std::remainder(_lastGimbalYaw - heading, 360.0);
    }
    if (CompanyPayloadInterface::instance()) {
        return std::remainder(static_cast<double>(CompanyPayloadInterface::instance()->yaw()), 360.0);
    }
    return 0.0;
}

bool CompanyCsvLogger::hasGimbalAttitude() const
{
    if (_hasGimbalAttitude) {
        return true;
    }
    return (CompanyPayloadInterface::instance() != nullptr);
}

bool CompanyCsvLogger::hasLiveGimbalAttitude() const
{
    if (_hasGimbalAttitude) {
        constexpr qint64 kGimbalTimeoutMs = 3000;
        return (QDateTime::currentMSecsSinceEpoch() - _lastGimbalAttitudeMs) < kGimbalTimeoutMs;
    }
    const CompanyPayloadInterface *const payload = CompanyPayloadInterface::instance();
    return payload && !payload->isSimulation() && payload->isStabilized();
}

bool CompanyCsvLogger::hasDroneGpsTime() const
{
    return _hasDroneGpsTime && (_lastDroneTimeReceivedMs > 0) &&
           ((QDateTime::currentMSecsSinceEpoch() - _lastDroneTimeReceivedMs) < kDroneTimeTimeoutMs);
}

qint64 CompanyCsvLogger::currentDroneTimeMs() const
{
    return droneTimeAt(QDateTime::currentMSecsSinceEpoch());
}

QString CompanyCsvLogger::timeSource() const
{
    if (!_hasDroneGpsTime) {
        return QStringLiteral("PC");
    }
    return hasDroneGpsTime() ? QStringLiteral("DRONE") : QStringLiteral("DRONE (held)");
}

void CompanyCsvLogger::_noteDroneTime(qint64 droneMs)
{
    constexpr qint64 kStepMs = 500;
    constexpr qsizetype kSamples = 30;
    constexpr qsizetype kLateSamples = 20;
    constexpr qint64 kLateSpreadMs = 200;

    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    const qint64 offsetMs = droneMs - nowMs;
    if (_hasDroneGpsTime && (offsetMs < (_droneClockOffsetMs - kStepMs))) {
        // Usually held up on the way, such as after a dropout. One of the clocks was changed only if it stays like this.
        _lateClockOffsets.append(offsetMs);
        if (_lateClockOffsets.size() > kLateSamples) {
            _lateClockOffsets.removeFirst();
        }
        const auto [lowest, highest] = std::minmax_element(_lateClockOffsets.cbegin(), _lateClockOffsets.cend());
        if ((_lateClockOffsets.size() < kLateSamples) || ((*highest - *lowest) > kLateSpreadMs)) {
            return;
        }
        _clockOffsets = _lateClockOffsets;
    } else {
        // No message can arrive before it was sent
        if (_hasDroneGpsTime && (offsetMs > (_droneClockOffsetMs + kStepMs))) {
            _clockOffsets.clear();
        }
        _clockOffsets.append(offsetMs);
        if (_clockOffsets.size() > kSamples) {
            _clockOffsets.removeFirst();
        }
    }
    _lateClockOffsets.clear();

    // The message that was fastest on its way shows the drone's clock best
    _droneClockOffsetMs = *std::max_element(_clockOffsets.cbegin(), _clockOffsets.cend());
    _lastDroneTimeReceivedMs = nowMs;
    _hasDroneGpsTime = true;
    _clockSilenceTimer.start(kDroneTimeTimeoutMs + 100);
    if ((nowMs - _lastDroneTimeSignalEmittedMs) >= 100) {
        _lastDroneTimeSignalEmittedMs = nowMs;
        emit droneTimeChanged();
    }
}

void CompanyCsvLogger::_forgetDroneTime()
{
    _hasDroneGpsTime = false;
    _droneClockOffsetMs = 0;
    _lastDroneTimeReceivedMs = 0;
    _clockOffsets.clear();
    _lateClockOffsets.clear();
}

qint64 CompanyCsvLogger::snapshotTimeMs()
{
    // One shutter press reaches the camera, the PC screen grab and the loggers within a few milliseconds
    constexpr qint64 kSamePressMs = 200;
    if (!_snapshotTimeAge.isValid() || (_snapshotTimeAge.elapsed() > kSamePressMs)) {
        _snapshotTimeMs = currentDroneTimeMs();
        _snapshotTimeAge.start();
    }
    return _snapshotTimeMs;
}

bool CompanyCsvLogger::snapshotTakenRecently() const
{
    constexpr qint64 kPhotoReportDelayMs = 2000;
    return _snapshotTimeAge.isValid() && (_snapshotTimeAge.elapsed() < kPhotoReportDelayMs);
}

QString CompanyCsvLogger::snapshotFileStamp()
{
    return QDateTime::fromMSecsSinceEpoch(snapshotTimeMs(), QTimeZone::UTC)
        .toString(QStringLiteral("yyyyMMdd_HHmmss_zzz"));
}

QString CompanyCsvLogger::formattedHmsMs() const
{
    const qint64 tMs = currentDroneTimeMs();
    const QDateTime dt = QDateTime::fromMSecsSinceEpoch(tMs, QTimeZone::UTC);
    return dt.toString(QStringLiteral("HH:mm:ss:zzz"));
}

QString CompanyCsvLogger::droneUtcTimestamp() const
{
    const qint64 tMs = currentDroneTimeMs();
    const QDateTime dt = QDateTime::fromMSecsSinceEpoch(tMs, QTimeZone::UTC);
    return dt.toString(QStringLiteral("yyyy-MM-dd HH:mm:ss.zzz Z"));
}

void CompanyCsvLogger::setLoggingActive(bool active)
{
    if (_loggingActive == active) {
        return;
    }

    _loggingActive = active;
    emit loggingActiveChanged(_loggingActive);

    // Keep QGC core mavlinkSettings in sync for operators expecting standard QGC logging
    SettingsManager *sm = SettingsManager::instance();
    if (sm && sm->mavlinkSettings() && sm->mavlinkSettings()->saveCsvTelemetry()) {
        sm->mavlinkSettings()->saveCsvTelemetry()->setRawValue(_loggingActive);
    }

    if (_loggingActive) {
        startLogging();
    } else {
        stopLogging();
    }
}

void CompanyCsvLogger::setLoggingRateHz(int rateHz)
{
    if (rateHz < 1) rateHz = 1;
    if (rateHz > 50) rateHz = 50;

    if (_loggingRateHz != rateHz) {
        _loggingRateHz = rateHz;
        emit loggingRateHzChanged(_loggingRateHz);
        if (_timer.isActive()) {
            _timer.setInterval(1000 / _loggingRateHz);
        }
    }
}

void CompanyCsvLogger::startLogging()
{
    if (!_loggingActive) {
        _loggingActive = true;
        emit loggingActiveChanged(_loggingActive);
    }

    _initializeTelemetryCsv();
    _timer.setInterval(1000 / _loggingRateHz);
    _timer.start();

    qCDebug(CompanyCsvLoggerLog) << "Telemetry CSV logging started at" << _loggingRateHz << "Hz";
}

void CompanyCsvLogger::stopLogging()
{
    _timer.stop();
    _closeTelemetryCsv();

    if (_loggingActive) {
        _loggingActive = false;
        emit loggingActiveChanged(_loggingActive);
    }

    qCDebug(CompanyCsvLoggerLog) << "Telemetry CSV logging stopped";
}

void CompanyCsvLogger::startNewFile()
{
    if (!_loggingActive || !_csvFile.isOpen()) {
        return;
    }
    _closeTelemetryCsv();
    _initializeTelemetryCsv();
}

void CompanyCsvLogger::openLogFolder()
{
    const QString path = logSavePath();
    QDir dir(path);
    if (!dir.exists()) {
        dir.mkpath(QStringLiteral("."));
    }
    QDesktopServices::openUrl(QUrl::fromLocalFile(path));
}

void CompanyCsvLogger::_onActiveVehicleChanged(Vehicle *vehicle)
{
    _disconnectVehicle();
    if (vehicle) {
        _connectVehicle(vehicle);
    }
}

void CompanyCsvLogger::_connectVehicle(Vehicle *vehicle)
{
    if (!vehicle) {
        return;
    }
    _currentVehicle = vehicle;
    for (QElapsedTimer* const heard : {&_autopilotHeard, &_gimbalHeard, &_gimbalRatesHeard, &_laserHeard,
                                       &_downwardHeard}) {
        heard->invalidate();
    }
    _laserComponent = -1;
    _obstacleComponent = -1;
    if (_clockVehicleId != vehicle->id()) {
        _clockVehicleId = vehicle->id();
        _forgetDroneTime();
    }
    connect(_currentVehicle, &Vehicle::mavlinkMessageReceived,
            this, &CompanyCsvLogger::_onMavlinkMessageReceived);
    connect(_currentVehicle.data(), &QObject::destroyed, this, [this]() {
        _disconnectVehicle();
    });

    qCDebug(CompanyCsvLoggerLog) << "Connected to Vehicle ID:" << vehicle->id();

    if (!_loggingActive) {
        startLogging();
    }
}

void CompanyCsvLogger::_disconnectVehicle()
{
    if (_currentVehicle) {
        disconnect(_currentVehicle, &Vehicle::mavlinkMessageReceived,
                   this, &CompanyCsvLogger::_onMavlinkMessageReceived);
        _currentVehicle = nullptr;
    }
    // The drone's time goes on until another drone connects
    _lastDroneTimeReceivedMs = 0;
    emit droneTimeChanged();
}

QString CompanyCsvLogger::_droneDataAge() const
{
    return _autopilotHeard.isValid() ? QString::number(_autopilotHeard.elapsed()) : QStringLiteral("N/A");
}

CompanyCsvLogger::GimbalReading CompanyCsvLogger::_gimbalReading() const
{
    // A gimbal reports through the drone or, on a network of its own, to its payload adapter
    const CompanyPayloadInterface* const payload = CompanyPayloadInterface::instance();
    const qint64 linkAgeMs = _gimbalHeard.isValid() ? _gimbalHeard.elapsed() : -1;
    const qint64 payloadAgeMs = (payload && !payload->isSimulation()) ? payload->gimbalAgeMs() : -1;

    GimbalReading reading;
    reading.ageMs = ((linkAgeMs < 0) || (payloadAgeMs < 0)) ? std::max(linkAgeMs, payloadAgeMs)
                                                            : std::min(linkAgeMs, payloadAgeMs);
    if (isLive(_gimbalHeard)) {
        reading.pitch = _lastGimbalPitch;
        reading.roll = _lastGimbalRoll;
        reading.yaw = lastGimbalYaw();
        reading.bodyYaw = lastGimbalBodyYaw();
    } else if ((payloadAgeMs >= 0) && (payloadAgeMs < kLiveMs)) {
        const double heading = (_currentVehicle && _currentVehicle->heading())
            ? _currentVehicle->heading()->rawValue().toDouble() : qQNaN();
        reading.pitch = payload->pitch();
        reading.roll = payload->roll();
        reading.bodyYaw = std::remainder(static_cast<double>(payload->yaw()), 360.0);
        reading.yaw = std::remainder(reading.bodyYaw + heading, 360.0);
    }
    return reading;
}

double CompanyCsvLogger::_laserDistance() const
{
    const CompanyPayloadInterface* const payload = CompanyPayloadInterface::instance();
    if (payload && !payload->isSimulation() && payload->lrfValid() && (payload->lrfDistance() > 0.01f)) {
        return payload->lrfDistance();
    }
    // A sensor that also looks sideways measures obstacles around the drone, not along the camera's view
    const bool isObstacleSensor = (_laserComponent >= 0) && (_laserComponent == _obstacleComponent);
    return (isLive(_laserHeard) && !isObstacleSensor && (_lastLrfDistance > 0.01)) ? _lastLrfDistance : qQNaN();
}

QString CompanyCsvLogger::_zoomText() const
{
    // Zoom follows from the field of view, which the camera has to report first
    const CompanyPayloadInterface* const payload = CompanyPayloadInterface::instance();
    const bool known = payload && !payload->isSimulation() && payload->cameraConnected() && (payload->fov() > 0.1f);
    return numberText(known ? payload->zoom() : qQNaN(), 2);
}

bool CompanyCsvLogger::_hasGpsFix() const
{
    VehicleGPSFactGroup* const gps =
        _currentVehicle ? qobject_cast<VehicleGPSFactGroup*>(_currentVehicle->gpsFactGroup()) : nullptr;
    return gps && gps->lock() && (gps->lock()->rawValue().toInt() >= GPS_FIX_TYPE_2D_FIX);
}

QString CompanyCsvLogger::_closingColumns() const
{
    const CompanyPayloadInterface* const instance = CompanyPayloadInterface::instance();
    const CompanyPayloadInterface* const payload = (instance && !instance->isSimulation()) ? instance : nullptr;
    const qint64 gimbalAgeMs = _gimbalReading().ageMs;
    const double pressureAltM = _hasBaroPressure ? CompanyDataOutput::pressureAltitudeM(_lastBaroPressure) : qQNaN();
    const double downwardM = (isLive(_downwardHeard) && (_lastDownwardDistance > 0.01)) ? _lastDownwardDistance
                                                                                       : qQNaN();
    return QStringList({
        _droneDataAge(),
        (gimbalAgeMs < 0) ? QStringLiteral("N/A") : QString::number(gimbalAgeMs),
        cellText(payload ? payload->gimbalError() : QString()),
        // "36.5 °C" without its unit
        cellText(payload ? payload->gimbalTemperature().section(u' ', 0, 0) : QString()),
        cellText(payload ? payload->gimbalMotorStatus() : QString()),
        numberText(pressureAltM, 1),
        numberText(downwardM, 2),
    }).join(u',');
}

void CompanyCsvLogger::_onMavlinkMessageReceived(const mavlink_message_t &message)
{
    bool sensorUpdated = false;

    if (_currentVehicle && message.compid == _currentVehicle->defaultComponentId()) {
        _autopilotHeard.start();
    }

    // Gimbals and other devices on the link report sensors and clocks of their own under the drone's system ID
    switch (message.msgid) {
    case MAVLINK_MSG_ID_SYSTEM_TIME:
    case MAVLINK_MSG_ID_GPS_RAW_INT:
    case MAVLINK_MSG_ID_SCALED_PRESSURE:
    case MAVLINK_MSG_ID_RAW_IMU:
    case MAVLINK_MSG_ID_SCALED_IMU:
    case MAVLINK_MSG_ID_HIGHRES_IMU:
    case MAVLINK_MSG_ID_VIBRATION:
    case MAVLINK_MSG_ID_POWER_STATUS:
    case MAVLINK_MSG_ID_SYS_STATUS:
        if (_currentVehicle && message.compid != _currentVehicle->defaultComponentId()) {
            return;
        }
        break;
    default:
        break;
    }

    switch (message.msgid) {
    case MAVLINK_MSG_ID_SYSTEM_TIME: {
        mavlink_system_time_t st{};
        mavlink_msg_system_time_decode(&message, &st);
        if (st.time_unix_usec > 1000000000000000ULL) {
            _noteDroneTime(static_cast<qint64>(st.time_unix_usec / 1000ULL));
        }
        break;
    }
    case MAVLINK_MSG_ID_GPS_RAW_INT: {
        mavlink_gps_raw_int_t gps{};
        mavlink_msg_gps_raw_int_decode(&message, &gps);
        if (gps.time_usec > 1000000000000000ULL) {
            _noteDroneTime(static_cast<qint64>(gps.time_usec / 1000ULL));
        }
        break;
    }
    case MAVLINK_MSG_ID_SCALED_PRESSURE: {
        mavlink_scaled_pressure_t p{};
        mavlink_msg_scaled_pressure_decode(&message, &p);
        _lastBaroPressure = p.press_abs;
        _hasBaroPressure = true;
        _lastBaroTempC = static_cast<double>(p.temperature) * 0.01;
        _hasBaroTemp = true;
        sensorUpdated = true;
        break;
    }
    case MAVLINK_MSG_ID_RAW_IMU: {
        mavlink_raw_imu_t imu{};
        mavlink_msg_raw_imu_decode(&message, &imu);
        _lastMagX = imu.xmag;
        _lastMagY = imu.ymag;
        _lastMagZ = imu.zmag;
        _hasMag = true;
        _lastAccX = imu.xacc;
        _lastAccY = imu.yacc;
        _lastAccZ = imu.zacc;
        _lastGyroX = static_cast<double>(imu.xgyro) * 0.001 * 57.2957795;
        _lastGyroY = static_cast<double>(imu.ygyro) * 0.001 * 57.2957795;
        _lastGyroZ = static_cast<double>(imu.zgyro) * 0.001 * 57.2957795;
        _hasImu = true;
        sensorUpdated = true;
        break;
    }
    case MAVLINK_MSG_ID_SCALED_IMU: {
        mavlink_scaled_imu_t simu{};
        mavlink_msg_scaled_imu_decode(&message, &simu);
        _lastMagX = simu.xmag;
        _lastMagY = simu.ymag;
        _lastMagZ = simu.zmag;
        _hasMag = true;
        _lastAccX = simu.xacc;
        _lastAccY = simu.yacc;
        _lastAccZ = simu.zacc;
        _lastGyroX = static_cast<double>(simu.xgyro) * 0.001 * 57.2957795;
        _lastGyroY = static_cast<double>(simu.ygyro) * 0.001 * 57.2957795;
        _lastGyroZ = static_cast<double>(simu.zgyro) * 0.001 * 57.2957795;
        _hasImu = true;
        sensorUpdated = true;
        break;
    }
    case MAVLINK_MSG_ID_HIGHRES_IMU: {
        mavlink_highres_imu_t himu{};
        mavlink_msg_highres_imu_decode(&message, &himu);
        if (himu.fields_updated & 0x003F) {
            _lastAccX = static_cast<double>(himu.xacc) * (1000.0 / 9.80665);
            _lastAccY = static_cast<double>(himu.yacc) * (1000.0 / 9.80665);
            _lastAccZ = static_cast<double>(himu.zacc) * (1000.0 / 9.80665);
            _lastGyroX = static_cast<double>(himu.xgyro) * 57.2957795;
            _lastGyroY = static_cast<double>(himu.ygyro) * 57.2957795;
            _lastGyroZ = static_cast<double>(himu.zgyro) * 57.2957795;
            _hasImu = true;
        }
        if (himu.fields_updated & 0x01C0) {
            _lastMagX = himu.xmag * 1000.0;
            _lastMagY = himu.ymag * 1000.0;
            _lastMagZ = himu.zmag * 1000.0;
            _hasMag = true;
            sensorUpdated = true;
        }
        if (himu.fields_updated & 0x0200) {
            _lastBaroPressure = himu.abs_pressure;
            _hasBaroPressure = true;
            _lastBaroTempC = himu.temperature;
            _hasBaroTemp = true;
            sensorUpdated = true;
        }
        break;
    }
    case MAVLINK_MSG_ID_VIBRATION: {
        mavlink_vibration_t vibe{};
        mavlink_msg_vibration_decode(&message, &vibe);
        _lastVibeX = vibe.vibration_x;
        _lastVibeY = vibe.vibration_y;
        _lastVibeZ = vibe.vibration_z;
        _lastClip0 = vibe.clipping_0;
        _lastClip1 = vibe.clipping_1;
        _lastClip2 = vibe.clipping_2;
        _hasVibe = true;
        break;
    }
    case MAVLINK_MSG_ID_POWER_STATUS: {
        mavlink_power_status_t ps{};
        mavlink_msg_power_status_decode(&message, &ps);
        _lastVccV = static_cast<double>(ps.Vcc) * 0.001;
        _hasPowerStatus = true;
        break;
    }
    case MAVLINK_MSG_ID_SYS_STATUS: {
        mavlink_sys_status_t ss{};
        mavlink_msg_sys_status_decode(&message, &ss);
        _lastCpuLoadPct = static_cast<double>(ss.load) * 0.1;
        _hasCpuLoad = true;
        break;
    }
    case MAVLINK_MSG_ID_SERVO_OUTPUT_RAW: {
        mavlink_servo_output_raw_t srv{};
        mavlink_msg_servo_output_raw_decode(&message, &srv);
        _lastMotorPwm[0] = srv.servo1_raw;
        _lastMotorPwm[1] = srv.servo2_raw;
        _lastMotorPwm[2] = srv.servo3_raw;
        _lastMotorPwm[3] = srv.servo4_raw;
        _hasMotors = true;
        break;
    }
    case MAVLINK_MSG_ID_RC_CHANNELS: {
        mavlink_rc_channels_t rc{};
        mavlink_msg_rc_channels_decode(&message, &rc);
        _lastRcPwm[0] = rc.chan1_raw;
        _lastRcPwm[1] = rc.chan2_raw;
        _lastRcPwm[2] = rc.chan3_raw;
        _lastRcPwm[3] = rc.chan4_raw;
        _hasRc = true;
        break;
    }
    case MAVLINK_MSG_ID_RANGEFINDER: {
        mavlink_rangefinder_t rf{};
        mavlink_msg_rangefinder_decode(&message, &rf);
        // The autopilot uses this message for its height sensor only
        if (_currentVehicle && (message.compid == _currentVehicle->defaultComponentId())) {
            _lastDownwardDistance = rf.distance;
            _downwardHeard.start();
        } else {
            _lastLrfDistance = rf.distance;
            _hasLrfDistance = true;
            _laserComponent = -1;
            _laserHeard.start();
        }
        sensorUpdated = true;
        break;
    }
    case MAVLINK_MSG_ID_DISTANCE_SENSOR: {
        mavlink_distance_sensor_t ds{};
        mavlink_msg_distance_sensor_decode(&message, &ds);
        if (ds.orientation == MAV_SENSOR_ROTATION_PITCH_270) {
            _lastDownwardDistance = ds.current_distance * 0.01;
            _downwardHeard.start();
            sensorUpdated = true;
        } else if (ds.orientation == MAV_SENSOR_ROTATION_NONE) {
            _lastLrfDistance = ds.current_distance * 0.01;
            _hasLrfDistance = true;
            _laserComponent = message.compid;
            _laserHeard.start();
            sensorUpdated = true;
        } else if (ds.orientation <= MAV_SENSOR_ROTATION_YAW_315) {
            _obstacleComponent = message.compid;
        }
        break;
    }
    case MAVLINK_MSG_ID_MOUNT_STATUS: {
        mavlink_mount_status_t ms{};
        mavlink_msg_mount_status_decode(&message, &ms);
        _lastGimbalPitch = ms.pointing_a * 0.01;
        _lastGimbalRoll  = ms.pointing_b * 0.01;
        _lastGimbalYaw   = ms.pointing_c * 0.01;
        _lastGimbalYawInBodyFrame = true;
        _hasGimbalAttitude = true;
        _lastGimbalAttitudeMs = QDateTime::currentMSecsSinceEpoch();
        _gimbalHeard.start();
        sensorUpdated = true;
        break;
    }
    case MAVLINK_MSG_ID_GIMBAL_DEVICE_ATTITUDE_STATUS: {
        mavlink_gimbal_device_attitude_status_t gas{};
        mavlink_msg_gimbal_device_attitude_status_decode(&message, &gas);
        float rollRad = 0.0f;
        float pitchRad = 0.0f;
        float yawRad = 0.0f;
        mavlink_quaternion_to_euler(gas.q, &rollRad, &pitchRad, &yawRad);
        constexpr double kRadToDeg = 180.0 / 3.14159265358979323846;
        _lastGimbalRoll  = static_cast<double>(rollRad) * kRadToDeg;
        _lastGimbalPitch = static_cast<double>(pitchRad) * kRadToDeg;
        _lastGimbalYaw   = static_cast<double>(yawRad) * kRadToDeg;
        if (gas.flags & GIMBAL_DEVICE_FLAGS_YAW_IN_VEHICLE_FRAME) {
            _lastGimbalYawInBodyFrame = true;
        } else if (gas.flags & GIMBAL_DEVICE_FLAGS_YAW_IN_EARTH_FRAME) {
            _lastGimbalYawInBodyFrame = false;
        } else {
            // Older gimbals set neither frame flag; yaw lock then implies the earth frame
            _lastGimbalYawInBodyFrame = !(gas.flags & GIMBAL_DEVICE_FLAGS_YAW_LOCK);
        }
        if (std::isfinite(gas.angular_velocity_x) && std::isfinite(gas.angular_velocity_y) && std::isfinite(gas.angular_velocity_z)) {
            _lastGimbalRollRate  = static_cast<double>(gas.angular_velocity_x) * kRadToDeg;
            _lastGimbalPitchRate = static_cast<double>(gas.angular_velocity_y) * kRadToDeg;
            _lastGimbalYawRate   = static_cast<double>(gas.angular_velocity_z) * kRadToDeg;
            _hasGimbalRates = true;
            _gimbalRatesHeard.start();
        }
        _hasGimbalAttitude = true;
        _lastGimbalAttitudeMs = QDateTime::currentMSecsSinceEpoch();
        _gimbalHeard.start();
        sensorUpdated = true;
        break;
    }
    default:
        break;
    }

    if (sensorUpdated) {
        const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
        if (nowMs - _lastSensorsSignalEmittedMs >= 100) {
            _lastSensorsSignalEmittedMs = nowMs;
            emit rawSensorsChanged();
        }
    }
}

void CompanyCsvLogger::_initializeTelemetryCsv()
{
    if (_csvFile.isOpen()) {
        return;
    }

    const QString dirPath = logSavePath();
    QDir dir(dirPath);
    if (!dir.exists()) {
        dir.mkpath(QStringLiteral("."));
    }

    const QString nowStr = QDateTime::currentDateTimeUtc().toString("yyyy-MM-dd_HH-mm-ss");
    const int sysId = _currentVehicle ? _currentVehicle->id() : 1;
#ifdef IZI_PRODUCT_TETHERED
    _currentLogFileName = QStringLiteral("%1_vehicle%2_tether_telemetry.csv").arg(nowStr).arg(sysId);
#else
    _currentLogFileName = QStringLiteral("%1_vehicle%2_chandipur_telemetry.csv").arg(nowStr).arg(sysId);
#endif

    _csvFile.setFileName(dir.absoluteFilePath(_currentLogFileName));
    if (!_csvFile.open(QIODevice::WriteOnly | QIODevice::Text | QIODevice::Append)) {
        qCWarning(CompanyCsvLoggerLog) << "Failed to open CSV file:" << _csvFile.fileName();
        return;
    }

    _csvStream.setDevice(&_csvFile);
    _writeHeader();

    // Open companion ArduPilot DataFlash .bin file alongside CSV
    QString binFileName = _currentLogFileName;
    if (binFileName.endsWith(QStringLiteral(".csv"))) {
        binFileName.chop(4);
    }
    binFileName += QStringLiteral(".bin");
    _binFile.setFileName(dir.absoluteFilePath(binFileName));
    if (_binFile.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        _writeBinFmtHeaders();
    } else {
        qCWarning(CompanyCsvLoggerLog) << "Failed to open BIN file:" << _binFile.fileName();
    }

    _samplesLogged = 0;
    emit samplesLoggedChanged(_samplesLogged);
    emit currentLogFileNameChanged(_currentLogFileName);

    qCDebug(CompanyCsvLoggerLog) << "Opened CSV/BIN telemetry log:" << _csvFile.fileName();
}

void CompanyCsvLogger::_closeTelemetryCsv()
{
    if (_csvFile.isOpen()) {
        _csvStream.flush();
        _csvFile.close();
        qCDebug(CompanyCsvLoggerLog) << "Closed CSV telemetry log. Total samples:" << _samplesLogged;
    }
    if (_binFile.isOpen()) {
        _binFile.flush();
        _binFile.close();
    }
}

namespace {

#pragma pack(push, 1)
struct DfHeader {
    uint8_t head1 = 0xA3;
    uint8_t head2 = 0x95;
    uint8_t msgid = 0;
};

struct DfFmt {
    DfHeader hdr{0xA3, 0x95, 0x80};
    uint8_t type = 0;
    uint8_t length = 0;
    char name[4]{};
    char format[16]{};
    char labels[64]{};
};

struct DfGps {
    DfHeader hdr{0xA3, 0x95, 130};
    uint64_t timeUs = 0;
    uint8_t status = 0;
    uint8_t nSats = 0;
    int32_t lat = 0;
    int32_t lng = 0;
    float alt = 0.0f;
    float altRel = 0.0f;
    float hdop = 0.0f;
    float vdop = 0.0f;
};

struct DfAtt {
    DfHeader hdr{0xA3, 0x95, 131};
    uint64_t timeUs = 0;
    float roll = 0.0f;
    float pitch = 0.0f;
    float yaw = 0.0f;
};

struct DfMnt {
    DfHeader hdr{0xA3, 0x95, 132};
    uint64_t timeUs = 0;
    float roll = 0.0f;
    float pitch = 0.0f;
    float yaw = 0.0f;
};

struct DfRfnd {
    DfHeader hdr{0xA3, 0x95, 133};
    uint64_t timeUs = 0;
    float dist = 0.0f;
    uint8_t stat = 0;
};

struct DfBaro {
    DfHeader hdr{0xA3, 0x95, 134};
    uint64_t timeUs = 0;
    float alt = 0.0f;
    float press = 0.0f;
};

struct DfMag {
    DfHeader hdr{0xA3, 0x95, 135};
    uint64_t timeUs = 0;
    float magX = 0.0f;
    float magY = 0.0f;
    float magZ = 0.0f;
};

struct DfCam {
    DfHeader hdr{0xA3, 0x95, 136};
    uint64_t timeUs = 0;
    float fov = 0.0f;
};

struct DfMsg {
    DfHeader hdr{0xA3, 0x95, 137};
    uint64_t timeUs = 0;
    char message[64]{};
};

#ifdef IZI_PRODUCT_TETHERED
struct DfTeth {
    DfHeader hdr{0xA3, 0x95, 138};
    uint64_t timeUs = 0;
    float tension = 0.0f;
    float length = 0.0f;
    float volt = 0.0f;
    float curr = 0.0f;
    float temp = 0.0f;
};
#endif
#pragma pack(pop)

static_assert(sizeof(DfFmt)  == 89, "DfFmt size mismatch");
static_assert(sizeof(DfGps)  == 37, "DfGps size mismatch");
static_assert(sizeof(DfAtt)  == 23, "DfAtt size mismatch");
static_assert(sizeof(DfMnt)  == 23, "DfMnt size mismatch");
static_assert(sizeof(DfRfnd) == 16, "DfRfnd size mismatch");
static_assert(sizeof(DfBaro) == 19, "DfBaro size mismatch");
static_assert(sizeof(DfMag)  == 23, "DfMag size mismatch");
static_assert(sizeof(DfCam)  == 15, "DfCam size mismatch");
static_assert(sizeof(DfMsg)  == 75, "DfMsg size mismatch");

void writeFmtRecord(QFile &file, uint8_t type, uint8_t length, const char *name, const char *fmt, const char *labels)
{
    DfFmt rec{};
    rec.type = type;
    rec.length = length;
    std::memcpy(rec.name, name, std::min(std::strlen(name), sizeof(rec.name)));
    std::memcpy(rec.format, fmt, std::min(std::strlen(fmt), sizeof(rec.format)));
    std::memcpy(rec.labels, labels, std::min(std::strlen(labels), sizeof(rec.labels)));
    file.write(reinterpret_cast<const char *>(&rec), sizeof(rec));
}

} // namespace

uint64_t CompanyCsvLogger::_currentBinTimeUs() const
{
    const qint64 nowUs = currentDroneTimeMs() * 1000LL;
    return (nowUs > 0) ? static_cast<uint64_t>(nowUs)
                       : static_cast<uint64_t>(QDateTime::currentMSecsSinceEpoch() * 1000LL);
}

void CompanyCsvLogger::_writeBinFmtHeaders()
{
    if (!_binFile.isOpen()) {
        return;
    }
    writeFmtRecord(_binFile, 128, sizeof(DfFmt),  "FMT",  "BBnNZ",     "Type,Length,Name,Format,Columns");
    writeFmtRecord(_binFile, 130, sizeof(DfGps),  "GPS",  "QBBLLffff", "TimeUS,Status,NSats,Lat,Lng,Alt,AltRel,HDop,VDop");
    writeFmtRecord(_binFile, 131, sizeof(DfAtt),  "ATT",  "Qfff",      "TimeUS,Roll,Pitch,Yaw");
    writeFmtRecord(_binFile, 132, sizeof(DfMnt),  "MNT",  "Qfff",      "TimeUS,Roll,Pitch,Yaw");
    writeFmtRecord(_binFile, 133, sizeof(DfRfnd), "RFND", "QfB",       "TimeUS,Dist,Stat");
    writeFmtRecord(_binFile, 134, sizeof(DfBaro), "BARO", "Qff",       "TimeUS,Alt,Press");
    writeFmtRecord(_binFile, 135, sizeof(DfMag),  "MAG",  "Qfff",      "TimeUS,MagX,MagY,MagZ");
    writeFmtRecord(_binFile, 136, sizeof(DfCam),  "CAM",  "Qf",        "TimeUS,FOV");
    writeFmtRecord(_binFile, 137, sizeof(DfMsg),  "MSG",  "QZ",        "TimeUS,Message");
#ifdef IZI_PRODUCT_TETHERED
    writeFmtRecord(_binFile, 138, sizeof(DfTeth), "TETH", "Qfffff",    "TimeUS,Tension,Length,Volt,Curr,Temp");
#endif
    _binFile.flush();
}

void CompanyCsvLogger::_writeBinMsg(uint64_t timeUs, const QString &message)
{
    if (!_binFile.isOpen()) {
        return;
    }
    DfMsg pkt{};
    pkt.timeUs = timeUs;
    const QByteArray utf8 = message.toUtf8();
    const size_t copyLen = std::min(static_cast<size_t>(utf8.size()), sizeof(pkt.message) - 1);
    std::memcpy(pkt.message, utf8.constData(), copyLen);
    _binFile.write(reinterpret_cast<const char *>(&pkt), sizeof(pkt));
}

void CompanyCsvLogger::_writeHeader()
{
    if (!_csvFile.isOpen()) {
        return;
    }

    _csvStream << "Timestamp,"
               << "Event,"
               << "FlightMode,"
               << "Armed,"
               << "Latitude_deg,"
               << "Longitude_deg,"
               << "AltAMSL_m,"
               << "AltRel_m,"
               << "GroundSpeed_mps,"
               << "Airspeed_mps,"
               << "ClimbRate_mps,"
               << "GPSFixType,"
               << "Satellites,"
               << "HDOP,"
               << "VDOP,"
               << "BatteryVoltage_V,"
               << "BatteryCurrent_A,"
               << "BatteryPercent,"
               << "Pitch_deg,"
               << "Roll_deg,"
               << "Yaw_deg,"
               << "GimbalPitch_deg,"
               << "GimbalRoll_deg,"
               << "GimbalYaw_deg,"
               << "GimbalRelYaw_deg,"
               << "GimbalPitchRate_dps,"
               << "GimbalRollRate_dps,"
               << "GimbalYawRate_dps,"
               << "GimbalMode,"
               << "GimbalStabilized,"
               << "Zoom_x,"
               << "FocalLength_mm,"
               << "FOV_deg,"
               << "HFOV_deg,"
               << "VFOV_deg,"
               << "DFOV_deg,"
               << "SwathWidth_m,"
               << "SwathHeight_m,"
               << "LiveGSD_cm_px,"
               << "ActiveSensor,"
               << "ThermalPalette,"
               << "PayloadRecording,"
               << "LRF_Distance_m,"
               << "TargetLat_deg,"
               << "TargetLon_deg,"
               << "BaroPressure_hPa,"
               << "BaroTemp_C,"
               << "MagX_mG,"
               << "MagY_mG,"
               << "MagZ_mG,"
               << "GPSWeek,"
               << "GPSTow_s,"
               << "BatteryConsumed_mAh,"
               << "AccX_mG,"
               << "AccY_mG,"
               << "AccZ_mG,"
               << "GyroX_dps,"
               << "GyroY_dps,"
               << "GyroZ_dps,"
               << "VibeX,"
               << "VibeY,"
               << "VibeZ,"
               << "Clip0,"
               << "Clip1,"
               << "Clip2,"
               << "Vcc_V,"
               << "CpuLoad_pct,"
               << "Motor1_pwm,"
               << "Motor2_pwm,"
               << "Motor3_pwm,"
               << "Motor4_pwm,"
               << "RC1_pwm,"
               << "RC2_pwm,"
               << "RC3_pwm,"
               << "RC4_pwm,"
#ifdef IZI_PRODUCT_TETHERED
               << "TetherTension_N,"
               << "TetherLength_m,"
               << "StationVoltage_V,"
               << "StationCurrent_A,"
               << "DrumTemp_C,"
               << "WinchStatus,"
#endif
               << "EventDetails,"
               // As in _closingColumns()
               << "DroneDataAge_ms,"
               << "GimbalDataAge_ms,"
               << "GimbalError,"
               << "GimbalTemp_C,"
               << "GimbalMotorStatus,"
               << "PressureAlt_m,"
               << "DownwardDistance_m\n";
    _csvStream.flush();
}

void CompanyCsvLogger::_onPeriodicTimeout()
{
    if (!_loggingActive || !_csvFile.isOpen()) {
        return;
    }

    // PERF-04 Safety Guard: Halt logging if drive has less than 200 MB free
    static int checkCounter = 0;
    if (++checkCounter % 10 == 0) { // Check storage health periodically every 10 samples
        const QStorageInfo storage(_csvFile.fileName());
        if (storage.isValid()) {
            constexpr qint64 minFreeBytes = 200 * 1024 * 1024; // 200 MB
            if (storage.bytesAvailable() < minFreeBytes) {
                const double freeMb = static_cast<double>(storage.bytesAvailable()) / (1024.0 * 1024.0);
                qCWarning(CompanyCsvLoggerLog) << "Low disk space (" << freeMb << "MB). Stopping CSV telemetry logging.";
                stopLogging();
                return;
            }
        }
    }

    _writeTelemetryRow();
}

void CompanyCsvLogger::_writeTelemetryRow()
{
    if (!_currentVehicle) {
        return;
    }

    const qint64 droneUtcMs = currentDroneTimeMs();
    const QString nowIso = QDateTime::fromMSecsSinceEpoch(droneUtcMs, QTimeZone::UTC)
                               .toString(QStringLiteral("yyyy-MM-ddTHH:mm:ss.zzzZ"));
    const double gpsTotalSec = (static_cast<double>(droneUtcMs) / 1000.0) - 315964800.0 + 18.0;
    const int gpsWeekVal = (gpsTotalSec > 0.0) ? static_cast<int>(std::floor(gpsTotalSec / 604800.0)) : 0;
    const double gpsTowVal = (gpsTotalSec > 0.0) ? (gpsTotalSec - static_cast<double>(gpsWeekVal) * 604800.0) : 0.0;
    const QString gpsWeekStr = (gpsWeekVal > 0) ? QString::number(gpsWeekVal) : QStringLiteral("N/A");
    const QString gpsTowStr  = (gpsWeekVal > 0) ? QString::number(gpsTowVal, 'f', 3) : QStringLiteral("N/A");

    // 1. GPS Coordinates (defensive check against fake zeros)
    const QGeoCoordinate coord = _currentVehicle->coordinate();
    QString latStr = QStringLiteral("N/A");
    QString lonStr = QStringLiteral("N/A");
    if (coord.isValid() && (std::abs(coord.latitude()) > 0.000001 || std::abs(coord.longitude()) > 0.000001)) {
        latStr = QString::number(coord.latitude(), 'f', 6);
        lonStr = QString::number(coord.longitude(), 'f', 6);
    }

    // 2. Altitudes
    const double amsl = _currentVehicle->altitudeAMSL() ? _currentVehicle->altitudeAMSL()->rawValue().toDouble() : 0.0;
    const double rel  = _currentVehicle->altitudeRelative() ? _currentVehicle->altitudeRelative()->rawValue().toDouble() : 0.0;
    // Without a fix the autopilot sends a height that is not above sea level
    const QString amslStr = numberText(_hasGpsFix() ? amsl : qQNaN(), 1);
    const QString relStr  = QString::number(rel, 'f', 1);

    // 3. Satellites, GPS Fix Type & DOP
    int sats = 0;
    int fixLock = 0;
    double hdop = 99.0;
    double vdop = 99.0;
    VehicleGPSFactGroup *gpsGroup = qobject_cast<VehicleGPSFactGroup*>(_currentVehicle->gpsFactGroup());
    if (gpsGroup) {
        if (gpsGroup->count()) {
            sats = gpsGroup->count()->rawValue().toInt();
        }
        if (gpsGroup->lock()) {
            fixLock = gpsGroup->lock()->rawValue().toInt();
        }
        if (gpsGroup->hdop()) {
            hdop = gpsGroup->hdop()->rawValue().toDouble();
        }
        if (gpsGroup->vdop()) {
            vdop = gpsGroup->vdop()->rawValue().toDouble();
        }
    }
    QString gpsFixStr = QStringLiteral("No Fix");
    switch (fixLock) {
    case 2: gpsFixStr = QStringLiteral("2D"); break;
    case 3: gpsFixStr = QStringLiteral("3D"); break;
    case 4: gpsFixStr = QStringLiteral("DGPS"); break;
    case 5: gpsFixStr = QStringLiteral("RTK Float"); break;
    case 6: gpsFixStr = QStringLiteral("RTK Fixed"); break;
    default: break;
    }
    const QString satsStr = (sats > 0) ? QString::number(sats) : QStringLiteral("0");
    const QString hdopStr = (hdop < 90.0) ? QString::number(hdop, 'f', 2) : QStringLiteral("N/A");
    const QString vdopStr = (vdop < 90.0) ? QString::number(vdop, 'f', 2) : QStringLiteral("N/A");

    // 4. Autopilot Attitude
    const double pitch = _currentVehicle->pitch() ? _currentVehicle->pitch()->rawValue().toDouble() : 0.0;
    const double roll  = _currentVehicle->roll() ? _currentVehicle->roll()->rawValue().toDouble() : 0.0;
    const double yaw   = _currentVehicle->heading() ? _currentVehicle->heading()->rawValue().toDouble() : 0.0;
    const QString pitchStr = QString::number(pitch, 'f', 1);
    const QString rollStr  = QString::number(roll, 'f', 1);
    const QString yawStr   = QString::number(yaw, 'f', 1);

    // 5. Gimbal Attitude
    const GimbalReading gimbal = _gimbalReading();
    const QString gPitchStr = numberText(gimbal.pitch, 2);
    const QString gRollStr  = numberText(gimbal.roll, 2);
    const QString gYawStr   = numberText(gimbal.yaw, 2);

    // 6. LRF Distance
    const double laserM = _laserDistance();
    const QString lrfStr = numberText(laserM, 2);

    // 7. Barometer Absolute Pressure
    const QString baroStr = _hasBaroPressure ? QString::number(_lastBaroPressure, 'f', 2) : QStringLiteral("N/A");

    // 8. Magnetometer Tri-axial Field
    const QString magXStr = _hasMag ? QString::number(_lastMagX, 'f', 1) : QStringLiteral("N/A");
    const QString magYStr = _hasMag ? QString::number(_lastMagY, 'f', 1) : QStringLiteral("N/A");
    const QString magZStr = _hasMag ? QString::number(_lastMagZ, 'f', 1) : QStringLiteral("N/A");

    // 9. Camera, Gimbal Rates, Full FOV/Swath/GSD & Target Geolocation
    double hfovDeg = 0.0;
    QString fovStr = QStringLiteral("N/A");
    QString hfovStr = QStringLiteral("N/A");
    QString vfovStr = QStringLiteral("N/A");
    QString dfovStr = QStringLiteral("N/A");
    QString swathWStr = QStringLiteral("N/A");
    QString swathHStr = QStringLiteral("N/A");
    QString liveGsdStr = QStringLiteral("N/A");
    QString gimbalModeStr = QStringLiteral("N/A");
    QString gimbalStabStr = QStringLiteral("N/A");
    const QString zoomStr = _zoomText();
    QString focalStr = QStringLiteral("N/A");
    QString sensorStr = QStringLiteral("N/A");
    QString thermalPalStr = QStringLiteral("N/A");
    QString payloadRecStr = QStringLiteral("0");

    bool fovReported = false;
    if (CompanyPayloadInterface *payload = CompanyPayloadInterface::instance()) {
        if (payload->fov() > 0.1f) {
            hfovDeg = static_cast<double>(payload->fov());
            // The adapter keeps its last FOV after the camera link drops
            fovReported = payload->cameraConnected();
        }
        gimbalModeStr = payload->gimbalStatus().isEmpty() ? QStringLiteral("N/A") : payload->gimbalStatus();
        gimbalStabStr = stabilizedText(payload);
        if (payload->focalLength() > 0.01f) {
            focalStr = QString::number(payload->focalLength(), 'f', 1);
        }
        sensorStr = payload->activeSensor().isEmpty() ? QStringLiteral("N/A") : payload->activeSensor();
        thermalPalStr = payload->thermalPalette().isEmpty() ? QStringLiteral("N/A") : payload->thermalPalette();
        payloadRecStr = payload->isRecording() ? QStringLiteral("1") : QStringLiteral("0");
    }
    if (hfovDeg <= 0.1) {
        VideoManager *vm = VideoManager::instance();
        if (vm && vm->hfov() > 1.0) {
            hfovDeg = vm->hfov();
            fovReported = true;
        }
    }
    if (hfovDeg <= 0.1) {
        const double z = (CompanyPayloadInterface::instance() && CompanyPayloadInterface::instance()->zoom() > 0.1f)
            ? static_cast<double>(CompanyPayloadInterface::instance()->zoom())
            : 1.0;
        const bool isIr = sensorStr.contains(QStringLiteral("IR"), Qt::CaseInsensitive)
                       || sensorStr.contains(QStringLiteral("THERMAL"), Qt::CaseInsensitive);
        hfovDeg = (isIr ? 24.0 : 67.4) / z;
    }
    if (hfovDeg > 0.1 && hfovDeg < 179.0) {
        constexpr double kDegToRad = 3.14159265358979323846 / 180.0;
        constexpr double kRadToDeg = 180.0 / 3.14159265358979323846;
        const bool isIr = sensorStr.contains(QStringLiteral("IR"), Qt::CaseInsensitive)
                       || sensorStr.contains(QStringLiteral("THERMAL"), Qt::CaseInsensitive);
        const double aspect = isIr ? (4.0 / 3.0) : (16.0 / 9.0);
        const double hPx = isIr ? 640.0 : 1920.0;
        const double tanHalfH = std::tan(hfovDeg * 0.5 * kDegToRad);
        const double tanHalfV = tanHalfH / aspect;
        const double vfovDeg = 2.0 * std::atan(tanHalfV) * kRadToDeg;
        const double dfovDeg = 2.0 * std::atan(std::hypot(tanHalfH, tanHalfV)) * kRadToDeg;
        fovStr  = QString::number(hfovDeg, 'f', 1);
        hfovStr = QString::number(hfovDeg, 'f', 1);
        vfovStr = QString::number(vfovDeg, 'f', 1);
        dfovStr = QString::number(dfovDeg, 'f', 1);

        const double agl = (rel > 0.5) ? rel : 0.0;
        if (agl > 0.5) {
            const double swathW = 2.0 * agl * tanHalfH;
            const double swathH = 2.0 * agl * tanHalfV;
            const double gsdCmPx = (swathW / hPx) * 100.0;
            swathWStr  = QString::number(swathW, 'f', 1);
            swathHStr  = QString::number(swathH, 'f', 1);
            liveGsdStr = QString::number(gsdCmPx, 'f', 2);
        }
    }

    // Gimbal Relative Yaw & Angular Rates
    const bool hasRates = _hasGimbalRates && isLive(_gimbalRatesHeard);
    const QString gRelYawStr = numberText(gimbal.bodyYaw, 2);
    const QString gPitchRateStr = numberText(hasRates ? _lastGimbalPitchRate : qQNaN(), 2);
    const QString gRollRateStr  = numberText(hasRates ? _lastGimbalRollRate : qQNaN(), 2);
    const QString gYawRateStr   = numberText(hasRates ? _lastGimbalYawRate : qQNaN(), 2);

    // Target Geolocation (from LRF slant range or AGL + gimbal pitch/yaw)
    QString targetLatStr = QStringLiteral("N/A");
    QString targetLonStr = QStringLiteral("N/A");
    const bool aimKnown = std::isfinite(gimbal.pitch) && std::isfinite(gimbal.yaw);
    if (aimKnown && coord.isValid() &&
        (std::abs(coord.latitude()) > 0.000001 || std::abs(coord.longitude()) > 0.000001)) {
        const double gPitchVal = gimbal.pitch;
        const double gYawVal = gimbal.yaw;
        double groundDistM = -1.0;
        constexpr double kDegToRad = 3.14159265358979323846 / 180.0;
        if (std::isfinite(laserM)) {
            groundDistM = laserM * std::cos(std::abs(gPitchVal) * kDegToRad);
        } else if (rel > 1.0 && gPitchVal < -5.0) {
            const double depRad = std::abs(gPitchVal) * kDegToRad;
            groundDistM = (depRad >= 1.55) ? 0.0 : (rel / std::tan(depRad));
            if (groundDistM > 5000.0) groundDistM = -1.0;
        }
        if (groundDistM >= 0.0) {
            const QGeoCoordinate targetCoord = coord.atDistanceAndAzimuth(groundDistM, gYawVal);
            if (targetCoord.isValid()) {
                targetLatStr = QString::number(targetCoord.latitude(), 'f', 6);
                targetLonStr = QString::number(targetCoord.longitude(), 'f', 6);
            }
        }
    }

    // 10. Flight Mode, Armed, Speed & Battery
    const QString modeStr = _currentVehicle->flightMode();
    const QString armedStr = _currentVehicle->armed() ? QStringLiteral("1") : QStringLiteral("0");
    const QString gSpdStr = _currentVehicle->groundSpeed()
        ? QString::number(_currentVehicle->groundSpeed()->rawValue().toDouble(), 'f', 2)
        : QStringLiteral("N/A");
    const QString aSpdStr = _currentVehicle->airSpeed()
        ? QString::number(_currentVehicle->airSpeed()->rawValue().toDouble(), 'f', 2)
        : QStringLiteral("N/A");
    const QString climbStr = _currentVehicle->climbRate()
        ? QString::number(_currentVehicle->climbRate()->rawValue().toDouble(), 'f', 2)
        : QStringLiteral("N/A");

    QString batVoltStr = QStringLiteral("N/A");
    QString batCurrStr = QStringLiteral("N/A");
    QString batPctStr = QStringLiteral("N/A");
    QString batMahStr = QStringLiteral("N/A");
    if (QmlObjectListModel *bats = _currentVehicle->batteries(); bats && bats->count() > 0) {
        if (auto *bat0 = qobject_cast<BatteryFactGroup *>(bats->get(0))) {
            if (bat0->voltage() && !std::isnan(bat0->voltage()->rawValue().toDouble())) {
                batVoltStr = QString::number(bat0->voltage()->rawValue().toDouble(), 'f', 2);
            }
            if (bat0->current() && !std::isnan(bat0->current()->rawValue().toDouble())) {
                batCurrStr = QString::number(bat0->current()->rawValue().toDouble(), 'f', 2);
            }
            if (bat0->percentRemaining() && !std::isnan(bat0->percentRemaining()->rawValue().toDouble())) {
                batPctStr = QString::number(bat0->percentRemaining()->rawValue().toDouble(), 'f', 0);
            }
            if (bat0->mahConsumed() && !std::isnan(bat0->mahConsumed()->rawValue().toDouble())) {
                batMahStr = QString::number(bat0->mahConsumed()->rawValue().toDouble(), 'f', 0);
            }
        }
    }

    const QString baroTempStr = _hasBaroTemp ? QString::number(_lastBaroTempC, 'f', 1) : QStringLiteral("N/A");
    const QString accXStr  = _hasImu ? QString::number(_lastAccX, 'f', 1) : QStringLiteral("N/A");
    const QString accYStr  = _hasImu ? QString::number(_lastAccY, 'f', 1) : QStringLiteral("N/A");
    const QString accZStr  = _hasImu ? QString::number(_lastAccZ, 'f', 1) : QStringLiteral("N/A");
    const QString gyroXStr = _hasImu ? QString::number(_lastGyroX, 'f', 2) : QStringLiteral("N/A");
    const QString gyroYStr = _hasImu ? QString::number(_lastGyroY, 'f', 2) : QStringLiteral("N/A");
    const QString gyroZStr = _hasImu ? QString::number(_lastGyroZ, 'f', 2) : QStringLiteral("N/A");
    const QString vibeXStr = _hasVibe ? QString::number(_lastVibeX, 'f', 2) : QStringLiteral("N/A");
    const QString vibeYStr = _hasVibe ? QString::number(_lastVibeY, 'f', 2) : QStringLiteral("N/A");
    const QString vibeZStr = _hasVibe ? QString::number(_lastVibeZ, 'f', 2) : QStringLiteral("N/A");
    const QString clip0Str = _hasVibe ? QString::number(_lastClip0) : QStringLiteral("N/A");
    const QString clip1Str = _hasVibe ? QString::number(_lastClip1) : QStringLiteral("N/A");
    const QString clip2Str = _hasVibe ? QString::number(_lastClip2) : QStringLiteral("N/A");
    const QString vccStr   = _hasPowerStatus ? QString::number(_lastVccV, 'f', 2) : QStringLiteral("N/A");
    const QString cpuStr   = _hasCpuLoad ? QString::number(_lastCpuLoadPct, 'f', 1) : QStringLiteral("N/A");
    const QString m1Str    = _hasMotors ? QString::number(_lastMotorPwm[0]) : QStringLiteral("N/A");
    const QString m2Str    = _hasMotors ? QString::number(_lastMotorPwm[1]) : QStringLiteral("N/A");
    const QString m3Str    = _hasMotors ? QString::number(_lastMotorPwm[2]) : QStringLiteral("N/A");
    const QString m4Str    = _hasMotors ? QString::number(_lastMotorPwm[3]) : QStringLiteral("N/A");
    const QString rc1Str   = _hasRc ? QString::number(_lastRcPwm[0]) : QStringLiteral("N/A");
    const QString rc2Str   = _hasRc ? QString::number(_lastRcPwm[1]) : QStringLiteral("N/A");
    const QString rc3Str   = _hasRc ? QString::number(_lastRcPwm[2]) : QStringLiteral("N/A");
    const QString rc4Str   = _hasRc ? QString::number(_lastRcPwm[3]) : QStringLiteral("N/A");

    _csvStream << nowIso << ","
               << "TELEMETRY,"
               << modeStr << ","
               << armedStr << ","
               << latStr << ","
               << lonStr << ","
               << amslStr << ","
               << relStr << ","
               << gSpdStr << ","
               << aSpdStr << ","
               << climbStr << ","
               << gpsFixStr << ","
               << satsStr << ","
               << hdopStr << ","
               << vdopStr << ","
               << batVoltStr << ","
               << batCurrStr << ","
               << batPctStr << ","
               << pitchStr << ","
               << rollStr << ","
               << yawStr << ","
               << gPitchStr << ","
               << gRollStr << ","
               << gYawStr << ","
               << gRelYawStr << ","
               << gPitchRateStr << ","
               << gRollRateStr << ","
               << gYawRateStr << ","
               << gimbalModeStr << ","
               << gimbalStabStr << ","
               << zoomStr << ","
               << focalStr << ","
               << fovStr << ","
               << hfovStr << ","
               << vfovStr << ","
               << dfovStr << ","
               << swathWStr << ","
               << swathHStr << ","
               << liveGsdStr << ","
               << sensorStr << ","
               << thermalPalStr << ","
               << payloadRecStr << ","
               << lrfStr << ","
               << targetLatStr << ","
               << targetLonStr << ","
               << baroStr << ","
               << baroTempStr << ","
               << magXStr << ","
               << magYStr << ","
               << magZStr << ","
               << gpsWeekStr << ","
               << gpsTowStr << ","
               << batMahStr << ","
               << accXStr << ","
               << accYStr << ","
               << accZStr << ","
               << gyroXStr << ","
               << gyroYStr << ","
               << gyroZStr << ","
               << vibeXStr << ","
               << vibeYStr << ","
               << vibeZStr << ","
               << clip0Str << ","
               << clip1Str << ","
               << clip2Str << ","
               << vccStr << ","
               << cpuStr << ","
               << m1Str << ","
               << m2Str << ","
               << m3Str << ","
               << m4Str << ","
               << rc1Str << ","
               << rc2Str << ","
               << rc3Str << ","
               << rc4Str << ",";

#ifdef IZI_PRODUCT_TETHERED
    SafeTManager *safeT = SafeTManager::instance();
    const QString tensionStr = safeT ? QString::number(safeT->tensionN(), 'f', 1) : QStringLiteral("0.0");
    const QString lengthStr  = safeT ? QString::number(safeT->tetherLengthM(), 'f', 1) : QStringLiteral("0.0");
    const QString voltStr    = safeT ? QString::number(safeT->stationVoltageV(), 'f', 1) : QStringLiteral("0.0");
    const QString currStr    = safeT ? QString::number(safeT->stationCurrentA(), 'f', 2) : QStringLiteral("0.0");
    const QString tempStr    = safeT ? QString::number(safeT->drumTempC(), 'f', 1) : QStringLiteral("0.0");
    const QString winchStr   = safeT ? safeT->winchStatus() : QStringLiteral("N/A");

    _csvStream << tensionStr << ","
               << lengthStr << ","
               << voltStr << ","
               << currStr << ","
               << tempStr << ","
               << winchStr << ",";
#endif

    _csvStream << modeStr << "," << _closingColumns() << "\n";
    _csvStream.flush();

    // Write matching binary records to DataFlash .bin file
    if (_binFile.isOpen()) {
        const uint64_t timeUs = _currentBinTimeUs();
        const bool validCoord = coord.isValid() && (std::abs(coord.latitude()) > 0.000001 || std::abs(coord.longitude()) > 0.000001);

        DfGps gpsPkt{};
        gpsPkt.timeUs = timeUs;
        gpsPkt.status = validCoord ? 3 : 0;
        gpsPkt.nSats  = static_cast<uint8_t>(std::clamp(sats, 0, 255));
        gpsPkt.lat    = validCoord ? static_cast<int32_t>(std::llround(coord.latitude() * 1e7)) : 0;
        gpsPkt.lng    = validCoord ? static_cast<int32_t>(std::llround(coord.longitude() * 1e7)) : 0;
        gpsPkt.alt    = static_cast<float>(amsl);
        gpsPkt.altRel = static_cast<float>(rel);
        gpsPkt.hdop   = (hdop < 90.0) ? static_cast<float>(hdop) : 0.0f;
        gpsPkt.vdop   = (vdop < 90.0) ? static_cast<float>(vdop) : 0.0f;
        _binFile.write(reinterpret_cast<const char *>(&gpsPkt), sizeof(gpsPkt));

        DfAtt attPkt{};
        attPkt.timeUs = timeUs;
        attPkt.roll   = static_cast<float>(roll);
        attPkt.pitch  = static_cast<float>(pitch);
        attPkt.yaw    = static_cast<float>(yaw);
        _binFile.write(reinterpret_cast<const char *>(&attPkt), sizeof(attPkt));

        if (hasGimbalAttitude() || CompanyPayloadInterface::instance()) {
            DfMnt mntPkt{};
            mntPkt.timeUs = timeUs;
            mntPkt.roll   = static_cast<float>(lastGimbalRoll());
            mntPkt.pitch  = static_cast<float>(lastGimbalPitch());
            mntPkt.yaw    = static_cast<float>(lastGimbalYaw());
            _binFile.write(reinterpret_cast<const char *>(&mntPkt), sizeof(mntPkt));
        }

        if (hasLrfDistance()) {
            DfRfnd rfndPkt{};
            rfndPkt.timeUs = timeUs;
            rfndPkt.dist   = static_cast<float>(lastLrfDistance());
            rfndPkt.stat   = 4;
            _binFile.write(reinterpret_cast<const char *>(&rfndPkt), sizeof(rfndPkt));
        }

        if (_hasBaroPressure) {
            DfBaro baroPkt{};
            baroPkt.timeUs = timeUs;
            baroPkt.alt    = static_cast<float>(rel);
            baroPkt.press  = static_cast<float>(_lastBaroPressure * 100.0); // hPa -> Pa
            _binFile.write(reinterpret_cast<const char *>(&baroPkt), sizeof(baroPkt));
        }

        if (_hasMag) {
            DfMag magPkt{};
            magPkt.timeUs = timeUs;
            magPkt.magX   = static_cast<float>(_lastMagX);
            magPkt.magY   = static_cast<float>(_lastMagY);
            magPkt.magZ   = static_cast<float>(_lastMagZ);
            _binFile.write(reinterpret_cast<const char *>(&magPkt), sizeof(magPkt));
        }

        if (fovStr != QStringLiteral("N/A")) {
            DfCam camPkt{};
            camPkt.timeUs = timeUs;
            camPkt.fov    = fovStr.toFloat();
            _binFile.write(reinterpret_cast<const char *>(&camPkt), sizeof(camPkt));
        }

#ifdef IZI_PRODUCT_TETHERED
        if (safeT) {
            DfTeth tethPkt{};
            tethPkt.timeUs  = timeUs;
            tethPkt.tension = safeT->tensionN();
            tethPkt.length  = safeT->tetherLengthM();
            tethPkt.volt    = safeT->stationVoltageV();
            tethPkt.curr    = safeT->stationCurrentA();
            tethPkt.temp    = safeT->drumTempC();
            _binFile.write(reinterpret_cast<const char *>(&tethPkt), sizeof(tethPkt));
        }
#endif

        if ((_samplesLogged % qMax(1, _loggingRateHz)) == 0) {
            _writeBinMsg(timeUs, QStringLiteral("MODE:%1").arg(modeStr));
        }
        _binFile.flush();
    }

    _samplesLogged++;
    emit samplesLoggedChanged(_samplesLogged);

    // Mirror GCS-only gimbal/FOV/LRF/target parameters back to autopilot .bin DataFlash log
    // NaN marks a value as unavailable so it is left out of the .bin instead of being recorded as a real zero
    const double unavailable = std::nan("");
    _mirrorPayloadToAutopilotBin(
        droneUtcMs,
        gimbal.pitch,
        gimbal.roll,
        gimbal.yaw,
        gimbal.bodyYaw,
        hasRates ? _lastGimbalPitchRate : unavailable,
        hasRates ? _lastGimbalRollRate  : unavailable,
        hasRates ? _lastGimbalYawRate   : unavailable,
        zoomStr   != QStringLiteral("N/A") ? zoomStr.toDouble()   : unavailable,
        focalStr  != QStringLiteral("N/A") ? focalStr.toDouble()  : unavailable,
        hfovStr   != QStringLiteral("N/A") ? hfovStr.toDouble()   : unavailable,
        vfovStr   != QStringLiteral("N/A") ? vfovStr.toDouble()   : unavailable,
        dfovStr   != QStringLiteral("N/A") ? dfovStr.toDouble()   : unavailable,
        fovReported,
        swathWStr != QStringLiteral("N/A") ? swathWStr.toDouble() : unavailable,
        swathHStr != QStringLiteral("N/A") ? swathHStr.toDouble() : unavailable,
        liveGsdStr != QStringLiteral("N/A") ? liveGsdStr.toDouble() : unavailable,
        laserM,
        targetLatStr != QStringLiteral("N/A") ? targetLatStr.toDouble() : unavailable,
        targetLonStr != QStringLiteral("N/A") ? targetLonStr.toDouble() : unavailable);
}

void CompanyCsvLogger::_sendStatusTextToVehicle(const QString &text)
{
    if (!_currentVehicle || text.isEmpty()) {
        return;
    }
    VehicleLinkManager *vlm = _currentVehicle->vehicleLinkManager();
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

    mavlink_statustext_t st{};
    st.severity = MAV_SEVERITY_INFO;
    const QByteArray bytes = text.toLatin1();
    std::memcpy(st.text, bytes.constData(), std::min<size_t>(bytes.size(), sizeof(st.text) - 1));
    mavlink_message_t msg{};
    mavlink_msg_statustext_encode_chan(sysId, compId, chan, &msg, &st);
    _currentVehicle->sendMessageOnLinkThreadSafe(link.get(), msg);
}

void CompanyCsvLogger::_mirrorPayloadToAutopilotBin(qint64 droneUtcMs, double gPitch, double gRoll, double gYaw, double gRelYaw,
                                                    double gPitchRate, double gRollRate, double gYawRate,
                                                    double zoom, double focalMm,
                                                    double hfov, double vfov, double dfov, bool fovReported,
                                                    double swathW, double swathH, double liveGsd,
                                                    double lrfM, double targetLat, double targetLon)
{
    if (!_currentVehicle) {
        return;
    }
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    if ((nowMs - _lastBinMirrorMs) < 1000) {
        return;
    }
    _lastBinMirrorMs = nowMs;

    VehicleLinkManager *vlm = _currentVehicle->vehicleLinkManager();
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
    const uint32_t bootMs = static_cast<uint32_t>(nowMs & 0xFFFFFFFFULL);

    // 1. Send GIMBAL_DEVICE_ATTITUDE_STATUS so ArduPilot logs GMB1/MNT in .bin even for IP-only gimbals
    if (std::isfinite(gPitch) && std::isfinite(gRoll) && std::isfinite(gRelYaw)) {
        constexpr double kDegToRad = 3.14159265358979323846 / 180.0;
        const double cr = std::cos(gRoll * 0.5 * kDegToRad);
        const double sr = std::sin(gRoll * 0.5 * kDegToRad);
        const double cp = std::cos(gPitch * 0.5 * kDegToRad);
        const double sp = std::sin(gPitch * 0.5 * kDegToRad);
        const double cy = std::cos(gRelYaw * 0.5 * kDegToRad);
        const double sy = std::sin(gRelYaw * 0.5 * kDegToRad);
        mavlink_gimbal_device_attitude_status_t gas{};
        gas.target_system = static_cast<uint8_t>(_currentVehicle->id());
        gas.target_component = MAV_COMP_ID_AUTOPILOT1;
        gas.time_boot_ms = bootMs;
        gas.flags = GIMBAL_DEVICE_FLAGS_ROLL_LOCK | GIMBAL_DEVICE_FLAGS_PITCH_LOCK |
                    GIMBAL_DEVICE_FLAGS_YAW_IN_VEHICLE_FRAME;
        gas.q[0] = static_cast<float>(cr * cp * cy + sr * sp * sy);
        gas.q[1] = static_cast<float>(sr * cp * cy - cr * sp * sy);
        gas.q[2] = static_cast<float>(cr * sp * cy + sr * cp * sy);
        gas.q[3] = static_cast<float>(cr * cp * sy - sr * sp * cy);
        gas.angular_velocity_x = static_cast<float>(gRollRate * kDegToRad);
        gas.angular_velocity_y = static_cast<float>(gPitchRate * kDegToRad);
        gas.angular_velocity_z = static_cast<float>(gYawRate * kDegToRad);
        mavlink_message_t gasMsg{};
        mavlink_msg_gimbal_device_attitude_status_encode_chan(sysId, compId, chan, &gasMsg, &gas);
        _currentVehicle->sendMessageOnLinkThreadSafe(link.get(), gasMsg);
    }

    const bool hasTarget = std::isfinite(targetLat) && std::isfinite(targetLon) &&
                           ((std::abs(targetLat) > 0.0001) || (std::abs(targetLon) > 0.0001));

    // 2. Send NAMED_VALUE_FLOAT for gimbal, FOV, Swath, GSD, LRF & Target coordinates
    auto sendNamedFloat = [&](const char *name, double val) {
        if (!std::isfinite(val)) {
            return;
        }
        mavlink_named_value_float_t nvf{};
        nvf.time_boot_ms = bootMs;
        nvf.value = static_cast<float>(val);
        std::strncpy(nvf.name, name, sizeof(nvf.name) - 1);
        mavlink_message_t msg{};
        mavlink_msg_named_value_float_encode_chan(sysId, compId, chan, &msg, &nvf);
        _currentVehicle->sendMessageOnLinkThreadSafe(link.get(), msg);
    };
    sendNamedFloat("GMB_PIT", gPitch);
    sendNamedFloat("GMB_ROL", gRoll);
    sendNamedFloat("GMB_YAW", gYaw);
    sendNamedFloat("GMB_RYAW", gRelYaw);
    sendNamedFloat("GMB_PRT", gPitchRate);
    sendNamedFloat("GMB_RRT", gRollRate);
    sendNamedFloat("GMB_YRT", gYawRate);
    const CompanyPayloadInterface *payload = CompanyPayloadInterface::instance();
    if (payload) {
        sendNamedFloat("GMB_STAB", payload->isStabilized() ? 1.0 : 0.0);
        sendNamedFloat("CAM_REC", payload->isRecording() ? 1.0 : 0.0);
    }
    sendNamedFloat("CAM_ZOOM", zoom);
    sendNamedFloat("CAM_FOCL", focalMm);
    sendNamedFloat("CAM_HFOV", hfov);
    sendNamedFloat("CAM_VFOV", vfov);
    sendNamedFloat("CAM_DFOV", dfov);
    // 1 = reported live by the camera, 0 = estimated or last known value
    sendNamedFloat("CAM_FOVOK", fovReported ? 1.0 : 0.0);
    double irHfov = std::nan("");
    double irVfov = std::nan("");
    if (const VideoManager *vm = VideoManager::instance(); vm && (vm->thermalHfov() > 1.0)) {
        constexpr double kThermalAspect = 4.0 / 3.0;
        irHfov = vm->thermalHfov();
        irVfov = qRadiansToDegrees(2.0 * std::atan(std::tan(qDegreesToRadians(irHfov) * 0.5) / kThermalAspect));
    }
    sendNamedFloat("CAM_IRHF", irHfov);
    sendNamedFloat("CAM_IRVF", irVfov);
    sendNamedFloat("CAM_SWW", swathW);
    sendNamedFloat("CAM_SWH", swathH);
    sendNamedFloat("CAM_GSD", liveGsd);
    sendNamedFloat("LRF_DIST", lrfM);
    if (hasTarget) {
        sendNamedFloat("TGT_LAT", targetLat);
        sendNamedFloat("TGT_LON", targetLon);
    }

    // 3. Every 2s, send compact STATUSTEXT lines (<50 chars each) so ArduPilot writes
    //    gimbal, FOV, GSD, LRF, swath, and target geolocation into onboard .bin MSG table.
    if ((nowMs - _lastBinStatusTextMs) >= 2000) {
        _lastBinStatusTextMs = nowMs;
        // FlightLogAnalyzer only parses numeric fields, so unavailable values are written as 0 in these lines
        const auto textValue = [](double value, int decimals) {
            return QString::number(std::isfinite(value) ? value : 0.0, 'f', decimals);
        };
        _sendStatusTextToVehicle(QStringLiteral("IZI TIME %1")
                                     .arg(QDateTime::fromMSecsSinceEpoch(droneUtcMs, QTimeZone::UTC)
                                              .toString(QStringLiteral("yyyy-MM-ddTHH:mm:ss.zzzZ"))));

        const QString gmbFovLine = QStringLiteral("IZI GMB P%1 R%2 Y%3 F%4x%5 D%6 G%7")
            .arg(textValue(gPitch, 1))
            .arg(textValue(gRoll, 1))
            .arg(textValue(gYaw, 0))
            .arg(textValue(hfov, 1))
            .arg(textValue(vfov, 1))
            .arg(textValue(dfov, 1))
            .arg(textValue(liveGsd, 2));
        // Zeros here would be read back as a gimbal looking straight ahead
        if (std::isfinite(gPitch) && std::isfinite(gRoll) && std::isfinite(gYaw)) {
            _sendStatusTextToVehicle(gmbFovLine);
        }

        QString fovLine = QStringLiteral("IZI FOV H%1 V%2 D%3 %4")
            .arg(textValue(hfov, 1), textValue(vfov, 1), textValue(dfov, 1),
                 fovReported ? QStringLiteral("CAM") : QStringLiteral("EST"));
        if (std::isfinite(irHfov)) {
            fovLine += QStringLiteral(" IR%1x%2").arg(textValue(irHfov, 1), textValue(irVfov, 1));
        }
        _sendStatusTextToVehicle(fovLine);

        const QString tgtLine = hasTarget
            ? QStringLiteral("IZI TGT %1,%2 L%3 S%4x%5 Z%6")
                  .arg(textValue(targetLat, 5))
                  .arg(textValue(targetLon, 5))
                  .arg(textValue(lrfM, 0))
                  .arg(textValue(swathW, 0))
                  .arg(textValue(swathH, 0))
                  .arg(textValue(zoom, 1))
            : QStringLiteral("IZI TGT N/A L%1 S%2x%3 Z%4")
                  .arg(textValue(lrfM, 0))
                  .arg(textValue(swathW, 0))
                  .arg(textValue(swathH, 0))
                  .arg(textValue(zoom, 1));
        _sendStatusTextToVehicle(tgtLine);

        if (payload) {
            _sendStatusTextToVehicle(QStringLiteral("IZI PLD %1|%2|%3")
                                         .arg(payload->gimbalStatus(), payload->activeSensor(), payload->thermalPalette()));
        }
    }
}

void CompanyCsvLogger::logSnapshotEvent(const QString &fileName,
                                      double lat, double lon,
                                      double altAmsl, double altRel,
                                      double pitch, double roll, double yaw,
                                      double gimbalPitch, double gimbalRoll, double gimbalYaw,
                                      double fov,
                                      qint64 captureUtcMs)
{
    const qint64 droneUtcMs = (captureUtcMs > 0) ? captureUtcMs : snapshotTimeMs();
    const QString nowIso = QDateTime::fromMSecsSinceEpoch(droneUtcMs, QTimeZone::UTC)
                               .toString(QStringLiteral("yyyy-MM-ddTHH:mm:ss.zzzZ"));
    const double gpsTotalSec = (static_cast<double>(droneUtcMs) / 1000.0) - 315964800.0 + 18.0;
    const int gpsWeekVal = (gpsTotalSec > 0.0) ? static_cast<int>(std::floor(gpsTotalSec / 604800.0)) : 0;
    const double gpsTowVal = (gpsTotalSec > 0.0) ? (gpsTotalSec - static_cast<double>(gpsWeekVal) * 604800.0) : 0.0;
    const QString gpsWeekStr = (gpsWeekVal > 0) ? QString::number(gpsWeekVal) : QStringLiteral("N/A");
    const QString gpsTowStr  = (gpsWeekVal > 0) ? QString::number(gpsTowVal, 'f', 3) : QStringLiteral("N/A");

    const QString latStr = (std::abs(lat) > 0.000001) ? QString::number(lat, 'f', 6) : QStringLiteral("N/A");
    const QString lonStr = (std::abs(lon) > 0.000001) ? QString::number(lon, 'f', 6) : QStringLiteral("N/A");
    const QString amslStr = numberText(_hasGpsFix() ? altAmsl : qQNaN(), 1);
    const QString relStr  = !std::isnan(altRel) ? QString::number(altRel, 'f', 1) : QStringLiteral("N/A");
    const QString pitchStr = !std::isnan(pitch) ? QString::number(pitch, 'f', 1) : QStringLiteral("N/A");
    const QString rollStr  = !std::isnan(roll) ? QString::number(roll, 'f', 1) : QStringLiteral("N/A");
    const QString yawStr   = !std::isnan(yaw) ? QString::number(yaw, 'f', 1) : QStringLiteral("N/A");
    // Callers may pass angles kept from a gimbal that has gone silent, or simulated ones
    const bool gimbalLive = std::isfinite(_gimbalReading().pitch);
    const bool hasRates = _hasGimbalRates && isLive(_gimbalRatesHeard);
    const QString gPitchStr = numberText(gimbalLive ? gimbalPitch : qQNaN(), 2);
    const QString gRollStr  = numberText(gimbalLive ? gimbalRoll : qQNaN(), 2);
    const QString gYawStr   = numberText(gimbalLive ? gimbalYaw : qQNaN(), 2);
    const QString fovStr    = (fov > 1.0) ? QString::number(fov, 'f', 1) : QStringLiteral("N/A");

    // Write to continuous telemetry log if open
    if (_csvFile.isOpen()) {
        CompanyPayloadInterface *payload = CompanyPayloadInterface::instance();
        _csvStream << nowIso << ","
                   << "SNAPSHOT,"
                   << (_currentVehicle ? _currentVehicle->flightMode() : QStringLiteral("N/A")) << ","
                   << ((_currentVehicle && _currentVehicle->armed()) ? "1" : "0") << ","
                   << latStr << ","
                   << lonStr << ","
                   << amslStr << ","
                   << relStr << ","
                   << "N/A," // GroundSpeed_mps
                   << "N/A," // Airspeed_mps
                   << "N/A," // ClimbRate_mps
                   << "N/A," // GPSFixType
                   << "N/A," // Satellites
                   << "N/A," // HDOP
                   << "N/A," // VDOP
                   << "N/A," // BatteryVoltage_V
                   << "N/A," // BatteryCurrent_A
                   << "N/A," // BatteryPercent
                   << pitchStr << ","
                   << rollStr << ","
                   << yawStr << ","
                   << gPitchStr << ","
                   << gRollStr << ","
                   << gYawStr << ","
                   << "N/A," // GimbalRelYaw_deg
                   << numberText(hasRates ? _lastGimbalPitchRate : qQNaN(), 2) << ","
                   << numberText(hasRates ? _lastGimbalRollRate : qQNaN(), 2) << ","
                   << numberText(hasRates ? _lastGimbalYawRate : qQNaN(), 2) << ","
                   << (payload && !payload->gimbalStatus().isEmpty() ? payload->gimbalStatus() : QStringLiteral("N/A")) << ","
                   << stabilizedText(payload) << ","
                   << _zoomText() << ","
                   << (payload && payload->focalLength() > 0.01f ? QString::number(payload->focalLength(), 'f', 1) : QStringLiteral("N/A")) << ","
                   << fovStr << ","
                   << fovStr << "," // HFOV_deg
                   << "N/A," // VFOV_deg
                   << "N/A," // DFOV_deg
                   << "N/A," // SwathWidth_m
                   << "N/A," // SwathHeight_m
                   << "N/A," // LiveGSD_cm_px
                   << (payload && !payload->activeSensor().isEmpty() ? payload->activeSensor() : QStringLiteral("N/A")) << ","
                   << (payload && !payload->thermalPalette().isEmpty() ? payload->thermalPalette() : QStringLiteral("N/A")) << ","
                   << (payload && payload->isRecording() ? "1" : "0") << ","
                   << numberText(_laserDistance(), 2) << ","
                   << "N/A," // TargetLat_deg
                   << "N/A," // TargetLon_deg
                   << (_hasBaroPressure ? QString::number(_lastBaroPressure, 'f', 2) : "N/A") << ","
                   << (_hasBaroTemp ? QString::number(_lastBaroTempC, 'f', 1) : "N/A") << ","
                   << (_hasMag ? QString::number(_lastMagX, 'f', 1) : "N/A") << ","
                   << (_hasMag ? QString::number(_lastMagY, 'f', 1) : "N/A") << ","
                   << (_hasMag ? QString::number(_lastMagZ, 'f', 1) : "N/A") << ","
                   << gpsWeekStr << ","
                   << gpsTowStr << ","
                   << QString(23, QLatin1Char(','))
#ifdef IZI_PRODUCT_TETHERED
                   << ",,,,,," // empty tether fields
#endif
                   << fileName << "," << _closingColumns() << "\n";
        _csvStream.flush();
    }
    if (_binFile.isOpen()) {
        _writeBinMsg(_currentBinTimeUs(), QStringLiteral("SNAPSHOT:%1").arg(fileName));
        _binFile.flush();
    }
    // Split across lines because ArduPilot stores at most 50 characters per STATUSTEXT
    _sendStatusTextToVehicle(QStringLiteral("IZI SNAP TIME %1 F%2").arg(nowIso, fovStr));
    _sendStatusTextToVehicle(QStringLiteral("IZI SNAP FILE %1").arg(fileName));
    _sendStatusTextToVehicle(QStringLiteral("IZI SNAP POS %1,%2").arg(latStr, lonStr));

    // Trigger MAV_CMD_DO_DIGICAM_CONTROL so ArduPilot logs a native CAM/TRIG record in onboard .bin
    if (_currentVehicle && _dronePhotoCommand &&
        !fileName.contains(QStringLiteral("SPLASH"), Qt::CaseInsensitive)) {
        _currentVehicle->sendMavCommand(
            MAV_COMP_ID_AUTOPILOT1,
            MAV_CMD_DO_DIGICAM_CONTROL,
            false,
            0.0f, 0.0f, 0.0f, 0.0f, 1.0f);
    }

    // Record camera shutter event mark in PPK events.mrk when PPK logging is active
    if (PpkGpsLogger *ppk = PpkGpsLogger::instance(); ppk && ppk->isLogging()) {
        ppk->markEvent(fileName.isEmpty() ? QStringLiteral("SNAPSHOT") : fileName, droneUtcMs);
    }

    // Also append to dedicated snapshots_metadata.csv in photo save path
    SettingsManager *sm = SettingsManager::instance();
    const QString photoDir = (sm && sm->appSettings()) ? sm->appSettings()->photoSavePath() : logSavePath();
    QDir dir(photoDir);
    if (!dir.exists()) {
        dir.mkpath(QStringLiteral("."));
    }

    const QString metaFilePath = dir.absoluteFilePath(QStringLiteral("snapshots_metadata.csv"));
    const bool exists = QFile::exists(metaFilePath);
    QFile metaFile(metaFilePath);
    if (metaFile.open(QIODevice::WriteOnly | QIODevice::Append | QIODevice::Text)) {
        QTextStream metaStream(&metaFile);
        if (!exists) {
            metaStream << "Timestamp,Filename,Latitude_deg,Longitude_deg,AltAMSL_m,AltRel_m,"
                       << "Pitch_deg,Roll_deg,Yaw_deg,GimbalPitch_deg,GimbalRoll_deg,GimbalYaw_deg,FOV_deg\n";
        }
        metaStream << nowIso << ","
                   << fileName << ","
                   << latStr << ","
                   << lonStr << ","
                   << amslStr << ","
                   << relStr << ","
                   << pitchStr << ","
                   << rollStr << ","
                   << yawStr << ","
                   << gPitchStr << ","
                   << gRollStr << ","
                   << gYawStr << ","
                   << fovStr << "\n";
        metaStream.flush();
    }

    _eventsLogged++;
    emit eventsLoggedChanged(_eventsLogged);

    qCDebug(CompanyCsvLoggerLog) << "Logged snapshot event:" << fileName << "Lat:" << latStr << "Lon:" << lonStr;
}

void CompanyCsvLogger::logRecordStartEvent(const QString &fileName)
{
    const qint64 droneUtcMs = currentDroneTimeMs();
    const QString nowIso = QDateTime::fromMSecsSinceEpoch(droneUtcMs, QTimeZone::UTC)
                               .toString(QStringLiteral("yyyy-MM-ddTHH:mm:ss.zzzZ"));
    const double gpsTotalSec = (static_cast<double>(droneUtcMs) / 1000.0) - 315964800.0 + 18.0;
    const int gpsWeekVal = (gpsTotalSec > 0.0) ? static_cast<int>(std::floor(gpsTotalSec / 604800.0)) : 0;
    const double gpsTowVal = (gpsTotalSec > 0.0) ? (gpsTotalSec - static_cast<double>(gpsWeekVal) * 604800.0) : 0.0;
    const QString gpsWeekStr = (gpsWeekVal > 0) ? QString::number(gpsWeekVal) : QStringLiteral("N/A");
    const QString gpsTowStr  = (gpsWeekVal > 0) ? QString::number(gpsTowVal, 'f', 3) : QStringLiteral("N/A");

    if (_csvFile.isOpen()) {
        _csvStream << nowIso << ","
                   << "RECORD_START,"
                   << QString(48, QLatin1Char(','))
                   << gpsWeekStr << ","
                   << gpsTowStr << ","
                   << QString(23, QLatin1Char(','))
#ifdef IZI_PRODUCT_TETHERED
                   << ",,,,,," // empty tether fields
#endif
                   << "START: " << fileName << "," << _closingColumns() << "\n";
        _csvStream.flush();
    }
    if (_binFile.isOpen()) {
        _writeBinMsg(_currentBinTimeUs(), QStringLiteral("RECORD_START:%1").arg(fileName));
        _binFile.flush();
    }
    _sendStatusTextToVehicle(QStringLiteral("IZI REC_START %1").arg(fileName));

    _eventsLogged++;
    emit eventsLoggedChanged(_eventsLogged);
    qCDebug(CompanyCsvLoggerLog) << "Logged video record start event:" << fileName;
}

void CompanyCsvLogger::logRecordStopEvent(const QString &fileName, int durationSec)
{
    const qint64 droneUtcMs = currentDroneTimeMs();
    const QString nowIso = QDateTime::fromMSecsSinceEpoch(droneUtcMs, QTimeZone::UTC)
                               .toString(QStringLiteral("yyyy-MM-ddTHH:mm:ss.zzzZ"));
    const double gpsTotalSec = (static_cast<double>(droneUtcMs) / 1000.0) - 315964800.0 + 18.0;
    const int gpsWeekVal = (gpsTotalSec > 0.0) ? static_cast<int>(std::floor(gpsTotalSec / 604800.0)) : 0;
    const double gpsTowVal = (gpsTotalSec > 0.0) ? (gpsTotalSec - static_cast<double>(gpsWeekVal) * 604800.0) : 0.0;
    const QString gpsWeekStr = (gpsWeekVal > 0) ? QString::number(gpsWeekVal) : QStringLiteral("N/A");
    const QString gpsTowStr  = (gpsWeekVal > 0) ? QString::number(gpsTowVal, 'f', 3) : QStringLiteral("N/A");

    if (_csvFile.isOpen()) {
        _csvStream << nowIso << ","
                   << "RECORD_STOP,"
                   << QString(48, QLatin1Char(','))
                   << gpsWeekStr << ","
                   << gpsTowStr << ","
                   << QString(23, QLatin1Char(','))
#ifdef IZI_PRODUCT_TETHERED
                   << ",,,,,," // empty tether fields
#endif
                   << "STOP: " << fileName << " (duration: " << durationSec << "s)," << _closingColumns() << "\n";
        _csvStream.flush();
    }
    if (_binFile.isOpen()) {
        _writeBinMsg(_currentBinTimeUs(), QStringLiteral("RECORD_STOP:%1 (%2s)").arg(fileName).arg(durationSec));
        _binFile.flush();
    }
    _sendStatusTextToVehicle(QStringLiteral("IZI REC_STOP %1 %2s").arg(fileName).arg(durationSec));

    _eventsLogged++;
    emit eventsLoggedChanged(_eventsLogged);
    qCDebug(CompanyCsvLoggerLog) << "Logged video record stop event:" << fileName << "Duration:" << durationSec;
}

void CompanyCsvLogger::_onVideoImageFileChanged(const QString &imageFile)
{
    if (imageFile.isEmpty()) {
        return;
    }

    logVehicleSnapshot(QFileInfo(imageFile).fileName());
}

void CompanyCsvLogger::logVehicleSnapshot(const QString &fileName, qint64 captureUtcMs)
{
    double lat = 0.0;
    double lon = 0.0;
    double amsl = 0.0;
    double rel = 0.0;
    double pitch = 0.0;
    double roll = 0.0;
    double yaw = 0.0;
    double gPitch = std::nan("");
    double gRoll  = std::nan("");
    double gYaw   = std::nan("");
    double fov    = std::nan("");

    if (_currentVehicle) {
        const QGeoCoordinate coord = _currentVehicle->coordinate();
        if (coord.isValid()) {
            lat = coord.latitude();
            lon = coord.longitude();
        }
        if (_currentVehicle->altitudeAMSL()) amsl = _currentVehicle->altitudeAMSL()->rawValue().toDouble();
        if (_currentVehicle->altitudeRelative()) rel = _currentVehicle->altitudeRelative()->rawValue().toDouble();
        if (_currentVehicle->pitch()) pitch = _currentVehicle->pitch()->rawValue().toDouble();
        if (_currentVehicle->roll()) roll = _currentVehicle->roll()->rawValue().toDouble();
        if (_currentVehicle->heading()) yaw = _currentVehicle->heading()->rawValue().toDouble();

        const GimbalReading gimbal = _gimbalReading();
        gPitch = gimbal.pitch;
        gRoll = gimbal.roll;
        gYaw = gimbal.yaw;
    }

    VideoManager *vm = VideoManager::instance();
    if (vm && vm->hfov() > 1.0) {
        fov = vm->hfov();
    }

    logSnapshotEvent(fileName, lat, lon, amsl, rel, pitch, roll, yaw, gPitch, gRoll, gYaw, fov, captureUtcMs);
}

void CompanyCsvLogger::_onVideoRecordingChanged()
{
    VideoManager *vm = VideoManager::instance();
    if (!vm) {
        return;
    }

    if (vm->recording()) {
        _recordStartTimeMs = QDateTime::currentMSecsSinceEpoch();
        logRecordStartEvent(QStringLiteral("ActiveVideoStream"));
    } else {
        const qint64 durationSec = (_recordStartTimeMs > 0) ? ((QDateTime::currentMSecsSinceEpoch() - _recordStartTimeMs) / 1000) : 0;
        _recordStartTimeMs = 0;
        logRecordStopEvent(QStringLiteral("ActiveVideoStream"), static_cast<int>(durationSec));
    }
}
