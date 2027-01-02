#pragma once

#include <QtCore/QTemporaryDir>

#include "BaseClasses/VehicleTest.h"

/// Verifies that the logs of a finished flight are collected without the pilot doing anything.
class CompanyFlightLogManagerTest : public VehicleTest
{
    Q_OBJECT

protected slots:
    void init() override;
    void cleanup() override;

private slots:
    void _downloadsLogAfterLanding();
    void _downloadsNothingUnlessAsked();
    void _startsNewCsvFile();

private:
    [[nodiscard]] QFileInfoList _savedLogs() const;

    std::unique_ptr<QTemporaryDir> _saveDir;
    QVariant _previousSavePath;
    int _previousDelayMs = 0;
};
