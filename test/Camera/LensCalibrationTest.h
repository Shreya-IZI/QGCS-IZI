#pragma once

#include "UnitTest.h"

/// Verifies the correction of lens distortion for picture positions.
class LensCalibrationTest : public UnitTest
{
    Q_OBJECT

protected slots:
    void cleanup() override;

private slots:
    void _withoutCalibrationUsesPinhole();
    void _undoesDistortion();
    void _onlyUsedAtCalibratedZoom();
    void _rejectsUnusableFiles();

public:
    static constexpr double kWidth = 1920.0;
    static constexpr double kHeight = 1080.0;

    /// Writes a calibration with strong barrel distortion and imports it. Returns the import's error.
    static QString importTestLens(double k1 = -0.28);
    /// Picture position (0..1) at which the test lens shows a direction given as tangents
    static QPointF pictureOf(double right, double down);
    /// Direction at the centre of the test lens's picture
    static QPointF centreDirection();
};
