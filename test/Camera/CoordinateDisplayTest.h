#pragma once

#include "UnitTest.h"

/// Verifies how positions are written, and that typed positions are read exactly or refused.
class CoordinateDisplayTest : public UnitTest
{
    Q_OBJECT

protected slots:
    void init() override;
    void cleanup() override;

private slots:
    void _keepsChoice();
    void _writesPositions_data();
    void _writesPositions();
    void _readsTypedPositions_data();
    void _readsTypedPositions();
    void _refusesBadInput_data();
    void _refusesBadInput();
};
