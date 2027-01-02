#pragma once

#include <QtCore/QList>
#include <QtCore/QRect>
#include <QtCore/QRectF>
#include <QtGui/QImage>

#include <cstdint>
#include <deque>
#include <vector>

/// Finds things that appear, disappear or move in a steady view. It learns what the scene looks like and how much
/// each part of it normally flickers, so waves and leaves count less than something new on calm ground.
class ChangeFinder
{
public:
    enum class State
    {
        Learning,
        Watching,
        TooBusy  ///< So much changes at once that nothing can be singled out
    };

    struct Result
    {
        QList<QRectF> boxes;  ///< Every confirmed change visible now, in fractions of the picture
        int newChanges = 0;   ///< How many of them were confirmed in this picture
    };

    /// @param level 0 = low, 1 = medium, 2 = high
    void setSensitivity(int level);

    /// Forgets the scene, as after a camera movement
    void reset();

    /// Examines the next picture; meant to be called about ten times per second
    [[nodiscard]] Result process(const QImage& picture, qint64 nowMs);

    [[nodiscard]] State state() const { return _state; }

private:
    struct Track
    {
        QRect box;
        QPointF restingAt;
        qint64 startMs = 0;
        qint64 lastSeenMs = 0;
        qint64 restingSinceMs = 0;
        int hits = 0;
        bool confirmed = false;
    };

    void _learn(const std::vector<uint8_t>& cells);
    void _learnFlicker(const std::vector<uint8_t>& cells, float weight);
    /// A hovering drone sways a little, which shifts edges a little without anything having changed
    [[nodiscard]] bool _nearbyInScene(int cell, float value, float tolerance) const;
    [[nodiscard]] QList<QRect> _patches(const std::vector<uint8_t>& changed) const;
    void _follow(const QList<QRect>& patches, qint64 nowMs);
    void _acceptAsScene(const QRect& box, const std::vector<uint8_t>& cells);

    static constexpr int kWidth = 320;
    static constexpr int kHeight = 180;
    static constexpr int kCells = kWidth * kHeight;

    int _minContrast = 22;
    int _minCells = 8;
    State _state = State::Learning;
    int _learned = 0;
    std::vector<float> _scene;
    std::vector<float> _flicker;
    std::deque<std::vector<uint8_t>> _recent;
    QList<Track> _tracks;
};
