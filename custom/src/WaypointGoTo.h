#pragma once

#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QString>
#include <QtCore/QTimer>
#include <QtCore/QVariantList>
#include <QtCore/QVariantMap>
#include <QtPositioning/QGeoCoordinate>

#include "VehicleTypes.h"

class Vehicle;

/// Sends a flying drone to a waypoint of the mission stored on it. Never arms or takes off.
class WaypointGoTo : public QObject
{
    Q_OBJECT

    /// Of the active vehicle: index (on the drone), number (as in the planner), coordinate, and heightM above home,
    /// which is NaN if the drone does not store it that way
    Q_PROPERTY(QVariantList waypoints READ waypoints NOTIFY waypointsChanged)
    /// Index on the drone that it reports as its target, or -1
    Q_PROPERTY(int currentIndex READ currentIndex NOTIFY currentIndexChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)

public:
    explicit WaypointGoTo(QObject* parent = nullptr);

    static WaypointGoTo* instance();

    QVariantList waypoints() const { return _waypoints; }

    int currentIndex() const;

    bool busy() const { return _step != Step::Idle; }

    /// Why the drone cannot be sent to this entry of waypoints() now, or empty if it can
    Q_INVOKABLE QString blockReason(const QVariantMap& waypoint, bool hold) const;

    /// Flies to the waypoint and carries on with the mission from there. finished() follows if this returns true.
    Q_INVOKABLE bool continueFrom(const QVariantMap& waypoint);

    /// Flies to the waypoint at the present height and waits there. finished() follows if this returns true.
    Q_INVOKABLE bool flyAndHold(const QVariantMap& waypoint);

    static constexpr int MODE_RETRY_MS = 1500;
    static constexpr int MODE_ATTEMPTS = 3;
    static constexpr int TARGET_CHECK_MS = 2000;
    static constexpr int TARGET_CHECKS = 3;

signals:
    void waypointsChanged();
    void currentIndexChanged();
    void busyChanged();
    void finished(bool ok, const QString& message);

private slots:
    void _onActiveVehicleChanged(Vehicle* vehicle);
    void _onCurrentIndexChanged(int index);
    void _onFlightModeChanged(const QString& flightMode);
    void _onTimeout();

private:
    enum class Step
    {
        Idle,
        WaitAccept,       ///< For the answer to "make this the current waypoint"
        WaitTarget,       ///< Old firmware gives no answer, so wait until it reports the waypoint
        WaitMissionMode,  ///< For the switch to mission mode
        CheckTarget,      ///< In mission mode: is it really heading there?
        WaitHoldMode,
    };

    struct Request;

    static void _onCommandResult(void* data, int compId, const mavlink_command_ack_t& ack,
                                 VehicleTypes::MavCmdResultFailureCode_t failure);
    void _onAccepted();
    void _sendLegacySetCurrent();
    void _setStep(Step step, int timeoutMs = 0);
    void _finish(bool ok, const QString& message);
    void _readWaypoints();
    [[nodiscard]] QString _vehicleProblem() const;

    QPointer<Vehicle> _vehicle;
    QVariantList _waypoints;
    QTimer _timer;
    Step _step = Step::Idle;
    int _requestId = 0;
    int _tries = 0;
    int _targetIndex = -1;
    int _targetNumber = 0;
    bool _targetSeen = false;
    bool _transferFailed = false;
    QString _expectedMode;
};
