#include "A10trPayloadAdapter.h"

#include <QtCore/QSettings>
#include <algorithm>

QGC_LOGGING_CATEGORY(A10trPayloadLog, "Company.Tether.A10trPayload")

A10trPayloadAdapter::A10trPayloadAdapter(QObject *parent)
    : CompanyPayloadInterface(parent)
{
    QSettings settings;
    settings.beginGroup(QStringLiteral("Company_A10trPayload"));
    _host = settings.value(QStringLiteral("host"), _host).toString();
    _controlPort = settings.value(QStringLiteral("controlPort"), _controlPort).toInt();
    _eoRtspUrl = settings.value(QStringLiteral("eoRtspUrl"), _eoRtspUrl).toString();
    _irRtspUrl = settings.value(QStringLiteral("irRtspUrl"), _irRtspUrl).toString();
    settings.endGroup();

    connect(&_socket, &QTcpSocket::connected, this, [this]() {
        _connected = true;
        emit cameraConnectedChanged();
        emit statusChanged();
        qCInfo(A10trPayloadLog) << "Connected to A10TR Pro control endpoint" << _host << _controlPort;
    });
    connect(&_socket, &QTcpSocket::disconnected, this, [this]() {
        _connected = false;
        emit cameraConnectedChanged();
        emit statusChanged();
    });
    connect(&_socket, &QTcpSocket::errorOccurred, this, [this](QAbstractSocket::SocketError) {
        _connected = false;
        emit cameraConnectedChanged();
        emit statusChanged();
        qCWarning(A10trPayloadLog) << "A10TR Pro link error:" << _socket.errorString();
    });
}

A10trPayloadAdapter::~A10trPayloadAdapter()
{
    disconnectPayload();
}

void A10trPayloadAdapter::setHost(const QString &host)
{
    const QString trimmed = host.trimmed();
    if (trimmed.isEmpty() || _host == trimmed) {
        return;
    }
    _host = trimmed;
    QSettings settings;
    settings.setValue(QStringLiteral("Company_A10trPayload/host"), _host);
    emit configChanged();
}

void A10trPayloadAdapter::setControlPort(int port)
{
    if (port < 1 || port > 65535 || _controlPort == port) {
        return;
    }
    _controlPort = port;
    QSettings settings;
    settings.setValue(QStringLiteral("Company_A10trPayload/controlPort"), _controlPort);
    emit configChanged();
}

void A10trPayloadAdapter::setEoRtspUrl(const QString &url)
{
    const QString trimmed = url.trimmed();
    if (trimmed.isEmpty() || _eoRtspUrl == trimmed) {
        return;
    }
    _eoRtspUrl = trimmed;
    QSettings settings;
    settings.setValue(QStringLiteral("Company_A10trPayload/eoRtspUrl"), _eoRtspUrl);
    emit configChanged();
}

void A10trPayloadAdapter::setIrRtspUrl(const QString &url)
{
    const QString trimmed = url.trimmed();
    if (trimmed.isEmpty() || _irRtspUrl == trimmed) {
        return;
    }
    _irRtspUrl = trimmed;
    QSettings settings;
    settings.setValue(QStringLiteral("Company_A10trPayload/irRtspUrl"), _irRtspUrl);
    emit configChanged();
}

void A10trPayloadAdapter::connectPayload()
{
    _socket.abort();
    _socket.connectToHost(_host, static_cast<quint16>(_controlPort));
    // TODO(ViewLink SDK): Initialize VLK_ConnectTCP(_host, _controlPort) here when vendor SDK is linked.
}

void A10trPayloadAdapter::disconnectPayload()
{
    if (_socket.state() != QAbstractSocket::UnconnectedState) {
        _socket.abort();
    }
    _connected = false;
    emit cameraConnectedChanged();
    emit statusChanged();
    // TODO(ViewLink SDK): Call VLK_Disconnect() here when vendor SDK is linked.
}

void A10trPayloadAdapter::setPitch(float deg)
{
    _pitch = std::clamp(deg, -90.0f, 30.0f);
    emit attitudeChanged();
    // TODO(ViewLink SDK): Transmit absolute pitch angle via VLK_TurnTo(_yaw, _pitch).
}

void A10trPayloadAdapter::setYaw(float deg)
{
    _yaw = std::clamp(deg, -180.0f, 180.0f);
    emit attitudeChanged();
    // TODO(ViewLink SDK): Transmit absolute yaw angle via VLK_TurnTo(_yaw, _pitch).
}

void A10trPayloadAdapter::setRoll(float deg)
{
    _roll = std::clamp(deg, -45.0f, 45.0f);
    emit attitudeChanged();
}

void A10trPayloadAdapter::setGimbalRate(float pitchDegPerSec, float yawDegPerSec)
{
    Q_UNUSED(pitchDegPerSec);
    Q_UNUSED(yawDegPerSec);
    // TODO(ViewLink SDK): Call VLK_Move(yawRate, pitchRate) when vendor SDK is linked.
}

void A10trPayloadAdapter::center()
{
    _pitch = 0.0f;
    _yaw = 0.0f;
    emit attitudeChanged();
    // TODO(ViewLink SDK): Call VLK_Home().
}

void A10trPayloadAdapter::pointNadir()
{
    _pitch = -90.0f;
    emit attitudeChanged();
    // TODO(ViewLink SDK): Call VLK_TurnTo(_yaw, -90.0f).
}

void A10trPayloadAdapter::setZoom(float zoomLevel)
{
    _zoom = std::clamp(zoomLevel, 1.0f, 30.0f);
    emit zoomChanged();
    // TODO(ViewLink SDK): Call VLK_ZoomTo(_zoom).
}

void A10trPayloadAdapter::stepZoom(int direction)
{
    setZoom(_zoom + (direction > 0 ? 1.0f : -1.0f));
}

void A10trPayloadAdapter::setFocus(float focusLevel)
{
    _focus = std::clamp(focusLevel, 0.0f, 1.0f);
    emit focusChanged();
}

void A10trPayloadAdapter::triggerSnapshot()
{
    // TODO(ViewLink SDK): Call VLK_Photograph().
    qCInfo(A10trPayloadLog) << "A10TR Pro photo capture requested (awaiting ViewLink SDK)";
}

void A10trPayloadAdapter::startRecording()
{
    _recording = true;
    emit recordingChanged();
    // TODO(ViewLink SDK): Call VLK_StartRecord().
}

void A10trPayloadAdapter::stopRecording()
{
    _recording = false;
    emit recordingChanged();
    // TODO(ViewLink SDK): Call VLK_StopRecord().
}

void A10trPayloadAdapter::setThermalPalette(const QString &palette)
{
    if (_thermalPalette != palette) {
        _thermalPalette = palette;
        emit thermalPaletteChanged();
        // TODO(ViewLink SDK): Map palette name to VLK_SetIRColor().
    }
}

void A10trPayloadAdapter::setCameraView(const QString &view)
{
    if (_cameraView != view) {
        _cameraView = view;
        _activeSensor = (view == QStringLiteral("IR") || view == QStringLiteral("PIP_IR"))
                            ? QStringLiteral("IR")
                            : QStringLiteral("EO");
        emit cameraViewChanged();
        emit activeSensorChanged();
        emit fovChanged();
        // TODO(ViewLink SDK): Call VLK_SetImageType() for EO / IR / PIP / Split.
    }
}

void A10trPayloadAdapter::triggerLrfMeasurement()
{
    // TODO(ViewLink SDK): Trigger laser rangefinder via ViewLink SDK.
    qCInfo(A10trPayloadLog) << "A10TR Pro LRF measurement requested (awaiting ViewLink SDK)";
}
