#pragma once

#include <QtCore/QLoggingCategory>
#include <QtCore/QObject>
#include <QtCore/QString>
#include <algorithm>
#include <cmath>

#include <limits>

Q_DECLARE_LOGGING_CATEGORY(CompanyPayloadLog)

/// Clean, vendor-neutral payload abstraction interface for IZI Ground Control Station.
/// Decouples UI, CSV telemetry logging, and DRDO UDP data broadcasting from concrete payload hardware.
class CompanyPayloadInterface : public QObject
{
    Q_OBJECT

    // Gimbal Properties
    Q_PROPERTY(float pitch READ pitch WRITE setPitch NOTIFY attitudeChanged)
    Q_PROPERTY(float yaw READ yaw WRITE setYaw NOTIFY attitudeChanged)
    Q_PROPERTY(float roll READ roll WRITE setRoll NOTIFY attitudeChanged)
    Q_PROPERTY(QString pitchStr READ pitchStr NOTIFY attitudeChanged)
    Q_PROPERTY(QString yawStr READ yawStr NOTIFY attitudeChanged)
    Q_PROPERTY(QString rollStr READ rollStr NOTIFY attitudeChanged)
    Q_PROPERTY(bool isStabilized READ isStabilized NOTIFY statusChanged)
    Q_PROPERTY(QString gimbalStatus READ gimbalStatus NOTIFY statusChanged)

    // Camera & Zoom Properties
    Q_PROPERTY(float zoom READ zoom WRITE setZoom NOTIFY zoomChanged)
    Q_PROPERTY(QString zoomStr READ zoomStr NOTIFY zoomChanged)
    Q_PROPERTY(float focus READ focus WRITE setFocus NOTIFY focusChanged)
    Q_PROPERTY(bool capturesPhotos READ capturesPhotos CONSTANT)
    Q_PROPERTY(bool capturesVideo READ capturesVideo CONSTANT)
    Q_PROPERTY(bool isRecording READ isRecording NOTIFY recordingChanged)
    Q_PROPERTY(bool isCapturingPhoto READ isCapturingPhoto NOTIFY photoCaptureChanged)
    Q_PROPERTY(QString activeSensor READ activeSensor NOTIFY activeSensorChanged)

    // Gimbal health (empty when the gimbal does not report it)
    Q_PROPERTY(QString gimbalMode READ gimbalMode NOTIFY gimbalHealthChanged)
    Q_PROPERTY(QString gimbalActivity READ gimbalActivity NOTIFY gimbalHealthChanged)
    Q_PROPERTY(QString gimbalStabilization READ gimbalStabilization NOTIFY gimbalHealthChanged)
    Q_PROPERTY(QString gimbalError READ gimbalError NOTIFY gimbalHealthChanged)
    Q_PROPERTY(QString gimbalTemperature READ gimbalTemperature NOTIFY gimbalHealthChanged)
    Q_PROPERTY(QString gimbalMotorStatus READ gimbalMotorStatus NOTIFY gimbalHealthChanged)
    Q_PROPERTY(QString gimbalTracking READ gimbalTracking NOTIFY gimbalHealthChanged)
    Q_PROPERTY(QString gimbalCalibration READ gimbalCalibration NOTIFY gimbalHealthChanged)
    Q_PROPERTY(bool gimbalFault READ gimbalFault NOTIFY gimbalHealthChanged)

    /// Following a target chosen by the operator: "" (not following), "AIMING", "STARTING", "TRACKING"
    Q_PROPERTY(float heldDirection READ heldDirection NOTIFY heldDirectionChanged)
    Q_PROPERTY(QString targetTracking READ targetTracking NOTIFY targetTrackingChanged)

    // Thermal Properties
    Q_PROPERTY(bool thermalAvailable READ thermalAvailable NOTIFY thermalStatusChanged)
    Q_PROPERTY(QString thermalPalette READ thermalPalette WRITE setThermalPalette NOTIFY thermalPaletteChanged)
    Q_PROPERTY(bool thermalStreamAvailable READ thermalStreamAvailable NOTIFY thermalStatusChanged)

    // Camera View & Link Properties ("EO", "IR", "DUAL", "PIP", "PIP_IR")
    Q_PROPERTY(QString cameraView READ cameraView NOTIFY cameraViewChanged)
    Q_PROPERTY(bool cameraConnected READ cameraConnected NOTIFY cameraConnectedChanged)
    Q_PROPERTY(QString cameraRecordSource READ cameraRecordSource NOTIFY cameraRecordSourceChanged)

    // Laser Rangefinder (LRF) Properties
    // The laser is only ever switched on by the operator, never by the app itself
    Q_PROPERTY(float lrfDistance READ lrfDistance NOTIFY lrfDistanceChanged)
    Q_PROPERTY(QString lrfDistanceStr READ lrfDistanceStr NOTIFY lrfDistanceChanged)
    Q_PROPERTY(bool lrfValid READ lrfValid NOTIFY lrfDistanceChanged)
    Q_PROPERTY(bool laserSwitchable READ laserSwitchable CONSTANT)
    Q_PROPERTY(int laserRateHz READ laserRateHz NOTIFY laserChanged)
    Q_PROPERTY(bool laserPending READ laserPending NOTIFY laserChanged)
    Q_PROPERTY(bool laserMayBeOn READ laserMayBeOn NOTIFY laserChanged)
    Q_PROPERTY(int laserSecondsLeft READ laserSecondsLeft NOTIFY laserChanged)

    // Video & Optics Properties
    Q_PROPERTY(bool eoAvailable READ eoAvailable NOTIFY streamStatusChanged)
    Q_PROPERTY(float fov READ fov NOTIFY fovChanged)
    Q_PROPERTY(QString fovStr READ fovStr NOTIFY fovChanged)
    Q_PROPERTY(float eoFov READ eoFov NOTIFY fovChanged)
    Q_PROPERTY(float irFov READ irFov NOTIFY fovChanged)
    Q_PROPERTY(float focalLength READ focalLength NOTIFY zoomChanged)

    // Simulation Metadata
    Q_PROPERTY(bool isSimulation READ isSimulation CONSTANT)
    Q_PROPERTY(QString payloadModel READ payloadModel CONSTANT)

public:
    explicit CompanyPayloadInterface(QObject *parent = nullptr);
    ~CompanyPayloadInterface() override;

    static CompanyPayloadInterface *instance();
    static void setInstance(CompanyPayloadInterface *inst);

    // --- Gimbal Interface ---
    virtual float pitch() const = 0;
    virtual float yaw() const = 0;
    virtual float roll() const = 0;
    virtual QString pitchStr() const;
    virtual QString yawStr() const;
    virtual QString rollStr() const;
    virtual bool isStabilized() const = 0;
    virtual QString gimbalStatus() const = 0;
    /// Milliseconds since the gimbal last reported its angles, or -1 if it never did
    virtual qint64 gimbalAgeMs() const { return -1; }

    virtual QString gimbalMode() const { return QString(); }

    virtual QString gimbalActivity() const { return QString(); }

    virtual QString gimbalStabilization() const { return QString(); }

    virtual QString gimbalError() const { return QString(); }

    virtual QString gimbalTemperature() const { return QString(); }

    virtual QString gimbalMotorStatus() const { return QString(); }

    virtual QString gimbalTracking() const { return QString(); }

    virtual QString gimbalCalibration() const { return QString(); }

    virtual bool gimbalFault() const { return false; }

    virtual QString targetTracking() const { return QString(); }

    /// Centres the point at these nose-relative angles, then has the camera follow what is there.
    /// False when the payload cannot do this now.
    Q_INVOKABLE virtual bool trackTarget(float pitchDeg, float yawDeg)
    {
        Q_UNUSED(pitchDeg);
        Q_UNUSED(yawDeg);
        return false;
    }

    Q_INVOKABLE virtual void stopTracking() {}

    /// Points the camera in this compass direction and keeps it there while the drone turns, until the gimbal is moved
    /// otherwise. False when the payload cannot do this now.
    Q_INVOKABLE virtual bool holdDirection(float pitchDeg, float directionDeg)
    {
        Q_UNUSED(pitchDeg);
        Q_UNUSED(directionDeg);
        return false;
    }
    Q_INVOKABLE virtual void endHold() {}
    /// Compass direction being held, from 0 to 360, or NaN
    virtual float heldDirection() const { return std::numeric_limits<float>::quiet_NaN(); }

    Q_INVOKABLE virtual void setPitch(float pitchDeg);
    Q_INVOKABLE virtual void setYaw(float yawDeg) = 0;
    Q_INVOKABLE virtual void setRoll(float rollDeg) = 0;
    Q_INVOKABLE virtual void setPitchYaw(float pitchDeg, float yawDeg);
    /// Continuous slew in deg/s until a zero rate is sent; no-op for payloads without direct gimbal control
    Q_INVOKABLE virtual void setGimbalRate(float pitchRateDegS, float yawRateDegS);
    /// Stops any slew and returns the gimbal to pitch 0 / yaw 0 (forward)
    Q_INVOKABLE virtual void resetGimbal();
    Q_INVOKABLE virtual void center() = 0;

    // --- Camera Interface ---
    virtual float zoom() const = 0;
    virtual QString zoomStr() const;
    virtual float focus() const = 0;
    virtual bool capturesPhotos() const = 0;
    virtual bool capturesVideo() const = 0;
    virtual bool isRecording() const = 0;
    virtual bool isCapturingPhoto() const = 0;
    virtual QString activeSensor() const = 0;

    Q_INVOKABLE virtual void setZoom(float zoomFactor) = 0;
    Q_INVOKABLE virtual void stepZoom(int direction);

    /// Zooms until the picture shown spans this horizontal field of view. False when the payload cannot do this now.
    Q_INVOKABLE virtual bool zoomToFov(float hfovDeg)
    {
        Q_UNUSED(hfovDeg);
        return false;
    }

    Q_INVOKABLE virtual void setFocus(float focusValue) = 0;
    Q_INVOKABLE virtual void triggerSnapshot() = 0;
    Q_INVOKABLE virtual void startRecording() = 0;
    Q_INVOKABLE virtual void stopRecording() = 0;
    Q_INVOKABLE virtual void toggleRecording();
    Q_INVOKABLE virtual QString photoSaveDirectory();
    Q_INVOKABLE virtual void notifyMediaScan(const QString &filePath);
    Q_INVOKABLE void say(const QString &text);

    // --- Thermal Interface ---
    virtual bool thermalAvailable() const = 0;
    virtual QString thermalPalette() const = 0;
    virtual bool thermalStreamAvailable() const = 0;
    Q_INVOKABLE virtual void setThermalPalette(const QString &palette) = 0;

    // --- Camera View & Link Interface (defaults suit payloads without view control) ---
    virtual QString cameraView() const { return _cameraView; }
    Q_INVOKABLE virtual void setCameraView(const QString &view);
    virtual bool cameraConnected() const { return true; }
    virtual QString cameraRecordSource() const { return _cameraRecordSource; }
    Q_INVOKABLE virtual void setCameraRecordSource(const QString &source);

    // --- LRF Interface ---
    virtual float lrfDistance() const = 0;
    virtual QString lrfDistanceStr() const;
    virtual bool lrfValid() const = 0;

    virtual bool laserSwitchable() const { return false; }

    /// Measurements per second the camera confirmed, 0 when off, -1 when not known
    virtual int laserRateHz() const { return -1; }

    /// The camera has not answered the last change yet
    virtual bool laserPending() const { return false; }

    /// On, or switched on from here and not confirmed to be off since
    virtual bool laserMayBeOn() const { return false; }

    /// Until the laser goes off by itself, -1 if it was not switched on from here
    virtual int laserSecondsLeft() const { return -1; }

    /// Only for an operator's press. 0 switches the laser off, anything else starts its time again.
    Q_INVOKABLE virtual void setLaserRate(int rateHz) { Q_UNUSED(rateHz); }

    // --- Video & Optics Interface ---
    virtual bool eoAvailable() const = 0;
    virtual float fov() const = 0;
    virtual QString fovStr() const;

    /// Horizontal FOV of one sensor whichever is shown; 0 when not reported
    virtual float eoFov() const { return 0.0f; }

    virtual float irFov() const { return 0.0f; }
    virtual float focalLength() const = 0;

    // --- Metadata ---
    virtual bool isSimulation() const = 0;
    virtual QString payloadModel() const = 0;

    // --- Safety Enforcement ---
    // Clamps pitch input strictly within [-45.0, +100.0] degrees
    static float clampPitch(float pitchDeg);

signals:
    void attitudeChanged();
    void statusChanged();
    void zoomChanged();
    void focusChanged();
    void recordingChanged();
    void photoCaptureChanged();
    /// The camera confirmed or refused the last photo
    void photoResult(bool taken);
    void activeSensorChanged();
    void thermalStatusChanged();
    void thermalPaletteChanged();
    void cameraViewChanged();
    void cameraConnectedChanged();
    void cameraRecordSourceChanged();
    void lrfDistanceChanged();
    void laserChanged();
    void streamStatusChanged();
    void fovChanged();
    void gimbalHealthChanged();
    void targetTrackingChanged();
    /// Following ended without the operator asking for it
    void targetTrackingFailed(const QString& reason);
    void heldDirectionChanged();
    /// The direction is no longer held, without the operator asking for it
    void directionHoldFailed(const QString& reason);
    void snapshotCaptured(const QString &filePath);

protected:
    static CompanyPayloadInterface *_instance;

    QString _cameraView = QStringLiteral("EO");
    QString _cameraRecordSource = QStringLiteral("BOTH");
};
