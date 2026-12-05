#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QTimer>

#include "CompanyPayloadInterface.h"
#include "MAVLinkLib.h"

class GremsyVioLink;
class VideoSettings;

/// Real payload adapter for the Gremsy VIO G1 (EO + radiometric IR + LRF).
/// Uses the camera-side approach of Gremsy's own tools: one RTSP stream (rtsp://<ip>:8554/payload) whose
/// content (EO / IR / side-by-side / picture-in-picture) and IR palette are selected on the camera.
class GremsyVioPayloadAdapter : public CompanyPayloadInterface
{
    Q_OBJECT

    Q_PROPERTY(QString vioHost READ vioHost WRITE setVioHost NOTIFY linkSettingsChanged)
    Q_PROPERTY(QString vioHostOverride READ vioHostOverride NOTIFY linkSettingsChanged)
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
    int vioPort() const { return _port; }
    int vioLocalPort() const { return _localPort; }
    QString videoUrl() const;
    QString lastError() const { return _lastError; }
    void setVioHost(const QString &host);
    void setVioPort(int port);
    void setVioLocalPort(int port);

    // --- Gimbal Implementation (read-only attitude; gimbal moves stay on the autopilot gimbal manager) ---
    float pitch() const override { return _pitch; }
    float yaw() const override { return _yaw; }
    float roll() const override { return _roll; }
    bool isStabilized() const override { return _hasAttitude && cameraConnected(); }
    QString gimbalStatus() const override;
    void setYaw(float yawDeg) override;
    void setRoll(float rollDeg) override;
    void center() override;

    // --- Camera Implementation ---
    float zoom() const override { return 1.0f; }
    float focus() const override { return 0.0f; }
    bool capturesPhotos() const override { return true; }
    bool capturesVideo() const override { return true; }
    bool isRecording() const override { return _isRecording; }
    bool isCapturingPhoto() const override { return _isCapturingPhoto; }
    QString activeSensor() const override;
    void setZoom(float zoomFactor) override;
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

    // --- LRF Implementation (read-only distance; no laser fire command) ---
    float lrfDistance() const override { return _lrfDistance; }
    bool lrfValid() const override;

    // --- Video & Optics ---
    bool eoAvailable() const override { return cameraConnected(); }
    float fov() const override { return _hfov; }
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
    void _refreshHost();

private:
    void _openLink();
    void _applyCameraState();
    void _migrateVideoUrlOnce();
    [[nodiscard]] QString _effectiveHost() const;
    [[nodiscard]] static VideoSettings *_videoSettings();
    void _saveSettings() const;
    void _setError(const QString &error);
    void _setRecording(bool recording);
    void _handleGimbalAttitude(float pitchDeg, float rollDeg, float yawDeg);
    void _handleLrfMeters(float meters);
    [[nodiscard]] static int _viewToSource(const QString &view);
    [[nodiscard]] static int _paletteToId(const QString &palette);
    [[nodiscard]] static int _recordSourceToId(const QString &source);

    GremsyVioLink *_link = nullptr;
    bool _started = false;

    QString _host;
    QString _hostOverride;
    int _port = 14566;
    int _localPort = 14565;
    QString _lastError;

    QString _thermalPalette = QStringLiteral("WHITE_HOT");

    float _pitch = 0.0f;
    float _roll = 0.0f;
    float _yaw = 0.0f;
    bool _hasAttitude = false;

    float _lrfDistance = 0.0f;
    qint64 _lrfUpdatedMs = -1;
    float _hfov = 0.0f;

    bool _isRecording = false;
    bool _isCapturingPhoto = false;
    qint64 _recordStartMs = 0;
    QString _recordName;

    QElapsedTimer _clock;
    QTimer _statusTimer;
};
