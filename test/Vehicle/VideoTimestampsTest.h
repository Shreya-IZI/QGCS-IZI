#pragma once

#include "UnitTest.h"

class VideoTimestampsTest : public UnitTest
{
    Q_OBJECT

private slots:
    void init() override;
    void cleanup() override;

    void _subtractsDelay();
    void _subtitlesChangeWithEveryFrame();
    void _listsEveryFrame();
    void _printsTimeIntoCopy();
    void _finishesInterruptedCopies();
    void _reportsBrokenVideo();

private:
    /// A plain grey video of 60 pictures with a list of frame times beside it
    void _makeVideo(const QString& file);
};
