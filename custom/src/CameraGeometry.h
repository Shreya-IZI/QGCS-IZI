#pragma once

#include <QtCore/QList>
#include <QtCore/QtTypes>
#include <QtPositioning/QGeoCoordinate>

#include <deque>

class Vehicle;

/// Relates the picture on screen to the ground, from the drone's position, the gimbal angles and the field of view.
namespace CameraGeometry
{
struct Fov
{
    double hfovDeg = 0.0;
    bool reported = false;
};

struct Location
{
    bool valid = false;
    bool approximate = false;  ///< Camera field of view was not reported, so a nominal one was used
    QGeoCoordinate coord;
    double groundDistM = 0.0;
    double rayAzimuthDeg = 0.0;
    double rayPitchDownDeg = 0.0;
};

[[nodiscard]] Fov currentFov();

/// Where the line of sight through a picture position meets level ground.
/// @param heightM Height of the camera above that ground
/// @param rightTan, downTan Direction relative to the camera axis, as tangents (LensCalibration::offsetAt)
[[nodiscard]] Location locateDirection(Vehicle* vehicle, double heightM, double rightTan, double downTan);

/// The same for a position in the daylight picture
/// @param normX, normY Position in fractions of the picture, whose size in pixels is pictureW x pictureH
[[nodiscard]] Location locate(Vehicle* vehicle, double heightM, double normX, double normY, double pictureW,
                              double pictureH);

/// The ground in view: far left, far right, near right, near left. Cut off at MAX_FOOTPRINT_M or near the horizon.
/// Empty if no ground is in view or the camera angle is not known.
/// @param halfWidthTan, halfHeightTan Tangents of half the horizontal and half the vertical field of view
[[nodiscard]] QList<QGeoCoordinate> footprint(Vehicle* vehicle, double heightM, double halfWidthTan,
                                              double halfHeightTan);

inline constexpr double MAX_FOOTPRINT_M = 1800.0;
}  // namespace CameraGeometry

/// Tells whether the picture shifts because of the camera, zoom or drone rather than the scene.
class CameraMotionWatch
{
public:
    /// Call for every examined picture. The vehicle may be null if only the gimbal is connected.
    [[nodiscard]] bool moving(Vehicle* vehicle, double heightM, qint64 nowMs);

private:
    struct Pose
    {
        qint64 ms = 0;
        double pitchDeg = 0.0;
        double azimuthDeg = 0.0;
        double hfovDeg = 0.0;
    };

    std::deque<Pose> _history;
};
