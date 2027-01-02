#pragma once

#include "UnitTest.h"

class MissionReportTest : public UnitTest
{
    Q_OBJECT

private slots:
    void _findsLastFlight();
    void _separatesFlights();
    void _knowsMissingReadings();
    void _findsPhotos();
    void _findsFiles();
    void _writesPdf();
};
