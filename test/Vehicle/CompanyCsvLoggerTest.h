#pragma once

#include <QtCore/QStringList>

#include "BaseClasses/VehicleTestManualConnect.h"

/// Checks that the flight log tells live values from ones kept while the drone is silent.
class CompanyCsvLoggerTest : public VehicleTestManualConnect
{
    Q_OBJECT

private slots:
    void _ageGrowsWhileDroneIsSilent();
    void _writesOnlyRecentGimbalAndLaserValues();
    void _writesPayloadGimbal();
    void _noSeaLevelHeightWithoutFix();
    void _droneClockIsSteadyAndHeld();
    void _droneClockFollowsARealChange();

private:
    /// All rows of the current log, the column names first
    QList<QStringList> _rows() const;
    [[nodiscard]] static QString _cell(const QList<QStringList>& rows, const QStringList& row, const char* column);
    /// Value in the newest row
    [[nodiscard]] QString _newest(const char* column) const;
    void _connect();
    void _sendGimbal(float pitchDeg, float yawDeg);
    void _sendDistance(uint8_t component, uint8_t orientation, uint16_t centimetres);
};
