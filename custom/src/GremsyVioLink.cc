#include "GremsyVioLink.h"

#include <QtNetwork/QNetworkDatagram>
#include <QtNetwork/QUdpSocket>

#include <cstring>

#include "CrewStation.h"
#include "LinkManager.h"
#include "MAVLinkProtocol.h"
#include "QGCLoggingCategory.h"

QGC_LOGGING_CATEGORY(GremsyVioLinkLog, "Company.GremsyVioLink")

GremsyVioLink::GremsyVioLink(QObject *parent)
    : QObject(parent)
{
    _clock.start();

    _heartbeatTimer.setInterval(1000);
    (void) connect(&_heartbeatTimer, &QTimer::timeout, this, &GremsyVioLink::_onHeartbeatTimer);

    _retryTimer.setInterval(200);
    (void) connect(&_retryTimer, &QTimer::timeout, this, &GremsyVioLink::_onRetryTimer);
}

GremsyVioLink::~GremsyVioLink()
{
    close();
}

void GremsyVioLink::open(const QString &host, quint16 remotePort, quint16 localPort)
{
    close();

    _remoteAddress = QHostAddress(host);
    _remotePort = remotePort;
    if (_remoteAddress.isNull() || (_remotePort == 0)) {
        qCWarning(GremsyVioLinkLog) << "Invalid payload address" << host << remotePort;
        return;
    }

    LinkManager *linkManager = LinkManager::instance();
    if (!linkManager) {
        qCWarning(GremsyVioLinkLog) << "LinkManager not available";
        return;
    }
    _channel = linkManager->allocateMavlinkChannel();
    if (_channel == LinkManager::invalidMavlinkChannel()) {
        qCWarning(GremsyVioLinkLog) << "No free MAVLink channel for the VIO payload link";
        return;
    }
    _channelValid = true;
    // LinkManager starts channels in MAVLink 1 output mode; PARAM_EXT_SET (msg id 323) needs MAVLink 2
    mavlink_get_channel_status(_channel)->flags &= ~MAVLINK_STATUS_FLAG_OUT_MAVLINK1;

    _socket = new QUdpSocket(this);
    if (!_socket->bind(QHostAddress::AnyIPv4, localPort)) {
        qCWarning(GremsyVioLinkLog) << "Local UDP port" << localPort << "unavailable, using a free port:"
                                    << _socket->errorString();
        (void) _socket->bind(QHostAddress::AnyIPv4, 0);
    }
    (void) connect(_socket, &QUdpSocket::readyRead, this, &GremsyVioLink::_readDatagrams);

    qCDebug(GremsyVioLinkLog) << "Payload link opened. remote:" << _remoteAddress.toString()
                              << "remotePort:" << _remotePort
                              << "localPort:" << _socket->localPort();

    _heartbeatTimer.start();
    _retryTimer.start();
    _onHeartbeatTimer();
}

void GremsyVioLink::close()
{
    _heartbeatTimer.stop();
    _retryTimer.stop();
    _pending.clear();

    if (_socket) {
        _socket->close();
        _socket->deleteLater();
        _socket = nullptr;
    }

    if (_channelValid) {
        LinkManager *linkManager = LinkManager::instance();
        if (linkManager) {
            linkManager->freeMavlinkChannel(_channel);
        }
        _channelValid = false;
    }

    _lastHeartbeatMs = -1;
    _setConnected(false);
}

void GremsyVioLink::setCameraParam(const QString &paramId, uint32_t value)
{
    if (!_channelValid) {
        return;
    }

    mavlink_param_ext_set_t param{};
    param.target_system = _payloadSystemId;
    param.target_component = _cameraComponentId;
    param.param_type = MAV_PARAM_EXT_TYPE_UINT32;
    (void) qstrncpy(param.param_id, paramId.toLatin1().constData(), MAVLINK_MSG_PARAM_EXT_SET_FIELD_PARAM_ID_LEN);
    static_assert(sizeof(value) <= MAVLINK_MSG_PARAM_EXT_SET_FIELD_PARAM_VALUE_LEN);
    (void) std::memcpy(param.param_value, &value, sizeof(value));

    mavlink_message_t message{};
    (void) mavlink_msg_param_ext_set_encode_chan(static_cast<uint8_t>(MAVLinkProtocol::instance()->getSystemId()),
                                                 static_cast<uint8_t>(MAVLinkProtocol::getComponentId()), _channel,
                                                 &message, &param);

    qCDebug(GremsyVioLinkLog) << "PARAM_EXT_SET" << paramId << "=" << value;
    _sendReliable(QStringLiteral("P:") + paramId, message);
}

void GremsyVioLink::requestCameraParam(const QString &paramId)
{
    if (!_channelValid) {
        return;
    }

    mavlink_param_ext_request_read_t request{};
    request.target_system = _payloadSystemId;
    request.target_component = _cameraComponentId;
    request.param_index = -1;
    (void) qstrncpy(request.param_id, paramId.toLatin1().constData(),
                    MAVLINK_MSG_PARAM_EXT_REQUEST_READ_FIELD_PARAM_ID_LEN);

    mavlink_message_t message{};
    (void) mavlink_msg_param_ext_request_read_encode_chan(
        static_cast<uint8_t>(MAVLinkProtocol::instance()->getSystemId()),
        static_cast<uint8_t>(MAVLinkProtocol::getComponentId()), _channel, &message, &request);
    _sendMessage(message);
}

void GremsyVioLink::sendCameraCommand(uint16_t command, float p1, float p2, float p3, float p4, float p5, float p6,
                                      float p7, bool reliable)
{
    const float params[7] = {p1, p2, p3, p4, p5, p6, p7};
    _sendCommand(_cameraComponentId, command, params, reliable);
}

void GremsyVioLink::sendPayloadCommand(uint16_t command, float p1, float p2, float p3, float p4, float p5, float p6,
                                       float p7, bool reliable)
{
    const float params[7] = {p1, p2, p3, p4, p5, p6, p7};
    _sendCommand(PayloadComponentId, command, params, reliable);
}

void GremsyVioLink::sendGimbalCommand(uint16_t command, float p1, float p2, float p3, float p4, float p5, float p6,
                                      float p7, bool reliable)
{
    const float params[7] = {p1, p2, p3, p4, p5, p6, p7};
    _sendCommand(_gimbalComponentId, command, params, reliable);
}
void GremsyVioLink::_sendCommand(uint8_t targetComponent, uint16_t command, const float (&params)[7], bool reliable)
{
    if (!_channelValid) {
        return;
    }

    mavlink_command_long_t cmd{};
    cmd.target_system = _payloadSystemId;
    cmd.target_component = targetComponent;
    cmd.command = command;
    cmd.confirmation = 0;
    cmd.param1 = params[0];
    cmd.param2 = params[1];
    cmd.param3 = params[2];
    cmd.param4 = params[3];
    cmd.param5 = params[4];
    cmd.param6 = params[5];
    cmd.param7 = params[6];

    mavlink_message_t message{};
    (void) mavlink_msg_command_long_encode_chan(static_cast<uint8_t>(MAVLinkProtocol::instance()->getSystemId()),
                                                static_cast<uint8_t>(MAVLinkProtocol::getComponentId()), _channel,
                                                &message, &cmd);

    if (reliable) {
        _sendReliable(QStringLiteral("C:%1:%2").arg(targetComponent).arg(command), message);
    } else {
        _sendMessage(message);
    }
}

void GremsyVioLink::dropPending()
{
    _pending.clear();
}

void GremsyVioLink::_sendReliable(const QString &key, const mavlink_message_t &message)
{
    // A newer request with the same key replaces the older one (e.g. palette pressed twice)
    PendingRequest request;
    request.message = message;
    request.attemptsLeft = MaxAttempts - 1;
    request.deadlineMs = _clock.elapsed() + AckTimeoutMs;
    _pending.insert(key, request);
    _sendMessage(message);
}

void GremsyVioLink::_sendMessage(const mavlink_message_t &message)
{
    if (!_socket || !CrewStation::instance()->maySendToCamera(message)) {
        return;
    }

    uint8_t buffer[MAVLINK_MAX_PACKET_LEN];
    const uint16_t length = mavlink_msg_to_send_buffer(buffer, &message);
    (void) _socket->writeDatagram(reinterpret_cast<const char *>(buffer), length, _remoteAddress, _remotePort);
}

void GremsyVioLink::_readDatagrams()
{
    if (!_socket) {
        return;
    }

    while (_socket->hasPendingDatagrams()) {
        const QNetworkDatagram datagram = _socket->receiveDatagram();
        if (!datagram.isValid() || !datagram.senderAddress().isEqual(_remoteAddress, QHostAddress::TolerantConversion)) {
            continue;
        }

        const QByteArray data = datagram.data();
        for (const char byte : data) {
            mavlink_message_t message{};
            mavlink_status_t status{};
            if (mavlink_parse_char(_channel, static_cast<uint8_t>(byte), &message, &status) == MAVLINK_FRAMING_OK) {
                _handleMessage(message);
            }
        }
    }
}

void GremsyVioLink::_handleMessage(const mavlink_message_t &message)
{
    switch (message.msgid) {
    case MAVLINK_MSG_ID_HEARTBEAT:
        if (isGimbalComponent(message.compid)) {
            _gimbalComponentId = message.compid;
        }
        if (_isCameraComponent(message.compid) || (message.compid == PayloadComponentId)) {
            if (_isCameraComponent(message.compid)) {
                _cameraComponentId = message.compid;
            }
            _payloadSystemId = message.sysid;
            _lastHeartbeatMs = _clock.elapsed();
            _setConnected(true);
        }
        break;

    case MAVLINK_MSG_ID_PARAM_EXT_ACK: {
        mavlink_param_ext_ack_t ack{};
        mavlink_msg_param_ext_ack_decode(&message, &ack);
        char idBuffer[MAVLINK_MSG_PARAM_EXT_ACK_FIELD_PARAM_ID_LEN + 1] = {};
        (void) std::memcpy(idBuffer, ack.param_id, MAVLINK_MSG_PARAM_EXT_ACK_FIELD_PARAM_ID_LEN);
        const QString paramId = QString::fromLatin1(idBuffer);
        const QString key = QStringLiteral("P:") + paramId;

        if (ack.param_result == PARAM_ACK_IN_PROGRESS) {
            if (_pending.contains(key)) {
                _pending[key].deadlineMs = _clock.elapsed() + AckTimeoutMs;
            }
            break;
        }
        if (_pending.remove(key)) {
            const bool accepted = (ack.param_result == PARAM_ACK_ACCEPTED);
            qCDebug(GremsyVioLinkLog) << "PARAM_EXT_ACK" << paramId << "result:" << ack.param_result;
            emit paramResult(paramId, accepted);
        }
        break;
    }

    case MAVLINK_MSG_ID_COMMAND_ACK: {
        mavlink_command_ack_t ack{};
        mavlink_msg_command_ack_decode(&message, &ack);
        const QString key = QStringLiteral("C:%1:%2").arg(message.compid).arg(ack.command);

        if (ack.result == MAV_RESULT_IN_PROGRESS) {
            if (_pending.contains(key)) {
                _pending[key].deadlineMs = _clock.elapsed() + AckTimeoutMs;
            }
            break;
        }
        if (_pending.remove(key)) {
            qCDebug(GremsyVioLinkLog) << "COMMAND_ACK" << ack.command << "result:" << ack.result;
            emit commandResult(ack.command, ack.result == MAV_RESULT_ACCEPTED);
        }
        break;
    }

    default:
        break;
    }

    emit messageReceived(message);
}

void GremsyVioLink::_onHeartbeatTimer()
{
    if (_channelValid) {
        mavlink_message_t message{};
        (void) mavlink_msg_heartbeat_pack_chan(static_cast<uint8_t>(MAVLinkProtocol::instance()->getSystemId()),
                                               static_cast<uint8_t>(MAVLinkProtocol::getComponentId()), _channel,
                                               &message, MAV_TYPE_GCS, MAV_AUTOPILOT_INVALID, 0, 0, MAV_STATE_ACTIVE);
        _sendMessage(message);
    }

    if (_connected && ((_lastHeartbeatMs < 0) || ((_clock.elapsed() - _lastHeartbeatMs) > LinkTimeoutMs))) {
        qCWarning(GremsyVioLinkLog) << "Payload heartbeat lost";
        _setConnected(false);
    }
}

void GremsyVioLink::_onRetryTimer()
{
    const qint64 now = _clock.elapsed();
    for (auto it = _pending.begin(); it != _pending.end();) {
        if (now < it->deadlineMs) {
            ++it;
            continue;
        }
        if (it->attemptsLeft > 0) {
            it->attemptsLeft--;
            it->deadlineMs = now + AckTimeoutMs;
            _sendMessage(it->message);
            ++it;
            continue;
        }

        const QString key = it.key();
        it = _pending.erase(it);
        qCWarning(GremsyVioLinkLog) << "No acknowledgement from payload for" << key;
        if (key.startsWith(QStringLiteral("P:"))) {
            emit paramResult(key.mid(2), false);
        } else {
            emit commandResult(static_cast<uint16_t>(key.section(QLatin1Char(':'), 2, 2).toUInt()), false);
        }
    }
}

void GremsyVioLink::_setConnected(bool connected)
{
    if (_connected != connected) {
        _connected = connected;
        emit connectedChanged(_connected);
    }
}

bool GremsyVioLink::_isCameraComponent(uint8_t compId)
{
    return (compId >= MAV_COMP_ID_CAMERA) && (compId <= MAV_COMP_ID_CAMERA6);
}

bool GremsyVioLink::isGimbalComponent(uint8_t compId)
{
    return (compId == MAV_COMP_ID_GIMBAL) || ((compId >= MAV_COMP_ID_GIMBAL2) && (compId <= MAV_COMP_ID_GIMBAL6));
}
