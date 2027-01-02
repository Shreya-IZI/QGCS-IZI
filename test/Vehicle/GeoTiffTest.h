#pragma once

#include "UnitTest.h"

class GeoTiffTest : public UnitTest
{
    Q_OBJECT

private slots:
    void _findsPlaces_data();
    void _findsPlaces();
    void _cutsIntoMapSquares();
    void _keepsSavedMapAround();
    void _stops();
    void _refusesUnusableFiles();
};
