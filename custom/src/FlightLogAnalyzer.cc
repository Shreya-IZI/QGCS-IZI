#include "FlightLogAnalyzer.h"

#include <algorithm>
#include <cmath>
#include <limits>

#include <QtCore/QApplicationStatic>
#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QFileInfo>
#include <QtCore/QJsonArray>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QPointF>
#include <QtCore/QStandardPaths>
#include <QtCore/QTextStream>
#include <QtCore/QUrl>
#include <QtGui/QPageLayout>
#include <QtGui/QPageSize>
#include <QtGui/QPdfWriter>
#include <QtGui/QTextDocument>

#include "LogFileParser.h"
#include "MAVLinkLib.h"
#include "QGCLoggingCategory.h"

QGC_LOGGING_CATEGORY(FlightLogAnalyzerLog, "custom.analyze.flightloganalyzer")

Q_APPLICATION_STATIC(FlightLogAnalyzer, _flightLogAnalyzerInstance);

namespace {
constexpr double kEarthRadiusMeters = 6371000.0;
constexpr double kDegToRad = 3.14159265358979323846 / 180.0;
constexpr double kPropServiceIntervalHours = 10.0;
constexpr double kMotorServiceIntervalHours = 25.0;
constexpr int kBatteryCycleLimit = 200;

QString csvEscape(const QString &value)
{
    if (value.contains(QLatin1Char(',')) || value.contains(QLatin1Char('"')) || value.contains(QLatin1Char('\n'))) {
        QString escaped = value;
        escaped.replace(QLatin1Char('"'), QStringLiteral("\"\""));
        return QStringLiteral("\"%1\"").arg(escaped);
    }
    return value;
}

QString htmlEscape(const QString &value)
{
    return value.toHtmlEscaped();
}

QString normalizeLocalPath(const QString &rawPath)
{
    if (rawPath.startsWith(QStringLiteral("file://"), Qt::CaseInsensitive)) {
        return QUrl(rawPath).toLocalFile();
    }
    return rawPath;
}
} // namespace

FlightLogAnalyzer::FlightLogAnalyzer(QObject *parent)
    : QObject(parent)
    , _parser(new LogFileParser(this))
{
    connect(_parser, &LogFileParser::parsingChanged, this, &FlightLogAnalyzer::analyzingChanged);
    connect(_parser, &LogFileParser::parseProgressChanged, this, &FlightLogAnalyzer::progressChanged);
    connect(_parser, &LogFileParser::parseFileFinished, this, &FlightLogAnalyzer::_onParseFinished);

    _loadHistory();
}

FlightLogAnalyzer::~FlightLogAnalyzer() = default;

FlightLogAnalyzer *FlightLogAnalyzer::instance()
{
    return _flightLogAnalyzerInstance();
}

bool FlightLogAnalyzer::analyzing() const
{
    return _parser && _parser->parsing();
}

float FlightLogAnalyzer::progress() const
{
    return _parser ? _parser->parseProgress() : 0.0f;
}

void FlightLogAnalyzer::analyzeFile(const QString &filePath,
                                    const QString &droneId,
                                    const QString &batteryId,
                                    const QString &pilotName)
{
    const QString localPath = normalizeLocalPath(filePath).trimmed();
    if (localPath.isEmpty()) {
        _errorMessage = tr("No log file selected.");
        emit errorMessageChanged();
        emit analysisFinished(false, _errorMessage);
        return;
    }

    const QFileInfo info(localPath);
    if (!info.exists() || !info.isFile()) {
        _errorMessage = tr("Log file not found: %1").arg(localPath);
        emit errorMessageChanged();
        emit analysisFinished(false, _errorMessage);
        return;
    }

    const QString suffix = info.suffix().toLower();
    if (suffix != QStringLiteral("bin") && suffix != QStringLiteral("log")
        && suffix != QStringLiteral("ulg") && suffix != QStringLiteral("tlog")
        && suffix != QStringLiteral("csv")) {
        _errorMessage = tr("Unsupported log format: .%1. Supported formats: .tlog, .csv, .bin, .log, .ulg.").arg(suffix);
        emit errorMessageChanged();
        emit analysisFinished(false, _errorMessage);
        return;
    }

    _errorMessage.clear();
    emit errorMessageChanged();

    _pendingDroneId = droneId.trimmed().isEmpty() ? QStringLiteral("UAS-1") : droneId.trimmed();
    _pendingBatteryId = batteryId.trimmed().isEmpty() ? QStringLiteral("PACK-01") : batteryId.trimmed();
    _pendingPilotName = pilotName.trimmed().isEmpty() ? QStringLiteral("Pilot") : pilotName.trimmed();

    qCDebug(FlightLogAnalyzerLog) << "Starting analysis for:" << localPath;
    if (suffix == QStringLiteral("tlog")) {
        _analyzeTLogFile(localPath);
        return;
    }
    if (suffix == QStringLiteral("csv")) {
        _analyzeCsvFile(localPath);
        return;
    }

    _isTLog = false;
    _tlogSamples.clear();
    _parser->startParsingAsync(localPath);
}

void FlightLogAnalyzer::clearAnalysis()
{
    if (_parser) {
        _parser->clear();
    }
    _hasAnalysis = false;
    _isTLog = false;
    _tlogSamples.clear();
    _errorMessage.clear();
    _currentFilePath.clear();
    _currentFileName.clear();
    _altField.clear();
    _speedField.clear();
    _voltField.clear();
    _currField.clear();
    _mahField.clear();
    _gimbalPitchField.clear();
    _gimbalRollField.clear();
    _gimbalYawField.clear();
    _remField.clear();
    _satField.clear();
    _hdopField.clear();
    _summary.clear();
    _anomalies.clear();
    _trackPath.clear();
    _modeSegments.clear();
    _minTimestamp = 0.0;
    _maxTimestamp = 0.0;
    _healthScore = 100;
    _healthStatus = tr("Healthy");

    emit errorMessageChanged();
    emit analysisChanged();
}

void FlightLogAnalyzer::_onParseFinished(const QString &filePath, bool ok, const QString &errorMsg)
{
    if (!ok) {
        _errorMessage = errorMsg.isEmpty() ? tr("Failed to parse flight log.") : errorMsg;
        qCWarning(FlightLogAnalyzerLog) << "Parse failed for" << filePath << ":" << _errorMessage;
        emit errorMessageChanged();
        emit analysisFinished(false, _errorMessage);
        return;
    }

    _currentFilePath = filePath;
    _currentFileName = QFileInfo(filePath).fileName();
    _computeAnalysis();
    _detectAnomalies();
    _hasAnalysis = true;
    _recordCurrentFlightToHistory();

    emit analysisChanged();
    emit analysisFinished(true, tr("Analyzed %1").arg(_currentFileName));
}

QString FlightLogAnalyzer::_firstExistingField(const QStringList &candidates) const
{
    if (!_parser) {
        return {};
    }
    const QStringList fields = _parser->plottableFields();
    for (const QString &candidate : candidates) {
        if (fields.contains(candidate)) {
            return candidate;
        }
    }
    return {};
}

double FlightLogAnalyzer::_haversineMeters(double lat1, double lon1, double lat2, double lon2)
{
    const double dLat = (lat2 - lat1) * kDegToRad;
    const double dLon = (lon2 - lon1) * kDegToRad;
    const double a = std::sin(dLat * 0.5) * std::sin(dLat * 0.5)
                   + std::cos(lat1 * kDegToRad) * std::cos(lat2 * kDegToRad)
                   * std::sin(dLon * 0.5) * std::sin(dLon * 0.5);
    const double c = 2.0 * std::atan2(std::sqrt(a), std::sqrt(std::max(0.0, 1.0 - a)));
    return kEarthRadiusMeters * c;
}

QString FlightLogAnalyzer::_formatDuration(double seconds)
{
    const int total = std::max(0, static_cast<int>(std::llround(seconds)));
    const int hrs = total / 3600;
    const int mins = (total % 3600) / 60;
    const int secs = total % 60;
    if (hrs > 0) {
        return QStringLiteral("%1h %2m %3s").arg(hrs).arg(mins, 2, 10, QLatin1Char('0')).arg(secs, 2, 10, QLatin1Char('0'));
    }
    return QStringLiteral("%1m %2s").arg(mins).arg(secs, 2, 10, QLatin1Char('0'));
}

void FlightLogAnalyzer::_computeAnalysis()
{
    _summary.clear();
    _trackPath.clear();
    _modeSegments = _parser->modeSegments();
    _minTimestamp = std::max(0.0, _parser->minTimestamp());
    _maxTimestamp = std::max(_minTimestamp, _parser->maxTimestamp());

    const double durationSec = std::max(0.0, _maxTimestamp - _minTimestamp);

    // GPS path & distance calculation
    const QVariantList rawGps = _parser->gpsPath();
    double totalDistanceM = 0.0;
    double prevLat = 0.0;
    double prevLon = 0.0;
    bool havePrev = false;

    // Downsample trackPath to at most ~1500 points for smooth QML MapPolyline rendering
    const qsizetype rawCount = rawGps.size();
    const qsizetype step = std::max<qsizetype>(1, rawCount / 1500);
    _trackPath.reserve(static_cast<int>(std::min<qsizetype>(rawCount, 1600)));

    for (qsizetype i = 0; i < rawCount; ++i) {
        const QVariantMap pt = rawGps.at(i).toMap();
        const double lat = pt.value(QStringLiteral("latitude")).toDouble();
        const double lon = pt.value(QStringLiteral("longitude")).toDouble();
        if (havePrev) {
            const double seg = _haversineMeters(prevLat, prevLon, lat, lon);
            // Ignore impossible GPS teleports > 500m in a single step
            if (seg < 500.0) {
                totalDistanceM += seg;
            }
        }
        prevLat = lat;
        prevLon = lon;
        havePrev = true;

        if ((i % step) == 0 || i == rawCount - 1) {
            _trackPath.append(pt);
        }
    }

    // Resolve common APM DataFlash and PX4 ULog field names
    _altField = _parser->gpsAltitudeFieldName();
    if (_altField.isEmpty()) {
        _altField = _firstExistingField({
            QStringLiteral("CTUN.Alt"),
            QStringLiteral("BARO.Alt"),
            QStringLiteral("POS.RelHomeAlt"),
            QStringLiteral("GPS.Alt"),
            QStringLiteral("vehicle_global_position.alt"),
            QStringLiteral("vehicle_local_position.z")
        });
    }

    _speedField = _firstExistingField({
        QStringLiteral("GPS.Spd"),
        QStringLiteral("GPS2.Spd"),
        QStringLiteral("ARSP.Airspeed"),
        QStringLiteral("vehicle_gps_position.vel_m_s"),
        QStringLiteral("sensor_gps.vel_m_s"),
        QStringLiteral("sensor_gps[0].vel_m_s")
    });

    _voltField = _firstExistingField({
        QStringLiteral("BAT.Volt"),
        QStringLiteral("BAT[0].Volt"),
        QStringLiteral("CURR.Volt"),
        QStringLiteral("battery_status.voltage_v"),
        QStringLiteral("battery_status[0].voltage_v"),
        QStringLiteral("battery_status.voltage_filtered_v")
    });

    _gimbalPitchField = _firstExistingField({
        QStringLiteral("MNT.Pit"),
        QStringLiteral("GMB1.Pit"),
        QStringLiteral("MNT.DesPit")
    });
    _gimbalRollField = _firstExistingField({
        QStringLiteral("MNT.Rol"),
        QStringLiteral("GMB1.Rol"),
        QStringLiteral("MNT.DesRol")
    });
    _gimbalYawField = _firstExistingField({
        QStringLiteral("MNT.Yaw"),
        QStringLiteral("GMB1.Yaw"),
        QStringLiteral("MNT.DesYaw")
    });

    _currField = _firstExistingField({
        QStringLiteral("BAT.Curr"),
        QStringLiteral("BAT[0].Curr"),
        QStringLiteral("CURR.Curr"),
        QStringLiteral("battery_status.current_a"),
        QStringLiteral("battery_status[0].current_a"),
        QStringLiteral("battery_status.current_filtered_a")
    });

    _mahField = _firstExistingField({
        QStringLiteral("BAT.CurrTot"),
        QStringLiteral("BAT[0].CurrTot"),
        QStringLiteral("CURR.CurrTot"),
        QStringLiteral("battery_status.discharged_mah"),
        QStringLiteral("battery_status[0].discharged_mah")
    });

    _remField = _firstExistingField({
        QStringLiteral("BAT.RemPct"),
        QStringLiteral("BAT[0].RemPct"),
        QStringLiteral("battery_status.remaining"),
        QStringLiteral("battery_status[0].remaining")
    });

    _satField = _firstExistingField({
        QStringLiteral("GPS.NSats"),
        QStringLiteral("GPS2.NSats"),
        QStringLiteral("vehicle_gps_position.satellites_used"),
        QStringLiteral("sensor_gps.satellites_used"),
        QStringLiteral("sensor_gps[0].satellites_used")
    });

    _hdopField = _firstExistingField({
        QStringLiteral("GPS.HDop"),
        QStringLiteral("GPS2.HDop"),
        QStringLiteral("vehicle_gps_position.hdop"),
        QStringLiteral("sensor_gps.hdop"),
        QStringLiteral("sensor_gps[0].hdop")
    });

    // Altitude metrics (relative to start altitude if MSL)
    double maxAltM = 0.0;
    if (!_altField.isEmpty()) {
        const QVariantList altSamples = _parser->fieldSamples(_altField);
        if (!altSamples.isEmpty()) {
            const bool isLocalNedZ = (_altField == QStringLiteral("vehicle_local_position.z"));
            const double startAlt = altSamples.first().toPointF().y();
            double minVal = startAlt;
            double maxVal = startAlt;
            for (const QVariant &v : altSamples) {
                const double y = v.toPointF().y();
                minVal = std::min(minVal, y);
                maxVal = std::max(maxVal, y);
            }
            if (isLocalNedZ) {
                maxAltM = std::max(0.0, -minVal);
            } else if (_altField.contains(QStringLiteral("Rel"), Qt::CaseInsensitive)
                       || _altField == QStringLiteral("CTUN.Alt")
                       || _altField == QStringLiteral("BARO.Alt")) {
                maxAltM = std::max(0.0, maxVal);
            } else {
                maxAltM = std::max(0.0, maxVal - startAlt);
            }
        }
    }

    // Ground speed metrics
    double maxSpeedMs = 0.0;
    if (!_speedField.isEmpty()) {
        const QVariantMap mm = _parser->fieldMinMax(_speedField);
        maxSpeedMs = std::max(0.0, mm.value(QStringLiteral("max")).toDouble());
    } else if (rawCount > 1 && durationSec > 1.0) {
        // Estimate average speed if no dedicated speed channel
        maxSpeedMs = totalDistanceM / durationSec;
    }

    // Battery metrics
    double startVoltage = 0.0;
    double minVoltage = 0.0;
    double maxVoltage = 0.0;
    double voltageSag = 0.0;
    if (!_voltField.isEmpty()) {
        const QVariantList vSamples = _parser->fieldSamples(_voltField);
        if (!vSamples.isEmpty()) {
            startVoltage = vSamples.first().toPointF().y();
            minVoltage = std::numeric_limits<double>::max();
            maxVoltage = std::numeric_limits<double>::lowest();
            for (const QVariant &v : vSamples) {
                const double val = v.toPointF().y();
                if (val > 1.0) {
                    minVoltage = std::min(minVoltage, val);
                    maxVoltage = std::max(maxVoltage, val);
                }
            }
            if (minVoltage == std::numeric_limits<double>::max()) {
                minVoltage = 0.0;
                maxVoltage = 0.0;
            } else {
                voltageSag = std::max(0.0, maxVoltage - minVoltage);
            }
        }
    }

    double maxCurrentA = 0.0;
    double avgCurrentA = 0.0;
    if (!_currField.isEmpty()) {
        const QVariantList cSamples = _parser->fieldSamples(_currField);
        double sum = 0.0;
        int count = 0;
        for (const QVariant &v : cSamples) {
            const double val = v.toPointF().y();
            if (val >= 0.0 && val < 500.0) {
                maxCurrentA = std::max(maxCurrentA, val);
                sum += val;
                ++count;
            }
        }
        if (count > 0) {
            avgCurrentA = sum / count;
        }
    }

    double consumedMah = 0.0;
    if (!_mahField.isEmpty()) {
        const QVariantList mSamples = _parser->fieldSamples(_mahField);
        if (!mSamples.isEmpty()) {
            const double firstMah = mSamples.first().toPointF().y();
            const double lastMah = mSamples.last().toPointF().y();
            consumedMah = std::max(0.0, lastMah - firstMah);
            if (consumedMah <= 0.0 && lastMah > 0.0) {
                consumedMah = lastMah;
            }
        }
    } else if (avgCurrentA > 0.0 && durationSec > 0.0) {
        consumedMah = (avgCurrentA * (durationSec / 3600.0)) * 1000.0;
    }

    const double drainRateMahPerMin = (durationSec >= 10.0) ? (consumedMah / (durationSec / 60.0)) : 0.0;

    double startPct = -1.0;
    double endPct = -1.0;
    if (!_remField.isEmpty()) {
        const QVariantList rSamples = _parser->fieldSamples(_remField);
        if (!rSamples.isEmpty()) {
            startPct = rSamples.first().toPointF().y();
            endPct = rSamples.last().toPointF().y();
            // PX4 battery_status.remaining is 0.0..1.0; normalize to 0..100
            if (startPct <= 1.0 && endPct <= 1.0 && (startPct > 0.0 || endPct > 0.0)) {
                startPct *= 100.0;
                endPct *= 100.0;
            }
        }
    }

    // GPS quality metrics
    int minSats = -1;
    int maxSats = -1;
    if (!_satField.isEmpty()) {
        const QVariantList sSamples = _parser->fieldSamples(_satField);
        for (const QVariant &v : sSamples) {
            const int s = static_cast<int>(std::llround(v.toPointF().y()));
            if (s >= 0 && s < 64) {
                if (minSats < 0 || s < minSats) {
                    minSats = s;
                }
                if (s > maxSats) {
                    maxSats = s;
                }
            }
        }
    }

    double worstHdop = -1.0;
    if (!_hdopField.isEmpty()) {
        const QVariantList hSamples = _parser->fieldSamples(_hdopField);
        for (const QVariant &v : hSamples) {
            const double h = v.toPointF().y();
            if (h > 0.0 && h < 50.0) {
                worstHdop = std::max(worstHdop, h);
            }
        }
    }

    // Vibration summary
    double maxVibration = 0.0;
    int totalClipCount = 0;
    const QStringList vibeFields = {
        QStringLiteral("VIBE.VibeX"), QStringLiteral("VIBE.VibeY"), QStringLiteral("VIBE.VibeZ"),
        QStringLiteral("VIBE[0].VibeX"), QStringLiteral("VIBE[0].VibeY"), QStringLiteral("VIBE[0].VibeZ")
    };
    for (const QString &vf : vibeFields) {
        const QVariantMap mm = _parser->fieldMinMax(vf);
        if (!mm.isEmpty()) {
            maxVibration = std::max(maxVibration, mm.value(QStringLiteral("max")).toDouble());
        }
    }
    const QStringList clipFields = {
        QStringLiteral("VIBE.Clip0"), QStringLiteral("VIBE.Clip1"), QStringLiteral("VIBE.Clip2"),
        QStringLiteral("vehicle_imu_status.accel_clipping[0]")
    };
    for (const QString &cf : clipFields) {
        const QVariantMap mm = _parser->fieldMinMax(cf);
        if (!mm.isEmpty()) {
            totalClipCount += static_cast<int>(mm.value(QStringLiteral("max")).toDouble());
        }
    }

    QStringList modes = _parser->modeNames();
    modes.removeDuplicates();

    const QDateTime startDt = _parser->startTime().isValid()
        ? _parser->startTime()
        : QFileInfo(_currentFilePath).lastModified();

    _summary[QStringLiteral("fileName")] = _currentFileName;
    _summary[QStringLiteral("filePath")] = _currentFilePath;
    _summary[QStringLiteral("vehicleType")] = _parser->detectedVehicleType().isEmpty()
        ? tr("Unknown Vehicle")
        : _parser->detectedVehicleType();
    _summary[QStringLiteral("startTimeStr")] = startDt.toLocalTime().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    _summary[QStringLiteral("startTimeIso")] = startDt.toUTC().toString(Qt::ISODate);
    _summary[QStringLiteral("durationSec")] = durationSec;
    _summary[QStringLiteral("durationStr")] = _formatDuration(durationSec);
    _summary[QStringLiteral("distanceM")] = totalDistanceM;
    _summary[QStringLiteral("distanceStr")] = (totalDistanceM >= 1000.0)
        ? QStringLiteral("%1 km").arg(totalDistanceM / 1000.0, 0, 'f', 2)
        : QStringLiteral("%1 m").arg(totalDistanceM, 0, 'f', 0);
    _summary[QStringLiteral("maxAltM")] = maxAltM;
    _summary[QStringLiteral("maxAltStr")] = QStringLiteral("%1 m").arg(maxAltM, 0, 'f', 1);
    _summary[QStringLiteral("maxSpeedMs")] = maxSpeedMs;
    _summary[QStringLiteral("maxSpeedStr")] = QStringLiteral("%1 m/s").arg(maxSpeedMs, 0, 'f', 1);
    _summary[QStringLiteral("startVoltage")] = startVoltage;
    _summary[QStringLiteral("minVoltage")] = minVoltage;
    _summary[QStringLiteral("voltageSag")] = voltageSag;
    _summary[QStringLiteral("maxCurrentA")] = maxCurrentA;
    _summary[QStringLiteral("avgCurrentA")] = avgCurrentA;
    _summary[QStringLiteral("consumedMah")] = consumedMah;
    _summary[QStringLiteral("drainRateMahPerMin")] = drainRateMahPerMin;
    _summary[QStringLiteral("startBatteryPct")] = startPct;
    _summary[QStringLiteral("endBatteryPct")] = endPct;
    _summary[QStringLiteral("minSats")] = minSats;
    _summary[QStringLiteral("maxSats")] = maxSats;
    _summary[QStringLiteral("worstHdop")] = worstHdop;
    _summary[QStringLiteral("maxVibration")] = maxVibration;
    _summary[QStringLiteral("clipCount")] = totalClipCount;
    _summary[QStringLiteral("modes")] = modes;
    _summary[QStringLiteral("sampleCount")] = _parser->sampleCount();
    _summary[QStringLiteral("dropoutCount")] = _parser->dropouts().size();
    _summary[QStringLiteral("droneId")] = _pendingDroneId;
    _summary[QStringLiteral("batteryId")] = _pendingBatteryId;
    _summary[QStringLiteral("pilotName")] = _pendingPilotName;
}

void FlightLogAnalyzer::_detectAnomalies()
{
    _anomalies.clear();
    int score = 100;

    auto addIssue = [&](const QString &severity,
                        const QString &category,
                        const QString &title,
                        const QString &detail,
                        double timestampSec,
                        int penalty) {
        QVariantMap item;
        item[QStringLiteral("severity")] = severity;
        item[QStringLiteral("category")] = category;
        item[QStringLiteral("title")] = title;
        item[QStringLiteral("detail")] = detail;
        item[QStringLiteral("timestamp")] = timestampSec;
        item[QStringLiteral("timeStr")] = (timestampSec >= 0.0) ? _formatDuration(timestampSec - _minTimestamp) : QStringLiteral("--");
        _anomalies.append(item);
        score = std::max(0, score - penalty);
    };

    // 1. High vibration & clipping checks
    const double maxVibe = _summary.value(QStringLiteral("maxVibration")).toDouble();
    const int clipCount = _summary.value(QStringLiteral("clipCount")).toInt();
    if (maxVibe > 60.0) {
        addIssue(QStringLiteral("critical"),
                 QStringLiteral("Vibration"),
                 tr("Critical Vibration Detected"),
                 tr("Peak vibration reached %1 m/s² (>60 m/s²). Inspect propellers, motor bearings, and flight controller damping.").arg(maxVibe, 0, 'f', 1),
                 _minTimestamp,
                 25);
    } else if (maxVibe > 30.0) {
        addIssue(QStringLiteral("warning"),
                 QStringLiteral("Vibration"),
                 tr("Elevated Vibration Levels"),
                 tr("Peak vibration reached %1 m/s² (>30 m/s²). Balance propellers and check frame fasteners.").arg(maxVibe, 0, 'f', 1),
                 _minTimestamp,
                 12);
    }
    if (clipCount > 0) {
        addIssue(QStringLiteral("critical"),
                 QStringLiteral("Vibration"),
                 tr("Accelerometer Clipping (%1 events)").arg(clipCount),
                 tr("IMU accelerometer saturated during flight. EKF altitude/position estimates may degrade."),
                 _minTimestamp,
                 20);
    }

    // 2. GPS quality checks
    const int minSats = _summary.value(QStringLiteral("minSats")).toInt();
    const double worstHdop = _summary.value(QStringLiteral("worstHdop")).toDouble();
    if (minSats >= 0 && minSats < 6) {
        addIssue(QStringLiteral("critical"),
                 QStringLiteral("GPS"),
                 tr("Low Satellite Count (min %1 sats)").arg(minSats),
                 tr("GNSS dropped below 6 satellites. Check antenna placement and RF interference."),
                 _minTimestamp,
                 20);
    } else if (minSats >= 6 && minSats < 9) {
        addIssue(QStringLiteral("warning"),
                 QStringLiteral("GPS"),
                 tr("Marginal GNSS Lock (min %1 sats)").arg(minSats),
                 tr("Satellite count dipped below 9 during the flight."),
                 _minTimestamp,
                 8);
    }
    if (worstHdop > 2.5) {
        addIssue(QStringLiteral("warning"),
                 QStringLiteral("GPS"),
                 tr("High GPS HDOP (%1)").arg(worstHdop, 0, 'f', 2),
                 tr("Horizontal dilution of precision exceeded 2.5, reducing position accuracy."),
                 _minTimestamp,
                 10);
    }

    // 3. Battery voltage sag / brownout / high drain
    const double voltageSag = _summary.value(QStringLiteral("voltageSag")).toDouble();
    const double minVolt = _summary.value(QStringLiteral("minVoltage")).toDouble();
    const double maxCurr = _summary.value(QStringLiteral("maxCurrentA")).toDouble();
    if (voltageSag > 4.0) {
        addIssue(QStringLiteral("critical"),
                 QStringLiteral("Power"),
                 tr("Severe Battery Voltage Sag (%1 V)").arg(voltageSag, 0, 'f', 2),
                 tr("Voltage dropped to %1 V during load. Battery pack may have high internal resistance or aged cells.").arg(minVolt, 0, 'f', 2),
                 _minTimestamp,
                 20);
    } else if (voltageSag > 2.5) {
        addIssue(QStringLiteral("warning"),
                 QStringLiteral("Power"),
                 tr("Notable Battery Voltage Sag (%1 V)").arg(voltageSag, 0, 'f', 2),
                 tr("Minimum voltage reached %1 V (peak current %2 A). Monitor pack health.").arg(minVolt, 0, 'f', 2).arg(maxCurr, 0, 'f', 1),
                 _minTimestamp,
                 10);
    }

    // 4. Motor / Actuator imbalance (ArduPilot RCOU.C1..C4 or PX4 actuator_outputs)
    const QStringList rcouFields = {
        QStringLiteral("RCOU.C1"), QStringLiteral("RCOU.C2"), QStringLiteral("RCOU.C3"), QStringLiteral("RCOU.C4")
    };
    QVector<double> motorAvgs;
    for (const QString &mf : rcouFields) {
        const QVariantList samples = _parser->fieldSamples(mf);
        if (!samples.isEmpty()) {
            double sum = 0.0;
            int cnt = 0;
            for (const QVariant &v : samples) {
                const double pwm = v.toPointF().y();
                if (pwm > 1100.0 && pwm < 2100.0) {
                    sum += pwm;
                    ++cnt;
                }
            }
            if (cnt > 20) {
                motorAvgs.append(sum / cnt);
            }
        }
    }
    if (motorAvgs.size() >= 4) {
        const auto [minIt, maxIt] = std::minmax_element(motorAvgs.cbegin(), motorAvgs.cend());
        const double spread = *maxIt - *minIt;
        if (spread > 180.0) {
            addIssue(QStringLiteral("warning"),
                     QStringLiteral("Propulsion"),
                     tr("Motor Output Imbalance (%1 µs spread)").arg(spread, 0, 'f', 0),
                     tr("Sustained PWM spread across motors 1–4 suggests CG offset, bent arm, or weak ESC/motor."),
                     _minTimestamp,
                     12);
        }
    }

    // 5. Scan logged events & text messages for EKF, Failsafe, Compass, Brownout, GPS glitches
    int ekfHits = 0;
    int failsafeHits = 0;
    int compassHits = 0;
    int brownoutHits = 0;
    int gpsGlitchHits = 0;

    auto scanEntry = [&](double ts, const QString &text, const QString &evType) {
        const QString lower = text.toLower();
        if ((lower.contains(QStringLiteral("failsafe")) || lower.contains(QStringLiteral("rtl_battery")) || lower.contains(QStringLiteral("radio failsafe"))) && failsafeHits < 3) {
            ++failsafeHits;
            addIssue(QStringLiteral("critical"), QStringLiteral("Failsafe"), tr("Failsafe Event"), text, ts, 25);
        } else if ((lower.contains(QStringLiteral("ekf")) && (lower.contains(QStringLiteral("err")) || lower.contains(QStringLiteral("fail")) || lower.contains(QStringLiteral("variance")) || lower.contains(QStringLiteral("glitch")) || evType == QStringLiteral("error"))) && ekfHits < 3) {
            ++ekfHits;
            addIssue(QStringLiteral("critical"), QStringLiteral("EKF"), tr("EKF Estimator Fault"), text, ts, 20);
        } else if ((lower.contains(QStringLiteral("compass")) || lower.contains(QStringLiteral("mag"))) && (lower.contains(QStringLiteral("err")) || lower.contains(QStringLiteral("fail")) || lower.contains(QStringLiteral("inconsistent")) || lower.contains(QStringLiteral("interference"))) && compassHits < 2) {
            ++compassHits;
            addIssue(QStringLiteral("warning"), QStringLiteral("Compass"), tr("Compass / Magnetometer Warning"), text, ts, 12);
        } else if ((lower.contains(QStringLiteral("brownout")) || lower.contains(QStringLiteral("watchdog")) || lower.contains(QStringLiteral("power_fail"))) && brownoutHits < 2) {
            ++brownoutHits;
            addIssue(QStringLiteral("critical"), QStringLiteral("Power"), tr("Power Brownout / Watchdog"), text, ts, 30);
        } else if (lower.contains(QStringLiteral("gps")) && (lower.contains(QStringLiteral("glitch")) || lower.contains(QStringLiteral("fail")) || lower.contains(QStringLiteral("lost"))) && gpsGlitchHits < 2) {
            ++gpsGlitchHits;
            addIssue(QStringLiteral("warning"), QStringLiteral("GPS"), tr("GPS Glitch Reported"), text, ts, 12);
        }
    };

    for (const QVariant &v : _parser->events()) {
        const QVariantMap ev = v.toMap();
        scanEntry(ev.value(QStringLiteral("time")).toDouble(),
                  ev.value(QStringLiteral("description")).toString(),
                  ev.value(QStringLiteral("type")).toString());
    }
    _binPayloadSamples.clear();
    BinPayloadSample runningPayload;
    static const QRegularExpression kIziGmbRe(
        QStringLiteral(R"(IZI GMB P([-+]?\d+(?:\.\d+)?) R([-+]?\d+(?:\.\d+)?) Y([-+]?\d+(?:\.\d+)?) F([-+]?\d+(?:\.\d+)?)x([-+]?\d+(?:\.\d+)?) D([-+]?\d+(?:\.\d+)?) G([-+]?\d+(?:\.\d+)?))"));
    static const QRegularExpression kIziTgtRe(
        QStringLiteral(R"(IZI TGT ([-+]?\d+(?:\.\d+)?),([-+]?\d+(?:\.\d+)?) L([-+]?\d+(?:\.\d+)?))"));

    for (const QVariant &v : _parser->messages()) {
        const QVariantMap msg = v.toMap();
        const double ts = msg.value(QStringLiteral("time")).toDouble();
        const QString text = msg.value(QStringLiteral("text")).toString();
        scanEntry(ts, text, QStringLiteral("message"));

        const QRegularExpressionMatch gm = kIziGmbRe.match(text);
        if (gm.hasMatch()) {
            runningPayload.timeSec = ts;
            runningPayload.hasGimbal = true;
            runningPayload.gimbalPitch = gm.captured(1).toDouble();
            runningPayload.gimbalRoll = gm.captured(2).toDouble();
            runningPayload.gimbalYaw = gm.captured(3).toDouble();
            runningPayload.hfov = gm.captured(4).toDouble();
            runningPayload.vfov = gm.captured(5).toDouble();
            runningPayload.dfov = gm.captured(6).toDouble();
            runningPayload.liveGsd = gm.captured(7).toDouble();
            _binPayloadSamples.append(runningPayload);
            continue;
        }
        const QRegularExpressionMatch tm = kIziTgtRe.match(text);
        if (tm.hasMatch()) {
            runningPayload.timeSec = ts;
            runningPayload.hasTarget = true;
            runningPayload.targetLat = tm.captured(1).toDouble();
            runningPayload.targetLon = tm.captured(2).toDouble();
            runningPayload.lrfM = tm.captured(3).toDouble();
            _binPayloadSamples.append(runningPayload);
        }
    }

    // 6. Data dropouts (ULog)
    const int dropouts = _parser->dropouts().size();
    if (dropouts > 5) {
        addIssue(QStringLiteral("info"),
                 QStringLiteral("Logging"),
                 tr("SD Card Log Dropouts (%1)").arg(dropouts),
                 tr("Logger experienced write dropouts. Consider a faster UHS-I/U3 microSD card."),
                 _minTimestamp,
                 4);
    }

    _healthScore = std::clamp(score, 0, 100);
    if (_healthScore >= 85) {
        _healthStatus = tr("Healthy");
    } else if (_healthScore >= 60) {
        _healthStatus = tr("Review Recommended");
    } else {
        _healthStatus = tr("Action Required");
    }

    _summary[QStringLiteral("healthScore")] = _healthScore;
    _summary[QStringLiteral("healthStatus")] = _healthStatus;
    _summary[QStringLiteral("issueCount")] = _anomalies.size();
}

QVariantMap FlightLogAnalyzer::telemetryAtTime(double timestampSeconds) const
{
    QVariantMap out;
    if (!_hasAnalysis) {
        return out;
    }

    if (_isTLog) {
        if (_tlogSamples.isEmpty()) {
            return out;
        }
        const auto lower = std::lower_bound(
            _tlogSamples.cbegin(), _tlogSamples.cend(), timestampSeconds,
            [](const TLogSample &s, double t) { return s.timeSec < t; });
        const TLogSample &sample = (lower == _tlogSamples.cend())
            ? _tlogSamples.constLast()
            : *lower;
        out[QStringLiteral("hasCoord")] = sample.hasCoord;
        if (sample.hasCoord) {
            out[QStringLiteral("latitude")] = sample.lat;
            out[QStringLiteral("longitude")] = sample.lon;
        }
        out[QStringLiteral("altitude")] = sample.alt;
        out[QStringLiteral("speed")] = sample.speed;
        out[QStringLiteral("voltage")] = sample.voltage;
        out[QStringLiteral("current")] = sample.current;
        out[QStringLiteral("hasGimbal")] = sample.hasGimbal;
        out[QStringLiteral("gimbalPitch")] = sample.gimbalPitch;
        out[QStringLiteral("gimbalRoll")] = sample.gimbalRoll;
        out[QStringLiteral("gimbalYaw")] = sample.gimbalYaw;
        out[QStringLiteral("mode")] = sample.mode;
        out[QStringLiteral("elapsedStr")] = _formatDuration(std::max(0.0, timestampSeconds - _minTimestamp));
        return out;
    }

    if (!_parser) {
        return out;
    }

    const QVariantMap coord = _parser->gpsCoordAt(timestampSeconds);
    if (!coord.isEmpty()) {
        out[QStringLiteral("latitude")] = coord.value(QStringLiteral("latitude"));
        out[QStringLiteral("longitude")] = coord.value(QStringLiteral("longitude"));
        out[QStringLiteral("hasCoord")] = true;
    } else {
        out[QStringLiteral("hasCoord")] = false;
    }

    auto lookup = [&](const QString &field) -> double {
        if (field.isEmpty()) {
            return std::numeric_limits<double>::quiet_NaN();
        }
        return _parser->fieldValueAt(field, timestampSeconds);
    };

    const double alt = lookup(_altField);
    const double spd = lookup(_speedField);
    const double volt = lookup(_voltField);
    const double curr = lookup(_currField);
    const double gPit = lookup(_gimbalPitchField);
    const double gRol = lookup(_gimbalRollField);
    const double gYaw = lookup(_gimbalYawField);

    bool hasGimbal = (!std::isnan(gPit) || !std::isnan(gRol) || !std::isnan(gYaw));
    double outGPit = std::isnan(gPit) ? 0.0 : gPit;
    double outGRol = std::isnan(gRol) ? 0.0 : gRol;
    double outGYaw = std::isnan(gYaw) ? 0.0 : gYaw;

    if (!_binPayloadSamples.isEmpty()) {
        const auto it = std::lower_bound(
            _binPayloadSamples.cbegin(), _binPayloadSamples.cend(), timestampSeconds,
            [](const BinPayloadSample &s, double t) { return s.timeSec < t; });
        const BinPayloadSample &ps = (it == _binPayloadSamples.cend()) ? _binPayloadSamples.constLast() : *it;
        if (!hasGimbal && ps.hasGimbal) {
            hasGimbal = true;
            outGPit = ps.gimbalPitch;
            outGRol = ps.gimbalRoll;
            outGYaw = ps.gimbalYaw;
        }
        if (ps.hfov > 0.1) {
            out[QStringLiteral("hfov")] = ps.hfov;
            out[QStringLiteral("vfov")] = ps.vfov;
            out[QStringLiteral("dfov")] = ps.dfov;
            out[QStringLiteral("liveGsd")] = ps.liveGsd;
        }
        out[QStringLiteral("hasTarget")] = ps.hasTarget;
        if (ps.hasTarget) {
            out[QStringLiteral("targetLat")] = ps.targetLat;
            out[QStringLiteral("targetLon")] = ps.targetLon;
            out[QStringLiteral("lrfDistance")] = ps.lrfM;
        }
    }

    out[QStringLiteral("altitude")] = std::isnan(alt) ? 0.0 : (_altField == QStringLiteral("vehicle_local_position.z") ? -alt : alt);
    out[QStringLiteral("speed")] = std::isnan(spd) ? 0.0 : spd;
    out[QStringLiteral("voltage")] = std::isnan(volt) ? 0.0 : volt;
    out[QStringLiteral("current")] = std::isnan(curr) ? 0.0 : curr;
    out[QStringLiteral("hasGimbal")] = hasGimbal;
    out[QStringLiteral("gimbalPitch")] = outGPit;
    out[QStringLiteral("gimbalRoll")] = outGRol;
    out[QStringLiteral("gimbalYaw")] = outGYaw;
    out[QStringLiteral("mode")] = _parser->modeAt(timestampSeconds);
    out[QStringLiteral("elapsedStr")] = _formatDuration(std::max(0.0, timestampSeconds - _minTimestamp));
    return out;
}

void FlightLogAnalyzer::updateCurrentFlightTags(const QString &droneId,
                                                const QString &batteryId,
                                                const QString &pilotName)
{
    if (!_hasAnalysis) {
        return;
    }
    _pendingDroneId = droneId.trimmed().isEmpty() ? QStringLiteral("UAS-1") : droneId.trimmed();
    _pendingBatteryId = batteryId.trimmed().isEmpty() ? QStringLiteral("PACK-01") : batteryId.trimmed();
    _pendingPilotName = pilotName.trimmed().isEmpty() ? QStringLiteral("Pilot") : pilotName.trimmed();

    _summary[QStringLiteral("droneId")] = _pendingDroneId;
    _summary[QStringLiteral("batteryId")] = _pendingBatteryId;
    _summary[QStringLiteral("pilotName")] = _pendingPilotName;

    _recordCurrentFlightToHistory();
    emit analysisChanged();
}

void FlightLogAnalyzer::_recordCurrentFlightToHistory()
{
    if (_currentFileName.isEmpty()) {
        return;
    }

    const QString entryId = _currentFilePath;
    QVariantMap record;
    record[QStringLiteral("id")] = entryId;
    record[QStringLiteral("fileName")] = _currentFileName;
    record[QStringLiteral("filePath")] = _currentFilePath;
    record[QStringLiteral("dateStr")] = _summary.value(QStringLiteral("startTimeStr")).toString();
    record[QStringLiteral("dateIso")] = _summary.value(QStringLiteral("startTimeIso")).toString();
    record[QStringLiteral("droneId")] = _summary.value(QStringLiteral("droneId")).toString();
    record[QStringLiteral("batteryId")] = _summary.value(QStringLiteral("batteryId")).toString();
    record[QStringLiteral("pilotName")] = _summary.value(QStringLiteral("pilotName")).toString();
    record[QStringLiteral("vehicleType")] = _summary.value(QStringLiteral("vehicleType")).toString();
    record[QStringLiteral("durationSec")] = _summary.value(QStringLiteral("durationSec")).toDouble();
    record[QStringLiteral("durationStr")] = _summary.value(QStringLiteral("durationStr")).toString();
    record[QStringLiteral("distanceM")] = _summary.value(QStringLiteral("distanceM")).toDouble();
    record[QStringLiteral("distanceStr")] = _summary.value(QStringLiteral("distanceStr")).toString();
    record[QStringLiteral("maxAltM")] = _summary.value(QStringLiteral("maxAltM")).toDouble();
    record[QStringLiteral("consumedMah")] = _summary.value(QStringLiteral("consumedMah")).toDouble();
    record[QStringLiteral("drainRateMahPerMin")] = _summary.value(QStringLiteral("drainRateMahPerMin")).toDouble();
    record[QStringLiteral("voltageSag")] = _summary.value(QStringLiteral("voltageSag")).toDouble();
    record[QStringLiteral("minVoltage")] = _summary.value(QStringLiteral("minVoltage")).toDouble();
    record[QStringLiteral("healthScore")] = _healthScore;
    record[QStringLiteral("healthStatus")] = _healthStatus;
    record[QStringLiteral("issueCount")] = _anomalies.size();

    bool replaced = false;
    for (int i = 0; i < _flightHistory.size(); ++i) {
        if (_flightHistory.at(i).toMap().value(QStringLiteral("id")).toString() == entryId) {
            _flightHistory[i] = record;
            replaced = true;
            break;
        }
    }
    if (!replaced) {
        _flightHistory.prepend(record);
    }

    _rebuildAggregates();
    _saveHistory();
    emit historyChanged();
}

void FlightLogAnalyzer::removeHistoryEntry(const QString &entryId)
{
    for (int i = 0; i < _flightHistory.size(); ++i) {
        if (_flightHistory.at(i).toMap().value(QStringLiteral("id")).toString() == entryId) {
            _flightHistory.removeAt(i);
            _rebuildAggregates();
            _saveHistory();
            emit historyChanged();
            return;
        }
    }
}

void FlightLogAnalyzer::markMaintenanceServiced(const QString &assetKey, const QString &componentType)
{
    const QString baselineKey = assetKey + QLatin1Char(':') + componentType;
    double currentMetric = 0.0;
    if (componentType == QStringLiteral("battery")) {
        for (const QVariant &v : _batteryPacks) {
            const QVariantMap pack = v.toMap();
            if (pack.value(QStringLiteral("batteryId")).toString() == assetKey) {
                currentMetric = pack.value(QStringLiteral("cycles")).toDouble();
                break;
            }
        }
    } else {
        for (const QVariant &v : _droneStats) {
            const QVariantMap drone = v.toMap();
            if (drone.value(QStringLiteral("droneId")).toString() == assetKey) {
                currentMetric = drone.value(QStringLiteral("totalHours")).toDouble();
                break;
            }
        }
    }

    _serviceBaselines[baselineKey] = currentMetric;
    _rebuildAggregates();
    _saveHistory();
    emit historyChanged();
}

void FlightLogAnalyzer::_rebuildAggregates()
{
    struct BatteryAgg {
        int cycles = 0;
        double totalMah = 0.0;
        double sumDrainRate = 0.0;
        int drainSamples = 0;
        double maxSag = 0.0;
        double minVoltage = 999.0;
        QString lastUsed;
    };

    struct DroneAgg {
        int flights = 0;
        double totalSec = 0.0;
        double totalDistanceM = 0.0;
        int sumHealth = 0;
        int totalIssues = 0;
        QString vehicleType;
        QString lastFlight;
    };

    struct PilotAgg {
        int flights = 0;
        double totalSec = 0.0;
        double totalDistanceM = 0.0;
        int sumHealth = 0;
        QString lastFlight;
    };

    QHash<QString, BatteryAgg> batMap;
    QHash<QString, DroneAgg> droneMap;
    QHash<QString, PilotAgg> pilotMap;

    double totalSecAll = 0.0;
    double totalDistAll = 0.0;
    int totalIssuesAll = 0;
    int sumHealthAll = 0;

    for (const QVariant &v : _flightHistory) {
        const QVariantMap r = v.toMap();
        const QString batId = r.value(QStringLiteral("batteryId"), QStringLiteral("PACK-01")).toString();
        const QString droneId = r.value(QStringLiteral("droneId"), QStringLiteral("UAS-1")).toString();
        const QString pilot = r.value(QStringLiteral("pilotName"), QStringLiteral("Pilot")).toString();
        const double dur = r.value(QStringLiteral("durationSec")).toDouble();
        const double dist = r.value(QStringLiteral("distanceM")).toDouble();
        const double mah = r.value(QStringLiteral("consumedMah")).toDouble();
        const double drain = r.value(QStringLiteral("drainRateMahPerMin")).toDouble();
        const double sag = r.value(QStringLiteral("voltageSag")).toDouble();
        const double minV = r.value(QStringLiteral("minVoltage")).toDouble();
        const int health = r.value(QStringLiteral("healthScore"), 100).toInt();
        const int issues = r.value(QStringLiteral("issueCount"), 0).toInt();
        const QString dateStr = r.value(QStringLiteral("dateStr")).toString();

        totalSecAll += dur;
        totalDistAll += dist;
        totalIssuesAll += issues;
        sumHealthAll += health;

        auto &ba = batMap[batId];
        ba.cycles += 1;
        ba.totalMah += mah;
        if (drain > 0.0) {
            ba.sumDrainRate += drain;
            ba.drainSamples += 1;
        }
        ba.maxSag = std::max(ba.maxSag, sag);
        if (minV > 1.0) {
            ba.minVoltage = std::min(ba.minVoltage, minV);
        }
        if (ba.lastUsed.isEmpty()) {
            ba.lastUsed = dateStr;
        }

        auto &da = droneMap[droneId];
        da.flights += 1;
        da.totalSec += dur;
        da.totalDistanceM += dist;
        da.sumHealth += health;
        da.totalIssues += issues;
        if (da.vehicleType.isEmpty()) {
            da.vehicleType = r.value(QStringLiteral("vehicleType")).toString();
        }
        if (da.lastFlight.isEmpty()) {
            da.lastFlight = dateStr;
        }

        auto &pa = pilotMap[pilot];
        pa.flights += 1;
        pa.totalSec += dur;
        pa.totalDistanceM += dist;
        pa.sumHealth += health;
        if (pa.lastFlight.isEmpty()) {
            pa.lastFlight = dateStr;
        }
    }

    _batteryPacks.clear();
    _maintenanceAlerts.clear();

    for (auto it = batMap.cbegin(); it != batMap.cend(); ++it) {
        const BatteryAgg &b = it.value();
        const double avgDrain = (b.drainSamples > 0) ? (b.sumDrainRate / b.drainSamples) : 0.0;
        const int baselineCycles = _serviceBaselines.value(it.key() + QStringLiteral(":battery"), 0).toInt();
        const int activeCycles = std::max(0, b.cycles - baselineCycles);

        QString rating = tr("Good");
        if (activeCycles >= kBatteryCycleLimit || b.maxSag > 4.0) {
            rating = tr("Replace Soon");
        } else if (activeCycles >= kBatteryCycleLimit * 3 / 4 || b.maxSag > 2.5) {
            rating = tr("Degrading");
        }

        QVariantMap row;
        row[QStringLiteral("batteryId")] = it.key();
        row[QStringLiteral("cycles")] = b.cycles;
        row[QStringLiteral("activeCycles")] = activeCycles;
        row[QStringLiteral("avgDrainMahPerMin")] = avgDrain;
        row[QStringLiteral("maxSag")] = b.maxSag;
        row[QStringLiteral("minVoltage")] = (b.minVoltage < 900.0) ? b.minVoltage : 0.0;
        row[QStringLiteral("totalMah")] = b.totalMah;
        row[QStringLiteral("rating")] = rating;
        row[QStringLiteral("lastUsed")] = b.lastUsed;
        _batteryPacks.append(row);

        if (rating != tr("Good")) {
            QVariantMap alert;
            alert[QStringLiteral("assetKey")] = it.key();
            alert[QStringLiteral("componentType")] = QStringLiteral("battery");
            alert[QStringLiteral("severity")] = (rating == tr("Replace Soon")) ? QStringLiteral("critical") : QStringLiteral("warning");
            alert[QStringLiteral("title")] = tr("Battery %1: %2").arg(it.key(), rating);
            alert[QStringLiteral("detail")] = tr("%1 cycles logged, peak voltage sag %2 V.").arg(activeCycles).arg(b.maxSag, 0, 'f', 2);
            _maintenanceAlerts.append(alert);
        }
    }

    _droneStats.clear();
    for (auto it = droneMap.cbegin(); it != droneMap.cend(); ++it) {
        const DroneAgg &d = it.value();
        const double totalHours = d.totalSec / 3600.0;
        const double propBaseline = _serviceBaselines.value(it.key() + QStringLiteral(":props"), 0.0).toDouble();
        const double motorBaseline = _serviceBaselines.value(it.key() + QStringLiteral(":motors"), 0.0).toDouble();
        const double hoursSinceProps = std::max(0.0, totalHours - propBaseline);
        const double hoursSinceMotors = std::max(0.0, totalHours - motorBaseline);

        QVariantMap row;
        row[QStringLiteral("droneId")] = it.key();
        row[QStringLiteral("vehicleType")] = d.vehicleType;
        row[QStringLiteral("flights")] = d.flights;
        row[QStringLiteral("totalHours")] = totalHours;
        row[QStringLiteral("totalHoursStr")] = QStringLiteral("%1 h").arg(totalHours, 0, 'f', 2);
        row[QStringLiteral("totalDistanceKm")] = d.totalDistanceM / 1000.0;
        row[QStringLiteral("avgHealth")] = (d.flights > 0) ? (d.sumHealth / d.flights) : 100;
        row[QStringLiteral("totalIssues")] = d.totalIssues;
        row[QStringLiteral("propProgress")] = std::clamp(hoursSinceProps / kPropServiceIntervalHours, 0.0, 1.0);
        row[QStringLiteral("motorProgress")] = std::clamp(hoursSinceMotors / kMotorServiceIntervalHours, 0.0, 1.0);
        row[QStringLiteral("lastFlight")] = d.lastFlight;
        _droneStats.append(row);

        if (hoursSinceProps >= kPropServiceIntervalHours * 0.8) {
            QVariantMap alert;
            alert[QStringLiteral("assetKey")] = it.key();
            alert[QStringLiteral("componentType")] = QStringLiteral("props");
            alert[QStringLiteral("severity")] = (hoursSinceProps >= kPropServiceIntervalHours) ? QStringLiteral("critical") : QStringLiteral("warning");
            alert[QStringLiteral("title")] = tr("%1 — Propeller Inspection").arg(it.key());
            alert[QStringLiteral("detail")] = tr("%1 / %2 flight hours since last prop service.").arg(hoursSinceProps, 0, 'f', 1).arg(kPropServiceIntervalHours, 0, 'f', 0);
            _maintenanceAlerts.append(alert);
        }
        if (hoursSinceMotors >= kMotorServiceIntervalHours * 0.8) {
            QVariantMap alert;
            alert[QStringLiteral("assetKey")] = it.key();
            alert[QStringLiteral("componentType")] = QStringLiteral("motors");
            alert[QStringLiteral("severity")] = (hoursSinceMotors >= kMotorServiceIntervalHours) ? QStringLiteral("critical") : QStringLiteral("warning");
            alert[QStringLiteral("title")] = tr("%1 — Motor & Bearing Service").arg(it.key());
            alert[QStringLiteral("detail")] = tr("%1 / %2 flight hours since last motor service.").arg(hoursSinceMotors, 0, 'f', 1).arg(kMotorServiceIntervalHours, 0, 'f', 0);
            _maintenanceAlerts.append(alert);
        }
    }

    _pilotLogbook.clear();
    for (auto it = pilotMap.cbegin(); it != pilotMap.cend(); ++it) {
        const PilotAgg &p = it.value();
        QVariantMap row;
        row[QStringLiteral("pilotName")] = it.key();
        row[QStringLiteral("flights")] = p.flights;
        row[QStringLiteral("totalHoursStr")] = QStringLiteral("%1 h").arg(p.totalSec / 3600.0, 0, 'f', 2);
        row[QStringLiteral("totalDistanceKm")] = p.totalDistanceM / 1000.0;
        row[QStringLiteral("avgHealth")] = (p.flights > 0) ? (p.sumHealth / p.flights) : 100;
        row[QStringLiteral("lastFlight")] = p.lastFlight;
        _pilotLogbook.append(row);
    }

    _fleetOverview.clear();
    _fleetOverview[QStringLiteral("totalFlights")] = _flightHistory.size();
    _fleetOverview[QStringLiteral("totalHoursStr")] = (totalSecAll >= 3600.0)
        ? QStringLiteral("%1 h").arg(totalSecAll / 3600.0, 0, 'f', 1)
        : _formatDuration(totalSecAll);
    _fleetOverview[QStringLiteral("totalDistanceKmStr")] = (totalDistAll >= 1000.0)
        ? QStringLiteral("%1 km").arg(totalDistAll / 1000.0, 0, 'f', 2)
        : QStringLiteral("%1 m").arg(totalDistAll, 0, 'f', 0);
    _fleetOverview[QStringLiteral("avgHealthScore")] = _flightHistory.isEmpty() ? 100 : (sumHealthAll / static_cast<int>(_flightHistory.size()));
    _fleetOverview[QStringLiteral("totalIssues")] = totalIssuesAll;
    _fleetOverview[QStringLiteral("alertCount")] = _maintenanceAlerts.size();
}

QString FlightLogAnalyzer::_historyFilePath() const
{
    const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(appData);
    return QDir(appData).filePath(QStringLiteral("izi_flight_analytics.json"));
}

void FlightLogAnalyzer::_loadHistory()
{
    QFile file(_historyFilePath());
    if (!file.exists() || !file.open(QIODevice::ReadOnly)) {
        _rebuildAggregates();
        return;
    }

    const QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
    if (!doc.isObject()) {
        _rebuildAggregates();
        return;
    }

    const QJsonObject rootObj = doc.object();
    const QVariantList rawFlights = rootObj.value(QStringLiteral("flights")).toArray().toVariantList();
    _flightHistory.clear();
    for (const QVariant &v : rawFlights) {
        QVariantMap r = v.toMap();
        // Drop any corrupted > 24h entries from earlier .tlog parser bug
        if (r.value(QStringLiteral("durationSec")).toDouble() <= 86400.0) {
            _flightHistory.append(r);
        }
    }
    _serviceBaselines = rootObj.value(QStringLiteral("serviceBaselines")).toObject().toVariantMap();
    _rebuildAggregates();
}

void FlightLogAnalyzer::_saveHistory() const
{
    QJsonObject rootObj;
    rootObj[QStringLiteral("flights")] = QJsonArray::fromVariantList(_flightHistory);
    rootObj[QStringLiteral("serviceBaselines")] = QJsonObject::fromVariantMap(_serviceBaselines);

    QFile file(_historyFilePath());
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        qCWarning(FlightLogAnalyzerLog) << "Unable to save analytics history to" << file.fileName();
        return;
    }
    file.write(QJsonDocument(rootObj).toJson(QJsonDocument::Indented));
}

bool FlightLogAnalyzer::exportCsvReport(const QString &filePath) const
{
    if (!_hasAnalysis) {
        return false;
    }
    const QString localPath = normalizeLocalPath(filePath);
    QFile file(localPath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        qCWarning(FlightLogAnalyzerLog) << "Failed to open CSV report path:" << localPath;
        return false;
    }

    QTextStream out(&file);
    out << "Section,Metric,Value\n";
    out << "Summary,File," << csvEscape(_currentFileName) << "\n";
    out << "Summary,Date," << csvEscape(_summary.value(QStringLiteral("startTimeStr")).toString()) << "\n";
    out << "Summary,Drone ID," << csvEscape(_summary.value(QStringLiteral("droneId")).toString()) << "\n";
    out << "Summary,Battery Pack," << csvEscape(_summary.value(QStringLiteral("batteryId")).toString()) << "\n";
    out << "Summary,Pilot," << csvEscape(_summary.value(QStringLiteral("pilotName")).toString()) << "\n";
    out << "Summary,Vehicle Type," << csvEscape(_summary.value(QStringLiteral("vehicleType")).toString()) << "\n";
    out << "Summary,Duration," << csvEscape(_summary.value(QStringLiteral("durationStr")).toString()) << "\n";
    out << "Summary,Distance," << csvEscape(_summary.value(QStringLiteral("distanceStr")).toString()) << "\n";
    out << "Summary,Max Altitude," << csvEscape(_summary.value(QStringLiteral("maxAltStr")).toString()) << "\n";
    out << "Summary,Max Speed," << csvEscape(_summary.value(QStringLiteral("maxSpeedStr")).toString()) << "\n";
    out << "Summary,Health Score," << _healthScore << "\n";
    out << "Summary,Health Status," << csvEscape(_healthStatus) << "\n";
    out << "Battery,Start Voltage (V)," << QString::number(_summary.value(QStringLiteral("startVoltage")).toDouble(), 'f', 2) << "\n";
    out << "Battery,Min Voltage (V)," << QString::number(_summary.value(QStringLiteral("minVoltage")).toDouble(), 'f', 2) << "\n";
    out << "Battery,Voltage Sag (V)," << QString::number(_summary.value(QStringLiteral("voltageSag")).toDouble(), 'f', 2) << "\n";
    out << "Battery,Peak Current (A)," << QString::number(_summary.value(QStringLiteral("maxCurrentA")).toDouble(), 'f', 1) << "\n";
    out << "Battery,Consumed (mAh)," << QString::number(_summary.value(QStringLiteral("consumedMah")).toDouble(), 'f', 0) << "\n";
    out << "Battery,Drain Rate (mAh/min)," << QString::number(_summary.value(QStringLiteral("drainRateMahPerMin")).toDouble(), 'f', 1) << "\n";
    out << "GNSS,Min Satellites," << _summary.value(QStringLiteral("minSats")).toInt() << "\n";
    out << "GNSS,Worst HDOP," << QString::number(_summary.value(QStringLiteral("worstHdop")).toDouble(), 'f', 2) << "\n";
    out << "Vibration,Peak (m/s2)," << QString::number(_summary.value(QStringLiteral("maxVibration")).toDouble(), 'f', 2) << "\n";
    out << "Vibration,Clip Count," << _summary.value(QStringLiteral("clipCount")).toInt() << "\n";

    if (!_anomalies.isEmpty()) {
        out << "\nSeverity,Category,Time,Title,Detail\n";
        for (const QVariant &v : _anomalies) {
            const QVariantMap a = v.toMap();
            out << csvEscape(a.value(QStringLiteral("severity")).toString()) << ","
                << csvEscape(a.value(QStringLiteral("category")).toString()) << ","
                << csvEscape(a.value(QStringLiteral("timeStr")).toString()) << ","
                << csvEscape(a.value(QStringLiteral("title")).toString()) << ","
                << csvEscape(a.value(QStringLiteral("detail")).toString()) << "\n";
        }
    }
    return true;
}

bool FlightLogAnalyzer::exportPdfReport(const QString &filePath) const
{
    if (!_hasAnalysis) {
        return false;
    }
    QString localPath = normalizeLocalPath(filePath);
    if (!localPath.endsWith(QStringLiteral(".pdf"), Qt::CaseInsensitive)) {
        localPath += QStringLiteral(".pdf");
    }

    QPdfWriter writer(localPath);
    writer.setPageSize(QPageSize(QPageSize::A4));
    writer.setPageMargins(QMarginsF(16, 16, 16, 16), QPageLayout::Millimeter);
    writer.setResolution(150);

    QString html;
    html += QStringLiteral("<html><body style='font-family: sans-serif; color: #1f2937;'>");
    html += QStringLiteral("<h1 style='color:#dc2626; margin-bottom:4px;'>IZI GCS — Post-Flight Analysis Report</h1>");
    html += QStringLiteral("<p style='color:#6b7280; margin-top:0;'>Generated: %1 &nbsp;|&nbsp; File: <b>%2</b></p><hr/>")
                .arg(htmlEscape(QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"))),
                     htmlEscape(_currentFileName));

    html += QStringLiteral("<h2>Flight Summary</h2>");
    html += QStringLiteral("<table width='100%' cellspacing='0' cellpadding='6' border='1' style='border-collapse:collapse; border-color:#d1d5db;'>");
    auto addRow = [&](const QString &k1, const QString &v1, const QString &k2, const QString &v2) {
        html += QStringLiteral("<tr><td style='background:#f3f4f6;'><b>%1</b></td><td>%2</td>"
                               "<td style='background:#f3f4f6;'><b>%3</b></td><td>%4</td></tr>")
                    .arg(htmlEscape(k1), htmlEscape(v1), htmlEscape(k2), htmlEscape(v2));
    };

    addRow(tr("Drone ID"), _summary.value(QStringLiteral("droneId")).toString(),
           tr("Pilot"), _summary.value(QStringLiteral("pilotName")).toString());
    addRow(tr("Battery Pack"), _summary.value(QStringLiteral("batteryId")).toString(),
           tr("Vehicle Type"), _summary.value(QStringLiteral("vehicleType")).toString());
    addRow(tr("Flight Date"), _summary.value(QStringLiteral("startTimeStr")).toString(),
           tr("Duration"), _summary.value(QStringLiteral("durationStr")).toString());
    addRow(tr("Distance"), _summary.value(QStringLiteral("distanceStr")).toString(),
           tr("Max Altitude"), _summary.value(QStringLiteral("maxAltStr")).toString());
    addRow(tr("Max Speed"), _summary.value(QStringLiteral("maxSpeedStr")).toString(),
           tr("Health Score"), QStringLiteral("%1 / 100 (%2)").arg(_healthScore).arg(_healthStatus));
    addRow(tr("Battery Consumed"),
           QStringLiteral("%1 mAh (%2 mAh/min)")
               .arg(_summary.value(QStringLiteral("consumedMah")).toDouble(), 0, 'f', 0)
               .arg(_summary.value(QStringLiteral("drainRateMahPerMin")).toDouble(), 0, 'f', 1),
           tr("Voltage Sag / Min V"),
           QStringLiteral("%1 V / %2 V")
               .arg(_summary.value(QStringLiteral("voltageSag")).toDouble(), 0, 'f', 2)
               .arg(_summary.value(QStringLiteral("minVoltage")).toDouble(), 0, 'f', 2));
    addRow(tr("Min Satellites"),
           (_summary.value(QStringLiteral("minSats")).toInt() >= 0) ? QString::number(_summary.value(QStringLiteral("minSats")).toInt()) : QStringLiteral("--"),
           tr("Worst HDOP"),
           (_summary.value(QStringLiteral("worstHdop")).toDouble() > 0.0) ? QString::number(_summary.value(QStringLiteral("worstHdop")).toDouble(), 'f', 2) : QStringLiteral("--"));
    html += QStringLiteral("</table>");

    html += QStringLiteral("<h2>Automated Issue Detection (%1)</h2>").arg(_anomalies.size());
    if (_anomalies.isEmpty()) {
        html += QStringLiteral("<p style='color:#16a34a;'><b>No anomalies detected.</b> All checked EKF, GNSS, vibration, power, and failsafe metrics were within normal limits.</p>");
    } else {
        html += QStringLiteral("<table width='100%' cellspacing='0' cellpadding='6' border='1' style='border-collapse:collapse; border-color:#d1d5db;'>"
                               "<tr style='background:#f3f4f6;'><th>Severity</th><th>Category</th><th>Time</th><th>Issue</th><th>Details</th></tr>");
        for (const QVariant &v : _anomalies) {
            const QVariantMap a = v.toMap();
            html += QStringLiteral("<tr><td><b>%1</b></td><td>%2</td><td>%3</td><td>%4</td><td>%5</td></tr>")
                        .arg(htmlEscape(a.value(QStringLiteral("severity")).toString().toUpper()),
                             htmlEscape(a.value(QStringLiteral("category")).toString()),
                             htmlEscape(a.value(QStringLiteral("timeStr")).toString()),
                             htmlEscape(a.value(QStringLiteral("title")).toString()),
                             htmlEscape(a.value(QStringLiteral("detail")).toString()));
        }
        html += QStringLiteral("</table>");
    }

    html += QStringLiteral("</body></html>");

    QTextDocument doc;
    doc.setHtml(html);
    doc.print(&writer);
    return QFileInfo::exists(localPath);
}

bool FlightLogAnalyzer::exportLogbookCsv(const QString &filePath) const
{
    const QString localPath = normalizeLocalPath(filePath);
    QFile file(localPath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        return false;
    }

    QTextStream out(&file);
    out << "Date,Pilot,Drone ID,Battery Pack,Log File,Duration,Distance,Consumed mAh,Voltage Sag V,Health Score,Issues\n";
    for (const QVariant &v : _flightHistory) {
        const QVariantMap r = v.toMap();
        out << csvEscape(r.value(QStringLiteral("dateStr")).toString()) << ","
            << csvEscape(r.value(QStringLiteral("pilotName")).toString()) << ","
            << csvEscape(r.value(QStringLiteral("droneId")).toString()) << ","
            << csvEscape(r.value(QStringLiteral("batteryId")).toString()) << ","
            << csvEscape(r.value(QStringLiteral("fileName")).toString()) << ","
            << csvEscape(r.value(QStringLiteral("durationStr")).toString()) << ","
            << csvEscape(r.value(QStringLiteral("distanceStr")).toString()) << ","
            << QString::number(r.value(QStringLiteral("consumedMah")).toDouble(), 'f', 0) << ","
            << QString::number(r.value(QStringLiteral("voltageSag")).toDouble(), 'f', 2) << ","
            << r.value(QStringLiteral("healthScore")).toInt() << ","
            << r.value(QStringLiteral("issueCount")).toInt() << "\n";
    }
    return true;
}

QString FlightLogAnalyzer::aiBatteryDrainInsight() const
{
    if (_flightHistory.isEmpty()) {
        return {};
    }
    const QVariantMap latest = _flightHistory.first().toMap();
    QStringList lines;
    lines << tr("• Last Analyzed Log (%1, Pack %2): Consumed %3 mAh (%4 mAh/min), Voltage Sag %5 V, Min %6 V.")
                 .arg(latest.value(QStringLiteral("fileName")).toString(),
                      latest.value(QStringLiteral("batteryId")).toString())
                 .arg(latest.value(QStringLiteral("consumedMah")).toDouble(), 0, 'f', 0)
                 .arg(latest.value(QStringLiteral("drainRateMahPerMin")).toDouble(), 0, 'f', 1)
                 .arg(latest.value(QStringLiteral("voltageSag")).toDouble(), 0, 'f', 2)
                 .arg(latest.value(QStringLiteral("minVoltage")).toDouble(), 0, 'f', 2);

    const QString latestPack = latest.value(QStringLiteral("batteryId")).toString();
    for (const QVariant &v : _batteryPacks) {
        const QVariantMap p = v.toMap();
        if (p.value(QStringLiteral("batteryId")).toString() == latestPack) {
            lines << tr("• Pack %1 Health: %2 (%3 cycles, avg %4 mAh/min).")
                         .arg(latestPack,
                              p.value(QStringLiteral("rating")).toString())
                         .arg(p.value(QStringLiteral("cycles")).toInt())
                         .arg(p.value(QStringLiteral("avgDrainMahPerMin")).toDouble(), 0, 'f', 1);
            break;
        }
    }
    return lines.join(QLatin1Char('\n'));
}

QString FlightLogAnalyzer::aiLatestFlightSummary() const
{
    if (_flightHistory.isEmpty()) {
        return {};
    }
    const QVariantMap latest = _flightHistory.first().toMap();
    return tr("Last Analyzed Flight (%1): %2, %3, Max Alt %4 m, Health %5/100 (%6), Issues: %7.")
        .arg(latest.value(QStringLiteral("fileName")).toString(),
             latest.value(QStringLiteral("durationStr")).toString(),
             latest.value(QStringLiteral("distanceStr")).toString())
        .arg(latest.value(QStringLiteral("maxAltM")).toDouble(), 0, 'f', 1)
        .arg(latest.value(QStringLiteral("healthScore")).toInt())
        .arg(latest.value(QStringLiteral("healthStatus")).toString())
        .arg(latest.value(QStringLiteral("issueCount")).toInt());
}

QString FlightLogAnalyzer::aiAnomalyInsight() const
{
    if (!_hasAnalysis) {
        return {};
    }
    if (_anomalies.isEmpty()) {
        return tr("• Latest log (%1): 0 anomalies detected (Health %2/100).").arg(_currentFileName).arg(_healthScore);
    }
    QStringList lines;
    lines << tr("• Latest log (%1) flagged %2 issue(s):").arg(_currentFileName).arg(_anomalies.size());
    const int limit = std::min<int>(3, static_cast<int>(_anomalies.size()));
    for (int i = 0; i < limit; ++i) {
        const QVariantMap a = _anomalies.at(i).toMap();
        lines << tr("  - [%1] %2: %3")
                     .arg(a.value(QStringLiteral("severity")).toString().toUpper(),
                          a.value(QStringLiteral("title")).toString(),
                          a.value(QStringLiteral("detail")).toString());
    }
    return lines.join(QLatin1Char('\n'));
}

QString FlightLogAnalyzer::aiMaintenanceInsight() const
{
    if (_maintenanceAlerts.isEmpty()) {
        return tr("Fleet Maintenance: No overdue alerts (%1 flights, %2 logged).")
            .arg(_fleetOverview.value(QStringLiteral("totalFlights")).toInt())
            .arg(_fleetOverview.value(QStringLiteral("totalHoursStr")).toString());
    }
    QStringList lines;
    lines << tr("Fleet Maintenance Alerts (%1):").arg(_maintenanceAlerts.size());
    for (const QVariant &v : _maintenanceAlerts) {
        const QVariantMap a = v.toMap();
        lines << tr("• [%1] %2 — %3")
                     .arg(a.value(QStringLiteral("severity")).toString().toUpper(),
                          a.value(QStringLiteral("title")).toString(),
                          a.value(QStringLiteral("detail")).toString());
    }
    return lines.join(QLatin1Char('\n'));
}

QVariantList FlightLogAnalyzer::listSavedMissions(const QString &dirPath) const
{
    QVariantList result;
    const QString localDir = normalizeLocalPath(dirPath).trimmed();
    if (localDir.isEmpty()) {
        return result;
    }

    QDir dir(localDir);
    if (!dir.exists()) {
        return result;
    }

    const QFileInfoList files = dir.entryInfoList(
        { QStringLiteral("*.plan"), QStringLiteral("*.PLAN") },
        QDir::Files | QDir::Readable,
        QDir::Time);

    for (const QFileInfo &fi : files) {
        QVariantMap item;
        item[QStringLiteral("fileName")] = fi.fileName();
        item[QStringLiteral("baseName")] = fi.completeBaseName();
        item[QStringLiteral("filePath")] = fi.absoluteFilePath();
        item[QStringLiteral("modifiedStr")] = fi.lastModified().toString(QStringLiteral("yyyy-MM-dd HH:mm"));
        const qint64 sz = fi.size();
        item[QStringLiteral("sizeStr")] = (sz < 1024)
            ? QStringLiteral("%1 B").arg(sz)
            : QStringLiteral("%1 KB").arg(sz / 1024.0, 0, 'f', 1);
        result.append(item);
    }
    return result;
}

QString FlightLogAnalyzer::buildAutoMissionFilePath(const QString &dirPath, const QString &prefix) const
{
    const QString localDir = normalizeLocalPath(dirPath).trimmed();
    if (localDir.isEmpty()) {
        return {};
    }
    QDir dir(localDir);
    if (!dir.exists()) {
        dir.mkpath(QStringLiteral("."));
    }
    const QString cleanPrefix = prefix.trimmed().isEmpty() ? QStringLiteral("Mission") : prefix.trimmed();
    const QString stamp = QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd_HH-mm-ss"));
    return dir.filePath(QStringLiteral("%1_%2.plan").arg(cleanPrefix, stamp));
}

bool FlightLogAnalyzer::copyLogFile(const QString &sourcePath, const QString &destinationPath) const
{
    const QString src = normalizeLocalPath(sourcePath).trimmed();
    const QString dst = normalizeLocalPath(destinationPath).trimmed();
    if (src.isEmpty() || dst.isEmpty() || !QFileInfo::exists(src)) {
        return false;
    }
    if (QFileInfo::exists(dst)) {
        QFile::remove(dst);
    }
    return QFile::copy(src, dst);
}

void FlightLogAnalyzer::_analyzeTLogFile(const QString &filePath)
{
    QFile file(filePath);
    if (!file.open(QIODevice::ReadOnly)) {
        _errorMessage = tr("Unable to open telemetry log: %1").arg(filePath);
        emit errorMessageChanged();
        emit analysisFinished(false, _errorMessage);
        return;
    }

    _summary.clear();
    _anomalies.clear();
    _trackPath.clear();
    _modeSegments.clear();
    _tlogSamples.clear();
    _isTLog = true;

    mavlink_message_t rxMsg{};
    mavlink_message_t decodedMsg{};
    mavlink_status_t parseStatus{};
    mavlink_status_t outStatus{};

    double firstTsSec = -1.0;
    double lastTsSec = 0.0;
    double curTsSec = 0.0;
    int packetCount = 0;

    double totalDistanceM = 0.0;
    double prevLat = 0.0;
    double prevLon = 0.0;
    bool havePrevCoord = false;

    double maxAltM = 0.0;
    double maxSpeedMs = 0.0;
    double startVoltage = 0.0;
    double minVoltage = std::numeric_limits<double>::max();
    double maxVoltage = 0.0;
    double maxCurrentA = 0.0;
    double sumCurrentA = 0.0;
    int currentSamples = 0;
    double consumedMah = 0.0;
    double firstConsumedMah = -1.0;
    double lastConsumedMah = 0.0;
    int minSats = -1;
    int maxSats = -1;
    double worstHdop = -1.0;
    double maxVibration = 0.0;
    int totalClipCount = 0;
    QString vehicleTypeStr = tr("MAVLink UAS");
    QString currentMode = QStringLiteral("UNKNOWN");
    QStringList seenModes;

    double curLat = 0.0;
    double curLon = 0.0;
    bool curHasCoord = false;
    double curAlt = 0.0;
    double curSpeed = 0.0;
    double curVolt = 0.0;
    double curCurr = 0.0;
    double curGimbalPitch = 0.0;
    double curGimbalRoll = 0.0;
    double curGimbalYaw = 0.0;
    bool curHasGimbal = false;
    double lastSampleRecordedSec = -1.0;

    QVector<QPair<double, QString>> statusTexts;
    double motorSums[4] = {0.0, 0.0, 0.0, 0.0};
    int motorCounts[4] = {0, 0, 0, 0};

    QVector<QVariantMap> rawTrackPoints;
    const QByteArray data = file.readAll();
    const char *bytes = data.constData();
    const qsizetype totalBytes = data.size();

    qsizetype pos = 0;
    bool expectingTimestamp = true;
    while (pos < totalBytes) {
        // Standard QGC .tlog format: 8-byte big-endian microsecond timestamp ONLY at packet boundaries
        if (expectingTimestamp && pos + 9 <= totalBytes) {
            const uint8_t nextMagic = static_cast<uint8_t>(bytes[pos + 8]);
            if (nextMagic == 0xFD || nextMagic == 0xFE) {
                const auto *u = reinterpret_cast<const quint8 *>(bytes + pos);
                const quint64 tsUsec = (static_cast<quint64>(u[0]) << 56)
                                     | (static_cast<quint64>(u[1]) << 48)
                                     | (static_cast<quint64>(u[2]) << 40)
                                     | (static_cast<quint64>(u[3]) << 32)
                                     | (static_cast<quint64>(u[4]) << 24)
                                     | (static_cast<quint64>(u[5]) << 16)
                                     | (static_cast<quint64>(u[6]) << 8)
                                     | static_cast<quint64>(u[7]);
                if (tsUsec > 1500000000000000ULL && tsUsec < 2200000000000000ULL) {
                    const double candidateSec = static_cast<double>(tsUsec) * 1e-6;
                    if (firstTsSec < 0.0) {
                        firstTsSec = candidateSec;
                        curTsSec = candidateSec;
                        lastTsSec = candidateSec;
                    } else if (candidateSec >= firstTsSec && (candidateSec - firstTsSec) <= 43200.0) {
                        // Accept only monotonic/plausible timestamps within 12 hours of log start
                        curTsSec = candidateSec;
                        lastTsSec = std::max(lastTsSec, candidateSec);
                    }
                    pos += 8;
                    expectingTimestamp = false;
                }
            }
        }

        const uint8_t byte = static_cast<uint8_t>(bytes[pos++]);
        const uint8_t frameState = mavlink_frame_char_buffer(&rxMsg, &parseStatus, byte, &decodedMsg, &outStatus);
        if (frameState == MAVLINK_FRAMING_BAD_CRC || frameState == MAVLINK_FRAMING_BAD_SIGNATURE) {
            expectingTimestamp = true;
            continue;
        }
        if (frameState != MAVLINK_FRAMING_OK) {
            continue;
        }
        expectingTimestamp = true;

        ++packetCount;
        const double relSec = (firstTsSec >= 0.0) ? std::max(0.0, curTsSec - firstTsSec) : 0.0;

        switch (decodedMsg.msgid) {
        case MAVLINK_MSG_ID_HEARTBEAT: {
            mavlink_heartbeat_t hb{};
            mavlink_msg_heartbeat_decode(&decodedMsg, &hb);
            if (hb.type != MAV_TYPE_GCS && hb.type != MAV_TYPE_GIMBAL && hb.type != MAV_TYPE_ONBOARD_CONTROLLER) {
                if (hb.type == MAV_TYPE_QUADROTOR) vehicleTypeStr = tr("Quadrotor");
                else if (hb.type == MAV_TYPE_HEXAROTOR) vehicleTypeStr = tr("Hexarotor");
                else if (hb.type == MAV_TYPE_OCTOROTOR) vehicleTypeStr = tr("Octorotor");
                else if (hb.type == MAV_TYPE_FIXED_WING) vehicleTypeStr = tr("Fixed Wing");
                else if (hb.type == MAV_TYPE_VTOL_TILTROTOR || hb.type == MAV_TYPE_VTOL_TAILSITTER_QUADROTOR) vehicleTypeStr = tr("VTOL");

                if (hb.autopilot == MAV_AUTOPILOT_ARDUPILOTMEGA) {
                    switch (hb.custom_mode) {
                    case 0: currentMode = QStringLiteral("STABILIZE"); break;
                    case 2: currentMode = QStringLiteral("ALT_HOLD"); break;
                    case 3: currentMode = QStringLiteral("AUTO"); break;
                    case 4: currentMode = QStringLiteral("GUIDED"); break;
                    case 5: currentMode = QStringLiteral("LOITER"); break;
                    case 6: currentMode = QStringLiteral("RTL"); break;
                    case 9: currentMode = QStringLiteral("LAND"); break;
                    case 16: currentMode = QStringLiteral("POSHOLD"); break;
                    case 17: currentMode = QStringLiteral("BRAKE"); break;
                    case 21: currentMode = QStringLiteral("SMART_RTL"); break;
                    case 24: currentMode = QStringLiteral("ZIGZAG"); break;
                    default: currentMode = QStringLiteral("MODE_%1").arg(hb.custom_mode); break;
                    }
                } else {
                    currentMode = (hb.base_mode & MAV_MODE_FLAG_AUTO_ENABLED) ? QStringLiteral("AUTO") : QStringLiteral("MANUAL");
                }
                if (!seenModes.contains(currentMode)) {
                    seenModes.append(currentMode);
                }
            }
            break;
        }
        case MAVLINK_MSG_ID_GLOBAL_POSITION_INT: {
            mavlink_global_position_int_t gpos{};
            mavlink_msg_global_position_int_decode(&decodedMsg, &gpos);
            const double lat = static_cast<double>(gpos.lat) * 1e-7;
            const double lon = static_cast<double>(gpos.lon) * 1e-7;
            const double alt = static_cast<double>(gpos.relative_alt) * 1e-3;
            const double spd = std::hypot(static_cast<double>(gpos.vx) * 0.01, static_cast<double>(gpos.vy) * 0.01);

            curAlt = alt;
            curSpeed = spd;
            maxAltM = std::max(maxAltM, alt);
            maxSpeedMs = std::max(maxSpeedMs, spd);

            if (std::fabs(lat) > 0.001 && std::fabs(lon) > 0.001 && std::fabs(lat) <= 90.0 && std::fabs(lon) <= 180.0) {
                curLat = lat;
                curLon = lon;
                curHasCoord = true;
                if (havePrevCoord) {
                    const double seg = _haversineMeters(prevLat, prevLon, lat, lon);
                    if (seg < 500.0) {
                        totalDistanceM += seg;
                    }
                }
                prevLat = lat;
                prevLon = lon;
                havePrevCoord = true;

                QVariantMap pt;
                pt[QStringLiteral("latitude")] = lat;
                pt[QStringLiteral("longitude")] = lon;
                rawTrackPoints.append(pt);
            }
            break;
        }
        case MAVLINK_MSG_ID_GPS_RAW_INT: {
            mavlink_gps_raw_int_t gps{};
            mavlink_msg_gps_raw_int_decode(&decodedMsg, &gps);
            if (gps.satellites_visible != 255) {
                const int sats = static_cast<int>(gps.satellites_visible);
                if (minSats < 0 || sats < minSats) minSats = sats;
                if (sats > maxSats) maxSats = sats;
            }
            if (gps.eph != UINT16_MAX && gps.eph > 0) {
                const double hdop = static_cast<double>(gps.eph) * 0.01;
                if (hdop < 50.0) {
                    worstHdop = std::max(worstHdop, hdop);
                }
            }
            break;
        }
        case MAVLINK_MSG_ID_SYS_STATUS: {
            mavlink_sys_status_t sys{};
            mavlink_msg_sys_status_decode(&decodedMsg, &sys);
            if (sys.voltage_battery != UINT16_MAX && sys.voltage_battery > 1000) {
                const double v = static_cast<double>(sys.voltage_battery) * 0.001;
                if (startVoltage <= 0.0) startVoltage = v;
                minVoltage = std::min(minVoltage, v);
                maxVoltage = std::max(maxVoltage, v);
                curVolt = v;
            }
            if (sys.current_battery >= 0) {
                const double a = static_cast<double>(sys.current_battery) * 0.01;
                if (a < 500.0) {
                    maxCurrentA = std::max(maxCurrentA, a);
                    sumCurrentA += a;
                    ++currentSamples;
                    curCurr = a;
                }
            }
            break;
        }
        case MAVLINK_MSG_ID_BATTERY_STATUS: {
            mavlink_battery_status_t bat{};
            mavlink_msg_battery_status_decode(&decodedMsg, &bat);
            if (bat.current_consumed >= 0) {
                const double c = static_cast<double>(bat.current_consumed);
                if (firstConsumedMah < 0.0) {
                    firstConsumedMah = c;
                }
                lastConsumedMah = std::max(lastConsumedMah, c);
            }
            break;
        }
        case MAVLINK_MSG_ID_VIBRATION: {
            mavlink_vibration_t vib{};
            mavlink_msg_vibration_decode(&decodedMsg, &vib);
            maxVibration = std::max({maxVibration,
                                     static_cast<double>(vib.vibration_x),
                                     static_cast<double>(vib.vibration_y),
                                     static_cast<double>(vib.vibration_z)});
            totalClipCount = std::max(totalClipCount,
                                      static_cast<int>(vib.clipping_0 + vib.clipping_1 + vib.clipping_2));
            break;
        }
        case MAVLINK_MSG_ID_SERVO_OUTPUT_RAW: {
            mavlink_servo_output_raw_t srv{};
            mavlink_msg_servo_output_raw_decode(&decodedMsg, &srv);
            const uint16_t ch[4] = { srv.servo1_raw, srv.servo2_raw, srv.servo3_raw, srv.servo4_raw };
            for (int c = 0; c < 4; ++c) {
                if (ch[c] > 1100 && ch[c] < 2100) {
                    motorSums[c] += ch[c];
                    motorCounts[c] += 1;
                }
            }
            break;
        }
        case MAVLINK_MSG_ID_MOUNT_STATUS: {
            mavlink_mount_status_t ms{};
            mavlink_msg_mount_status_decode(&decodedMsg, &ms);
            curGimbalPitch = static_cast<double>(ms.pointing_a) / 100.0;
            curGimbalRoll = static_cast<double>(ms.pointing_b) / 100.0;
            curGimbalYaw = static_cast<double>(ms.pointing_c) / 100.0;
            curHasGimbal = true;
            break;
        }
        case MAVLINK_MSG_ID_GIMBAL_DEVICE_ATTITUDE_STATUS: {
            mavlink_gimbal_device_attitude_status_t gd{};
            mavlink_msg_gimbal_device_attitude_status_decode(&decodedMsg, &gd);
            const double w = gd.q[0];
            const double x = gd.q[1];
            const double y = gd.q[2];
            const double z = gd.q[3];
            const double normSq = w * w + x * x + y * y + z * z;
            if (normSq > 1e-6) {
                const double sinrCosp = 2.0 * (w * x + y * z);
                const double cosrCosp = 1.0 - 2.0 * (x * x + y * y);
                const double sinp = std::clamp(2.0 * (w * y - z * x), -1.0, 1.0);
                const double sinyCosp = 2.0 * (w * z + x * y);
                const double cosyCosp = 1.0 - 2.0 * (y * y + z * z);
                constexpr double kRad2Deg = 57.29577951308232;
                curGimbalRoll = std::atan2(sinrCosp, cosrCosp) * kRad2Deg;
                curGimbalPitch = std::asin(sinp) * kRad2Deg;
                curGimbalYaw = std::atan2(sinyCosp, cosyCosp) * kRad2Deg;
                curHasGimbal = true;
            }
            break;
        }
        case MAVLINK_MSG_ID_STATUSTEXT: {
            mavlink_statustext_t st{};
            mavlink_msg_statustext_decode(&decodedMsg, &st);
            const QString txt = QString::fromLatin1(st.text, strnlen(st.text, sizeof(st.text))).trimmed();
            if (!txt.isEmpty()) {
                statusTexts.append({relSec, txt});
            }
            break;
        }
        default:
            break;
        }

        // Record a replay sample every ~0.5s for smooth scrubbing
        if (firstTsSec >= 0.0 && (lastSampleRecordedSec < 0.0 || (relSec - lastSampleRecordedSec) >= 0.5)) {
            TLogSample s;
            s.timeSec = relSec;
            s.lat = curLat;
            s.lon = curLon;
            s.hasCoord = curHasCoord;
            s.alt = curAlt;
            s.speed = curSpeed;
            s.voltage = curVolt;
            s.current = curCurr;
            s.gimbalPitch = curGimbalPitch;
            s.gimbalRoll = curGimbalRoll;
            s.gimbalYaw = curGimbalYaw;
            s.hasGimbal = curHasGimbal;
            s.mode = currentMode;
            _tlogSamples.append(s);
            lastSampleRecordedSec = relSec;
        }
    }

    if (packetCount == 0) {
        _errorMessage = tr("No valid MAVLink packets found in %1.").arg(QFileInfo(filePath).fileName());
        emit errorMessageChanged();
        emit analysisFinished(false, _errorMessage);
        return;
    }

    // Downsample trackPath for QML MapPolyline
    const qsizetype rawCount = rawTrackPoints.size();
    const qsizetype step = std::max<qsizetype>(1, rawCount / 1500);
    for (qsizetype i = 0; i < rawCount; i += step) {
        _trackPath.append(rawTrackPoints.at(i));
    }
    if (rawCount > 1 && ((rawCount - 1) % step) != 0) {
        _trackPath.append(rawTrackPoints.constLast());
    }

    const double durationSec = (firstTsSec >= 0.0) ? std::max(0.0, lastTsSec - firstTsSec) : 0.0;
    const double avgCurrentA = (currentSamples > 0) ? (sumCurrentA / currentSamples) : 0.0;
    if (firstConsumedMah >= 0.0 && lastConsumedMah >= firstConsumedMah) {
        consumedMah = lastConsumedMah - firstConsumedMah;
    }
    if (consumedMah <= 0.0 && avgCurrentA > 0.0 && durationSec > 0.0) {
        consumedMah = (avgCurrentA * (durationSec / 3600.0)) * 1000.0;
    }
    if (minVoltage == std::numeric_limits<double>::max()) {
        minVoltage = 0.0;
    }
    const double voltageSag = (maxVoltage > minVoltage && minVoltage > 0.0) ? (maxVoltage - minVoltage) : 0.0;
    const double drainRate = (durationSec >= 10.0) ? (consumedMah / (durationSec / 60.0)) : 0.0;

    _currentFilePath = filePath;
    _currentFileName = QFileInfo(filePath).fileName();
    _minTimestamp = 0.0;
    _maxTimestamp = durationSec;

    const QDateTime startDt = (firstTsSec > 1000000000.0)
        ? QDateTime::fromSecsSinceEpoch(static_cast<qint64>(firstTsSec))
        : QFileInfo(filePath).lastModified();

    _summary[QStringLiteral("fileName")] = _currentFileName;
    _summary[QStringLiteral("filePath")] = _currentFilePath;
    _summary[QStringLiteral("vehicleType")] = vehicleTypeStr;
    _summary[QStringLiteral("startTimeStr")] = startDt.toLocalTime().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    _summary[QStringLiteral("startTimeIso")] = startDt.toUTC().toString(Qt::ISODate);
    _summary[QStringLiteral("durationSec")] = durationSec;
    _summary[QStringLiteral("durationStr")] = _formatDuration(durationSec);
    _summary[QStringLiteral("distanceM")] = totalDistanceM;
    _summary[QStringLiteral("distanceStr")] = (totalDistanceM >= 1000.0)
        ? QStringLiteral("%1 km").arg(totalDistanceM / 1000.0, 0, 'f', 2)
        : QStringLiteral("%1 m").arg(totalDistanceM, 0, 'f', 0);
    _summary[QStringLiteral("maxAltM")] = maxAltM;
    _summary[QStringLiteral("maxAltStr")] = QStringLiteral("%1 m").arg(maxAltM, 0, 'f', 1);
    _summary[QStringLiteral("maxSpeedMs")] = maxSpeedMs;
    _summary[QStringLiteral("maxSpeedStr")] = QStringLiteral("%1 m/s").arg(maxSpeedMs, 0, 'f', 1);
    _summary[QStringLiteral("startVoltage")] = startVoltage;
    _summary[QStringLiteral("minVoltage")] = minVoltage;
    _summary[QStringLiteral("voltageSag")] = voltageSag;
    _summary[QStringLiteral("maxCurrentA")] = maxCurrentA;
    _summary[QStringLiteral("avgCurrentA")] = avgCurrentA;
    _summary[QStringLiteral("consumedMah")] = consumedMah;
    _summary[QStringLiteral("drainRateMahPerMin")] = drainRate;
    _summary[QStringLiteral("minSats")] = minSats;
    _summary[QStringLiteral("maxSats")] = maxSats;
    _summary[QStringLiteral("worstHdop")] = worstHdop;
    _summary[QStringLiteral("maxVibration")] = maxVibration;
    _summary[QStringLiteral("clipCount")] = totalClipCount;
    _summary[QStringLiteral("modes")] = seenModes;
    _summary[QStringLiteral("sampleCount")] = packetCount;
    _summary[QStringLiteral("dropoutCount")] = 0;
    _summary[QStringLiteral("droneId")] = _pendingDroneId;
    _summary[QStringLiteral("batteryId")] = _pendingBatteryId;
    _summary[QStringLiteral("pilotName")] = _pendingPilotName;

    // Anomaly detection on .tlog metrics + STATUSTEXT messages
    int score = 100;
    auto addIssue = [&](const QString &severity, const QString &category, const QString &title,
                        const QString &detail, double ts, int penalty) {
        QVariantMap item;
        item[QStringLiteral("severity")] = severity;
        item[QStringLiteral("category")] = category;
        item[QStringLiteral("title")] = title;
        item[QStringLiteral("detail")] = detail;
        item[QStringLiteral("timestamp")] = ts;
        item[QStringLiteral("timeStr")] = _formatDuration(ts);
        _anomalies.append(item);
        score = std::max(0, score - penalty);
    };

    if (maxVibration > 60.0) {
        addIssue(QStringLiteral("critical"), QStringLiteral("Vibration"), tr("Critical Vibration Detected"),
                 tr("Peak vibration reached %1 m/s² (>60 m/s²).").arg(maxVibration, 0, 'f', 1), 0.0, 25);
    } else if (maxVibration > 30.0) {
        addIssue(QStringLiteral("warning"), QStringLiteral("Vibration"), tr("Elevated Vibration Levels"),
                 tr("Peak vibration reached %1 m/s² (>30 m/s²).").arg(maxVibration, 0, 'f', 1), 0.0, 12);
    }
    if (totalClipCount > 0) {
        addIssue(QStringLiteral("critical"), QStringLiteral("Vibration"), tr("Accelerometer Clipping (%1)").arg(totalClipCount),
                 tr("IMU accelerometer saturated during flight."), 0.0, 20);
    }
    if (minSats >= 0 && minSats < 6) {
        addIssue(QStringLiteral("critical"), QStringLiteral("GPS"), tr("Low Satellite Count (min %1)").arg(minSats),
                 tr("GNSS dropped below 6 satellites during telemetry log."), 0.0, 20);
    }
    if (worstHdop > 2.5) {
        addIssue(QStringLiteral("warning"), QStringLiteral("GPS"), tr("High GPS HDOP (%1)").arg(worstHdop, 0, 'f', 2),
                 tr("HDOP exceeded 2.5 during flight."), 0.0, 10);
    }
    if (voltageSag > 4.0) {
        addIssue(QStringLiteral("critical"), QStringLiteral("Power"), tr("Severe Battery Voltage Sag (%1 V)").arg(voltageSag, 0, 'f', 2),
                 tr("Minimum voltage reached %1 V.").arg(minVoltage, 0, 'f', 2), 0.0, 20);
    } else if (voltageSag > 2.5) {
        addIssue(QStringLiteral("warning"), QStringLiteral("Power"), tr("Notable Battery Voltage Sag (%1 V)").arg(voltageSag, 0, 'f', 2),
                 tr("Minimum voltage reached %1 V.").arg(minVoltage, 0, 'f', 2), 0.0, 10);
    }

    QVector<double> motorAvgs;
    for (int c = 0; c < 4; ++c) {
        if (motorCounts[c] > 20) motorAvgs.append(motorSums[c] / motorCounts[c]);
    }
    if (motorAvgs.size() == 4) {
        const auto [mn, mx] = std::minmax_element(motorAvgs.cbegin(), motorAvgs.cend());
        if ((*mx - *mn) > 180.0) {
            addIssue(QStringLiteral("warning"), QStringLiteral("Propulsion"),
                     tr("Motor Output Imbalance (%1 µs spread)").arg(*mx - *mn, 0, 'f', 0),
                     tr("Sustained PWM spread across motors 1–4."), 0.0, 12);
        }
    }

    int failsafeHits = 0;
    int ekfHits = 0;
    int compassHits = 0;
    for (const auto &entry : statusTexts) {
        const QString lower = entry.second.toLower();
        if (lower.contains(QStringLiteral("failsafe")) && failsafeHits < 3) {
            ++failsafeHits;
            addIssue(QStringLiteral("critical"), QStringLiteral("Failsafe"), tr("Failsafe Event"), entry.second, entry.first, 25);
        } else if (lower.contains(QStringLiteral("ekf")) && (lower.contains(QStringLiteral("err")) || lower.contains(QStringLiteral("fail")) || lower.contains(QStringLiteral("variance"))) && ekfHits < 3) {
            ++ekfHits;
            addIssue(QStringLiteral("critical"), QStringLiteral("EKF"), tr("EKF Estimator Fault"), entry.second, entry.first, 20);
        } else if ((lower.contains(QStringLiteral("compass")) || lower.contains(QStringLiteral("mag"))) && (lower.contains(QStringLiteral("err")) || lower.contains(QStringLiteral("fail")) || lower.contains(QStringLiteral("inconsistent"))) && compassHits < 2) {
            ++compassHits;
            addIssue(QStringLiteral("warning"), QStringLiteral("Compass"), tr("Compass Warning"), entry.second, entry.first, 12);
        }
    }

    _healthScore = std::clamp(score, 0, 100);
    _healthStatus = (_healthScore >= 85) ? tr("Healthy")
                  : (_healthScore >= 60) ? tr("Review Recommended")
                                         : tr("Action Required");
    _summary[QStringLiteral("healthScore")] = _healthScore;
    _summary[QStringLiteral("healthStatus")] = _healthStatus;
    _summary[QStringLiteral("issueCount")] = _anomalies.size();

    _hasAnalysis = true;
    _recordCurrentFlightToHistory();
    emit analysisChanged();
    emit analysisFinished(true, tr("Analyzed %1 (%2 MAVLink packets)").arg(_currentFileName).arg(packetCount));
}

void FlightLogAnalyzer::_analyzeCsvFile(const QString &filePath)
{
    QFile file(filePath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        _errorMessage = tr("Unable to open CSV log: %1").arg(filePath);
        emit errorMessageChanged();
        emit analysisFinished(false, _errorMessage);
        return;
    }

    if (_parser) {
        _parser->clear();
    }
    _hasAnalysis = false;
    _isTLog = true;
    _tlogSamples.clear();
    _summary.clear();
    _anomalies.clear();
    _trackPath.clear();
    _modeSegments.clear();

    QTextStream in(&file);
    if (in.atEnd()) {
        _errorMessage = tr("CSV log file is empty.");
        emit errorMessageChanged();
        emit analysisFinished(false, _errorMessage);
        return;
    }

    const QStringList headers = in.readLine().split(QLatin1Char(','));
    auto colIndex = [&](const QString &name) -> int {
        for (int i = 0; i < headers.size(); ++i) {
            if (headers.at(i).trimmed().compare(name, Qt::CaseInsensitive) == 0) {
                return i;
            }
        }
        return -1;
    };

    const int iTs = colIndex(QStringLiteral("Timestamp"));
    const int iMode = colIndex(QStringLiteral("FlightMode"));
    const int iLat = colIndex(QStringLiteral("Latitude_deg"));
    const int iLon = colIndex(QStringLiteral("Longitude_deg"));
    const int iAltRel = colIndex(QStringLiteral("AltRel_m"));
    const int iAltAmsl = colIndex(QStringLiteral("AltAMSL_m"));
    const int iSpd = colIndex(QStringLiteral("GroundSpeed_mps"));
    const int iSats = colIndex(QStringLiteral("Satellites"));
    const int iHdop = colIndex(QStringLiteral("HDOP"));
    const int iVolt = colIndex(QStringLiteral("BatteryVoltage_V"));
    const int iCurr = colIndex(QStringLiteral("BatteryCurrent_A"));
    const int iGPit = colIndex(QStringLiteral("GimbalPitch_deg"));
    const int iGRol = colIndex(QStringLiteral("GimbalRoll_deg"));
    const int iGYaw = colIndex(QStringLiteral("GimbalYaw_deg"));

    auto parseDouble = [](const QStringList &cols, int idx, bool *okOut = nullptr) -> double {
        if (idx < 0 || idx >= cols.size()) {
            if (okOut) *okOut = false;
            return 0.0;
        }
        const QString s = cols.at(idx).trimmed();
        if (s.isEmpty() || s == QStringLiteral("N/A")) {
            if (okOut) *okOut = false;
            return 0.0;
        }
        bool ok = false;
        const double v = s.toDouble(&ok);
        if (okOut) *okOut = ok && std::isfinite(v);
        return ok ? v : 0.0;
    };

    QDateTime firstDt;
    QDateTime lastDt;
    double maxAlt = 0.0;
    double maxSpeed = 0.0;
    double totalDistM = 0.0;
    double prevLat = 0.0;
    double prevLon = 0.0;
    bool havePrevCoord = false;
    double minVolt = std::numeric_limits<double>::max();
    double maxVolt = 0.0;
    double maxCurr = 0.0;
    int minSats = -1;
    double worstHdop = -1.0;
    QStringList seenModes;
    QVariantList rawTrackPoints;
    int rowCount = 0;

    while (!in.atEnd()) {
        const QString line = in.readLine().trimmed();
        if (line.isEmpty()) {
            continue;
        }
        const QStringList cols = line.split(QLatin1Char(','));
        QDateTime dt;
        if (iTs >= 0 && iTs < cols.size()) {
            dt = QDateTime::fromString(cols.at(iTs).trimmed(), Qt::ISODateWithMs);
            if (!dt.isValid()) {
                dt = QDateTime::fromString(cols.at(iTs).trimmed(), Qt::ISODate);
            }
        }
        if (!dt.isValid()) {
            dt = firstDt.isValid() ? firstDt.addMSecs(rowCount * 1000) : QFileInfo(filePath).lastModified();
        }
        if (!firstDt.isValid()) {
            firstDt = dt;
        }
        lastDt = dt;
        const double relSec = std::max(0.0, static_cast<double>(firstDt.msecsTo(dt)) / 1000.0);

        bool latOk = false, lonOk = false, altOk = false, spdOk = false, voltOk = false, currOk = false;
        bool gpOk = false, grOk = false, gyOk = false, satOk = false, hdopOk = false;
        const double lat = parseDouble(cols, iLat, &latOk);
        const double lon = parseDouble(cols, iLon, &lonOk);
        double alt = parseDouble(cols, iAltRel, &altOk);
        if (!altOk) alt = parseDouble(cols, iAltAmsl, &altOk);
        const double spd = parseDouble(cols, iSpd, &spdOk);
        const double volt = parseDouble(cols, iVolt, &voltOk);
        const double curr = parseDouble(cols, iCurr, &currOk);
        const double gPit = parseDouble(cols, iGPit, &gpOk);
        const double gRol = parseDouble(cols, iGRol, &grOk);
        const double gYaw = parseDouble(cols, iGYaw, &gyOk);
        const double sats = parseDouble(cols, iSats, &satOk);
        const double hdop = parseDouble(cols, iHdop, &hdopOk);
        const QString mode = (iMode >= 0 && iMode < cols.size() && !cols.at(iMode).trimmed().isEmpty())
            ? cols.at(iMode).trimmed()
            : QStringLiteral("TELEMETRY");

        if (!seenModes.contains(mode) && mode != QStringLiteral("N/A")) {
            seenModes.append(mode);
        }

        const bool validCoord = latOk && lonOk && (std::abs(lat) > 0.0001 || std::abs(lon) > 0.0001);
        if (validCoord) {
            if (havePrevCoord) {
                const double seg = _haversineMeters(prevLat, prevLon, lat, lon);
                if (seg < 500.0) {
                    totalDistM += seg;
                }
            }
            prevLat = lat;
            prevLon = lon;
            havePrevCoord = true;
            QVariantMap pt;
            pt[QStringLiteral("latitude")] = lat;
            pt[QStringLiteral("longitude")] = lon;
            rawTrackPoints.append(pt);
        }

        if (altOk) maxAlt = std::max(maxAlt, alt);
        if (spdOk) maxSpeed = std::max(maxSpeed, spd);
        if (voltOk && volt > 1.0) {
            minVolt = std::min(minVolt, volt);
            maxVolt = std::max(maxVolt, volt);
        }
        if (currOk) maxCurr = std::max(maxCurr, curr);
        if (satOk) {
            const int sInt = static_cast<int>(sats);
            if (minSats < 0 || sInt < minSats) minSats = sInt;
        }
        if (hdopOk && hdop < 50.0) {
            worstHdop = std::max(worstHdop, hdop);
        }

        TLogSample s;
        s.timeSec = relSec;
        s.lat = lat;
        s.lon = lon;
        s.hasCoord = validCoord;
        s.alt = altOk ? alt : 0.0;
        s.speed = spdOk ? spd : 0.0;
        s.voltage = voltOk ? volt : 0.0;
        s.current = currOk ? curr : 0.0;
        s.gimbalPitch = gpOk ? gPit : 0.0;
        s.gimbalRoll = grOk ? gRol : 0.0;
        s.gimbalYaw = gyOk ? gYaw : 0.0;
        s.hasGimbal = gpOk || grOk || gyOk;
        s.mode = mode;
        _tlogSamples.append(s);
        ++rowCount;
    }

    if (rowCount == 0) {
        _errorMessage = tr("No telemetry rows found in %1.").arg(QFileInfo(filePath).fileName());
        emit errorMessageChanged();
        emit analysisFinished(false, _errorMessage);
        return;
    }

    const qsizetype rawCount = rawTrackPoints.size();
    const qsizetype step = std::max<qsizetype>(1, rawCount / 1500);
    for (qsizetype i = 0; i < rawCount; i += step) {
        _trackPath.append(rawTrackPoints.at(i));
    }
    if (rawCount > 1 && ((rawCount - 1) % step) != 0) {
        _trackPath.append(rawTrackPoints.constLast());
    }

    const double durationSec = (firstDt.isValid() && lastDt.isValid())
        ? std::max(0.0, static_cast<double>(firstDt.msecsTo(lastDt)) / 1000.0)
        : 0.0;
    if (minVolt == std::numeric_limits<double>::max()) {
        minVolt = 0.0;
    }

    _currentFilePath = filePath;
    _currentFileName = QFileInfo(filePath).fileName();
    _minTimestamp = 0.0;
    _maxTimestamp = durationSec;

    const QDateTime startDt = firstDt.isValid() ? firstDt : QFileInfo(filePath).lastModified();
    _summary[QStringLiteral("fileName")] = _currentFileName;
    _summary[QStringLiteral("filePath")] = _currentFilePath;
    _summary[QStringLiteral("vehicleType")] = tr("GCS Telemetry + Gimbal CSV");
    _summary[QStringLiteral("startTimeStr")] = startDt.toLocalTime().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    _summary[QStringLiteral("startTimeIso")] = startDt.toUTC().toString(Qt::ISODate);
    _summary[QStringLiteral("durationSec")] = durationSec;
    _summary[QStringLiteral("durationStr")] = _formatDuration(durationSec);
    _summary[QStringLiteral("distanceM")] = totalDistM;
    _summary[QStringLiteral("distanceKm")] = totalDistM / 1000.0;
    _summary[QStringLiteral("maxAltitudeM")] = maxAlt;
    _summary[QStringLiteral("maxSpeedMps")] = maxSpeed;
    _summary[QStringLiteral("minVoltageV")] = minVolt;
    _summary[QStringLiteral("maxVoltageV")] = maxVolt;
    _summary[QStringLiteral("voltageSagV")] = (maxVolt > minVolt && minVolt > 0.0) ? (maxVolt - minVolt) : 0.0;
    _summary[QStringLiteral("maxCurrentA")] = maxCurr;
    _summary[QStringLiteral("consumedMah")] = 0.0;
    _summary[QStringLiteral("minSatellites")] = std::max(0, minSats);
    _summary[QStringLiteral("worstHdop")] = (worstHdop > 0.0) ? worstHdop : 0.0;
    _summary[QStringLiteral("modesSummary")] = seenModes.isEmpty() ? tr("Telemetry") : seenModes.join(QStringLiteral(", "));

    _healthScore = 100;
    _healthStatus = tr("Healthy");
    _summary[QStringLiteral("healthScore")] = _healthScore;
    _summary[QStringLiteral("healthStatus")] = _healthStatus;
    _summary[QStringLiteral("issueCount")] = 0;

    _hasAnalysis = true;
    emit analysisChanged();
    emit analysisFinished(true, tr("Analyzed %1 (%2 CSV rows)").arg(_currentFileName).arg(rowCount));
}
