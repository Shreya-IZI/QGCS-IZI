#pragma once

#include <QtCore/QJsonObject>

#include "BaseClasses/VehicleTestManualConnect.h"

class CompanyDataOutput;

/// Checks what the UDP telemetry stream says about live, old and missing data.
class CompanyDataOutputTest : public VehicleTestManualConnect
{
    Q_OBJECT

private slots:
    void _pressureAltitude();
    void _nothingKnownWithoutDrone();
    void _usesOnlyAutopilotSensors();
    void _marksOldData();
    void _hidesPositionWithoutFix();

private:
    void _connect();
    /// One group of a packet built now
    QJsonObject _group(CompanyDataOutput& output, const char* name);
    void _sendImu(uint8_t component, int16_t mag);
    void _sendPressure();
    void _sendGps(uint8_t fix);
};
