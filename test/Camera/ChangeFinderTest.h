#pragma once

#include "UnitTest.h"

/// Verifies that things which appear, disappear or move are found once, and that a restless scene is not reported.
class ChangeFinderTest : public UnitTest
{
    Q_OBJECT

private slots:
    void _findsChange_data();
    void _findsChange();
    void _sensitivityDecidesFaintChanges();
    void _ignoresRestlessScene_data();
    void _ignoresRestlessScene();
    void _forgetsSceneOnReset();
};
