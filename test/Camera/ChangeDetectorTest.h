#pragma once

#include <QtCore/QTemporaryDir>
#include <QtCore/QVariant>

#include <memory>

#include "UnitTest.h"

/// Verifies that a change in the live video is marked, announced once and saved as a photo.
class ChangeDetectorTest : public UnitTest
{
    Q_OBJECT

private slots:
    void init() override;
    void cleanup() override;

    void _announcesAndSavesChange();
    void _reportsMissingVideo();

private:
    std::unique_ptr<QTemporaryDir> _saveDir;
    QVariant _previousSavePath;
};
