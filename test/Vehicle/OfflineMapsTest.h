#pragma once

#include "UnitTest.h"

class OfflineMapsTest : public UnitTest
{
    Q_OBJECT

private slots:
    void _knowsLocalAddresses_data();
    void _knowsLocalAddresses();
    void _blocksInternetOnly();
    void _importsMbTiles();
    void _enlargesSavedPictures();
    void _refusesUnusableMbTiles();
    void _keepsPacksThroughExportAndPruning();
    void _estimatesAndRefusesDownload();
};
