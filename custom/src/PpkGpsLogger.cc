#include "PpkGpsLogger.h"

#include <cmath>

#include <QtCore/QApplicationStatic>
#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QFileInfo>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QRegularExpression>
#include <QtCore/QStandardPaths>
#include <QtCore/QTimeZone>
#include <QtCore/QUrl>
#include <QtGui/QDesktopServices>

#include "AppSettings.h"
#include "Fact.h"
#include "GPSManager.h"
#include "GPSRTKFactGroup.h"
#include "GPSRtk.h"
#include "MultiVehicleManager.h"
#include "NTRIPManager.h"
#include "ParameterManager.h"
#include "QGCLoggingCategory.h"
#include "RTCMMavlink.h"
#include "SettingsManager.h"
#include "Vehicle.h"

QGC_LOGGING_CATEGORY(PpkGpsLoggerLog, "Company.PpkGpsLogger")

namespace {
constexpr qint64 kGpsEpochUnixSec = 315964800LL;  // 1980-01-06T00:00:00Z
constexpr int kGpsUtcLeapSeconds = 18;           // GPS - UTC offset since 2017-01-01
constexpr double kSecondsPerWeek = 604800.0;
constexpr double kRadToDeg = 57.2957795130823208768;
constexpr quint32 kArduPilotLogBitGpsRaw = (1u << 19);
}  // namespace

Q_APPLICATION_STATIC(PpkGpsLogger, _ppkGpsLoggerInstance);

PpkGpsLogger *PpkGpsLogger::instance()
{
    return _ppkGpsLoggerInstance();
}

PpkGpsLogger::PpkGpsLogger(QObject *parent)
    : QObject(parent)
{
}

PpkGpsLogger::~PpkGpsLogger()
{
    stopSession();
    _detachVehicle();
}

void PpkGpsLogger::init()
{
    if (_initialized) {
        return;
    }
    _initialized = true;

    if (auto *mvm = MultiVehicleManager::instance()) {
        (void) connect(mvm, &MultiVehicleManager::activeVehicleChanged,
                       this, &PpkGpsLogger::_onActiveVehicleChanged);
        _onActiveVehicleChanged(mvm->activeVehicle());
    }

    _setStatus(tr("PPK GNSS logger ready"));
}

QString PpkGpsLogger::ppkRootDirectory() const
{
    QString baseDir;
    if (auto *sm = SettingsManager::instance()) {
        if (auto *appSettings = sm->appSettings()) {
            baseDir = appSettings->telemetrySavePath();
        }
    }
    if (baseDir.isEmpty()) {
        baseDir = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation);
    }
    return QDir(baseDir).filePath(QStringLiteral("PPK"));
}

void PpkGpsLogger::setAutoLogOnArm(bool enabled)
{
    if (_autoLogOnArm != enabled) {
        _autoLogOnArm = enabled;
        emit autoLogOnArmChanged();
    }
}

bool PpkGpsLogger::startSession(const QString &label)
{
    if (_isLogging) {
        return true;
    }

    const QDateTime nowUtc = QDateTime::currentDateTimeUtc();
    const QString stamp = nowUtc.toString(QStringLiteral("yyyyMMdd_HHmmss"));
    QString safeLabel = label.trimmed();
    safeLabel.replace(QRegularExpression(QStringLiteral("[^A-Za-z0-9_-]")), QStringLiteral("_"));
    const QString folderName = safeLabel.isEmpty()
        ? QStringLiteral("%1_PPK").arg(stamp)
        : QStringLiteral("%1_%2_PPK").arg(stamp, safeLabel);

    const QString rootPath = ppkRootDirectory();
    const QString dirPath = QDir(rootPath).filePath(folderName);
    if (!QDir().mkpath(dirPath)) {
        _setStatus(tr("Failed to create PPK directory: %1").arg(dirPath));
        return false;
    }

    _rtcmFile.setFileName(QDir(dirPath).filePath(QStringLiteral("base_rtcm.rtcm3")));
    if (!_rtcmFile.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        _setStatus(tr("Failed to open base_rtcm.rtcm3"));
        return false;
    }

    _roverCsvFile.setFileName(QDir(dirPath).filePath(QStringLiteral("rover_gps_raw.csv")));
    if (!_roverCsvFile.open(QIODevice::WriteOnly | QIODevice::Text | QIODevice::Truncate)) {
        _rtcmFile.close();
        _setStatus(tr("Failed to open rover_gps_raw.csv"));
        return false;
    }
    _roverCsvStream.setDevice(&_roverCsvFile);
    _roverCsvStream << "utc_iso,gps_week,gps_tow_s,time_usec,gps_id,fix_type,satellites,"
                       "lat_deg,lon_deg,alt_msl_m,alt_ellipsoid_m,h_acc_m,v_acc_m,vel_acc_ms,"
                       "hdop,vdop,ground_speed_ms,cog_deg,roll_deg,pitch_deg,yaw_deg\n";
    _roverCsvStream.flush();

    _mrkFile.setFileName(QDir(dirPath).filePath(QStringLiteral("events.mrk")));
    if (!_mrkFile.open(QIODevice::WriteOnly | QIODevice::Text | QIODevice::Truncate)) {
        _roverCsvFile.close();
        _rtcmFile.close();
        _setStatus(tr("Failed to open events.mrk"));
        return false;
    }
    _mrkStream.setDevice(&_mrkFile);

    // NTRIPManager creates the shared RTCM stream after this logger is initialized, so connect here
    RTCMMavlink *const rtcm = NTRIPManager::instance()->rtcmMavlink();
    if (rtcm) {
        (void) connect(rtcm, &RTCMMavlink::rawRtcmReceived,
                       this, &PpkGpsLogger::_onRawRtcmReceived, Qt::UniqueConnection);
    } else {
        qCWarning(PpkGpsLoggerLog) << "RTCM stream unavailable; base data will not be recorded";
    }

    _sessionDir = dirPath;
    _sessionStartIso = nowUtc.toString(Qt::ISODateWithMs);
    _roverEpochs = 0;
    _rtcmBytes = 0;
    _rtcmFrames = 0;
    _eventMarkCount = 0;
    _isLogging = true;

    _writeSessionManifest();

    emit sessionChanged();
    emit statsChanged();
    emit loggingChanged();
    _setStatus(tr("PPK logging active → %1").arg(folderName));
    qCInfo(PpkGpsLoggerLog) << "Started PPK logging session:" << _sessionDir;
    return true;
}

void PpkGpsLogger::stopSession()
{
    if (!_isLogging) {
        return;
    }

    _isLogging = false;
    if (_roverCsvFile.isOpen()) {
        _roverCsvStream.flush();
        _roverCsvFile.close();
    }
    if (_mrkFile.isOpen()) {
        _mrkStream.flush();
        _mrkFile.close();
    }
    if (_rtcmFile.isOpen()) {
        _rtcmFile.flush();
        _rtcmFile.close();
    }

    _writeSessionManifest();

    emit loggingChanged();
    _setStatus(tr("PPK session saved (%1 epochs, %2 KB RTCM, %3 marks)")
                   .arg(_roverEpochs)
                   .arg(static_cast<double>(_rtcmBytes) / 1024.0, 0, 'f', 1)
                   .arg(_eventMarkCount));
    qCInfo(PpkGpsLoggerLog) << "Stopped PPK logging session:" << _sessionDir
                            << "epochs:" << _roverEpochs << "rtcmBytes:" << _rtcmBytes
                            << "marks:" << _eventMarkCount;
}

void PpkGpsLogger::markEvent(const QString &note, qint64 captureUtcMs)
{
    if (!_isLogging) {
        if (!startSession(QStringLiteral("manual"))) {
            return;
        }
    }

    qint64 utcMs = QDateTime::currentMSecsSinceEpoch();
    if (_lastSystemTimeUtcMs > 0 && _lastSystemTimeHostMs > 0) {
        const qint64 elapsed = utcMs - _lastSystemTimeHostMs;
        if (elapsed >= 0 && elapsed < 10000) {
            utcMs = _lastSystemTimeUtcMs + elapsed;
        }
    }
    if (captureUtcMs > 0) {
        utcMs = captureUtcMs;
    }

    const double ellh = (_lastAltEllipsoidM != 0.0) ? _lastAltEllipsoidM : _lastAltMslM;
    _writeEventMark(utcMs, _lastLatDeg, _lastLonDeg, ellh, _lastHAccM, _lastVAccM,
                    _lastFixType, note.isEmpty() ? QStringLiteral("MANUAL") : note);
}

bool PpkGpsLogger::enableOnboardPpkParams()
{
    if (!_vehicle) {
        _setStatus(tr("Connect a vehicle first to enable onboard PPK parameters."));
        return false;
    }
    ParameterManager *pm = _vehicle->parameterManager();
    if (!pm || !pm->parametersReady()) {
        _setStatus(tr("Waiting for vehicle parameters to load."));
        return false;
    }

    bool changed = false;
    const int compId = ParameterManager::defaultComponentId;
    if (pm->parameterExists(compId, QStringLiteral("GPS_RAW_DATA"))) {
        if (Fact *fact = pm->getParameter(compId, QStringLiteral("GPS_RAW_DATA"))) {
            fact->setRawValue(1);
            changed = true;
        }
    }
    if (pm->parameterExists(compId, QStringLiteral("LOG_BITMASK"))) {
        if (Fact *fact = pm->getParameter(compId, QStringLiteral("LOG_BITMASK"))) {
            const quint32 mask = fact->rawValue().toUInt();
            if ((mask & kArduPilotLogBitGpsRaw) == 0u) {
                fact->setRawValue(mask | kArduPilotLogBitGpsRaw);
                changed = true;
            }
        }
    }

    _refreshOnboardPpkState();
    if (changed) {
        _setStatus(tr("Enabled onboard raw GNSS logging (GPS_RAW_DATA=1, LOG_BITMASK GPS_RAW)."));
    } else if (_onboardPpkSupported) {
        _setStatus(tr("Onboard PPK raw GNSS logging is already enabled."));
    } else {
        _setStatus(tr("Vehicle firmware does not expose GPS_RAW_DATA parameter."));
    }
    return changed || _onboardPpkEnabled;
}

void PpkGpsLogger::openPpkFolder() const
{
    const QString target = !_sessionDir.isEmpty() && QDir(_sessionDir).exists()
        ? _sessionDir
        : ppkRootDirectory();
    QDir().mkpath(target);
    QDesktopServices::openUrl(QUrl::fromLocalFile(target));
}

void PpkGpsLogger::_onActiveVehicleChanged(Vehicle *vehicle)
{
    if (_vehicle == vehicle) {
        return;
    }
    if (_isLogging && _autoLogOnArm && !vehicle) {
        stopSession();
    }
    _detachVehicle();
    _attachVehicle(vehicle);
}

void PpkGpsLogger::_attachVehicle(Vehicle *vehicle)
{
    _vehicle = vehicle;
    if (!_vehicle) {
        _refreshOnboardPpkState();
        return;
    }

    (void) connect(_vehicle, &Vehicle::armedChanged,
                   this, &PpkGpsLogger::_onVehicleArmedChanged);
    (void) connect(_vehicle, &Vehicle::mavlinkMessageReceived,
                   this, &PpkGpsLogger::_onMavlinkMessageReceived);

    if (ParameterManager *pm = _vehicle->parameterManager()) {
        (void) connect(pm, &ParameterManager::parametersReadyChanged,
                       this, &PpkGpsLogger::_onParametersReadyChanged);
    }

    _refreshOnboardPpkState();
}

void PpkGpsLogger::_detachVehicle()
{
    if (_vehicle) {
        disconnect(_vehicle, nullptr, this, nullptr);
        if (ParameterManager *pm = _vehicle->parameterManager()) {
            disconnect(pm, nullptr, this, nullptr);
        }
        _vehicle = nullptr;
    }
}

void PpkGpsLogger::_onVehicleArmedChanged(bool armed)
{
    if (!_autoLogOnArm) {
        return;
    }
    if (armed && !_isLogging) {
        const QString label = _vehicle ? QStringLiteral("UAS%1").arg(_vehicle->id()) : QString();
        startSession(label);
    } else if (!armed && _isLogging) {
        stopSession();
    }
}

void PpkGpsLogger::_onParametersReadyChanged(bool ready)
{
    if (ready) {
        _refreshOnboardPpkState();
    }
}

void PpkGpsLogger::_refreshOnboardPpkState()
{
    bool supported = false;
    bool enabled = false;
    if (_vehicle) {
        if (ParameterManager *pm = _vehicle->parameterManager()) {
            const int compId = ParameterManager::defaultComponentId;
            if (pm->parametersReady() && pm->parameterExists(compId, QStringLiteral("GPS_RAW_DATA"))) {
                supported = true;
                if (Fact *fact = pm->getParameter(compId, QStringLiteral("GPS_RAW_DATA"))) {
                    enabled = (fact->rawValue().toInt() >= 1);
                }
            }
        }
    }

    if (_onboardPpkSupported != supported || _onboardPpkEnabled != enabled) {
        _onboardPpkSupported = supported;
        _onboardPpkEnabled = enabled;
        emit onboardPpkChanged();
    }
}

void PpkGpsLogger::_onRawRtcmReceived(const QByteArray &data)
{
    if (!_isLogging || !_rtcmFile.isOpen() || data.isEmpty()) {
        return;
    }
    const qint64 written = _rtcmFile.write(data);
    if (written > 0) {
        _rtcmBytes += static_cast<quint64>(written);
        ++_rtcmFrames;
        if ((_rtcmFrames % 10u) == 0u) {
            _rtcmFile.flush();
        }
        emit statsChanged();
    }
}

void PpkGpsLogger::_onMavlinkMessageReceived(const mavlink_message_t &message)
{
    switch (message.msgid) {
    case MAVLINK_MSG_ID_SYSTEM_TIME: {
        mavlink_system_time_t sysTime{};
        mavlink_msg_system_time_decode(&message, &sysTime);
        if (sysTime.time_unix_usec > 1500000000000000ULL) {
            _lastSystemTimeUtcMs = static_cast<qint64>(sysTime.time_unix_usec / 1000ULL);
            _lastSystemTimeHostMs = QDateTime::currentMSecsSinceEpoch();
        }
        break;
    }
    case MAVLINK_MSG_ID_ATTITUDE: {
        mavlink_attitude_t att{};
        mavlink_msg_attitude_decode(&message, &att);
        _lastRollDeg = static_cast<double>(att.roll) * kRadToDeg;
        _lastPitchDeg = static_cast<double>(att.pitch) * kRadToDeg;
        _lastYawDeg = static_cast<double>(att.yaw) * kRadToDeg;
        break;
    }
    case MAVLINK_MSG_ID_GPS_RAW_INT: {
        mavlink_gps_raw_int_t gps{};
        mavlink_msg_gps_raw_int_decode(&message, &gps);
        const double latDeg = static_cast<double>(gps.lat) * 1e-7;
        const double lonDeg = static_cast<double>(gps.lon) * 1e-7;
        const double altMslM = static_cast<double>(gps.alt) * 1e-3;
        const double altEllipM = (gps.alt_ellipsoid != 0) ? (static_cast<double>(gps.alt_ellipsoid) * 1e-3) : altMslM;
        const double hAccM = static_cast<double>(gps.h_acc) * 1e-3;
        const double vAccM = static_cast<double>(gps.v_acc) * 1e-3;
        const double velAccMs = static_cast<double>(gps.vel_acc) * 1e-3;
        const double hdop = (gps.eph != UINT16_MAX) ? (static_cast<double>(gps.eph) * 0.01) : 0.0;
        const double vdop = (gps.epv != UINT16_MAX) ? (static_cast<double>(gps.epv) * 0.01) : 0.0;
        const double groundSpeedMs = (gps.vel != UINT16_MAX) ? (static_cast<double>(gps.vel) * 0.01) : 0.0;
        const double cogDeg = (gps.cog != UINT16_MAX) ? (static_cast<double>(gps.cog) * 0.01) : 0.0;

        _lastLatDeg = latDeg;
        _lastLonDeg = lonDeg;
        _lastAltMslM = altMslM;
        _lastAltEllipsoidM = altEllipM;
        _lastHAccM = hAccM;
        _lastVAccM = vAccM;
        _lastFixType = gps.fix_type;

        qint64 utcMs = QDateTime::currentMSecsSinceEpoch();
        if (gps.time_usec > 1500000000000000ULL) {
            utcMs = static_cast<qint64>(gps.time_usec / 1000ULL);
        } else if (_lastSystemTimeUtcMs > 0 && _lastSystemTimeHostMs > 0) {
            const qint64 elapsed = utcMs - _lastSystemTimeHostMs;
            if (elapsed >= 0 && elapsed < 10000) {
                utcMs = _lastSystemTimeUtcMs + elapsed;
            }
        }

        _computeGpsWeekAndTow(utcMs, _gpsWeek, _gpsTowSec);

        if (_isLogging && _roverCsvFile.isOpen()) {
            const QString utcIso = QDateTime::fromMSecsSinceEpoch(utcMs, QTimeZone::UTC).toString(Qt::ISODateWithMs);
            _roverCsvStream
                << utcIso << ','
                << _gpsWeek << ','
                << QString::number(_gpsTowSec, 'f', 6) << ','
                << gps.time_usec << ','
                << 0 << ','
                << gps.fix_type << ','
                << gps.satellites_visible << ','
                << QString::number(latDeg, 'f', 8) << ','
                << QString::number(lonDeg, 'f', 8) << ','
                << QString::number(altMslM, 'f', 3) << ','
                << QString::number(altEllipM, 'f', 3) << ','
                << QString::number(hAccM, 'f', 3) << ','
                << QString::number(vAccM, 'f', 3) << ','
                << QString::number(velAccMs, 'f', 3) << ','
                << QString::number(hdop, 'f', 2) << ','
                << QString::number(vdop, 'f', 2) << ','
                << QString::number(groundSpeedMs, 'f', 2) << ','
                << QString::number(cogDeg, 'f', 2) << ','
                << QString::number(_lastRollDeg, 'f', 2) << ','
                << QString::number(_lastPitchDeg, 'f', 2) << ','
                << QString::number(_lastYawDeg, 'f', 2) << '\n';
            ++_roverEpochs;
            if ((_roverEpochs % 10u) == 0u) {
                _roverCsvStream.flush();
            }
            emit statsChanged();
        }
        break;
    }
    case MAVLINK_MSG_ID_GPS2_RAW: {
        if (!_isLogging || !_roverCsvFile.isOpen()) {
            break;
        }
        mavlink_gps2_raw_t gps2{};
        mavlink_msg_gps2_raw_decode(&message, &gps2);
        const double latDeg = static_cast<double>(gps2.lat) * 1e-7;
        const double lonDeg = static_cast<double>(gps2.lon) * 1e-7;
        const double altMslM = static_cast<double>(gps2.alt) * 1e-3;
        const double hdop = (gps2.eph != UINT16_MAX) ? (static_cast<double>(gps2.eph) * 0.01) : 0.0;
        const double vdop = (gps2.epv != UINT16_MAX) ? (static_cast<double>(gps2.epv) * 0.01) : 0.0;
        const double groundSpeedMs = (gps2.vel != UINT16_MAX) ? (static_cast<double>(gps2.vel) * 0.01) : 0.0;
        const double cogDeg = (gps2.cog != UINT16_MAX) ? (static_cast<double>(gps2.cog) * 0.01) : 0.0;
        const qint64 utcMs = (gps2.time_usec > 1500000000000000ULL)
            ? static_cast<qint64>(gps2.time_usec / 1000ULL)
            : QDateTime::currentMSecsSinceEpoch();
        int week = 0;
        double tow = 0.0;
        _computeGpsWeekAndTow(utcMs, week, tow);
        const QString utcIso = QDateTime::fromMSecsSinceEpoch(utcMs, QTimeZone::UTC).toString(Qt::ISODateWithMs);
        _roverCsvStream
            << utcIso << ','
            << week << ','
            << QString::number(tow, 'f', 6) << ','
            << gps2.time_usec << ','
            << 1 << ','
            << gps2.fix_type << ','
            << gps2.satellites_visible << ','
            << QString::number(latDeg, 'f', 8) << ','
            << QString::number(lonDeg, 'f', 8) << ','
            << QString::number(altMslM, 'f', 3) << ','
            << QString::number(altMslM, 'f', 3) << ','
            << "0.000,0.000,0.000,"
            << QString::number(hdop, 'f', 2) << ','
            << QString::number(vdop, 'f', 2) << ','
            << QString::number(groundSpeedMs, 'f', 2) << ','
            << QString::number(cogDeg, 'f', 2) << ','
            << QString::number(_lastRollDeg, 'f', 2) << ','
            << QString::number(_lastPitchDeg, 'f', 2) << ','
            << QString::number(_lastYawDeg, 'f', 2) << '\n';
        ++_roverEpochs;
        emit statsChanged();
        break;
    }
    case MAVLINK_MSG_ID_CAMERA_IMAGE_CAPTURED: {
        if (!_isLogging) {
            break;
        }
        mavlink_camera_image_captured_t cap{};
        mavlink_msg_camera_image_captured_decode(&message, &cap);
        const qint64 utcMs = (cap.time_utc > 1500000000000000ULL)
            ? static_cast<qint64>(cap.time_utc / 1000ULL)
            : QDateTime::currentMSecsSinceEpoch();
        const double latDeg = static_cast<double>(cap.lat) * 1e-7;
        const double lonDeg = static_cast<double>(cap.lon) * 1e-7;
        const double ellhM = static_cast<double>(cap.alt) * 1e-3;
        _writeEventMark(utcMs, latDeg, lonDeg, ellhM, _lastHAccM, _lastVAccM,
                        _lastFixType, QStringLiteral("IMG_%1").arg(cap.image_index));
        break;
    }
    case MAVLINK_MSG_ID_CAMERA_TRIGGER: {
        if (!_isLogging) {
            break;
        }
        mavlink_camera_trigger_t trig{};
        mavlink_msg_camera_trigger_decode(&message, &trig);
        const qint64 utcMs = (trig.time_usec > 1500000000000000ULL)
            ? static_cast<qint64>(trig.time_usec / 1000ULL)
            : QDateTime::currentMSecsSinceEpoch();
        const double ellh = (_lastAltEllipsoidM != 0.0) ? _lastAltEllipsoidM : _lastAltMslM;
        _writeEventMark(utcMs, _lastLatDeg, _lastLonDeg, ellh, _lastHAccM, _lastVAccM,
                        _lastFixType, QStringLiteral("TRIG_%1").arg(trig.seq));
        break;
    }
    default:
        break;
    }
}

void PpkGpsLogger::_computeGpsWeekAndTow(qint64 utcMsec, int &weekOut, double &towSecOut) const
{
    const double gpsTotalSec = (static_cast<double>(utcMsec) / 1000.0) - static_cast<double>(kGpsEpochUnixSec) + static_cast<double>(kGpsUtcLeapSeconds);
    if (gpsTotalSec <= 0.0) {
        weekOut = 0;
        towSecOut = 0.0;
        return;
    }
    weekOut = static_cast<int>(std::floor(gpsTotalSec / kSecondsPerWeek));
    towSecOut = gpsTotalSec - (static_cast<double>(weekOut) * kSecondsPerWeek);
}

void PpkGpsLogger::_writeEventMark(qint64 utcMsec, double latDeg, double lonDeg, double ellhM,
                                   double hAccM, double vAccM, int fixType, const QString &label)
{
    if (!_mrkFile.isOpen()) {
        return;
    }
    int week = 0;
    double tow = 0.0;
    _computeGpsWeekAndTow(utcMsec, week, tow);
    ++_eventMarkCount;

    // Map MAVLink GPS_FIX_TYPE to RTKLIB Q flag (50=RTK Fixed, 34=RTK Float, 16=3D Single)
    int qFlag = 16;
    if (fixType == 6) {
        qFlag = 50;
    } else if (fixType == 5) {
        qFlag = 34;
    }

    _mrkStream
        << _eventMarkCount << '\t'
        << QString::number(tow, 'f', 6) << '\t'
        << '[' << week << ']' << '\t'
        << "0.000,N\t0.000,E\t0.000,V\t"
        << QString::number(latDeg, 'f', 8) << ",Lat\t"
        << QString::number(lonDeg, 'f', 8) << ",Lon\t"
        << QString::number(ellhM, 'f', 3) << ",Ellh\t"
        << QString::number(hAccM, 'f', 3) << ", " << QString::number(vAccM, 'f', 3) << '\t'
        << qFlag << ",Q\t"
        << label << '\n';
    _mrkStream.flush();
    emit statsChanged();
}

void PpkGpsLogger::_writeSessionManifest()
{
    if (_sessionDir.isEmpty()) {
        return;
    }
    QJsonObject obj;
    obj.insert(QStringLiteral("startedAtUtc"), _sessionStartIso);
    obj.insert(QStringLiteral("updatedAtUtc"), QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs));
    obj.insert(QStringLiteral("active"), _isLogging);
    obj.insert(QStringLiteral("vehicleId"), _vehicle ? _vehicle->id() : 0);
    obj.insert(QStringLiteral("roverEpochs"), static_cast<qint64>(_roverEpochs));
    obj.insert(QStringLiteral("rtcmBytes"), static_cast<qint64>(_rtcmBytes));
    obj.insert(QStringLiteral("rtcmFrames"), static_cast<qint64>(_rtcmFrames));
    obj.insert(QStringLiteral("eventMarkCount"), _eventMarkCount);
    obj.insert(QStringLiteral("gpsWeek"), _gpsWeek);
    obj.insert(QStringLiteral("gpsTowSec"), _gpsTowSec);
    obj.insert(QStringLiteral("onboardPpkEnabled"), _onboardPpkEnabled);

    if (auto *gpsMgr = GPSManager::instance()) {
        if (auto *gpsRtk = gpsMgr->gpsRtk()) {
            if (auto *fg = qobject_cast<GPSRTKFactGroup *>(gpsRtk->gpsRtkFactGroup())) {
                QJsonObject baseObj;
                baseObj.insert(QStringLiteral("connected"), fg->connected()->rawValue().toBool());
                baseObj.insert(QStringLiteral("valid"), fg->valid()->rawValue().toBool());
                baseObj.insert(QStringLiteral("surveying"), fg->active()->rawValue().toBool());
                baseObj.insert(QStringLiteral("latitude"), fg->currentLatitude()->rawValue().toDouble());
                baseObj.insert(QStringLiteral("longitude"), fg->currentLongitude()->rawValue().toDouble());
                baseObj.insert(QStringLiteral("altitudeM"), fg->currentAltitude()->rawValue().toDouble());
                baseObj.insert(QStringLiteral("accuracyM"), fg->currentAccuracy()->rawValue().toDouble());
                baseObj.insert(QStringLiteral("durationSec"), fg->currentDuration()->rawValue().toDouble());
                baseObj.insert(QStringLiteral("satellitesInView"), fg->numSatellites()->rawValue().toInt());
                baseObj.insert(QStringLiteral("satellitesUsed"), fg->numSatellitesUsed()->rawValue().toInt());
                obj.insert(QStringLiteral("baseStation"), baseObj);
            }
        }
    }

    QFile f(QDir(_sessionDir).filePath(QStringLiteral("ppk_session_info.json")));
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        f.write(QJsonDocument(obj).toJson(QJsonDocument::Indented));
        f.close();
    }
}

void PpkGpsLogger::_setStatus(const QString &msg)
{
    if (_statusMessage != msg) {
        _statusMessage = msg;
        emit statusMessageChanged();
    }
}
