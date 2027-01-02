#include "CrewStation.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QRandomGenerator>
#include <QtCore/QSettings>
#include <QtNetwork/QNetworkDatagram>
#include <QtNetwork/QUdpSocket>

#include "CompanyPayloadInterface.h"
#include "Gimbal.h"
#include "GimbalController.h"
#include "LinkInterface.h"
#include "MAVLinkProtocol.h"
#include "MultiVehicleManager.h"
#include "QGCLoggingCategory.h"
#include "QmlObjectListModel.h"
#include "StationMessagePolicy.h"
#include "Vehicle.h"

QGC_LOGGING_CATEGORY(CrewStationLog, "Company.CrewStation")

Q_APPLICATION_STATIC(CrewStation, _crewStationInstance);

namespace {
constexpr int kProtocolVersion = 1;
constexpr int kSendIntervalMs = 300;
constexpr qint64 kGrantLastsMs = 3000;   ///< Payload station: without confirmation from the pilot's station
constexpr qint64 kGrantVoidMs = 4000;     ///< Payload station: between the two, leaves time to stop the camera
constexpr qint64 kPeerTimeoutMs = 5000;  ///< Must be longer than kGrantLastsMs, see the class comment
constexpr qint64 kBlockedNoticeIntervalMs = 3000;
constexpr qsizetype kMaxDatagramBytes = 2048;

constexpr const char* kSettingsGroup = "Company_CrewStation";

GimbalController* activeGimbalController()
{
    Vehicle* const vehicle = MultiVehicleManager::instance()->activeVehicle();
    GimbalController* const controller = vehicle ? vehicle->gimbalController() : nullptr;
    return controller && controller->activeGimbal() ? controller : nullptr;
}
}  // namespace

CrewStation* CrewStation::instance()
{
    return _crewStationInstance();
}

CrewStation::CrewStation(QObject* parent) : QObject(parent)
{
    _clock.start();
    _timer.setInterval(kSendIntervalMs);
    (void) connect(&_timer, &QTimer::timeout, this, &CrewStation::_tick);
}

CrewStation::~CrewStation() = default;

void CrewStation::start()
{
    if (_started) {
        return;
    }
    _started = true;

    QSettings settings;
    settings.beginGroup(kSettingsGroup);
    const int role = settings.value("role", 0).toInt();
    _role = (role == static_cast<int>(Role::Pilot) || role == static_cast<int>(Role::Payload)) ? static_cast<Role>(role)
                                                                                              : Role::Combined;
    _pilotAddress = settings.value("pilotAddress").toString();
    const int port = settings.value("port", kDefaultPort).toInt();
    _port = port > 0 && port <= 65535 ? port : kDefaultPort;

    LinkInterface::setOutgoingFilter([this](const mavlink_message_t& message) { return maySend(message); });
    _applyRole();
}

QString CrewStation::setRole(Role role)
{
    if (role == _role) {
        return {};
    }
    const QmlObjectListModel* const vehicles = MultiVehicleManager::instance()->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        const Vehicle* const vehicle = vehicles->value<Vehicle*>(i);
        if (vehicle && vehicle->armed()) {
            return tr("The role cannot be changed while the drone is armed.");
        }
    }

    if (_cameraAllowed) {
        emit cameraControlEnding();
    }
    _role = role;
    QSettings settings;
    settings.beginGroup(kSettingsGroup);
    settings.setValue("role", static_cast<int>(role));
    _applyRole();
    return {};
}

bool CrewStation::setPilotStation(const QString& address, int port)
{
    QHostAddress parsed;
    const QString trimmed = address.trimmed();
    if (!parsed.setAddress(trimmed) || parsed.protocol() != QAbstractSocket::IPv4Protocol || port < 1024 ||
        port > 65535) {
        return false;
    }
    _pilotAddress = trimmed;
    _port = port;
    QSettings settings;
    settings.beginGroup(kSettingsGroup);
    settings.setValue("pilotAddress", _pilotAddress);
    settings.setValue("port", _port);
    if (_role != Role::Combined) {
        _applyRole();
    }
    emit changed();
    return true;
}

void CrewStation::_applyRole()
{
    _closeLink();
    _activeRole = _role;
    MAVLinkProtocol::instance()->setSecondaryStation(_role == Role::Payload ? kPayloadSystemId : 0);
    if (_role != Role::Combined) {
        _openLink();
    }
    _updateCameraAllowed();
    emit changed();
}

void CrewStation::_openLink()
{
    _session = QRandomGenerator::global()->bounded(1u, 0x7fffffffu);
    _socket = new QUdpSocket(this);
    const quint16 localPort = _role == Role::Pilot ? static_cast<quint16>(_port) : 0;
    if (!_socket->bind(QHostAddress::AnyIPv4, localPort)) {
        _error = tr("Port %1 is already in use on this computer.").arg(_port);
    } else if (_role == Role::Payload && _pilotAddress.isEmpty()) {
        _error = tr("Enter the address of the pilot's computer.");
    }
    (void) connect(_socket, &QUdpSocket::readyRead, this, &CrewStation::_readDatagrams);
    if (_role == Role::Payload) {
        _peerAddress = QHostAddress(_pilotAddress);
        _peerPort = static_cast<quint16>(_port);
    }
    _timer.start();
}

void CrewStation::_closeLink()
{
    _timer.stop();
    delete _socket;
    _socket = nullptr;
    _error.clear();
    _connected = false;
    _peerAddress.clear();
    _peerPort = 0;
    _peerSession = 0;
    _peerSequence = 0;
    _peerHeardMs = -1;
    _request = 0;
    _granted = 0;
    _closed = 0;
    _sentMs.clear();
    _confirmedMs = -1;
    _pin = {};
}

bool CrewStation::requestPending() const
{
    return _request != 0 && _granted != _request;
}

void CrewStation::requestCamera()
{
    if (_role != Role::Payload || _request != 0 || !_connected) {
        return;
    }
    _request = ++_lastRequest;
    _sendPayloadState();
    emit changed();
}

void CrewStation::releaseCamera()
{
    if (_role != Role::Payload || _request == 0) {
        return;
    }
    _endGrant(QString(), false);
    _sendPayloadState();
}

void CrewStation::giveCamera()
{
    if (_role != Role::Pilot || !requestPending() || !_connected) {
        return;
    }
    emit cameraControlEnding();
    if (GimbalController* const gimbal = activeGimbalController(); gimbal && gimbal->activeGimbal()->gimbalHaveControl()) {
        gimbal->releaseGimbalControl();
    }
    _granted = _request;
    _updateCameraAllowed();
    _sendPilotState();
    emit changed();
}

void CrewStation::declineCamera()
{
    if (_role != Role::Pilot || !requestPending()) {
        return;
    }
    _closed = _request;
    _request = 0;
    _sendPilotState();
    emit changed();
}

void CrewStation::takeCamera()
{
    if (_role != Role::Pilot || _granted == 0) {
        return;
    }
    _endGrant(QString(), false);
    _sendPilotState();
}

// Camera control goes back to the pilot, at either station
void CrewStation::_endGrant(const QString& text, bool warning)
{
    if (_role == Role::Payload && _cameraAllowed) {
        emit cameraControlEnding();
        if (GimbalController* const gimbal = activeGimbalController();
            gimbal && gimbal->activeGimbal()->gimbalHaveControl()) {
            gimbal->releaseGimbalControl();
        }
    }
    if (_role == Role::Pilot) {
        _closed = _request;
    }
    _request = 0;
    _granted = 0;
    _updateCameraAllowed();
    if (!text.isEmpty()) {
        emit notice(text, warning);
    }
    emit changed();
}

void CrewStation::_updateCameraAllowed()
{
    const bool allowed = _role == Role::Combined || (_role == Role::Pilot && _granted == 0) ||
                         (_role == Role::Payload && _request != 0 && _granted == _request);
    if (allowed == _cameraAllowed) {
        return;
    }
    _cameraAllowed = allowed;
    if (!allowed) {
        return;
    }
    if (GimbalController* const gimbal = activeGimbalController();
        gimbal && _role != Role::Combined && !gimbal->activeGimbal()->gimbalHaveControl()) {
        gimbal->acquireGimbalControl();
    }
    emit cameraControlGained();
}

void CrewStation::sharePin(const QGeoCoordinate& coordinate)
{
    if (_role != Role::Payload || !coordinate.isValid()) {
        return;
    }
    _pin = {_pin.id + 1, coordinate};
    _sendPayloadState();
}

void CrewStation::clearPin()
{
    if (_role != Role::Payload || !_pin.coordinate.isValid()) {
        return;
    }
    _pin = {_pin.id + 1, QGeoCoordinate()};
    _sendPayloadState();
}

void CrewStation::_tick()
{
    const qint64 now = _clock.elapsed();
    if (_role == Role::Payload) {
        if (_cameraAllowed && now - _confirmedMs > kGrantLastsMs) {
            _endGrant(tr("Connection to the pilot's station lost. The pilot has the camera."), true);
        }
        _sendPayloadState();
    }
    if (_peerHeardMs >= 0 && now - _peerHeardMs > kPeerTimeoutMs) {
        _peerHeardMs = -1;
        _setConnected(false);
        const bool hadCamera = _role == Role::Pilot && _granted != 0;
        if (_role == Role::Pilot) {
            // A different payload station may connect now
            _peerAddress.clear();
            _peerPort = 0;
            _peerSession = 0;
        }
        if (hadCamera) {
            _endGrant(tr("Payload station disconnected. You have the camera again."), true);
        } else {
            _request = 0;
            emit notice(_role == Role::Pilot ? tr("Payload station disconnected.")
                                             : tr("Connection to the pilot's station lost."), true);
            emit changed();
        }
    }
    if (_role == Role::Pilot && _connected) {
        _sendPilotState();
    }
}

void CrewStation::_setConnected(bool connected)
{
    if (_connected != connected) {
        _connected = connected;
        emit changed();
    }
}

void CrewStation::_send(QJsonObject message, const QHostAddress& address, quint16 port)
{
    if (!_socket || address.isNull() || port == 0) {
        return;
    }
    message["izi"] = kProtocolVersion;
    message["session"] = static_cast<qint64>(_session);
    message["seq"] = ++_sequence;
    message["sysid"] = _role == Role::Payload ? kPayloadSystemId : MAVLinkProtocol::instance()->getSystemId();
    if (const CompanyPayloadInterface* const payload = CompanyPayloadInterface::instance(); payload && _cameraAllowed) {
        message["view"] = payload->cameraView();
        message["palette"] = payload->thermalPalette();
    }
    (void) _socket->writeDatagram(QJsonDocument(message).toJson(QJsonDocument::Compact), address, port);
}

void CrewStation::_sendPayloadState()
{
    QJsonObject message{{"from", "payload"}, {"want", _request}, {"pinId", _pin.id}};
    if (_pin.coordinate.isValid()) {
        message["lat"] = _pin.coordinate.latitude();
        message["lon"] = _pin.coordinate.longitude();
        message["alt"] = _pin.coordinate.altitude();
    }
    const qint64 now = _clock.elapsed();
    (void) _sentMs.removeIf([now](const auto& sent) { return now - sent.value() > kPeerTimeoutMs; });
    _send(message, _peerAddress, _peerPort);
    _sentMs.insert(_sequence, now);
}

void CrewStation::_sendPilotState()
{
    _send({{"from", "pilot"},
           {"to", static_cast<qint64>(_peerSession)},
           {"heard", _peerSequence},
           {"granted", _granted},
           {"closed", _closed}},
          _peerAddress, _peerPort);
}

void CrewStation::_readDatagrams()
{
    while (_socket && _socket->hasPendingDatagrams()) {
        const QNetworkDatagram datagram = _socket->receiveDatagram(kMaxDatagramBytes);
        const QJsonObject message = QJsonDocument::fromJson(datagram.data()).object();
        if (message["izi"].toInt() != kProtocolVersion) {
            continue;
        }
        const QString from = message["from"].toString();
        if (_role == Role::Pilot && from == QLatin1String("payload")) {
            _handlePayloadMessage(message, datagram.senderAddress(), static_cast<quint16>(datagram.senderPort()));
        } else if (_role == Role::Payload && from == QLatin1String("pilot") &&
                   datagram.senderAddress().isEqual(_peerAddress, QHostAddress::TolerantConversion)) {
            _handlePilotMessage(message);
        }
    }
}

void CrewStation::_handlePayloadMessage(const QJsonObject& message, const QHostAddress& address, quint16 port)
{
    const quint32 session = static_cast<quint32>(message["session"].toInteger());
    const qint64 sequence = message["seq"].toInteger();
    if (session == 0) {
        return;
    }
    if (_peerSession != 0 && session != _peerSession) {
        if (!address.isEqual(_peerAddress, QHostAddress::TolerantConversion)) {
            // Only one payload station at a time
            return;
        }
        // The payload station was restarted
        if (_granted != 0) {
            _endGrant(tr("Payload station restarted. You have the camera again."), true);
        }
        _request = 0;
        _peerSession = 0;
    }
    if (_peerSession == 0) {
        _peerSession = session;
        _peerSequence = 0;
        _closed = 0;
        _pin = {};
    }
    if (sequence <= _peerSequence) {
        return;
    }
    _peerSequence = sequence;
    _peerAddress = address;
    _peerPort = port;
    _peerHeardMs = _clock.elapsed();

    const QString error = message["sysid"].toInt() == MAVLinkProtocol::instance()->getSystemId()
                              ? tr("Both stations use MAVLink system ID %1. Give the pilot's station another one.")
                                    .arg(MAVLinkProtocol::instance()->getSystemId())
                              : QString();
    if (_error != error) {
        _error = error;
        emit changed();
    }
    if (!_connected) {
        _setConnected(true);
        emit notice(tr("Payload station connected."), false);
    }

    const int want = _error.isEmpty() ? message["want"].toInt() : 0;
    if (want != _request && (want == 0 || want != _closed)) {
        const bool hadCamera = _granted != 0;
        if (hadCamera) {
            _endGrant(tr("The payload pilot released the camera. You have it again."), false);
        }
        _request = want;
        if (want != 0) {
            emit notice(tr("The payload pilot asks for the camera."), false);
        }
        emit changed();
    }
    if (_granted != 0) {
        _adoptCameraState(message);
    }

    const int pinId = message["pinId"].toInt();
    if (pinId != _pin.id) {
        const QGeoCoordinate coordinate(message["lat"].toDouble(qQNaN()), message["lon"].toDouble(qQNaN()),
                                        message["alt"].toDouble(qQNaN()));
        const bool hadPin = _pin.coordinate.isValid();
        _pin = {pinId, coordinate};
        if (coordinate.isValid()) {
            emit pinReceived(coordinate);
        } else if (hadPin) {
            emit pinCleared();
        }
    }
    _sendPilotState();
}

void CrewStation::_handlePilotMessage(const QJsonObject& message)
{
    if (static_cast<quint32>(message["to"].toInteger()) != _session) {
        return;
    }
    const quint32 session = static_cast<quint32>(message["session"].toInteger());
    const qint64 sequence = message["seq"].toInteger();
    if (session != _peerSession) {
        _peerSession = session;
        _peerSequence = 0;
    }
    if (sequence <= _peerSequence) {
        return;
    }
    _peerSequence = sequence;
    _peerHeardMs = _clock.elapsed();
    _confirmedMs = qMax(_confirmedMs.load(), _sentMs.value(message["heard"].toInteger(), -1));
    if (!_connected) {
        _setConnected(true);
        emit notice(tr("Connected to the pilot's station."), false);
    }

    const int granted = message["granted"].toInt();
    if (_request != 0 && message["closed"].toInt() == _request) {
        _endGrant(_cameraAllowed ? tr("The pilot took the camera back.") : tr("The pilot declined. Try again later."),
                  _cameraAllowed);
    } else if (_request != 0 && granted == _request && _granted != granted) {
        if (_clock.elapsed() - _confirmedMs < kGrantLastsMs) {
            _granted = granted;
            _updateCameraAllowed();
            emit notice(tr("You have the camera."), false);
            emit changed();
        }
    } else if (_granted != 0 && granted != _granted) {
        _endGrant(tr("The pilot has the camera."), true);
    }
    if (!_cameraAllowed) {
        _adoptCameraState(message);
    }
}

void CrewStation::_adoptCameraState(const QJsonObject& message)
{
    if (message.contains("view")) {
        emit cameraStateReceived(message["view"].toString(), message["palette"].toString());
    }
}

bool CrewStation::_mayControlCamera() const
{
    return _cameraAllowed && (_activeRole != Role::Payload || _clock.elapsed() - _confirmedMs < kGrantVoidMs);
}

bool CrewStation::maySend(const mavlink_message_t& message)
{
    using StationMessagePolicy::Kind;

    const Role role = _activeRole;
    if (role == Role::Combined) {
        return true;
    }
    switch (StationMessagePolicy::classify(message)) {
    case Kind::Harmless:
        return true;
    case Kind::CameraAndFlight:
        if (role == Role::Payload) {
            notifyFlightBlocked();
            return false;
        }
        [[fallthrough]];
    case Kind::Camera:
        if (!_mayControlCamera()) {
            notifyCameraBlocked();
            return false;
        }
        return true;
    case Kind::Flight:
        if (role == Role::Payload) {
            notifyFlightBlocked();
        }
        return role != Role::Payload;
    case Kind::Background:
        break;
    }
    return role != Role::Payload;
}

bool CrewStation::maySendToCamera(const mavlink_message_t& message) const
{
    return _mayControlCamera() || StationMessagePolicy::classify(message) == StationMessagePolicy::Kind::Harmless;
}

void CrewStation::notifyCameraBlocked()
{
    _notifyBlocked(_activeRole == Role::Pilot ? tr("The payload pilot has the camera. Take it back first.")
                                              : tr("The pilot has the camera. Request it first."));
}

void CrewStation::notifyFlightBlocked()
{
    _notifyBlocked(tr("Blocked: this is the payload station. Only the pilot can fly or change the drone."));
}

void CrewStation::_notifyBlocked(const QString& text)
{
    const qint64 now = _clock.elapsed();
    qint64 last = _lastBlockedMs;
    if ((last >= 0 && now - last < kBlockedNoticeIntervalMs) || !_lastBlockedMs.compare_exchange_strong(last, now)) {
        return;
    }
    qCDebug(CrewStationLog) << text;
    // Sending can happen in the middle of other work, or in another thread
    (void) QMetaObject::invokeMethod(this, [this, text] { emit notice(text, true); }, Qt::QueuedConnection);
}
