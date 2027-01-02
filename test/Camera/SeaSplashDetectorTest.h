#pragma once

#include <QtCore/QTemporaryDir>

#include "BaseClasses/VehicleTestManualConnect.h"

/// Verifies the position calculated for a splash anywhere in the picture.
class SeaSplashDetectorTest : public VehicleTestManualConnect
{
    Q_OBJECT

protected slots:
    void init() override;
    void cleanup() override;

private slots:
    void _locatesSplash_data();
    void _locatesSplash();
    void _correctsLensDistortion();
    void _noLocationNearHorizon();
    void _locatesAnyPointWithTiltedCamera_data();
    void _locatesAnyPointWithTiltedCamera();
    void _splitViewFindsAndLocatesSplash_data();
    void _splitViewFindsAndLocatesSplash();
    void _splitViewWithoutKnownLayoutGivesNoLocation();

private:
    void _pointGimbal(double pitchDeg, double yawDeg, bool yawFromNose, double rollDeg = 0.0);
    void _compareWithExpected(double right, double down, double pitchDeg, double yawDeg);
    void _compareWithExpected(const QVariantMap& location, double heightM, double right, double down, double pitchDeg,
                              double yawDeg, double rollDeg);

    std::unique_ptr<QTemporaryDir> _saveDir;
    QVariant _previousSavePath;
    QString _previousCameraView;
};
