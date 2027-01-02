#pragma once

#include "UnitTest.h"

/// Verifies that splashes of a few pixels are found, and that other bright things are not taken for one.
class SmallSplashFinderTest : public UnitTest
{
    Q_OBJECT

private slots:
    void _findsSmallSplashOnce();
    void _ignoresOtherThings_data();
    void _ignoresOtherThings();
    void _ignoresCameraMovement();
    void _reportsRoughSea();
};
