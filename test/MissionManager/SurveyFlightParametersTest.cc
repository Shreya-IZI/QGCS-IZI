#include "SurveyFlightParametersTest.h"

#include "PlanMasterController.h"
#include "QGCMapPolygon.h"
#include "SurveyComplexItem.h"
#include "SurveyFlightParameters.h"

#include <QtPositioning/QGeoCoordinate>

void SurveyFlightParametersTest::_testPhotogrammetryCalculations()
{
    // 100m altitude, 13.2x8.8mm sensor, 5472px width, 8.8mm focal length
    const double widthM = SurveyFlightParameters::computeFootprintWidth(100.0, 13.2, 8.8);
    const double heightM = SurveyFlightParameters::computeFootprintHeight(100.0, 8.8, 8.8);
    QCOMPARE(qRound(widthM * 100.0), 15000);   // 150.00 m
    QCOMPARE(qRound(heightM * 100.0), 10000); // 100.00 m

    const double spacingM = SurveyFlightParameters::computeLineSpacing(widthM, 70.0);
    const double triggerM = SurveyFlightParameters::computeTriggerDistance(heightM, 80.0);
    QCOMPARE(qRound(spacingM * 100.0), 4500); // 45.00 m
    QCOMPARE(qRound(triggerM * 100.0), 2000); // 20.00 m

    const double gsdNadir = SurveyFlightParameters::computeGsdCmPerPx(100.0, 13.2, 5472, 8.8, 90.0);
    QVERIFY(qAbs(gsdNadir - 2.7412) < 0.01);

    const double gsdOblique = SurveyFlightParameters::computeGsdCmPerPx(100.0, 13.2, 5472, 8.8, 45.0);
    QVERIFY(gsdOblique > gsdNadir);
}

void SurveyFlightParametersTest::_testInvalidPhotogrammetryInputs()
{
    QCOMPARE(SurveyFlightParameters::computeFootprintWidth(0.0, 13.2, 8.8), 0.0);
    QCOMPARE(SurveyFlightParameters::computeFootprintHeight(100.0, 8.8, 0.0), 0.0);
    QCOMPARE(SurveyFlightParameters::computeLineSpacing(-5.0, 70.0), 0.0);
    QCOMPARE(SurveyFlightParameters::computeTriggerDistance(0.0, 80.0), 0.0);
    QCOMPARE(SurveyFlightParameters::computeGsdCmPerPx(100.0, 13.2, 0, 8.8), 0.0);
}

void SurveyFlightParametersTest::_testSurveySynchronizationAndSnapshot()
{
    PlanMasterController masterController;
    masterController.start();

    SurveyComplexItem survey(
        &masterController, false, QString());
    QGCMapPolygon* poly = survey.surveyAreaPolygon();
    QVERIFY(poly != nullptr);
    poly->beginReset();
    poly->clear();
    const QGeoCoordinate origin(23.2599, 77.4126, 0.0);
    poly->appendVertex(origin);
    poly->appendVertex(origin.atDistanceAndAzimuth(200.0, 90.0));
    poly->appendVertex(origin.atDistanceAndAzimuth(200.0, 180.0));
    poly->endReset();

    SurveyFlightParameters params;
    params.setPlanMasterController(&masterController);
    params.setSurveyItem(&survey);

    params.snapshotParameters();
    params.setPatternRotationDeg(45.0);
    params.setDoubleGrid(true);
    QCOMPARE(survey.gridAngle()->rawValue().toDouble(), 45.0);
    QCOMPARE(survey.refly90Degrees()->rawValue().toBool(), true);
    QVERIFY(params.pass2DistanceM() > 0.0);

    params.restoreSnapshot();
    QCOMPARE(params.doubleGrid(), false);

    params.resetToDefaults();
    QCOMPARE(params.frontOverlapPct(), 80.0);
    QCOMPARE(params.sideOverlapPct(), 70.0);
}

void SurveyFlightParametersTest::_testValidationErrors()
{
    SurveyFlightParameters params;
    QVERIFY(!params.isValid());
    QVERIFY(!params.validationErrors().isEmpty());
}

UT_REGISTER_TEST(SurveyFlightParametersTest, TestLabel::Unit, TestLabel::MissionManager)
