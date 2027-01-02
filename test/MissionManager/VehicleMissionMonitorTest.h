#pragma once

#include "BaseClasses/VehicleTestManualConnect.h"

/// Verifies that missions uploaded by another program are found while this app stays connected.
class VehicleMissionMonitorTest : public VehicleTestManualConnect
{
    Q_OBJECT

private slots:
    void _findsMissionFromOtherProgram();
    void _ignoresOwnUpload();
    void _reloadFindsReplacementOfSameSize();
    void _failedReadKeepsKnownMission();

private:
    void _connect();
    void _sendMissionCurrent(quint16 total);
    void _writeOwnMission(double latitude);
};
