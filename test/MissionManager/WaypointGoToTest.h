#pragma once

#include "BaseClasses/VehicleTestManualConnect.h"

class WaypointGoTo;

/// Sends a simulated drone to waypoints of its mission, and checks that it is left alone when it should be.
class WaypointGoToTest : public VehicleTestManualConnect
{
    Q_OBJECT

private slots:
    void _listsWaypoints_data();
    void _listsWaypoints();
    void _continuesMission_data();
    void _continuesMission();
    void _continuesWithoutModeChange();
    void _oldFirmwareWithoutAnswer();
    void _refusalKeepsFlightMode();
    void _pilotTakesOver();
    void _reportsWrongTarget();
    void _holdsAtWaypoint();
    void _holdRespectsDistanceLimit();
    void _blockedOnGround();
    void _blockedAfterMissionChange();
    void _blockedWhenMissionRestarts();

private:
    void _connect(MAV_AUTOPILOT autopilot);
    void _fly(const QString& flightMode);
    /// Waypoints 1 to 3 north of the drone, then return to launch
    void _writeMission(double firstDistanceM = 50.0);
};
