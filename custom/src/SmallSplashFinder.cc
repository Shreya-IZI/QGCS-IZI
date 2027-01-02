#include "SmallSplashFinder.h"

#include <algorithm>
#include <cmath>

namespace {
constexpr int kLearningPictures = 8;
constexpr int kLearningShare = 24;         ///< The sea brightness follows by 1/24 per picture, or about 2.5 s
constexpr int kLearningShareBright = 160;  ///< Slower under a bright patch, which would otherwise blend in

constexpr qint64 kConfirmMs = 450;
constexpr int kConfirmHits = 5;
constexpr qint64 kMaxGapMs = 250;
constexpr int kMaxDriftPx = 5;
constexpr int kMatchPx = 12;

constexpr int kMaxPixels = 600;  ///< Larger patches are left to the search for large splashes
constexpr int kMaxSidePx = 60;

// When the camera moves or the exposure changes, far more of the picture changes than waves alone cause
constexpr int kChanged = 12 * 256;
constexpr double kMinShiftShare = 0.04;
constexpr double kShiftRatio = 2.5;
constexpr double kUsualShareRate = 0.01;

constexpr int kPatchHits = 3;
constexpr qint64 kPatchMemoryMs = 10000;
constexpr qint64 kFlickerMemoryMs = 30000;
constexpr int kMaxAppearances = 2;

constexpr int kTextSaturation = 120;
constexpr qint64 kTextMemoryMs = 5000;
constexpr qint64 kOccupiedMemoryMs = 5000;
constexpr qint64 kNewPatchMs = 400;  ///< A growing splash may show a moment before it counts as a patch

int distance(const QPoint& a, const QPoint& b)
{
    return std::max(std::abs(a.x() - b.x()), std::abs(a.y() - b.y()));
}
}  // namespace

void SmallSplashFinder::reset()
{
    _picturesLearned = 0;
    _tracks.clear();
}

std::optional<QRectF> SmallSplashFinder::process(const QImage& picture, qint64 nowMs)
{
    const auto forget = [nowMs](std::deque<Patch>& patches, qint64 memoryMs) {
        while (!patches.empty() && nowMs - patches.front().ms > memoryMs) {
            patches.pop_front();
        }
    };
    forget(_patches, kPatchMemoryMs);
    forget(_flickering, kFlickerMemoryMs);

    const std::vector<int> pixels = _findBrightPixels(picture, nowMs);
    std::erase_if(_tracks, [nowMs](const Track& track) { return nowMs - track.lastSeenMs > kMaxGapMs; });
    const bool shifted = _changedShare > std::max(kMinShiftShare, kShiftRatio * _usualChangedShare);
    _usualChangedShare += kUsualShareRate * (_changedShare - _usualChangedShare);
    if (shifted) {
        reset();
        return std::nullopt;
    }

    const std::vector<QRect> boxes = _groupPixels(pixels);
    for (const QRect& box : boxes) {
        const QPoint base(box.center().x(), box.bottom());
        auto track = std::find_if(_tracks.begin(), _tracks.end(), [&](const Track& candidate) {
            return candidate.lastSeenMs != nowMs && distance(candidate.base, base) <= kMatchPx;
        });
        if (track == _tracks.end()) {
            const bool ignored =
                _isOnText(box, nowMs) || _hadBrightObject(box) || _wasOccupied(box, nowMs) || _flickers(base);
            _tracks.push_back({nowMs, nowMs, 1, base, box, ignored});
            continue;
        }
        track->lastSeenMs = nowMs;
        track->box = box;
        ++track->hits;
        track->ignored = track->ignored || distance(track->base, base) > kMaxDriftPx;
        if (track->hits == kPatchHits) {
            _flickering.push_back({nowMs, track->base});
            if (!track->ignored) {
                _patches.push_back({nowMs, track->base});
            }
        }
    }

    for (const QRect& box : boxes) {
        _occupy(box, nowMs);
    }

    for (Track& track : _tracks) {
        if (!track.ignored && !seaTooRough() && track.hits >= kConfirmHits && track.lastSeenMs == nowMs &&
            nowMs - track.startMs >= kConfirmMs) {
            track.ignored = true;
            return QRectF(static_cast<double>(track.box.x()) / kWidth, static_cast<double>(track.box.y()) / kHeight,
                          static_cast<double>(track.box.width()) / kWidth,
                          static_cast<double>(track.box.height()) / kHeight);
        }
    }
    return std::nullopt;
}

std::vector<int> SmallSplashFinder::_findBrightPixels(const QImage& picture, qint64 nowMs)
{
    const QImage image = picture.scaled(kWidth, kHeight, Qt::IgnoreAspectRatio, Qt::FastTransformation)
                             .convertToFormat(QImage::Format_RGB32);
    if (_picturesLearned == 0) {
        _sea.assign(kWidth * kHeight, 0);
        _bright.assign(kWidth * kHeight, 0);
        _textSeenMs.assign(kTilesX * kTilesY, -kTextMemoryMs);
        _occupied.assign(kTilesX * kTilesY, {-kOccupiedMemoryMs, -kOccupiedMemoryMs});
    }
    const bool first = _picturesLearned == 0;
    const bool learned = _picturesLearned >= kLearningPictures;
    _picturesLearned = std::min(_picturesLearned + 1, kLearningPictures);

    // Plain pointers keep this fast enough for the interface thread, even in debug builds
    std::vector<int> pixels;
    const int contrast = _thresholds.contrast * 256;
    const int minBrightness = _thresholds.minBrightness * 256;
    const int maxSaturation = _thresholds.maxSaturation;
    int changed = 0;
    int* sea = _sea.data();
    for (int y = 0; y < kHeight; ++y) {
        const QRgb* const row = reinterpret_cast<const QRgb*>(image.constScanLine(y));
        qint64* const textRow = _textSeenMs.data() + (y / kTile) * kTilesX;
        for (int x = 0; x < kWidth; ++x, ++sea) {
            const QRgb color = row[x];
            const int r = (color >> 16) & 0xff;
            const int g = (color >> 8) & 0xff;
            const int b = color & 0xff;
            const int brightness = 77 * r + 150 * g + 29 * b;
            if (first) {
                *sea = brightness;
                continue;
            }
            const int high = r > g ? (r > b ? r : b) : (g > b ? g : b);
            const int low = r < g ? (r < b ? r : b) : (g < b ? g : b);
            if (high - low > kTextSaturation) {
                textRow[x / kTile] = nowMs;
            }
            const int difference = brightness - *sea;
            changed += (difference > kChanged || difference < -kChanged) ? 1 : 0;
            const bool bright =
                learned && difference >= contrast && brightness >= minBrightness && high - low <= maxSaturation;
            if (bright) {
                pixels.push_back(y * kWidth + x);
            }
            *sea += difference / (bright ? kLearningShareBright : kLearningShare);
        }
    }
    _changedShare = static_cast<double>(changed) / (kWidth * kHeight);
    return pixels;
}

std::vector<QRect> SmallSplashFinder::_groupPixels(const std::vector<int>& pixels)
{
    for (const int pixel : pixels) {
        _bright[pixel] = 1;
    }
    std::vector<QRect> boxes;
    std::vector<int> pending;
    for (const int start : pixels) {
        if (!_bright[start]) {
            continue;
        }
        _bright[start] = 0;
        pending.assign(1, start);
        int count = 0;
        QRect box(start % kWidth, start / kWidth, 1, 1);
        while (!pending.empty()) {
            const QPoint at(pending.back() % kWidth, pending.back() / kWidth);
            pending.pop_back();
            ++count;
            box |= QRect(at, QSize(1, 1));
            for (int y = std::max(0, at.y() - 1); y <= std::min(kHeight - 1, at.y() + 1); ++y) {
                for (int x = std::max(0, at.x() - 1); x <= std::min(kWidth - 1, at.x() + 1); ++x) {
                    const int neighbour = y * kWidth + x;
                    if (_bright[neighbour]) {
                        _bright[neighbour] = 0;
                        pending.push_back(neighbour);
                    }
                }
            }
        }
        if (count >= _thresholds.minPixels && count <= kMaxPixels && box.width() <= kMaxSidePx &&
            box.height() <= kMaxSidePx) {
            boxes.push_back(box);
        }
    }
    return boxes;
}

QRect SmallSplashFinder::_tilesAround(const QRect& box)
{
    return QRect(QPoint(box.left() / kTile - 1, box.top() / kTile - 1),
                 QPoint(box.right() / kTile + 1, box.bottom() / kTile + 1)) &
           QRect(0, 0, kTilesX, kTilesY);
}

bool SmallSplashFinder::_wasOccupied(const QRect& box, qint64 nowMs) const
{
    const QRect tiles = _tilesAround(box);
    for (int y = tiles.top(); y <= tiles.bottom(); ++y) {
        for (int x = tiles.left(); x <= tiles.right(); ++x) {
            const Occupied& tile = _occupied[y * kTilesX + x];
            if (nowMs - tile.lastMs < kOccupiedMemoryMs && nowMs - tile.sinceMs > kNewPatchMs) {
                return true;
            }
        }
    }
    return false;
}

void SmallSplashFinder::_occupy(const QRect& box, qint64 nowMs)
{
    for (int y = box.top() / kTile; y <= box.bottom() / kTile; ++y) {
        for (int x = box.left() / kTile; x <= box.right() / kTile; ++x) {
            Occupied& tile = _occupied[y * kTilesX + x];
            if (nowMs - tile.lastMs > kOccupiedMemoryMs) {
                tile.sinceMs = nowMs;
            }
            tile.lastMs = nowMs;
        }
    }
}

bool SmallSplashFinder::_isOnText(const QRect& box, qint64 nowMs) const
{
    const QRect tiles = _tilesAround(box);
    for (int y = tiles.top(); y <= tiles.bottom(); ++y) {
        for (int x = tiles.left(); x <= tiles.right(); ++x) {
            if (nowMs - _textSeenMs[y * kTilesX + x] < kTextMemoryMs) {
                return true;
            }
        }
    }
    return false;
}

bool SmallSplashFinder::_hadBrightObject(const QRect& box) const
{
    // A boat or buoy that moved a little leaves its earlier image in the learned sea
    constexpr int kMargin = 16;
    constexpr int kObjectContrast = 25 * 256;
    const QRect area = box.adjusted(-kMargin, -kMargin, kMargin, kMargin) & QRect(0, 0, kWidth, kHeight);
    qint64 sum = 0;
    int brightest = 0;
    for (int y = area.top(); y <= area.bottom(); ++y) {
        for (int x = area.left(); x <= area.right(); ++x) {
            const int value = _sea[y * kWidth + x];
            sum += value;
            brightest = std::max(brightest, value);
        }
    }
    return brightest - sum / (area.width() * area.height()) > kObjectContrast;
}

bool SmallSplashFinder::_flickers(const QPoint& base) const
{
    return std::count_if(_flickering.begin(), _flickering.end(), [&base](const Patch& patch) {
               return distance(patch.base, base) <= kMatchPx;
           }) >= kMaxAppearances;
}
