#pragma once

#include "CompanyPayloadInterface.h"

#include <QtCore/QLoggingCategory>
#include <QtCore/QString>
#include <QtNetwork/QTcpSocket>

Q_DECLARE_LOGGING_CATEGORY(A10trPayloadLog)

/// Vendor-neutral adapter for the Viewpro A10TR Pro EO/IR/LRF gimbal camera (Tethered build).
/// Provides live RTSP stream configuration, safe software angle clamping, and control hooks.
/// Wire real ViewLink SDK calls inside the marked TODO(ViewLink SDK) methods once the SDK
/// headers and libraries are added to the repository.
class A10trPayloadAdapter : public CompanyPayloadInterface
{
    Q_OBJECT

    Q_PROPERTY(QString host READ host WRITE setHost NOTIFY configChanged)
    Q_PROPERTY(int controlPort READ controlPort WRITE setControlPort NOTIFY configChanged)
    Q_PROPERTY(QString eoRtspUrl READ eoRtspUrl WRITE setEoRtspUrl NOTIFY configChanged)
    Q_PROPERTY(QString irRtspUrl READ irRtspUrl WRITE setIrRtspUrl NOTIFY configChanged)

public:
    explicit A10trPayloadAdapter(QObject *parent = nullptr);
    ~A10trPayloadAdapter() override;

    QString host() const { return _host; }
    int controlPort() const { return _controlPort; }
    QString eoRtspUrl() const { return _eoRtspUrl; }
    QString irRtspUrl() const { return _irRtspUrl; }

    void setHost(const QString &host);
    void setControlPort(int port);
    void setEoRtspUrl(const QString &url);
    void setIrRtspUrl(const QString &url);

    Q_INVOKABLE void connectPayload();
    Q_INVOKABLE void disconnectPayload();

    // --- Gimbal Interface ---
    float pitch() const override { return _pitch; }
    float yaw() const override { return _yaw; }
    float roll() const override { return _roll; }
    bool isStabilized() const override { return _stabilized; }
    QString gimbalStatus() const override { return _connected ? QStringLiteral("ONLINE") : QStringLiteral("STANDBY"); }

    // --- Camera / Optics / Thermal / LRF ---
    float zoom() const override { return _zoom; }
    float focus() const override { return _focus; }
    bool capturesPhotos() const override { return true; }
    bool capturesVideo() const override { return true; }
    bool isRecording() const override { return _recording; }
    bool isCapturingPhoto() const override { return false; }
    QString activeSensor() const override { return _activeSensor; }
    bool thermalAvailable() const override { return true; }
    QString thermalPalette() const override { return _thermalPalette; }
    bool thermalStreamAvailable() const override { return true; }
    QString cameraView() const override { return _cameraView; }
    bool cameraConnected() const override { return _connected; }
    float lrfDistance() const override { return _lrfDistance; }
    bool lrfValid() const override { return _lrfValid; }
    bool laserSwitchable() const override { return true; }
    bool eoAvailable() const override { return true; }
    float fov() const override { return _activeSensor == QStringLiteral("IR") ? _irFov : _eoFov; }
    float eoFov() const override { return _eoFov; }
    float irFov() const override { return _irFov; }
    float focalLength() const override { return _focalLength; }
    bool isSimulation() const override { return false; }
    QString payloadModel() const override { return QStringLiteral("A10TR Pro (ViewLink Ready)"); }

    // --- Commands ---
    Q_INVOKABLE void setPitch(float deg) override;
    Q_INVOKABLE void setYaw(float deg) override;
    Q_INVOKABLE void setRoll(float deg) override;
    Q_INVOKABLE void center() override;
    Q_INVOKABLE void setZoom(float zoomLevel) override;
    Q_INVOKABLE void stepZoom(int direction) override;
    Q_INVOKABLE void setFocus(float focusLevel) override;
    Q_INVOKABLE void triggerSnapshot() override;
    Q_INVOKABLE void startRecording() override;
    Q_INVOKABLE void stopRecording() override;
    Q_INVOKABLE void setThermalPalette(const QString &palette) override;
    Q_INVOKABLE void setCameraView(const QString &view) override;
    Q_INVOKABLE void setGimbalRate(float pitchDegPerSec, float yawDegPerSec);
    Q_INVOKABLE void pointNadir();
    Q_INVOKABLE void triggerLrfMeasurement();

signals:
    void configChanged();

private:
    QString _host = QStringLiteral("192.168.2.119");
    int _controlPort = 2000;
    QString _eoRtspUrl = QStringLiteral("rtsp://192.168.2.119:554/stream0");
    QString _irRtspUrl = QStringLiteral("rtsp://192.168.2.119:554/stream1");

    QTcpSocket _socket;
    bool _connected = false;
    bool _stabilized = true;
    bool _recording = false;

    float _pitch = 0.0f;
    float _yaw = 0.0f;
    float _roll = 0.0f;
    float _zoom = 1.0f;
    float _focus = 0.5f;
    float _eoFov = 61.0f;
    float _irFov = 25.0f;
    float _focalLength = 4.3f;
    float _lrfDistance = 0.0f;
    bool _lrfValid = false;

    QString _activeSensor = QStringLiteral("EO");
    QString _cameraView = QStringLiteral("EO");
    QString _thermalPalette = QStringLiteral("WHITE_HOT");
};
