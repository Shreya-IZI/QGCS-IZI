#pragma once

#include "BaseClasses/VehicleTestManualConnect.h"

/// Checks the list of network addresses: what is refused, what follows what, and what is saved.
class AddressBookTest : public VehicleTestManualConnect
{
    Q_OBJECT

protected slots:
    void init() override;

private slots:
    void _refusesMistakes_data();
    void _refusesMistakes();
    void _cameraMovesEverything();
    void _correctsStrayFeeds();
    void _changesDroneLink();
    void _savesAndResetsEveryAddress();
    void _fixedWhileArmed();
    void _exportsWithoutPasswords();
    void _refusesBadFiles();
    void _testsDevices();
};
