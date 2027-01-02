#include "VehicleMissionMonitor.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QVariantMap>

#include <algorithm>
#include <cmath>

#include "LinkInterface.h"
#include "MissionItem.h"
#include "MissionManager.h"
#include "MultiVehicleManager.h"
#include "QGCLoggingCategory.h"
#include "Vehicle.h"
#include "VehicleLinkManager.h"

QGC_LOGGING_CATEGORY(VehicleMissionMonitorLog, "custom.vehiclemissionmonitor")

Q_APPLICATION_STATIC(VehicleMissionMonitor, _vehicleMissionMonitorInstance);

namespace {

constexpr int MAX_WAYPOINTS = 200;
// MISSION_CURRENT needs a moment to reflect an upload made by this app
constexpr qint64 OWN_WRITE_SETTLE_MS = 5000;

QString missionCommandName(MAV_CMD command)
{
    switch (command) {
        case MAV_CMD_NAV_TAKEOFF:
            return QStringLiteral("TAKEOFF");
        case MAV_CMD_NAV_LAND:
            return QStringLiteral("LAND");
        case MAV_CMD_NAV_RETURN_TO_LAUNCH:
            return QStringLiteral("RTL");
        default:
            return QStringLiteral("WAYPOINT");
    }
}

/// Vehicles store positions with less precision than the plan, so a mission read back is never bit-identical
bool sameMission(const QVariantList& a, const QVariantList& b)
{
    return std::equal(a.cbegin(), a.cend(), b.cbegin(), b.cend(), [](const QVariant& left, const QVariant& right) {
        const QVariantMap l = left.toMap();
        const QVariantMap r = right.toMap();
        const auto near = [&l, &r](const QString& key, double tolerance) {
            const double x = l.value(key).toDouble();
            const double y = r.value(key).toDouble();
            return (std::isnan(x) && std::isnan(y)) || (std::abs(x - y) <= tolerance);
        };
        return l.value(QStringLiteral("command")) == r.value(QStringLiteral("command")) &&
               near(QStringLiteral("lat"), 1e-6) && near(QStringLiteral("lng"), 1e-6) &&
               near(QStringLiteral("alt"), 0.1);
    });
}

bool isLogReplay(Vehicle* vehicle)
{
    const SharedLinkInterfacePtr link = vehicle->vehicleLinkManager()->primaryLink().lock();
    return link && link->isLogReplay();
}

}  // namespace

VehicleMissionMonitor* VehicleMissionMonitor::instance()
{
    return _vehicleMissionMonitorInstance();
}

VehicleMissionMonitor::VehicleMissionMonitor(QObject* parent) : QObject(parent)
{
    _changeTimer.setSingleShot(true);
    _changeTimer.setInterval(CHANGE_SETTLE_MS);
    (void) connect(&_changeTimer, &QTimer::timeout, this, &VehicleMissionMonitor::_readChangedMission);
    (void) connect(MultiVehicleManager::instance(), &MultiVehicleManager::activeVehicleChanged, this,
                   &VehicleMissionMonitor::_onActiveVehicleChanged);
    _onActiveVehicleChanged(MultiVehicleManager::instance()->activeVehicle());
}

void VehicleMissionMonitor::_onActiveVehicleChanged(Vehicle* vehicle)
{
    if (_vehicle) {
        (void) disconnect(_vehicle, nullptr, this, nullptr);
        (void) disconnect(_vehicle->missionManager(), nullptr, this, nullptr);
    }
    _changeTimer.stop();
    _ownWriteAge.invalidate();
    _known.clear();
    _hasMissionKey = false;
    _hasKnown = false;
    _transferFailed = false;
    _reloadRequested = false;
    _vehicle = vehicle;
    if (!vehicle) {
        return;
    }

    if (vehicle->isInitialConnectComplete()) {
        _known = _readWaypoints();
        _hasKnown = true;
    }
    MissionManager* missionManager = vehicle->missionManager();
    (void) connect(vehicle, &Vehicle::mavlinkMessageReceived, this, &VehicleMissionMonitor::_onMavlinkMessage);
    (void) connect(vehicle, &Vehicle::textMessageReceived, this, &VehicleMissionMonitor::_onTextMessage);
    (void) connect(missionManager, &MissionManager::newMissionItemsAvailable, this,
                   &VehicleMissionMonitor::_onMissionRead);
    (void) connect(missionManager, &MissionManager::sendComplete, this, &VehicleMissionMonitor::_onMissionWritten);
    (void) connect(missionManager, &MissionManager::removeAllComplete, this, &VehicleMissionMonitor::_onMissionRemoved);
    (void) connect(missionManager, &MissionManager::error, this, [this]() { _transferFailed = true; });
}

void VehicleMissionMonitor::reload()
{
    if (!_vehicle || isLogReplay(_vehicle)) {
        return;
    }
    _reloadRequested = true;
    // Does nothing while another transfer is running; that transfer then answers the request
    _vehicle->missionManager()->loadFromVehicle();
}

void VehicleMissionMonitor::_onMavlinkMessage(const mavlink_message_t& message)
{
    if (message.msgid != MAVLINK_MSG_ID_MISSION_CURRENT || message.compid != MAV_COMP_ID_AUTOPILOT1) {
        return;
    }
    mavlink_mission_current_t current{};
    mavlink_msg_mission_current_decode(&message, &current);
    // PX4 identifies each mission; ArduPilot only reports its size
    const quint32 key = (current.mission_id != 0) ? current.mission_id : current.total;
    if (key == 0) {
        return;
    }
    const bool changed = _hasMissionKey && (key != _missionKey);
    _missionKey = key;
    _hasMissionKey = true;
    if (changed && !_wroteRecently()) {
        _changeTimer.start();
    }
}

void VehicleMissionMonitor::_onTextMessage(int sysid, int componentid, int severity, const QString& text,
                                           const QString& description)
{
    Q_UNUSED(sysid);
    Q_UNUSED(componentid);
    Q_UNUSED(severity);
    Q_UNUSED(description);
    // Sent by ArduPilot after every upload, on the link that carried it
    if (text.contains(QStringLiteral("Flight plan received"), Qt::CaseInsensitive) && !_wroteRecently()) {
        _changeTimer.start();
    }
}

void VehicleMissionMonitor::_readChangedMission()
{
    if (!_vehicle || isLogReplay(_vehicle)) {
        return;
    }
    if (!_vehicle->isInitialConnectComplete() || _vehicle->missionManager()->inProgress()) {
        _changeTimer.start();
        return;
    }
    qCDebug(VehicleMissionMonitorLog) << "Mission on the vehicle changed; reading it";
    _vehicle->missionManager()->loadFromVehicle();
}

void VehicleMissionMonitor::_onMissionRead()
{
    if (_transferFailed) {
        // The list is empty after a failed read, which says nothing about the vehicle
        _transferFailed = false;
        _reloadRequested = false;
        return;
    }
    const QVariantList current = _readWaypoints();
    const bool external = _hasKnown && !current.isEmpty() && !sameMission(current, _known);
    _known = current;
    _hasKnown = true;
    if (external) {
        qCDebug(VehicleMissionMonitorLog) << "Found a mission from another program, waypoints:" << current.size();
        emit externalMissionFound(current);
    }
    _finishReload();
}

void VehicleMissionMonitor::_onMissionWritten(bool error)
{
    _transferFailed = false;
    _ownWriteAge.start();
    if (!error) {
        _known = _readWaypoints();
        _hasKnown = true;
    }
    _finishReload();
}

void VehicleMissionMonitor::_onMissionRemoved(bool error)
{
    _transferFailed = false;
    _ownWriteAge.start();
    if (!error) {
        _known.clear();
        _hasKnown = true;
    }
    _finishReload();
}

void VehicleMissionMonitor::_finishReload()
{
    if (_reloadRequested) {
        _reloadRequested = false;
        emit reloaded(_known);
    }
}

bool VehicleMissionMonitor::_wroteRecently() const
{
    return (_vehicle && _vehicle->missionManager()->inProgress()) ||
           (_ownWriteAge.isValid() && (_ownWriteAge.elapsed() < OWN_WRITE_SETTLE_MS));
}

QVariantList VehicleMissionMonitor::_readWaypoints() const
{
    QVariantList waypoints;
    if (!_vehicle) {
        return waypoints;
    }
    const QList<MissionItem*>& items = _vehicle->missionManager()->missionItems();
    for (const MissionItem* item : items) {
        // ArduPilot keeps the home position as item 0
        if (!item || (item->sequenceNumber() == 0 && _vehicle->apmFirmware())) {
            continue;
        }
        const QGeoCoordinate coordinate = item->coordinate();
        if (!coordinate.isValid() || (qFuzzyIsNull(coordinate.latitude()) && qFuzzyIsNull(coordinate.longitude()))) {
            continue;
        }
        waypoints.append(QVariantMap{
            {QStringLiteral("lat"), coordinate.latitude()},
            {QStringLiteral("lng"), coordinate.longitude()},
            {QStringLiteral("alt"), item->param7()},
            {QStringLiteral("command"), missionCommandName(item->command())},
        });
        if (waypoints.size() >= MAX_WAYPOINTS) {
            break;
        }
    }
    return waypoints;
}
