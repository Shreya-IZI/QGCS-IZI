#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QLoggingCategory>
#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QString>
#include <QtCore/QTextStream>
#include <QtCore/QTimer>
#include <QtCore/QTimeZone>

#include "QGCMAVLink.h"

class Vehicle;

Q_DECLARE_LOGGING_CATEGORY(CompanyCsvLoggerLog)

/// Authoritative CSV telemetry and event logger for Chandipur DRDO evaluation.
/// Captures high-resolution vehicle telemetry, raw MAVLink sensors (baro, mag, LRF),
/// gimbal attitude, payload FOV, and correlates snapshot/recording events.
class CompanyCsvLogger : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool    loggingActive        READ loggingActive        WRITE setLoggingActive       NOTIFY loggingActiveChanged)
    Q_PROPERTY(int     loggingRateHz        READ loggingRateHz        WRITE setLoggingRateHz       NOTIFY loggingRateHzChanged)
    Q_PROPERTY(QString logSavePath          READ logSavePath                                       CONSTANT)
    Q_PROPERTY(QString currentLogFileName   READ currentLogFileName                                NOTIFY currentLogFileNameChanged)
    Q_PROPERTY(int     samplesLogged        READ samplesLogged                                     NOTIFY samplesLoggedChanged)
    Q_PROPERTY(int     eventsLogged         READ eventsLogged                                      NOTIFY eventsLoggedChanged)
    Q_PROPERTY(double  lastBaroPressure     READ lastBaroPressure                                  NOTIFY rawSensorsChanged)
    Q_PROPERTY(double  lastMagX             READ lastMagX                                          NOTIFY rawSensorsChanged)
    Q_PROPERTY(double  lastMagY             READ lastMagY                                          NOTIFY rawSensorsChanged)
    Q_PROPERTY(double  lastMagZ             READ lastMagZ                                          NOTIFY rawSensorsChanged)
    Q_PROPERTY(double  lastLrfDistance      READ lastLrfDistance                                   NOTIFY rawSensorsChanged)
    Q_PROPERTY(bool    hasBaroPressure      READ hasBaroPressure                                   NOTIFY rawSensorsChanged)
    Q_PROPERTY(bool    hasMag               READ hasMag                                            NOTIFY rawSensorsChanged)
    Q_PROPERTY(bool    hasLrfDistance       READ hasLrfDistance                                    NOTIFY rawSensorsChanged)
    Q_PROPERTY(bool    hasDroneGpsTime      READ hasDroneGpsTime                                   NOTIFY droneTimeChanged)
    Q_PROPERTY(qint64  currentDroneTimeMs   READ currentDroneTimeMs                                NOTIFY droneTimeChanged)
    Q_PROPERTY(QString droneUtcTimestamp    READ droneUtcTimestamp                                 NOTIFY droneTimeChanged)
    Q_PROPERTY(QString formattedHmsMs       READ formattedHmsMs                                    NOTIFY droneTimeChanged)

public:
    explicit CompanyCsvLogger(QObject *parent = nullptr);
    ~CompanyCsvLogger() override;

    static CompanyCsvLogger *instance();

    bool    loggingActive() const { return _loggingActive; }
    int     loggingRateHz() const { return _loggingRateHz; }
    QString logSavePath() const;
    QString currentLogFileName() const { return _currentLogFileName; }
    int     samplesLogged() const { return _samplesLogged; }
    int     eventsLogged() const { return _eventsLogged; }

    double  lastBaroPressure() const { return _lastBaroPressure; }
    double  lastMagX() const { return _lastMagX; }
    double  lastMagY() const { return _lastMagY; }
    double  lastMagZ() const { return _lastMagZ; }
    double  lastLrfDistance() const;

    bool    hasBaroPressure() const { return _hasBaroPressure; }
    bool    hasMag() const { return _hasMag; }
    bool    hasLrfDistance() const;

    Q_INVOKABLE double lastGimbalPitch() const;
    double  lastGimbalRoll() const;
    /// Compass direction the camera points at, degrees in [-180, 180]
    double  lastGimbalYaw() const;
    /// Gimbal yaw relative to the drone's nose, degrees in [-180, 180]
    Q_INVOKABLE double lastGimbalBodyYaw() const;
    bool    hasGimbalAttitude() const;
    /// True only while a real gimbal or camera is reporting its angles, never for the simulated payload
    Q_INVOKABLE bool hasLiveGimbalAttitude() const;

    bool    hasDroneGpsTime() const;
    qint64  currentDroneTimeMs() const;
    Q_INVOKABLE qint64 liveDroneTimeMs() const { return currentDroneTimeMs(); }
    /// Capture time shared by everything one shutter press produces (file names, CSV, .bin, PPK mark)
    Q_INVOKABLE qint64 snapshotTimeMs();
    /// True shortly after a photo was requested here, while the drone may still be reporting that same photo
    [[nodiscard]] bool snapshotTakenRecently() const;
    /// snapshotTimeMs() formatted for photo file names, UTC
    Q_INVOKABLE QString snapshotFileStamp();
    /// Logs a photo using the active vehicle's current position and attitude
    Q_INVOKABLE void logVehicleSnapshot(const QString &fileName, qint64 captureUtcMs = 0);
    QString droneUtcTimestamp() const;
    QString formattedHmsMs() const;

    Q_INVOKABLE void setLoggingActive(bool active);
    Q_INVOKABLE void setLoggingRateHz(int rateHz);

    Q_INVOKABLE void startLogging();
    Q_INVOKABLE void stopLogging();
    /// Completes the current file and continues in a new one, so that a finished flight can be uploaded.
    Q_INVOKABLE void startNewFile();
    Q_INVOKABLE void openLogFolder();

    /// Explicit event logging API (for QML or programmatic calls)
    Q_INVOKABLE void logSnapshotEvent(const QString &fileName,
                                      double lat, double lon,
                                      double altAmsl, double altRel,
                                      double pitch, double roll, double yaw,
                                      double gimbalPitch, double gimbalRoll, double gimbalYaw,
                                      double fov,
                                      qint64 captureUtcMs = 0);

    Q_INVOKABLE void logRecordStartEvent(const QString &fileName);
    Q_INVOKABLE void logRecordStopEvent(const QString &fileName, int durationSec);

signals:
    void loggingActiveChanged(bool active);
    void loggingRateHzChanged(int rateHz);
    void currentLogFileNameChanged(const QString &fileName);
    void samplesLoggedChanged(int count);
    void eventsLoggedChanged(int count);
    void rawSensorsChanged();
    void droneTimeChanged();

private slots:
    void _onActiveVehicleChanged(Vehicle *vehicle);
    void _onMavlinkMessageReceived(const mavlink_message_t &message);
    void _onPeriodicTimeout();
    void _onVideoImageFileChanged(const QString &imageFile);
    void _onVideoRecordingChanged();

private:
    void _connectVehicle(Vehicle *vehicle);
    void _disconnectVehicle();
    void _initializeTelemetryCsv();
    void _closeTelemetryCsv();
    void _writeHeader();
    void _writeMetadataHeader();
    void _writeTelemetryRow();
    void _mirrorPayloadToAutopilotBin(qint64 droneUtcMs, double gPitch, double gRoll, double gYaw, double gRelYaw,
                                      double gPitchRate, double gRollRate, double gYawRate,
                                      double zoom, double focalMm,
                                      double hfov, double vfov, double dfov, bool fovReported,
                                      double swathW, double swathH, double liveGsd,
                                      double lrfM, double targetLat, double targetLon);
    void _sendStatusTextToVehicle(const QString &text);

    bool        _loggingActive = false;
    int         _loggingRateHz = 10;
    QString     _currentLogFileName;
    int         _samplesLogged = 0;
    int         _eventsLogged = 0;

    // Raw sensor values decoded from MAVLink (matching .bin BARO/IMU/VIBE/POWR/RCOU/RCIN)
    double      _lastBaroPressure = 0.0;
    double      _lastBaroTempC = 0.0;
    double      _lastMagX = 0.0;
    double      _lastMagY = 0.0;
    double      _lastMagZ = 0.0;
    double      _lastAccX = 0.0;
    double      _lastAccY = 0.0;
    double      _lastAccZ = 0.0;
    double      _lastGyroX = 0.0;
    double      _lastGyroY = 0.0;
    double      _lastGyroZ = 0.0;
    double      _lastVibeX = 0.0;
    double      _lastVibeY = 0.0;
    double      _lastVibeZ = 0.0;
    quint32     _lastClip0 = 0;
    quint32     _lastClip1 = 0;
    quint32     _lastClip2 = 0;
    double      _lastVccV = 0.0;
    double      _lastCpuLoadPct = 0.0;
    quint16     _lastMotorPwm[4] = {0, 0, 0, 0};
    quint16     _lastRcPwm[4] = {0, 0, 0, 0};
    double      _lastLrfDistance = 0.0;

    bool        _hasBaroPressure = false;
    bool        _hasBaroTemp = false;
    bool        _hasMag = false;
    bool        _hasImu = false;
    bool        _hasVibe = false;
    bool        _hasPowerStatus = false;
    bool        _hasCpuLoad = false;
    bool        _hasMotors = false;
    bool        _hasRc = false;
    bool        _hasLrfDistance = false;
    qint64      _lastBinMirrorMs = 0;
    qint64      _lastBinStatusTextMs = 0;

    // Raw gimbal attitude & rates decoded from MAVLink if available
    double      _lastGimbalPitch = 0.0;
    double      _lastGimbalRoll = 0.0;
    double      _lastGimbalYaw = 0.0;
    double      _lastGimbalPitchRate = 0.0;
    double      _lastGimbalRollRate = 0.0;
    double      _lastGimbalYawRate = 0.0;
    bool        _hasGimbalAttitude = false;
    qint64      _lastGimbalAttitudeMs = 0;
    bool        _hasGimbalRates = false;

    QFile              _csvFile;
    QTextStream        _csvStream;
    QTimer             _timer;

    QPointer<Vehicle>  _currentVehicle;
    qint64             _recordStartTimeMs = 0;

    // Drone GPS master clock synchronization
    uint64_t           _droneTimeUsec = 0;
    qint64             _lastDroneTimeReceivedMs = 0;
    qint64             _lastDroneTimeSignalEmittedMs = 0;
    qint64             _lastSensorsSignalEmittedMs = 0;
    bool               _hasDroneGpsTime = false;
    bool               _lastGimbalYawInBodyFrame = true;
    QElapsedTimer      _snapshotTimeAge;
    qint64             _snapshotTimeMs = 0;
};
