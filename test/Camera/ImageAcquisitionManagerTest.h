#pragma once

#include <QtCore/QTemporaryDir>

#include "BaseClasses/VehicleTestManualConnect.h"

/// Verifies that photos taken automatically are also saved on this computer.
class ImageAcquisitionManagerTest : public VehicleTestManualConnect
{
    Q_OBJECT

protected slots:
    void init() override;
    void cleanup() override;

private slots:
    void _autoTriggerSavesLiveFrame();
    void _dronePhotoSavesLiveFrame();
    void _noVideoSavesNothing();
    void _tellsDroneOncePerPhoto();

private:
    void _connect();
    void _sendCameraFeedback();

    std::unique_ptr<QTemporaryDir> _saveDir;
    QVariant _previousSavePath;
};
