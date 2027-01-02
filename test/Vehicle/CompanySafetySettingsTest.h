#pragma once

#include "UnitTest.h"

/// Checks the safety settings that every start of the app has to agree on.
class CompanySafetySettingsTest : public UnitTest
{
    Q_OBJECT

private slots:
    void init() override;
    void cleanup() override;

    void _keepsHighWindSettings();
    void _limitsHighWindLimit();
    void _usesMetricUnits();
};
