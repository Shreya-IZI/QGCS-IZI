#pragma once

#include "UnitTest.h"

class SurveyFlightParametersTest : public UnitTest
{
    Q_OBJECT

private slots:
    void _testPhotogrammetryCalculations();
    void _testInvalidPhotogrammetryInputs();
    void _testSurveySynchronizationAndSnapshot();
    void _testValidationErrors();
};
