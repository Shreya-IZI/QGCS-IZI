#include "WaypointGoTo.h"

#include <QtCore/QApplicationStatic>

#include <algorithm>
#include <cmath>
#include <memory>

#include "FirmwarePlugin.h"
#include "FlyViewSettings.h"
#include "MAVLinkProtocol.h"
#include "MissionItem.h"
#include "MissionManager.h"
#include "MultiVehicleManager.h"
#include "ParameterManager.h"
#include "QGCLoggingCategory.h"
#include "SettingsManager.h"
#include "Vehicle.h"
#include "VehicleLinkManager.h"
#include "VehicleSupports.h"

QGC_LOGGING_CATEGORY(WaypointGoToLog, "custom.waypointgoto")

Q_APPLICATION_STATIC(WaypointGoTo, _waypointGoToInstance);

namespace {
constexpr int kHoldModeTimeoutMs = 5000;
constexpr int kLegacyTargetTimeoutMs = 4000;

/// Takeoff, landing and return are left out: sending a drone there means something else
bool isWaypointCommand(MAV_CMD command)
{
    switch (command) {
        case MAV_CMD_NAV_WAYPOINT:
        case MAV_CMD_NAV_SPLINE_WAYPOINT:
        case MAV_CMD_NAV_LOITER_UNLIM:
        case MAV_CMD_NAV_LOITER_TURNS:
        case MAV_CMD_NAV_LOITER_TIME:
        case MAV_CMD_NAV_LOITER_TO_ALT:
            return true;
        default:
            return false;
    }
}

double heightAboveHomeM(const MissionItem& item, const QGeoCoordinate& home)
{
    switch (item.frame()) {
        case MAV_FRAME_GLOBAL_RELATIVE_ALT:
        case MAV_FRAME_GLOBAL_RELATIVE_ALT_INT:
            return item.param7();
        case MAV_FRAME_GLOBAL:
        case MAV_FRAME_GLOBAL_INT:
            return home.isValid() ? (item.param7() - home.altitude()) : qQNaN();
        default:
            return qQNaN();
    }
}

/// Drones store positions with less precision than the plan
bool sameWaypoint(const QVariant& left, const QVariant& right)
{
    const QVariantMap a = left.toMap();
    const QVariantMap b = right.toMap();
    const double heightA = a.value(QStringLiteral("heightM")).toDouble();
    const double heightB = b.value(QStringLiteral("heightM")).toDouble();
    return a.value(QStringLiteral("index")).toInt() == b.value(QStringLiteral("index")).toInt() &&
           a.value(QStringLiteral("coordinate"))
                   .value<QGeoCoordinate>()
                   .distanceTo(b.value(QStringLiteral("coordinate")).value<QGeoCoordinate>()) < 0.2 &&
           ((std::isnan(heightA) && std::isnan(heightB)) || std::abs(heightA - heightB) < 0.1);
}
}  // namespace

struct WaypointGoTo::Request
{
    QPointer<WaypointGoTo> owner;
    int id = 0;
};

WaypointGoTo* WaypointGoTo::instance()
{
    return _waypointGoToInstance();
}

WaypointGoTo::WaypointGoTo(QObject* parent) : QObject(parent)
{
    _timer.setSingleShot(true);
    (void) connect(&_timer, &QTimer::timeout, this, &WaypointGoTo::_onTimeout);
    (void) connect(MultiVehicleManager::instance(), &MultiVehicleManager::activeVehicleChanged, this,
                   &WaypointGoTo::_onActiveVehicleChanged);
    _onActiveVehicleChanged(MultiVehicleManager::instance()->activeVehicle());
}

int WaypointGoTo::currentIndex() const
{
    return _vehicle ? _vehicle->missionManager()->currentIndex() : -1;
}

void WaypointGoTo::_onActiveVehicleChanged(Vehicle* vehicle)
{
    if (_vehicle) {
        (void) disconnect(_vehicle, nullptr, this, nullptr);
        (void) disconnect(_vehicle->missionManager(), nullptr, this, nullptr);
    }
    if (busy()) {
        _finish(false, tr("The drone in use changed. Check where the previous one is heading."));
    }
    _vehicle = vehicle;
    _transferFailed = false;
    if (vehicle) {
        MissionManager* const missionManager = vehicle->missionManager();
        (void) connect(vehicle, &Vehicle::flightModeChanged, this, &WaypointGoTo::_onFlightModeChanged);
        (void) connect(vehicle, &Vehicle::homePositionChanged, this, &WaypointGoTo::_readWaypoints);
        (void) connect(missionManager, &MissionManager::currentIndexChanged, this,
                       &WaypointGoTo::_onCurrentIndexChanged);
        (void) connect(missionManager, &MissionManager::error, this, [this]() { _transferFailed = true; });
        (void) connect(missionManager, &MissionManager::newMissionItemsAvailable, this, &WaypointGoTo::_readWaypoints);
        (void) connect(missionManager, &MissionManager::sendComplete, this, &WaypointGoTo::_readWaypoints);
        (void) connect(missionManager, &MissionManager::removeAllComplete, this, &WaypointGoTo::_readWaypoints);
    }
    _readWaypoints();
    emit currentIndexChanged();
}

void WaypointGoTo::_readWaypoints()
{
    if (_vehicle && _vehicle->missionManager()->inProgress()) {
        return;  // Read again when the transfer ends
    }
    QVariantList waypoints;
    // After a failed transfer the list says nothing about what the drone holds
    if (_vehicle && !_transferFailed) {
        const int numberOffset = _vehicle->firmwarePlugin()->sendHomePositionToVehicle() ? 0 : 1;
        const QList<MissionItem*>& items = _vehicle->missionManager()->missionItems();
        for (const MissionItem* const item : items) {
            const QGeoCoordinate coordinate = item->coordinate();
            if ((item->sequenceNumber() == 0 && numberOffset == 0) || !isWaypointCommand(item->command()) ||
                !coordinate.isValid() ||
                (qFuzzyIsNull(coordinate.latitude()) && qFuzzyIsNull(coordinate.longitude()))) {
                continue;
            }
            waypoints.append(QVariantMap{
                {QStringLiteral("index"), item->sequenceNumber()},
                {QStringLiteral("number"), item->sequenceNumber() + numberOffset},
                {QStringLiteral("coordinate"),
                 QVariant::fromValue(QGeoCoordinate(coordinate.latitude(), coordinate.longitude()))},
                {QStringLiteral("heightM"), heightAboveHomeM(*item, _vehicle->homePosition())},
            });
        }
    }
    _transferFailed = false;

    // Reading the same mission again must not look like a change
    const bool same =
        std::equal(waypoints.cbegin(), waypoints.cend(), _waypoints.cbegin(), _waypoints.cend(), sameWaypoint);
    if (!same) {
        _waypoints = waypoints;
        emit waypointsChanged();
    }
}

QString WaypointGoTo::_vehicleProblem() const
{
    if (!_vehicle) {
        return tr("No drone connected.");
    }
    if (_vehicle->vehicleLinkManager()->communicationLost()) {
        return tr("The link to the drone is lost.");
    }
    if (!_vehicle->armed() || !_vehicle->flying()) {
        return tr("The drone is not flying.");
    }
    return QString();
}

QString WaypointGoTo::blockReason(const QVariantMap& waypoint, bool hold) const
{
    const QString problem = _vehicleProblem();
    if (!problem.isEmpty()) {
        return problem;
    }
    if (busy()) {
        return tr("The last go-to command is still being carried out.");
    }
    if (_vehicle->missionManager()->inProgress()) {
        return tr("The mission is being transferred. Try again in a moment.");
    }
    if (waypoint.isEmpty() || std::none_of(_waypoints.cbegin(), _waypoints.cend(), [&waypoint](const QVariant& known) {
            return sameWaypoint(known, waypoint);
        })) {
        return tr("The mission on the drone has changed.");
    }
    if (hold) {
        if (!_vehicle->supports()->guidedMode()) {
            return tr("This drone cannot fly to a single point.");
        }
        if (!_vehicle->coordinate().isValid() || std::isnan(_vehicle->altitudeAMSL()->rawValue().toDouble())) {
            return tr("The drone's position is not known.");
        }
        const double limitM =
            SettingsManager::instance()->flyViewSettings()->maxGoToLocationDistance()->rawValue().toDouble();
        const QGeoCoordinate target = waypoint.value(QStringLiteral("coordinate")).value<QGeoCoordinate>();
        if (_vehicle->coordinate().distanceTo(target) > limitM) {
            return tr("Too far: the limit for flying to a point is %1 %2.")
                .arg(qRound(FactMetaData::metersToAppSettingsHorizontalDistanceUnits(limitM).toDouble()))
                .arg(FactMetaData::appSettingsHorizontalDistanceUnitsString());
        }
        return QString();
    }
    // With this ArduPilot setting, entering mission mode starts over and ignores the chosen waypoint
    const QString restart = QStringLiteral("MIS_RESTART");
    ParameterManager* const parameters = _vehicle->parameterManager();
    if (_vehicle->apmFirmware() && _vehicle->flightMode() != _vehicle->missionFlightMode() &&
        parameters->parameterExists(ParameterManager::defaultComponentId, restart) &&
        parameters->getParameter(ParameterManager::defaultComponentId, restart)->rawValue().toInt() == 1) {
        return tr("The drone is set to restart missions from the beginning (MIS_RESTART = 1).");
    }
    return QString();
}

bool WaypointGoTo::continueFrom(const QVariantMap& waypoint)
{
    const QString reason = blockReason(waypoint, false);
    if (!reason.isEmpty()) {
        qCDebug(WaypointGoToLog) << "Not continuing from waypoint:" << reason;
        return false;
    }
    _targetIndex = waypoint.value(QStringLiteral("index")).toInt();
    _targetNumber = waypoint.value(QStringLiteral("number")).toInt();
    _targetSeen = false;
    _expectedMode = _vehicle->flightMode();
    ++_requestId;
    _setStep(Step::WaitAccept);

    // Freed by the handler
    auto request = std::make_unique<Request>();
    request->owner = this;
    request->id = _requestId;
    Vehicle::MavCmdAckHandlerInfo_t handler = {};
    handler.resultHandler = &WaypointGoTo::_onCommandResult;
    handler.resultHandlerData = request.release();
    _vehicle->sendMavCommandWithHandler(&handler, _vehicle->defaultComponentId(), MAV_CMD_DO_SET_MISSION_CURRENT,
                                        static_cast<float>(_targetIndex));
    return true;
}

void WaypointGoTo::_onCommandResult(void* data, int compId, const mavlink_command_ack_t& ack,
                                    VehicleTypes::MavCmdResultFailureCode_t failure)
{
    Q_UNUSED(compId);
    const std::unique_ptr<Request> request(static_cast<Request*>(data));
    WaypointGoTo* const self = request->owner;
    if (!self || self->_requestId != request->id || self->_step != Step::WaitAccept || !self->_vehicle) {
        return;
    }
    if (failure == VehicleTypes::MavCmdResultFailureNoResponseToCommand) {
        self->_finish(false, tr("No answer from the drone. Check where it is heading."));
    } else if (failure != VehicleTypes::MavCmdResultCommandResultOnly) {
        self->_finish(false, tr("The command was not sent because an earlier one is still waiting."));
    } else if (ack.result == MAV_RESULT_ACCEPTED) {
        self->_onAccepted();
    } else if (ack.result == MAV_RESULT_UNSUPPORTED) {
        self->_sendLegacySetCurrent();
    } else {
        self->_finish(false, tr("The drone refused waypoint %1. Its flight mode was not changed.")
                                 .arg(self->_targetNumber));
    }
}

void WaypointGoTo::_sendLegacySetCurrent()
{
    const SharedLinkInterfacePtr link = _vehicle->vehicleLinkManager()->primaryLink().lock();
    if (!link) {
        _finish(false, tr("The link to the drone is lost."));
        return;
    }
    if (currentIndex() == _targetIndex) {
        _onAccepted();
        return;
    }
    _setStep(Step::WaitTarget, kLegacyTargetTimeoutMs);
    mavlink_message_t message{};
    (void) mavlink_msg_mission_set_current_pack_chan(
        static_cast<uint8_t>(MAVLinkProtocol::instance()->getSystemId()),
        static_cast<uint8_t>(MAVLinkProtocol::getComponentId()), link->mavlinkChannel(), &message,
        static_cast<uint8_t>(_vehicle->id()), static_cast<uint8_t>(_vehicle->defaultComponentId()),
        static_cast<uint16_t>(_targetIndex));
    (void) _vehicle->sendMessageOnLinkThreadSafe(link.get(), message);
}

void WaypointGoTo::_onAccepted()
{
    const QString problem = _vehicleProblem();
    if (!problem.isEmpty()) {
        _finish(false, problem);
        return;
    }
    _targetSeen = _targetSeen || (currentIndex() == _targetIndex);
    _tries = 1;
    if (_vehicle->flightMode() == _vehicle->missionFlightMode()) {
        _setStep(Step::CheckTarget, TARGET_CHECK_MS);
        return;
    }
    _setStep(Step::WaitMissionMode, MODE_RETRY_MS);
    // Not Vehicle::startMission(), which would arm a PX4 drone that has just landed
    _vehicle->setFlightMode(_vehicle->missionFlightMode());
}

bool WaypointGoTo::flyAndHold(const QVariantMap& waypoint)
{
    const QString reason = blockReason(waypoint, true);
    if (!reason.isEmpty()) {
        qCDebug(WaypointGoToLog) << "Not flying to waypoint:" << reason;
        return false;
    }
    _targetIndex = waypoint.value(QStringLiteral("index")).toInt();
    _targetNumber = waypoint.value(QStringLiteral("number")).toInt();
    const int id = ++_requestId;
    _setStep(Step::WaitHoldMode, kHoldModeTimeoutMs);
    const double radiusM = _vehicle->inFwdFlight() ? SettingsManager::instance()
                                                         ->flyViewSettings()
                                                         ->forwardFlightGoToLocationLoiterRad()
                                                         ->rawValue()
                                                         .toDouble()
                                                   : 0.0;
    // On ArduPilot this can handle events while it waits, so the request may be over when it returns
    const bool sent = _vehicle->guidedModeGotoLocation(
        waypoint.value(QStringLiteral("coordinate")).value<QGeoCoordinate>(), radiusM);
    if (_requestId != id || _step != Step::WaitHoldMode || !_vehicle) {
        return true;
    }
    if (!sent) {
        _finish(false, tr("The drone was not sent to waypoint %1.").arg(_targetNumber));
    } else if (_vehicle->flightMode() == _vehicle->gotoFlightMode()) {
        _onFlightModeChanged(_vehicle->flightMode());
    }
    return true;
}

void WaypointGoTo::_onCurrentIndexChanged(int index)
{
    emit currentIndexChanged();
    if (!busy() || index != _targetIndex) {
        return;
    }
    _targetSeen = true;
    if (_step == Step::WaitTarget) {
        _onAccepted();
    }
}

void WaypointGoTo::_onFlightModeChanged(const QString& flightMode)
{
    switch (_step) {
        case Step::WaitHoldMode:
            if (_vehicle && flightMode == _vehicle->gotoFlightMode()) {
                _finish(true, tr("Go-to sent: waypoint %1 at the present height, then hold.").arg(_targetNumber));
            }
            break;
        case Step::WaitMissionMode:
            if (_vehicle && flightMode == _vehicle->missionFlightMode()) {
                _expectedMode = flightMode;
                _tries = 1;
                _setStep(Step::CheckTarget, TARGET_CHECK_MS);
                break;
            }
            [[fallthrough]];
        case Step::WaitAccept:
        case Step::WaitTarget:
        case Step::CheckTarget:
            // The pilot or a failsafe took over. Do not fight it.
            if (flightMode != _expectedMode) {
                _finish(false, tr("Stopped: the drone switched to %1.").arg(flightMode));
            }
            break;
        case Step::Idle:
            break;
    }
}

void WaypointGoTo::_onTimeout()
{
    if (!_vehicle) {
        _finish(false, tr("No drone connected."));
        return;
    }
    switch (_step) {
        case Step::WaitTarget:
            _finish(false, tr("The drone did not take waypoint %1. Its flight mode was not changed.")
                               .arg(_targetNumber));
            break;
        case Step::WaitMissionMode:
            if (_tries >= MODE_ATTEMPTS || !_vehicleProblem().isEmpty()) {
                _finish(false, tr("The drone did not switch to mission mode. It is still in %1.")
                                   .arg(_vehicle->flightMode()));
                break;
            }
            ++_tries;
            _setStep(Step::WaitMissionMode, MODE_RETRY_MS);
            _vehicle->setFlightMode(_vehicle->missionFlightMode());
            break;
        case Step::CheckTarget:
            // It may already have reached the waypoint and moved on
            if (_targetSeen && currentIndex() >= _targetIndex) {
                _finish(true, tr("Continuing the mission from waypoint %1.").arg(_targetNumber));
            } else if (_tries >= TARGET_CHECKS) {
                _finish(false, tr("The drone does not report heading to waypoint %1. Check where it is going.")
                                   .arg(_targetNumber));
            } else {
                ++_tries;
                _setStep(Step::CheckTarget, TARGET_CHECK_MS);
            }
            break;
        case Step::WaitHoldMode:
            _finish(false, tr("The drone did not start flying to waypoint %1. It is in %2.")
                               .arg(_targetNumber)
                               .arg(_vehicle->flightMode()));
            break;
        case Step::Idle:
        case Step::WaitAccept:
            break;
    }
}

void WaypointGoTo::_setStep(Step step, int timeoutMs)
{
    const bool wasBusy = busy();
    _step = step;
    if (timeoutMs > 0) {
        _timer.start(timeoutMs);
    } else {
        _timer.stop();
    }
    if (wasBusy != busy()) {
        emit busyChanged();
    }
}

void WaypointGoTo::_finish(bool ok, const QString& message)
{
    qCDebug(WaypointGoToLog) << "Finished:" << ok << message;
    _setStep(Step::Idle);
    emit finished(ok, message);
}
