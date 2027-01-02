#pragma once

#include "UnitTest.h"

/// Checks the measuring crosshair against a made-up camera whose ground positions are known.
class MeasureOverlayTest : public UnitTest
{
    Q_OBJECT

private slots:
    void _measuresBetweenTwoPoints_data();
    void _measuresBetweenTwoPoints();
    void _scaleMarksGroundDistance_data();
    void _scaleMarksGroundDistance();
    void _clearsWhenPictureMoves();
    void _saysWhenItCannotMeasure();
};
