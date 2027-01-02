#pragma once

#include "UnitTest.h"

/// Verifies that the operator's choice of flight values is kept, and that damaged settings cannot empty the screen.
class ReadingsLayoutTest : public UnitTest
{
    Q_OBJECT

protected slots:
    void init() override;
    void cleanup() override;

private slots:
    void _keepsChoices();
    void _limitsNumberOfTiles();
    void _checksLimits();
    void _survivesDamagedSettings_data();
    void _survivesDamagedSettings();
    void _ignoresLimitsInOtherUnits();
    void _namesEveryValue();
    void _colorLevels();
};
