#include "ChangeFinder.h"

#include <algorithm>
#include <array>
#include <cmath>

namespace {
constexpr int kLearningPictures = 30;
constexpr size_t kFlickerSpan = 5;  ///< Pictures between the two that are compared to measure flicker
constexpr float kFlickerFactor = 4.0f;
constexpr float kSceneWeight = 0.02f;
constexpr float kFlickerWeight = 0.01f;
constexpr int kMaxChangedShare = 40;  ///< Percent; beyond this the view itself changed
constexpr int kMaxPatches = 25;
constexpr int kJoinDistance = 2;    ///< Parts of one object may be separated by small gaps
constexpr int kSwayDistance = 2;    ///< How far edges may shift while the drone hovers
constexpr int kFollowDistance = 8;  ///< How far an object may move between two pictures
constexpr int kConfirmHits = 5;
constexpr qint64 kConfirmMs = 500;
constexpr qint64 kLostMs = 400;
constexpr qint64 kAcceptMs = 5000;  ///< Something that stays put this long becomes part of the scene
constexpr double kRestingDistance = 3.0;
}  // namespace

void ChangeFinder::setSensitivity(int level)
{
    static constexpr std::array<int, 3> kContrast{34, 22, 14};
    static constexpr std::array<int, 3> kSize{20, 8, 4};
    const size_t index = static_cast<size_t>(std::clamp(level, 0, 2));
    _minContrast = kContrast[index];
    _minCells = kSize[index];
}

void ChangeFinder::reset()
{
    _state = State::Learning;
    _learned = 0;
    _recent.clear();
    _tracks.clear();
}

ChangeFinder::Result ChangeFinder::process(const QImage& picture, qint64 nowMs)
{
    Result result;
    if (picture.isNull()) {
        return result;
    }
    const QImage small = picture.scaled(kWidth, kHeight, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
                             .convertToFormat(QImage::Format_Grayscale8);
    std::vector<uint8_t> cells(kCells);
    for (int y = 0; y < kHeight; ++y) {
        std::copy_n(small.constScanLine(y), kWidth, cells.begin() + (y * kWidth));
    }

    if (_learned < kLearningPictures) {
        _learn(cells);
        if (_learned == kLearningPictures) {
            _state = State::Watching;
        }
        return result;
    }

    // Clouds and automatic exposure brighten or darken the whole picture; only what differs from that counts
    std::array<int, 511> histogram{};
    for (int i = 0; i < kCells; ++i) {
        ++histogram[static_cast<size_t>(cells[i] - std::lround(_scene[i]) + 255)];
    }
    int shift = -255;
    for (int seen = 0; shift < 255; ++shift) {
        seen += histogram[static_cast<size_t>(shift + 255)];
        if (seen > kCells / 2) {
            break;
        }
    }

    std::vector<uint8_t> changed(kCells, 0);
    int changedCount = 0;
    for (int i = 0; i < kCells; ++i) {
        const float value = static_cast<float>(cells[i] - shift);
        const float threshold = std::max(static_cast<float>(_minContrast), kFlickerFactor * _flicker[i]);
        if ((std::abs(value - _scene[i]) > threshold) && !_nearbyInScene(i, value, threshold)) {
            changed[i] = 1;
            ++changedCount;
        }
    }
    if (changedCount > (kCells * kMaxChangedShare / 100)) {
        reset();
        _learn(cells);
        return result;
    }

    const QList<QRect> patches = _patches(changed);
    _state = (patches.size() > kMaxPatches) ? State::TooBusy : State::Watching;
    _learnFlicker(cells, kFlickerWeight);
    for (int i = 0; i < kCells; ++i) {
        if (!changed[i] || (_state == State::TooBusy)) {
            _scene[i] += kSceneWeight * (static_cast<float>(cells[i]) - _scene[i]);
        }
    }
    if (_state == State::TooBusy) {
        _tracks.clear();
        return result;
    }

    _follow(patches, nowMs);
    for (Track& track : _tracks) {
        if (!track.confirmed && (track.hits >= kConfirmHits) && ((nowMs - track.startMs) >= kConfirmMs)) {
            track.confirmed = true;
            ++result.newChanges;
        }
        if (track.confirmed && (track.lastSeenMs == nowMs)) {
            result.boxes.append(QRectF(static_cast<double>(track.box.x()) / kWidth,
                                       static_cast<double>(track.box.y()) / kHeight,
                                       static_cast<double>(track.box.width()) / kWidth,
                                       static_cast<double>(track.box.height()) / kHeight));
        }
    }
    (void) _tracks.removeIf([this, &cells, nowMs](const Track& track) {
        if (!track.confirmed || ((nowMs - track.restingSinceMs) < kAcceptMs)) {
            return false;
        }
        _acceptAsScene(track.box, cells);
        return true;
    });
    return result;
}

bool ChangeFinder::_nearbyInScene(int cell, float value, float tolerance) const
{
    const int x = cell % kWidth;
    const int y = cell / kWidth;
    float darkest = _scene[cell];
    float brightest = _scene[cell];
    for (int ny = std::max(0, y - kSwayDistance); ny <= std::min(kHeight - 1, y + kSwayDistance); ++ny) {
        for (int nx = std::max(0, x - kSwayDistance); nx <= std::min(kWidth - 1, x + kSwayDistance); ++nx) {
            const float neighbour = _scene[(ny * kWidth) + nx];
            darkest = std::min(darkest, neighbour);
            brightest = std::max(brightest, neighbour);
        }
    }
    return (value >= darkest - tolerance) && (value <= brightest + tolerance);
}

void ChangeFinder::_learn(const std::vector<uint8_t>& cells)
{
    if (_learned == 0) {
        _scene.assign(cells.begin(), cells.end());
        _flicker.assign(kCells, 0.0f);
    }
    ++_learned;
    const float weight = 1.0f / static_cast<float>(_learned);
    for (int i = 0; i < kCells; ++i) {
        _scene[i] += weight * (static_cast<float>(cells[i]) - _scene[i]);
    }
    const int comparisons = _learned - static_cast<int>(kFlickerSpan);
    _learnFlicker(cells, 1.0f / static_cast<float>(std::max(1, comparisons)));
}

void ChangeFinder::_learnFlicker(const std::vector<uint8_t>& cells, float weight)
{
    if (_recent.size() == kFlickerSpan) {
        const std::vector<uint8_t>& earlier = _recent.front();
        for (int i = 0; i < kCells; ++i) {
            const float difference = static_cast<float>(std::abs(cells[i] - earlier[i]));
            _flicker[i] += weight * (difference - _flicker[i]);
        }
        _recent.pop_front();
    }
    _recent.push_back(cells);
}

QList<QRect> ChangeFinder::_patches(const std::vector<uint8_t>& changed) const
{
    QList<QRect> patches;
    std::vector<uint8_t> visited(kCells, 0);
    std::vector<int> open;
    for (int start = 0; start < kCells; ++start) {
        if (!changed[start] || visited[start]) {
            continue;
        }
        int count = 0;
        int left = kWidth;
        int right = 0;
        int top = kHeight;
        int bottom = 0;
        visited[start] = 1;
        open.push_back(start);
        while (!open.empty()) {
            const int cell = open.back();
            open.pop_back();
            const int x = cell % kWidth;
            const int y = cell / kWidth;
            ++count;
            left = std::min(left, x);
            right = std::max(right, x);
            top = std::min(top, y);
            bottom = std::max(bottom, y);
            for (int ny = std::max(0, y - kJoinDistance); ny <= std::min(kHeight - 1, y + kJoinDistance); ++ny) {
                for (int nx = std::max(0, x - kJoinDistance); nx <= std::min(kWidth - 1, x + kJoinDistance); ++nx) {
                    const int next = (ny * kWidth) + nx;
                    if (changed[next] && !visited[next]) {
                        visited[next] = 1;
                        open.push_back(next);
                    }
                }
            }
        }
        if (count >= _minCells) {
            patches.append(QRect(QPoint(left, top), QPoint(right, bottom)));
        }
    }
    return patches;
}

void ChangeFinder::_follow(const QList<QRect>& patches, qint64 nowMs)
{
    const auto centreOf = [](const QRect& box) { return QRectF(box).center(); };
    for (const QRect& patch : patches) {
        const QRect reach = patch.adjusted(-kFollowDistance, -kFollowDistance, kFollowDistance, kFollowDistance);
        Track* nearest = nullptr;
        double nearestDistance = 0.0;
        for (Track& track : _tracks) {
            if ((track.lastSeenMs == nowMs) || !reach.intersects(track.box)) {
                continue;
            }
            const QPointF offset = centreOf(patch) - centreOf(track.box);
            const double distance = std::hypot(offset.x(), offset.y());
            if (!nearest || (distance < nearestDistance)) {
                nearest = &track;
                nearestDistance = distance;
            }
        }
        if (!nearest) {
            _tracks.append(Track{.box = patch,
                                 .restingAt = centreOf(patch),
                                 .startMs = nowMs,
                                 .lastSeenMs = nowMs,
                                 .restingSinceMs = nowMs,
                                 .hits = 1});
            continue;
        }
        nearest->box = patch;
        nearest->lastSeenMs = nowMs;
        ++nearest->hits;
        const QPointF moved = centreOf(patch) - nearest->restingAt;
        if (std::hypot(moved.x(), moved.y()) > kRestingDistance) {
            nearest->restingAt = centreOf(patch);
            nearest->restingSinceMs = nowMs;
        }
    }
    (void) _tracks.removeIf([nowMs](const Track& track) { return (nowMs - track.lastSeenMs) > kLostMs; });
}

void ChangeFinder::_acceptAsScene(const QRect& box, const std::vector<uint8_t>& cells)
{
    for (int y = box.top(); y <= box.bottom(); ++y) {
        for (int x = box.left(); x <= box.right(); ++x) {
            const int i = (y * kWidth) + x;
            _scene[i] = static_cast<float>(cells[i]);
        }
    }
}
