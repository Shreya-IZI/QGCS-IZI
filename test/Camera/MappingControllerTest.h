#pragma once

#include <memory>

#include <QtCore/QTemporaryDir>
#include <QtCore/QVariant>

#include "UnitTest.h"

class MappingController;

/// Flies a made-up drone and camera past the mapping logic.
class MappingControllerTest : public UnitTest
{
    Q_OBJECT

protected slots:
    void init() override;
    void cleanup() override;

private slots:
    void _spacingFollowsHeightAndOverlap();
    void _pointsDownThenPhotographsByDistance();
    void _countsWhatACameraMisses();
    void _pausesWhenPhotosAreUseless();
    void _followsSurveyPoints();
    void _timeModeNeedsNoPosition();
    void _refusesToStart();
    void _listsEveryPhoto();
    void _followsTheMission();
    void _staysStoppedForTheFlight();

private:
    std::unique_ptr<QTemporaryDir> _saveDir;
    QVariant _previousSavePath;
};
