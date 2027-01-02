#pragma once

#include <QtCore/QPoint>
#include <QtCore/QRect>
#include <QtCore/QRectF>
#include <QtGui/QImage>

#include <deque>
#include <optional>
#include <vector>

/// Finds splashes that cover only a few pixels, such as those seen from high up or far away. So small a patch cannot
/// be recognised by its looks, so it must appear suddenly on empty sea, stay in place, and be alone.
class SmallSplashFinder
{
public:
    struct Thresholds
    {
        int contrast = 38;       ///< Brighter than the sea at the same place by this much
        int minBrightness = 155;
        int maxSaturation = 65;  ///< Foam is white
        int minPixels = 8;
    };

    void setThresholds(const Thresholds& thresholds) { _thresholds = thresholds; }

    /// Forgets the sea learned so far, as after a camera movement
    void reset();

    /// Examines the next picture. Returns a new splash's box in fractions of the picture, once per splash.
    std::optional<QRectF> process(const QImage& picture, qint64 nowMs);

    /// True while so many white patches appear that small splashes cannot be told from breaking waves
    bool seaTooRough() const { return _patches.size() > kMaxOtherPatches; }

private:
    struct Track
    {
        qint64 startMs = 0;
        qint64 lastSeenMs = 0;
        int hits = 0;
        QPoint base;  ///< Bottom centre when first seen; a plume grows upwards but its base stays
        QRect box;
        bool ignored = false;
    };

    /// When something bright was last in a square of the picture, and since when without a break
    struct Occupied
    {
        qint64 sinceMs = 0;
        qint64 lastMs = 0;
    };

    struct Patch
    {
        qint64 ms = 0;
        QPoint base;
    };

    /// Also updates the learned sea and the share of changed pixels
    std::vector<int> _findBrightPixels(const QImage& picture, qint64 nowMs);
    std::vector<QRect> _groupPixels(const std::vector<int>& pixels);
    bool _isOnText(const QRect& box, qint64 nowMs) const;
    bool _hadBrightObject(const QRect& box) const;
    /// Something bright was here or close by moments ago, so it moved here rather than appeared
    bool _wasOccupied(const QRect& box, qint64 nowMs) const;
    void _occupy(const QRect& box, qint64 nowMs);
    /// Squares touching or next to the box
    static QRect _tilesAround(const QRect& box);
    bool _flickers(const QPoint& base) const;

    static constexpr int kWidth = 960;
    static constexpr int kHeight = 540;
    static constexpr int kTile = 12;  ///< Size of the squares for which text and bright objects are remembered
    static constexpr int kTilesX = kWidth / kTile;
    static constexpr int kTilesY = kHeight / kTile;
    static constexpr size_t kMaxOtherPatches = 3;

    Thresholds _thresholds;
    std::vector<int> _sea;         ///< Usual brightness of every pixel, times 256
    std::vector<uint8_t> _bright;  ///< 1 for a bright pixel that is not grouped yet
    std::vector<qint64> _textSeenMs;
    std::vector<Occupied> _occupied;
    double _changedShare = 0.0;  ///< Part of the last picture that differs from the learned sea
    double _usualChangedShare = 0.0;
    int _picturesLearned = 0;
    std::vector<Track> _tracks;
    std::deque<Patch> _patches;     ///< White patches that lasted a moment, during the last seconds
    std::deque<Patch> _flickering;  ///< The same over a longer time, to recognise places that keep lighting up
};
