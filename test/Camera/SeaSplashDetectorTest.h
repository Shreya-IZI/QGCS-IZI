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
    void _splitViewFindsAndLocatesSplash_data();
    void _splitViewFindsAndLocatesSplash();
    void _splitViewWithoutKnownLayoutGivesNoLocation();

private:
    void _pointGimbal(double pitchDeg, double yawDeg, bool yawFromNose);
    void _compareWithExpected(double right, double down, double pitchDeg, double yawDeg);

    std::unique_ptr<QTemporaryDir> _saveDir;
    QVariant _previousSavePath;
    QString _previousCameraView;
};
