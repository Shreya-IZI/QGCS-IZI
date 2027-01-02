#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QHash>
#include <QtCore/QLoggingCategory>
#include <QtCore/QObject>
#include <QtCore/QString>
#include <QtCore/QTimer>
#include <QtNetwork/QHostAddress>

#include "MAVLinkLib.h"

class QUdpSocket;

Q_DECLARE_LOGGING_CATEGORY(GremsyVioLinkLog)

/// Direct MAVLink-over-UDP connection to a Gremsy VIO payload across the IP radio link.
/// Kept separate from QGC's vehicle links so the payload (system ID 1) is never mistaken for the autopilot.
/// Reliable requests (PARAM_EXT_SET / COMMAND_LONG) are retried until the payload acknowledges them.
class GremsyVioLink : public QObject
{
    Q_OBJECT

public:
    explicit GremsyVioLink(QObject *parent = nullptr);
    ~GremsyVioLink() override;

    /// Opens (or re-opens) the socket. localPort 0 = any free port.
    void open(const QString &host, quint16 remotePort, quint16 localPort);
    void close();

    [[nodiscard]] bool connected() const { return _connected; }

    /// PARAM_EXT_SET (UINT32) to the camera component, retried until PARAM_EXT_ACK
    void setCameraParam(const QString &paramId, uint32_t value);
    /// Asks the camera component for a value; it arrives as PARAM_EXT_VALUE through messageReceived
    void requestCameraParam(const QString &paramId);

    /// COMMAND_LONG to the camera component. Reliable commands are retried until COMMAND_ACK.
    void sendCameraCommand(uint16_t command, float p1 = 0, float p2 = 0, float p3 = 0, float p4 = 0,
                           float p5 = 0, float p6 = 0, float p7 = 0, bool reliable = true);

    /// COMMAND_LONG to the payload management component (MAV_COMP_ID_USER2)
    void sendPayloadCommand(uint16_t command, float p1 = 0, float p2 = 0, float p3 = 0, float p4 = 0,
                            float p5 = 0, float p6 = 0, float p7 = 0, bool reliable = true);

    /// COMMAND_LONG to the gimbal component (learned from its heartbeat, MAV_COMP_ID_GIMBAL by default)
    void sendGimbalCommand(uint16_t command, float p1 = 0, float p2 = 0, float p3 = 0, float p4 = 0,
                           float p5 = 0, float p6 = 0, float p7 = 0, bool reliable = false);
    /// Forgets requests that wait for an acknowledgement, so they are not repeated
    void dropPending();

    static constexpr uint8_t PayloadComponentId = MAV_COMP_ID_USER2;
    [[nodiscard]] static bool isGimbalComponent(uint8_t compId);

signals:
    void connectedChanged(bool connected);
    void paramResult(const QString &paramId, bool accepted);
    void commandResult(uint16_t command, bool accepted);
    void messageReceived(const mavlink_message_t &message);

private slots:
    void _readDatagrams();
    void _onHeartbeatTimer();
    void _onRetryTimer();

private:
    struct PendingRequest
    {
        mavlink_message_t message{};
        int attemptsLeft = 0;
        qint64 deadlineMs = 0;
    };

    void _sendCommand(uint8_t targetComponent, uint16_t command, const float (&params)[7], bool reliable);
    void _sendReliable(const QString &key, const mavlink_message_t &message);
    void _sendMessage(const mavlink_message_t &message);
    void _handleMessage(const mavlink_message_t &message);
    void _setConnected(bool connected);
    [[nodiscard]] static bool _isCameraComponent(uint8_t compId);

    static constexpr int MaxAttempts = 3;
    static constexpr int AckTimeoutMs = 1000;
    static constexpr int LinkTimeoutMs = 3000;

    QUdpSocket *_socket = nullptr;
    QHostAddress _remoteAddress;
    quint16 _remotePort = 0;
    uint8_t _channel = 0;
    bool _channelValid = false;

    uint8_t _payloadSystemId = 1;
    uint8_t _cameraComponentId = MAV_COMP_ID_CAMERA2;
    uint8_t _gimbalComponentId = MAV_COMP_ID_GIMBAL;

    bool _connected = false;
    QElapsedTimer _clock;
    qint64 _lastHeartbeatMs = -1;

    QTimer _heartbeatTimer;
    QTimer _retryTimer;
    QHash<QString, PendingRequest> _pending;
};
