#include "CompanyDataOutput.h"

#include <cmath>

#include <QtCore/QApplicationStatic>
#include <QtCore/QDateTime>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QJsonValue>
#include <QtNetwork/QHostAddress>

#include "CompanyCsvLogger.h"
#include "CompanyNetworkSettings.h"
#include "CompanyPayloadInterface.h"
#include "Gimbal.h"
#include "GimbalController.h"
#include "MultiVehicleManager.h"
#include "QGCLoggingCategory.h"
#include "QGCNetworkHelper.h"
#include "Vehicle.h"
#include "VehicleGPSFactGroup.h"
#include "VideoManager.h"

QGC_LOGGING_CATEGORY(CompanyDataOutputLog, "Company.DataOutput")

Q_APPLICATION_STATIC(CompanyDataOutput, _companyDataOutputInstance);

namespace {
constexpr qint64 kLiveMs = 3000;

/// Unknown values are null, so the receiver cannot take them for a real zero
QJsonValue numberOrNull(double value, bool known = true)
{
    return (known && std::isfinite(value)) ? QJsonValue(value) : QJsonValue(QJsonValue::Null);
}

double factValue(const Fact* fact)
{
    return fact ? fact->rawValue().toDouble() : qQNaN();
}
}  // namespace

CompanyDataOutput *CompanyDataOutput::instance()
{
    return _companyDataOutputInstance();
}

CompanyDataOutput::CompanyDataOutput(QObject *parent)
    : QObject(parent)
{
    _networkSettings = CompanyNetworkSettings::instance();

    // Connect to network settings changes
    if (_networkSettings) {
        connect(_networkSettings, &CompanyNetworkSettings::udpTelemetryEnabledChanged,
                this, &CompanyDataOutput::_onSettingsChanged);
        connect(_networkSettings, &CompanyNetworkSettings::udpTelemetryDestIPChanged,
                this, &CompanyDataOutput::_onSettingsChanged);
        connect(_networkSettings, &CompanyNetworkSettings::udpTelemetryDestPortChanged,
                this, &CompanyDataOutput::_onSettingsChanged);
        connect(_networkSettings, &CompanyNetworkSettings::udpTelemetryRateHzChanged,
                this, &CompanyDataOutput::_onSettingsChanged);
    }

    // Connect to vehicle lifecycle
    MultiVehicleManager *mvm = MultiVehicleManager::instance();
    if (mvm) {
        connect(mvm, &MultiVehicleManager::activeVehicleChanged,
                this, &CompanyDataOutput::_onActiveVehicleChanged);
        _onActiveVehicleChanged(mvm->activeVehicle());
    }

    // Configure periodic transmission timer
    connect(&_timer, &QTimer::timeout, this, &CompanyDataOutput::_onPeriodicTimeout);

    _onSettingsChanged();
    qCDebug(CompanyDataOutputLog) << "CompanyDataOutput initialized";
}

void CompanyDataOutput::_onActiveVehicleChanged(Vehicle *vehicle)
{
    if (_activeVehicle) {
        disconnect(_activeVehicle.data(), nullptr, this, nullptr);
    }
    _activeVehicle = vehicle;
    _forgetVehicleData();
    if (_activeVehicle) {
        connect(_activeVehicle.data(), &Vehicle::mavlinkMessageReceived, this, &CompanyDataOutput::_onVehicleMessage);
    }
    qCDebug(CompanyDataOutputLog) << "Active vehicle changed to:" << (vehicle ? vehicle->id() : 0);
}

void CompanyDataOutput::_forgetVehicleData()
{
    for (QElapsedTimer& received : _received) {
        received.invalidate();
    }
}

void CompanyDataOutput::_onVehicleMessage(const mavlink_message_t& message)
{
    const bool fromAutopilot = _activeVehicle && message.compid == _activeVehicle->defaultComponentId();
    switch (message.msgid) {
    case MAVLINK_MSG_ID_GLOBAL_POSITION_INT:
        if (fromAutopilot) {
            _received[Position].start();
        }
        break;
    case MAVLINK_MSG_ID_GPS_RAW_INT:
        if (fromAutopilot) {
            _received[Satellites].start();
        }
        break;
    case MAVLINK_MSG_ID_ATTITUDE:
    case MAVLINK_MSG_ID_ATTITUDE_QUATERNION:
        if (fromAutopilot) {
            _received[Attitude].start();
        }
        break;
    case MAVLINK_MSG_ID_SCALED_PRESSURE:
        if (fromAutopilot) {
            _received[Pressure].start();
        }
        break;
    case MAVLINK_MSG_ID_RAW_IMU:
    case MAVLINK_MSG_ID_SCALED_IMU:
        if (fromAutopilot) {
            _received[Magnetometer].start();
        }
        break;
    case MAVLINK_MSG_ID_HIGHRES_IMU:
        if (fromAutopilot) {
            const uint16_t fields = mavlink_msg_highres_imu_get_fields_updated(&message);
            if (fields & 0x01C0) {
                _received[Magnetometer].start();
            }
            if (fields & 0x0200) {
                _received[Pressure].start();
            }
        }
        break;
    case MAVLINK_MSG_ID_MOUNT_STATUS:
    case MAVLINK_MSG_ID_GIMBAL_DEVICE_ATTITUDE_STATUS:
        _gimbalOnVehicleLink = true;
        _received[GimbalAngles].start();
        break;
    case MAVLINK_MSG_ID_RANGEFINDER:
        _lrfDistanceM = mavlink_msg_rangefinder_get_distance(&message);
        _received[Rangefinder].start();
        break;
    case MAVLINK_MSG_ID_DISTANCE_SENSOR: {
        const uint8_t orientation = mavlink_msg_distance_sensor_get_orientation(&message);
        if (orientation == MAV_SENSOR_ROTATION_PITCH_270 || orientation == MAV_SENSOR_ROTATION_NONE) {
            _lrfDistanceM = mavlink_msg_distance_sensor_get_current_distance(&message) * 0.01;
            _received[Rangefinder].start();
        }
        break;
    }
    default:
        break;
    }
}

bool CompanyDataOutput::_live(Group group) const
{
    return _received[group].isValid() && _received[group].elapsed() < kLiveMs;
}

bool CompanyDataOutput::_describe(Group group, QJsonObject& object) const
{
    const bool known = _received[group].isValid();
    object[QStringLiteral("status")] = !known ? QStringLiteral("none")
                                              : (_live(group) ? QStringLiteral("live") : QStringLiteral("old"));
    object[QStringLiteral("age_ms")] = known ? QJsonValue(_received[group].elapsed()) : QJsonValue(QJsonValue::Null);
    return known;
}

double CompanyDataOutput::pressureAltitudeM(double pressureHpa)
{
    return pressureHpa > 0.0 ? 44330.77 * (1.0 - std::pow(pressureHpa / 1013.25, 0.1902632)) : qQNaN();
}

void CompanyDataOutput::_onSettingsChanged()
{
    if (!_networkSettings) {
        return;
    }

    const QString newIP = _networkSettings->udpTelemetryDestIP();
    const int newPort = _networkSettings->udpTelemetryDestPort();
    const int newRate = _networkSettings->udpTelemetryRateHz();
    const bool shouldStream = _networkSettings->udpTelemetryEnabled();

    if (_destinationIP != newIP || _destinationPort != newPort) {
        _destinationIP = newIP;
        _destinationPort = newPort;
        emit destinationChanged();
    }

    if (_currentRateHz != newRate) {
        _currentRateHz = newRate;
        _updateTimerRate(_currentRateHz);
        emit currentRateHzChanged(_currentRateHz);
    }

    if (shouldStream && !_isStreaming) {
        startOutput();
    } else if (!shouldStream && _isStreaming) {
        stopOutput();
    }
}

void CompanyDataOutput::_updateTimerRate(int rateHz)
{
    if (rateHz < 1) rateHz = 1;
    if (rateHz > 50) rateHz = 50;

    const int intervalMs = 1000 / rateHz;
    _timer.setInterval(intervalMs);
    qCDebug(CompanyDataOutputLog) << "Timer rate updated to" << rateHz << "Hz (" << intervalMs << "ms)";
}

void CompanyDataOutput::startOutput()
{
    if (!_networkSettings) {
        return;
    }

    // Validate settings before arming broadcast
    if (!_networkSettings->isValidIPv4(_destinationIP)) {
        _lastError = QStringLiteral("Invalid destination IPv4 address: %1").arg(_destinationIP);
        emit lastErrorChanged(_lastError);
        qCWarning(CompanyDataOutputLog) << _lastError;
        return;
    }

    if (!_networkSettings->isValidPort(_destinationPort)) {
        _lastError = QStringLiteral("Invalid destination UDP port: %1").arg(_destinationPort);
        emit lastErrorChanged(_lastError);
        qCWarning(CompanyDataOutputLog) << _lastError;
        return;
    }

    _updateTimerRate(_currentRateHz);
    _timer.start();
    _isStreaming = true;
    _lastError.clear();
    emit lastErrorChanged(_lastError);
    emit streamingChanged(true);

    qCDebug(CompanyDataOutputLog) << "Started UDP telemetry output to"
                                 << _destinationIP << ":" << _destinationPort
                                 << "at" << _currentRateHz << "Hz";
}

void CompanyDataOutput::stopOutput()
{
    _timer.stop();
    _isStreaming = false;
    emit streamingChanged(false);

    qCDebug(CompanyDataOutputLog) << "Stopped UDP telemetry output";
}

void CompanyDataOutput::sendSinglePacket()
{
    _transmitPacket();
}

void CompanyDataOutput::_onPeriodicTimeout()
{
    if (!_isStreaming) {
        return;
    }

    _transmitPacket();
}

void CompanyDataOutput::_transmitPacket()
{
    if (!_networkSettings || !_networkSettings->udpTelemetryEnabled()) {
        return;
    }

    if (!_networkSettings->isValidIPv4(_destinationIP) || !_networkSettings->isValidPort(_destinationPort)) {
        _lastError = QStringLiteral("Validation failure: cannot transmit to %1:%2").arg(_destinationIP).arg(_destinationPort);
        emit lastErrorChanged(_lastError);
        return;
    }

    Vehicle *vehicle = _activeVehicle;
    if (!vehicle) {
        MultiVehicleManager *mvm = MultiVehicleManager::instance();
        if (mvm) {
            vehicle = mvm->activeVehicle();
        }
    }

    const QByteArray datagram = _buildTelemetryPayload(vehicle);
    if (datagram.isEmpty()) {
        return;
    }

    if (QGCNetworkHelper::isBlocked(_destinationIP)) {
        return;
    }

    const qint64 bytesWritten = _udpSocket.writeDatagram(
        datagram,
        QHostAddress(_destinationIP),
        static_cast<quint16>(_destinationPort)
    );

    if (bytesWritten > 0) {
        _packetsSent++;
        _bytesSent += bytesWritten;
        _lastPacketSample = QString::fromUtf8(datagram);
        _lastError.clear();

        emit metricsChanged();
        emit lastPacketSampleChanged(_lastPacketSample);
        emit lastErrorChanged(_lastError);
    } else {
        _lastError = _udpSocket.errorString();
        emit lastErrorChanged(_lastError);
        qCWarning(CompanyDataOutputLog) << "Failed to send UDP datagram:" << _lastError;
    }
}

QByteArray CompanyDataOutput::_buildTelemetryPayload(Vehicle *vehicle)
{
    CompanyCsvLogger *csv = CompanyCsvLogger::instance();

    QJsonObject rootObj;

    // 1. Packet Protocol Header (Explicitly labeled as test format pending DRDO ICD)
    QJsonObject headerObj;
    headerObj[QStringLiteral("protocol")]        = QStringLiteral("IZI_TEST_TELEMETRY_V2");
    headerObj[QStringLiteral("icd_status")]      = QStringLiteral("PENDING_DRDO_ICD_SPECIFICATION");
    headerObj[QStringLiteral("timestamp_utc")]   = QDateTime::currentDateTimeUtc().toString(QStringLiteral("yyyy-MM-ddTHH:mm:ss.zzzZ"));
    headerObj[QStringLiteral("sequence_number")] = static_cast<qint64>(_sequenceNumber++);
    headerObj[QStringLiteral("system_id")]       = vehicle ? vehicle->id() : 0;
    rootObj[QStringLiteral("header")] = headerObj;

    // 2. GPS Navigation (Latitude, Longitude, Altitude, Satellites, DOP)
    QJsonObject gpsObj;
    {
        const bool known = _describe(Position, gpsObj) && vehicle;
        const bool satellitesKnown = _received[Satellites].isValid() && vehicle;
        VehicleGPSFactGroup* const gps = vehicle ? qobject_cast<VehicleGPSFactGroup*>(vehicle->gpsFactGroup()) : nullptr;
        const int fix = (gps && satellitesKnown) ? gps->lock()->rawValue().toInt() : 0;
        const QGeoCoordinate coord = vehicle ? vehicle->coordinate() : QGeoCoordinate();
        const bool located = known && (fix >= GPS_FIX_TYPE_2D_FIX) && coord.isValid() &&
                             (std::abs(coord.latitude()) > 0.000001 || std::abs(coord.longitude()) > 0.000001);
        const double hdop = gps ? factValue(gps->hdop()) : qQNaN();
        const double vdop = gps ? factValue(gps->vdop()) : qQNaN();
        gpsObj[QStringLiteral("valid")]         = located && _live(Position) && _live(Satellites);
        gpsObj[QStringLiteral("fix_type")]      = numberOrNull(fix, satellitesKnown);
        gpsObj[QStringLiteral("latitude_deg")]  = numberOrNull(coord.latitude(), located);
        gpsObj[QStringLiteral("longitude_deg")] = numberOrNull(coord.longitude(), located);
        gpsObj[QStringLiteral("alt_amsl_m")]    = numberOrNull(vehicle ? factValue(vehicle->altitudeAMSL()) : 0.0,
                                                               located);
        gpsObj[QStringLiteral("alt_rel_m")]     = numberOrNull(vehicle ? factValue(vehicle->altitudeRelative()) : 0.0,
                                                               known);
        gpsObj[QStringLiteral("satellites")]    = numberOrNull(gps ? factValue(gps->count()) : 0.0,
                                                               gps && satellitesKnown);
        gpsObj[QStringLiteral("hdop")]          = numberOrNull(hdop, satellitesKnown && hdop < 90.0);
        gpsObj[QStringLiteral("vdop")]          = numberOrNull(vdop, satellitesKnown && vdop < 90.0);
    }
    rootObj[QStringLiteral("gps")] = gpsObj;

    // 3. Autopilot Attitude & State (Pitch, Roll, Yaw, Mode, Armed)
    QJsonObject apObj;
    {
        const bool known = _describe(Attitude, apObj) && vehicle;
        apObj[QStringLiteral("pitch_deg")]   = numberOrNull(vehicle ? factValue(vehicle->pitch()) : 0.0, known);
        apObj[QStringLiteral("roll_deg")]    = numberOrNull(vehicle ? factValue(vehicle->roll()) : 0.0, known);
        apObj[QStringLiteral("yaw_deg")]     = numberOrNull(vehicle ? factValue(vehicle->heading()) : 0.0, known);
        apObj[QStringLiteral("flight_mode")] = vehicle ? QJsonValue(vehicle->flightMode()) : QJsonValue();
        apObj[QStringLiteral("armed")]       = vehicle ? QJsonValue(vehicle->armed()) : QJsonValue();
    }
    rootObj[QStringLiteral("autopilot")] = apObj;

    // 4. Gimbal Attitude (Pitch, Roll, Yaw). A camera on its own network does not report through the vehicle.
    CompanyPayloadInterface *payload = CompanyPayloadInterface::instance();
    const bool realPayload = payload && !payload->isSimulation();
    if (realPayload && !_gimbalOnVehicleLink && csv->hasLiveGimbalAttitude()) {
        _received[GimbalAngles].start();
    }
    QJsonObject gimbalObj;
    {
        const bool known = _describe(GimbalAngles, gimbalObj);
        gimbalObj[QStringLiteral("available")] = _live(GimbalAngles);
        gimbalObj[QStringLiteral("pitch_deg")] = numberOrNull(csv->lastGimbalPitch(), known);
        gimbalObj[QStringLiteral("roll_deg")]  = numberOrNull(csv->lastGimbalRoll(), known);
        gimbalObj[QStringLiteral("yaw_deg")]   = numberOrNull(csv->lastGimbalYaw(), known);
    }
    rootObj[QStringLiteral("gimbal")] = gimbalObj;

    // 5. Laser Rangefinder (LRF Distance)
    if (realPayload && payload->lrfValid()) {
        _lrfDistanceM = payload->lrfDistance();
        _received[Rangefinder].start();
    }
    QJsonObject lrfObj;
    {
        const bool known = _describe(Rangefinder, lrfObj) && (_lrfDistanceM > 0.01);
        lrfObj[QStringLiteral("available")]  = known && _live(Rangefinder);
        lrfObj[QStringLiteral("distance_m")] = numberOrNull(_lrfDistanceM, known);
    }
    rootObj[QStringLiteral("lrf")] = lrfObj;

    // 6. Barometer. altitude_m is the autopilot's height above home; pressure_altitude_m follows from pressure alone.
    QJsonObject baroObj;
    {
        const bool known = _describe(Pressure, baroObj);
        baroObj[QStringLiteral("available")]           = _live(Pressure);
        baroObj[QStringLiteral("pressure_hpa")]        = numberOrNull(csv->lastBaroPressure(), known);
        baroObj[QStringLiteral("pressure_altitude_m")] = numberOrNull(pressureAltitudeM(csv->lastBaroPressure()), known);
        baroObj[QStringLiteral("altitude_m")]          = gpsObj[QStringLiteral("alt_rel_m")];
    }
    rootObj[QStringLiteral("barometer")] = baroObj;

    // 7. Magnetometer (MagX, MagY, MagZ in mG)
    QJsonObject magObj;
    {
        const bool known = _describe(Magnetometer, magObj);
        magObj[QStringLiteral("available")] = _live(Magnetometer);
        magObj[QStringLiteral("mag_x_mg")]  = numberOrNull(csv->lastMagX(), known);
        magObj[QStringLiteral("mag_y_mg")]  = numberOrNull(csv->lastMagY(), known);
        magObj[QStringLiteral("mag_z_mg")]  = numberOrNull(csv->lastMagZ(), known);
    }
    rootObj[QStringLiteral("magnetometer")] = magObj;

    // 8. Payload Optics (Horizontal FOV)
    QJsonObject payloadObj;
    if (payload && payload->fov() > 0.1f) {
        payloadObj[QStringLiteral("fov_deg")] = payload->fov();
    } else {
        VideoManager *vm = VideoManager::instance();
        if (vm && vm->hfov() > 1.0) {
            payloadObj[QStringLiteral("fov_deg")] = vm->hfov();
        } else {
            payloadObj[QStringLiteral("fov_deg")] = QJsonValue(QJsonValue::Null);
        }
    }
    if (payload) {
        payloadObj[QStringLiteral("simulation")] = payload->isSimulation();
        payloadObj[QStringLiteral("model")]      = payload->payloadModel();
    }
    rootObj[QStringLiteral("payload")] = payloadObj;

    const QJsonDocument doc(rootObj);
    return doc.toJson(QJsonDocument::Compact);
}
