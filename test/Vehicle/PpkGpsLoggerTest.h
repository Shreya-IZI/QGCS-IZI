#pragma once

#include "BaseClasses/VehicleTestManualConnect.h"

class Fact;

/// Checks which drone parameters the onboard raw GNSS logging button changes.
class PpkGpsLoggerTest : public VehicleTestManualConnect
{
    Q_OBJECT

private slots:
    void _enablesOnlyRawGnssData();
    void _keepsRawLoggingModeInUse();

private:
    void _connect();
    /// The parameter, holding a value as if the drone had reported it. Null if it has none.
    Fact* _reported(const char* name, int value);
};
