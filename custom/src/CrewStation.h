#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QHash>
#include <QtCore/QObject>
#include <QtCore/QString>
#include <QtCore/QTimer>
#include <QtNetwork/QHostAddress>
#include <QtPositioning/QGeoCoordinate>

#include <atomic>

#include "MAVLinkLib.h"

class QJsonObject;
class QUdpSocket;

/// Lets a second operator run the camera from another computer while the pilot flies.
///
/// The pilot's station decides who has the camera. The payload station repeats what it wants a few times a second, and
/// the pilot's station answers with what is granted. A grant only lasts while those answers keep coming, and ends at
/// the payload station before the pilot's station gives up on it, so both never have the camera when the link breaks.
class CrewStation : public QObject
{
    Q_OBJECT

    Q_PROPERTY(Role role READ role NOTIFY changed)
    Q_PROPERTY(bool flightAllowed READ flightAllowed NOTIFY changed)
    Q_PROPERTY(bool cameraAllowed READ cameraAllowed NOTIFY changed)
    /// The other station answers
    Q_PROPERTY(bool connected READ connected NOTIFY changed)
    /// Pilot: the payload pilot asks for the camera. Payload pilot: waiting for the pilot's answer.
    Q_PROPERTY(bool requestPending READ requestPending NOTIFY changed)
    Q_PROPERTY(QString pilotAddress READ pilotAddress NOTIFY changed)
    Q_PROPERTY(int port READ port NOTIFY changed)
    /// Why the stations cannot connect; empty if nothing is wrong
    Q_PROPERTY(QString error READ error NOTIFY changed)

public:
    enum class Role
    {
        Combined = 0,
        Pilot = 1,
        Payload = 2,
    };
    Q_ENUM(Role)

    explicit CrewStation(QObject* parent = nullptr);
    ~CrewStation() override;

    static CrewStation* instance();

    /// Loads the saved role and starts checking everything the app sends. Call once, before any drone is connected.
    void start();

    [[nodiscard]] Role role() const { return _role; }
    [[nodiscard]] bool flightAllowed() const { return _role != Role::Payload; }
    [[nodiscard]] bool cameraAllowed() const { return _cameraAllowed; }
    [[nodiscard]] bool connected() const { return _connected; }
    [[nodiscard]] bool requestPending() const;
    [[nodiscard]] QString pilotAddress() const { return _pilotAddress; }
    [[nodiscard]] int port() const { return _port; }
    [[nodiscard]] QString error() const { return _error; }

    /// Returns why the role cannot be changed now, or an empty text once it is changed
    Q_INVOKABLE QString setRole(CrewStation::Role role);
    /// Where the payload station finds the pilot's. Returns false if this is not an IPv4 address and a port.
    Q_INVOKABLE bool setPilotStation(const QString& address, int port);

    // Payload pilot
    Q_INVOKABLE void requestCamera();
    Q_INVOKABLE void releaseCamera();
    Q_INVOKABLE void sharePin(const QGeoCoordinate& coordinate);
    Q_INVOKABLE void clearPin();

    // Pilot
    Q_INVOKABLE void giveCamera();
    Q_INVOKABLE void declineCamera();
    Q_INVOKABLE void takeCamera();

    /// Whether this station may send the message to the drone. Thread safe.
    [[nodiscard]] bool maySend(const mavlink_message_t& message);
    /// The same for messages sent directly to the camera
    [[nodiscard]] bool maySendToCamera(const mavlink_message_t& message) const;
    /// Tells the operator who has the camera. Thread safe.
    Q_INVOKABLE void notifyCameraBlocked();
    Q_INVOKABLE void notifyFlightBlocked();

    static constexpr int kDefaultPort = 14700;
    /// Differs from the pilot's station, whose lost connection the drone must notice
    static constexpr int kPayloadSystemId = 254;

signals:
    void changed();
    /// Camera control is about to end; stopping the camera is still possible
    void cameraControlEnding();
    void cameraControlGained();
    void notice(const QString& text, bool warning);
    void pinReceived(const QGeoCoordinate& coordinate);
    void pinCleared();
    /// The view and palette chosen by the operator who has the camera
    void cameraStateReceived(const QString& view, const QString& palette);

private:
    /// Also false once the pilot may have taken the camera back while this computer was too busy to notice
    [[nodiscard]] bool _mayControlCamera() const;
    struct Pin
    {
        int id = 0;
        QGeoCoordinate coordinate;  ///< Invalid once cleared
    };

    void _openLink();
    void _closeLink();
    void _tick();
    void _readDatagrams();
    void _handlePayloadMessage(const QJsonObject& message, const QHostAddress& address, quint16 port);
    void _handlePilotMessage(const QJsonObject& message);
    void _send(QJsonObject message, const QHostAddress& address, quint16 port);
    void _sendPayloadState();
    void _sendPilotState();
    void _endGrant(const QString& text, bool warning);
    void _setConnected(bool connected);
    void _updateCameraAllowed();
    void _adoptCameraState(const QJsonObject& message);
    void _notifyBlocked(const QString& text);
    void _applyRole();

    Role _role = Role::Combined;
    std::atomic<Role> _activeRole = Role::Combined;  ///< Read while sending, possibly from another thread
    std::atomic_bool _cameraAllowed = true;
    std::atomic<qint64> _lastBlockedMs = -1;
    bool _started = false;
    QString _pilotAddress;
    int _port = kDefaultPort;
    QString _error;

    QUdpSocket* _socket = nullptr;
    QTimer _timer;
    QElapsedTimer _clock;
    bool _connected = false;
    quint32 _session = 0;
    qint64 _sequence = 0;

    // The other station
    QHostAddress _peerAddress;
    quint16 _peerPort = 0;
    quint32 _peerSession = 0;
    qint64 _peerSequence = 0;
    qint64 _peerHeardMs = -1;

    // Requests are numbered, so an answer to an old one is never taken for a new one
    int _request = 0;       ///< Pilot: what the payload station asks for. Payload pilot: own request. 0: none
    int _granted = 0;
    int _closed = 0;        ///< Pilot: request that was declined or ended
    int _lastRequest = 0;
    QHash<qint64, qint64> _sentMs;  ///< Payload pilot: when each recent message was sent
    std::atomic<qint64> _confirmedMs = -1;       ///< Payload pilot: when the last message known to have reached the pilot was sent
    Pin _pin;

    friend class CrewStationTest;
};
