#pragma once

#include <QtCore/QByteArray>
#include <QtCore/QFile>
#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QString>
#include <QtCore/QTextStream>

#include "MAVLinkMessageType.h"

class Vehicle;

/// Post-Processed Kinematic (PPK) GNSS logger for IZIGCS.
///
/// Produces synchronized PPK session files under `<TelemetrySavePath>/PPK/<timestamp>_PPK/`:
///   - `base_rtcm.rtcm3`        Raw RTCM3 stream from USB RTK Base or NTRIP (convbin / Emlid Studio compatible)
///   - `rover_gps_raw.csv`      High-rate rover GNSS epochs (GPS_RAW_INT / GPS2_RAW) with GPS Week/TOW and accuracy
///   - `events.mrk`             RTKLIB / Emlid camera shutter event marks (CAMERA_IMAGE_CAPTURED / CAMERA_TRIGGER)
///   - `ppk_session_info.json`  Session metadata and counts
///
/// Also provides one-click onboard autopilot raw GNSS logging configuration (`GPS_RAW_DATA = 1`) via the Fact System.
class PpkGpsLogger : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool isLogging READ isLogging NOTIFY loggingChanged)
    Q_PROPERTY(bool autoLogOnArm READ autoLogOnArm WRITE setAutoLogOnArm NOTIFY autoLogOnArmChanged)
    Q_PROPERTY(QString sessionDirectory READ sessionDirectory NOTIFY sessionChanged)
    Q_PROPERTY(QString ppkRootDirectory READ ppkRootDirectory CONSTANT)
    Q_PROPERTY(quint64 roverEpochs READ roverEpochs NOTIFY statsChanged)
    Q_PROPERTY(quint64 rtcmBytes READ rtcmBytes NOTIFY statsChanged)
    Q_PROPERTY(quint64 rtcmFrames READ rtcmFrames NOTIFY statsChanged)
    Q_PROPERTY(int eventMarkCount READ eventMarkCount NOTIFY statsChanged)
    Q_PROPERTY(int gpsWeek READ gpsWeek NOTIFY statsChanged)
    Q_PROPERTY(double gpsTowSec READ gpsTowSec NOTIFY statsChanged)
    Q_PROPERTY(bool onboardPpkSupported READ onboardPpkSupported NOTIFY onboardPpkChanged)
    Q_PROPERTY(bool onboardPpkEnabled READ onboardPpkEnabled NOTIFY onboardPpkChanged)
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY statusMessageChanged)

public:
    explicit PpkGpsLogger(QObject *parent = nullptr);
    ~PpkGpsLogger() override;

    static PpkGpsLogger *instance();

    void init();

    [[nodiscard]] bool isLogging() const { return _isLogging; }
    [[nodiscard]] bool autoLogOnArm() const { return _autoLogOnArm; }
    [[nodiscard]] QString sessionDirectory() const { return _sessionDir; }
    [[nodiscard]] QString ppkRootDirectory() const;
    [[nodiscard]] quint64 roverEpochs() const { return _roverEpochs; }
    [[nodiscard]] quint64 rtcmBytes() const { return _rtcmBytes; }
    [[nodiscard]] quint64 rtcmFrames() const { return _rtcmFrames; }
    [[nodiscard]] int eventMarkCount() const { return _eventMarkCount; }
    [[nodiscard]] int gpsWeek() const { return _gpsWeek; }
    [[nodiscard]] double gpsTowSec() const { return _gpsTowSec; }
    [[nodiscard]] bool onboardPpkSupported() const { return _onboardPpkSupported; }
    [[nodiscard]] bool onboardPpkEnabled() const { return _onboardPpkEnabled; }
    [[nodiscard]] QString statusMessage() const { return _statusMessage; }

    void setAutoLogOnArm(bool enabled);

    Q_INVOKABLE bool startSession(const QString &label = QString());
    Q_INVOKABLE void stopSession();
    Q_INVOKABLE void markEvent(const QString &note = QString(), qint64 captureUtcMs = 0);
    Q_INVOKABLE bool enableOnboardPpkParams();
    Q_INVOKABLE void openPpkFolder() const;

signals:
    void loggingChanged();
    void autoLogOnArmChanged();
    void sessionChanged();
    void statsChanged();
    void onboardPpkChanged();
    void statusMessageChanged();

private slots:
    void _onActiveVehicleChanged(Vehicle *vehicle);
    void _onVehicleArmedChanged(bool armed);
    void _onParametersReadyChanged(bool ready);
    void _onMavlinkMessageReceived(const mavlink_message_t &message);
    void _onRawRtcmReceived(const QByteArray &data);

private:
    void _attachVehicle(Vehicle *vehicle);
    void _detachVehicle();
    void _refreshOnboardPpkState();
    void _setStatus(const QString &msg);
    void _computeGpsWeekAndTow(qint64 utcMsec, int &weekOut, double &towSecOut) const;
    void _writeEventMark(qint64 utcMsec, double latDeg, double lonDeg, double ellhM,
                         double hAccM, double vAccM, int fixType, const QString &label);
    void _writeSessionManifest();

    QPointer<Vehicle> _vehicle;
    bool _initialized = false;
    bool _isLogging = false;
    bool _autoLogOnArm = true;

    QString _sessionDir;
    QString _sessionStartIso;
    QString _statusMessage;

    QFile _rtcmFile;
    QFile _roverCsvFile;
    QTextStream _roverCsvStream;
    QFile _mrkFile;
    QTextStream _mrkStream;

    quint64 _roverEpochs = 0;
    quint64 _rtcmBytes = 0;
    quint64 _rtcmFrames = 0;
    int _eventMarkCount = 0;
    int _gpsWeek = 0;
    double _gpsTowSec = 0.0;

    // Latest cached rover state for event marks
    double _lastLatDeg = 0.0;
    double _lastLonDeg = 0.0;
    double _lastAltMslM = 0.0;
    double _lastAltEllipsoidM = 0.0;
    double _lastHAccM = 0.0;
    double _lastVAccM = 0.0;
    int _lastFixType = 0;
    double _lastRollDeg = 0.0;
    double _lastPitchDeg = 0.0;
    double _lastYawDeg = 0.0;
    qint64 _lastSystemTimeUtcMs = 0;
    qint64 _lastSystemTimeHostMs = 0;

    bool _onboardPpkSupported = false;
    bool _onboardPpkEnabled = false;
};
