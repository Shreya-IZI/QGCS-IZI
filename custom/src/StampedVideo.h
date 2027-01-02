#pragma once

#include <atomic>

#include <QtCore/QList>
#include <QtCore/QString>
#include <QtCore/Qt>

/// Makes a copy of a recorded video with a text of its own printed into every frame.
class StampedVideo
{
public:
    struct Frame
    {
        qint64 positionUs = 0; ///< from the start of the video
        QString text;
    };

    /// Reads "<video>_frames.csv" as written by VideoTimestamps
    [[nodiscard]] static QList<Frame> readFrames(const QString& csvFile);

    /// Takes a while and runs in the background of other threads. The frames must be in the order of their positions.
    /// Returns an empty string or what went wrong. The copy only exists if everything worked.
    [[nodiscard]] static QString write(const QString& video, const QString& copy, const QList<Frame>& frames,
                                       Qt::Corner corner, const std::atomic<bool>& cancel);
};
