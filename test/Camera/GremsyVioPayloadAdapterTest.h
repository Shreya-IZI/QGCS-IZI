#pragma once

#include "UnitTest.h"

/// Verifies that the zoom and field of view of the VIO's daylight and thermal cameras are kept apart, and that
/// the gimbal's health messages are decoded.
class GremsyVioPayloadAdapterTest : public UnitTest
{
    Q_OBJECT

private slots:
    void _keepsSensorViewsApart();
    void _zoomFollowsShownSensor_data();
    void _zoomFollowsShownSensor();
    void _ignoresInvalidFov();
    void _reportsNothingBeforeGimbalSpeaks();
    void _readsGimbalFlags();
    void _readsGremsyStatus();
    void _ignoresAutopilotStatus();
    void _readsTracking();
    void _followsOperatorTarget();
    void _holdsCompassDirection();
    void _holdDoesNotSwingRoundBehindDrone();
    void _holdEndsWithoutHeadingOrAngle();
    void _zoomsToFieldOfView_data();
    void _zoomsToFieldOfView();
    void _manualZoomEndsZoomToFieldOfView();
    void _thermalZoomsAlongInPictureInPicture();
    void _laserStaysAsItIsUntilAsked();
    void _switchesLaser();
    void _quickLaserOffIsNotMistakenForOn();
    void _unansweredLaserOffIsNotShownAsOff();
    void _laserGoesOffWithTheApp();
    void _laserGoesOffByItself();
    void _laserStaysOnWhenAskedAgain();
};
