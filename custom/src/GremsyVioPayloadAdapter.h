#pragma once

#include <QtCore/QDeadlineTimer>
#include <QtCore/QElapsedTimer>
#include <QtCore/QTimer>

#include "CompanyPayloadInterface.h"
#include "MAVLinkLib.h"
#include <chrono>
#include <functional>
#include <limits>

class GremsyVioLink;
class Vehicle;
class VideoSettings;

/// Real payload adapter for the Gremsy VIO G1 (EO + radiometric IR + LRF).
/// Uses the camera-side approach of Gremsy's own tools: one RTSP stream (rtsp://<ip>:8554/payload) whose
/// content (EO / IR / side-by-side / picture-in-picture) and IR palette are selected on the camera.
class GremsyVioPayloadAdapter : public CompanyPayloadInterface
{
    Q_OBJECT

    Q_PROPERTY(QString vioHost READ vioHost WRITE setVioHost NOTIFY linkSettingsChanged)
    Q_PROPERTY(QString vioHostOverride READ vioHostOverride NOTIFY linkSettingsChanged)
    Q_PROPERTY(QString vioHostError READ vioHostError NOTIFY linkSettingsChanged)
    Q_PROPERTY(int vioPort READ vioPort WRITE setVioPort NOTIFY linkSettingsChanged)
    Q_PROPERTY(int vioLocalPort READ vioLocalPort WRITE setVioLocalPort NOTIFY linkSettingsChanged)
    Q_PROPERTY(QString videoUrl READ videoUrl NOTIFY linkSettingsChanged)
    Q_PROPERTY(QString lastError READ lastError NOTIFY lastErrorChanged)

public:
    explicit GremsyVioPayloadAdapter(QObject *parent = nullptr);
    ~GremsyVioPayloadAdapter() override;

    /// Opens the payload link (camera IP follows the operator's RTSP URL unless overridden). Call once the app core
    /// is initialised.
    void start();

    /// Persisted adapter choice read by the plugin before it creates the payload adapter.
    [[nodiscard]] static bool enabledInSettings();
    Q_INVOKABLE static void setEnabledInSettings(bool enabled);
    [[nodiscard]] static QString videoUrlForHost(const QString &host);

    /// Effective camera IP: the override if set, otherwise the host of the RTSP URL
    QString vioHost() const { return _host; }
    QString vioHostOverride() const { return _hostOverride; }
    /// Reason the last override entry was rejected; empty when the entry was accepted
    QString vioHostError() const { return _hostError; }
    int vioPort() const { return _port; }
    int vioLocalPort() const { return _localPort; }
    QString videoUrl() const;
    QString lastError() const { return _lastError; }
    void setVioHost(const QString &host);
    void setVioPort(int port);
    void setVioLocalPort(int port);

    // --- Gimbal Implementation (direct to the gimbal component over the payload link; no autopilot involved) ---
    float pitch() const override { return _pitch; }
    float yaw() const override { return _yaw; }
    float roll() const override { return _roll; }
    bool isStabilized() const override { return _hasAttitude && cameraConnected(); }
    qint64 gimbalAgeMs() const override { return (_attitudeMs < 0) ? -1 : (_clock.elapsed() - _attitudeMs); }
    QString gimbalStatus() const override;
    QString gimbalMode() const override;
    QString gimbalActivity() const override;
    QString gimbalStabilization() const override;
    QString gimbalError() const override;
    QString gimbalTemperature() const override;
    QString gimbalMotorStatus() const override;
    QString gimbalTracking() const override;
    QString gimbalCalibration() const override;
    bool gimbalFault() const override;
    QString targetTracking() const override;
    bool trackTarget(float pitchDeg, float yawDeg) override;
    void stopTracking() override;
    bool holdDirection(float pitchDeg, float directionDeg) override;
    void endHold() override;
    float heldDirection() const override { return _heldDirection; }
    void setPitch(float pitchDeg) override;
    void setYaw(float yawDeg) override;
    void setRoll(float rollDeg) override;
    void setPitchYaw(float pitchDeg, float yawDeg) override;
    void setGimbalRate(float pitchRateDegS, float yawRateDegS) override;
    void resetGimbal() override;
    void center() override;

    // --- Camera Implementation ---
    /// Zoom factor derived from the camera's reported horizontal FOV relative to the widest FOV seen for the sensor
    float zoom() const override;
    float focus() const override { return 0.0f; }
    bool capturesPhotos() const override { return true; }
    bool capturesVideo() const override { return true; }
    bool isRecording() const override { return _isRecording; }
    bool isCapturingPhoto() const override { return _isCapturingPhoto; }
    QString activeSensor() const override;
    void setZoom(float zoomFactor) override;
    void stepZoom(int direction) override;
    bool zoomToFov(float hfovDeg) override;
    void setFocus(float focusValue) override;
    void triggerSnapshot() override;
    void startRecording() override;
    void stopRecording() override;

    // --- Thermal Implementation ---
    bool thermalAvailable() const override { return true; }
    QString thermalPalette() const override { return _thermalPalette; }
    bool thermalStreamAvailable() const override { return cameraConnected(); }
    void setThermalPalette(const QString &palette) override;

    // --- Camera View & Link ---
    void setCameraView(const QString &view) override;
    bool cameraConnected() const override;
    void setCameraRecordSource(const QString &source) override;

    // --- LRF Implementation ---
    float lrfDistance() const override { return _lrfDistance; }
    bool lrfValid() const override;

    bool laserSwitchable() const override { return true; }

    int laserRateHz() const override { return _laserRateHz; }

    bool laserPending() const override { return _laserPending; }

    bool laserMayBeOn() const override { return _laserRateHz > 0 || _laserTurnedOn; }

    int laserSecondsLeft() const override;

    void setLaserRate(int rateHz) override;

    /// How long the laser stays on after the operator's last press
    void setLaserLimit(std::chrono::milliseconds limit) { _laserLimit = limit; }

    // --- Video & Optics ---
    bool eoAvailable() const override { return cameraConnected(); }

    float fov() const override { return (activeSensor() == QStringLiteral("IR")) ? _hfovIr : _hfovEo; }

    float eoFov() const override { return _hfovEo; }

    float irFov() const override { return _hfovIr; }
    float focalLength() const override { return 0.0f; }

    // --- Metadata ---
    bool isSimulation() const override { return false; }
    QString payloadModel() const override { return QStringLiteral("Gremsy VIO G1"); }

signals:
    void linkSettingsChanged();
    void lastErrorChanged();

private slots:
    void _onConnectedChanged(bool connected);
    void _onMessageReceived(const mavlink_message_t &message);
    void _onParamResult(const QString &paramId, bool accepted);
    void _onCommandResult(uint16_t command, bool accepted);
    void _onStatusTimer();
    void _onGimbalControlTimer();
    void _onActiveVehicleChanged(Vehicle *vehicle);
    void _onVehicleCommunicationLostChanged(bool communicationLost);
    void _refreshHost();

private:
    friend class GremsyVioPayloadAdapterTest;

    void _setHeldDirection(float directionDeg);
    void _failHold(const QString& reason);
    void _followHeldDirection();
    void _openLink();
    void _applyCameraState();
    void _migrateVideoUrlOnce();
    [[nodiscard]] QString _effectiveHost() const;
    [[nodiscard]] static QString _ipFromInput(const QString &input);
    [[nodiscard]] static VideoSettings *_videoSettings();
    void _saveSettings() const;
    void _setError(const QString &error);
    void _setRecording(bool recording);
    void _handleGimbalAttitude(float pitchDeg, float rollDeg, float yawDeg);
    void _forwardGimbalAttitudeToVehicle(float pitchDeg, float rollDeg, float yawDeg);
    /// NaN leaves that axis unchanged
    void _sendGimbalAngles(float pitchDeg, float yawDeg);
    /// Gremsy speed units; the control timer keeps resending while non-zero
    void _setGimbalSpeed(float pitchUnits, float yawUnits);
    void _resetGimbalOnVehicleLoss();
    /// Whether this station has the camera; tells the operator if not
    bool _mayControl();
    void _onControlEnding();
    void _onControlGained();
    /// Follows the other station's choice without sending anything
    void _adoptCameraState(const QString& view, const QString& palette);
    void _sendZoomStep(int direction);
    void _zoomThermalAlong();
    void _requestFov();
    void _stopZoomToFov();
    /// Takes the next step toward the field of view asked for, once the last one shows in the reported view
    void _continueZoom();
    void _handleLrfMeters(float meters);
    void _sendLaserRate(int rateHz);
    void _handleLaserResult(bool accepted);
    void _handleLaserReport(uint32_t mode);
    void _checkLaserLimit();
    /// For when nobody here can switch it off later. Leaves a laser alone that was switched on elsewhere.
    void _releaseLaser();
    void _handleGimbalHealth(const mavlink_message_t& message);
    void _handleTrackingStatus(float value);
    void _clearGimbalHealth();

    enum class TrackPhase
    {
        Idle,
        Aiming,
        Starting,
        Tracking
    };

    void _setTrackPhase(TrackPhase phase);
    void _startCameraTracker();
    void _endTracking(const QString& reason);
    void _checkTrackingStart();
    [[nodiscard]] bool _isFresh(qint64 updatedMs) const;
    [[nodiscard]] bool _motorsOff() const;
    [[nodiscard]] QStringList _gimbalFaults() const;
    [[nodiscard]] static int _viewToSource(const QString &view);
    [[nodiscard]] static int _paletteToId(const QString &palette);
    [[nodiscard]] static int _recordSourceToId(const QString &source);

    GremsyVioLink *_link = nullptr;
    bool _started = false;

    QString _host;
    QString _hostOverride;
    QString _hostError;
    int _port = 14566;
    int _localPort = 14565;
    QString _lastError;

    QString _thermalPalette = QStringLiteral("WHITE_HOT");

    float _pitch = 0.0f;
    float _roll = 0.0f;
    float _yaw = 0.0f;
    bool _hasAttitude = false;
    /// MOUNT_ORIENTATION is Euler and unambiguous past ±90° pitch, so it wins over the attitude-status quaternion
    bool _hasMountOrientation = false;
    float _gimbalPitchMin = -90.0f;
    float _gimbalPitchMax = 40.0f;
    /// Unwound yaw as the gimbal reports it (may exceed ±180); control uses it so the gimbal never winds into its stop
    float _yawRaw = 0.0f;
    /// Current speed command in Gremsy units, resent every control tick while non-zero
    float _gimbalPitchSpeed = 0.0f;
    float _gimbalYawSpeed = 0.0f;
    int _gimbalStopRepeats = 0;
    bool _hasGimbalTarget = false;
    qint64 _lastGimbalForwardMs = -1;
    float _gimbalTargetPitch = 0.0f;
    float _gimbalTargetYaw = 0.0f;
    qint64 _gimbalTargetDeadlineMs = 0;
    /// NaN unless a compass direction is held
    float _heldDirection = std::numeric_limits<float>::quiet_NaN();
    float _holdYawTrim = 0.0f;  ///< Speed that makes up for a steady turn of the drone, in Gremsy units
    qint64 _attitudeMs = -1;
    std::function<float()> _droneHeading;  ///< In degrees, NaN if unknown
    QTimer _gimbalControlTimer;

    /// The gimbal is reset when the drone link is lost, so it is not left pointing wherever the operator left it
    bool _hadVehicle = false;
    QMetaObject::Connection _vehicleCommLostConnection;

    uint16_t _gimbalFlags = 0;
    uint32_t _gimbalFailureFlags = 0;
    qint64 _gimbalFlagsMs = -1;
    /// Gremsy packs its own status and error bits into the two SYS_STATUS error counters
    uint16_t _gremsyStatus = 0;
    uint16_t _gremsyErrors = 0;
    qint64 _gremsyStatusMs = -1;
    int16_t _gimbalTemperatureCdeg = 0;
    qint64 _gimbalTemperatureMs = -1;
    TrackPhase _trackPhase = TrackPhase::Idle;
    qint64 _trackStartMs = 0;
    int _trackAttempts = 0;
    /// The link dropped while the camera was following; it is told to stop when the link returns
    bool _trackerLeftRunning = false;
    int _trackingStatus = 0;
    qint64 _trackingMs = -1;

    float _lrfDistance = 0.0f;
    qint64 _lrfUpdatedMs = -1;
    int _laserRateHz = -1;  ///< As the camera confirmed it, -1 if not known
    int _laserRequestedHz = 0;
    bool _laserPending = false;
    /// Changed again before the camera answered, so the next answer may belong to the earlier request
    bool _laserAnswerStale = false;
    bool _laserTurnedOn = false;  ///< From here, and not confirmed to be off since
    std::chrono::milliseconds _laserLimit = std::chrono::minutes(5);
    QDeadlineTimer _laserOffAt;
    float _hfovEo = 0.0f;
    float _hfovIr = 0.0f;
    float _widestHfovEo = 0.0f;
    float _widestHfovIr = 0.0f;
    float _zoomTargetHfov = 0.0f;  ///< 0 when not zooming to a field of view
    int _zoomDirection = 0;
    int _zoomStepsLeft = 0;
    /// The operator zoomed in the picture-in-picture view, where the camera itself only zooms the main picture
    bool _thermalFollowsZoom = false;
    int _thermalZoom = 0;  ///< Last factor sent while following, 0 if none
    qint64 _zoomStepMs = 0;
    QTimer _zoomTimer;

    bool _isRecording = false;
    bool _isCapturingPhoto = false;
    qint64 _recordStartMs = 0;
    QString _recordName;

    QElapsedTimer _clock;
    QTimer _statusTimer;
};
