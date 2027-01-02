#pragma once

#include <memory>

#include "BaseClasses/VehicleTestManualConnect.h"

class CrewStation;

/// Verifies that a separate payload pilot can run the camera but never the drone, and that only one station has the
/// camera at a time.
class CrewStationTest : public VehicleTestManualConnect
{
    Q_OBJECT

protected slots:
    void cleanup() override;

private slots:
    void _sortsMessages();
    void _handsCameraOver();
    void _pilotTakesCameraBack();
    void _pilotDeclines();
    void _neverBothWhenConnectionBreaks();
    void _onlyOnePayloadStation();
    void _ignoresForeignData();
    void _sharesPins();
    void _payloadStationCannotFly();
    void _pilotKeepsFlyingWithoutCamera();
    void _roleFixedWhileArmed();

private:
    /// Two stations in this process, connected through the network interface
    void _connectStations();
    void _giveCameraToPayload();
    /// Applies a role to the station that checks this process's messages
    void _useRole(int role);

    std::unique_ptr<CrewStation> _pilot;
    std::unique_ptr<CrewStation> _payload;
};
