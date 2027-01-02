#include "CameraGeometry.h"

#include <algorithm>
#include <cmath>

#include "CompanyCsvLogger.h"
#include "CompanyPayloadInterface.h"
#include "LensCalibration.h"
#include "Vehicle.h"
#include "VideoManager.h"

namespace {
constexpr double kDegToRad = 3.14159265358979323846 / 180.0;
constexpr double kRadToDeg = 180.0 / 3.14159265358979323846;
constexpr qint64 kPoseWindowMs = 500;
constexpr double kMaxRangeM = 3000.0;
constexpr double kNominalHfovDeg = 67.4;  ///< Same wide-angle default as the telemetry CSV
}  // namespace

CameraGeometry::Fov CameraGeometry::currentFov()
{
    const CompanyPayloadInterface *const payload = CompanyPayloadInterface::instance();
    if (payload && !payload->isSimulation() && payload->cameraConnected() && payload->fov() > 0.1f) {
        return {static_cast<double>(payload->fov()), true};
    }
    if (const VideoManager *const vm = VideoManager::instance(); vm && vm->hfov() > 1.0) {
        return {vm->hfov(), true};
    }
    return {kNominalHfovDeg, false};
}

CameraGeometry::Location CameraGeometry::locate(Vehicle* vehicle, double heightM, double normX, double normY,
                                                double pictureW, double pictureH)
{
    const Fov fov = currentFov();
    const double aspect = (pictureW > 0.0 && pictureH > 0.0) ? (pictureH / pictureW) : (9.0 / 16.0);
    const QPointF offset = LensCalibration::instance()->offsetAt(
        std::clamp(normX, 0.0, 1.0), std::clamp(normY, 0.0, 1.0), aspect, fov.hfovDeg, fov.reported);
    return locateDirection(vehicle, heightM, offset.x(), offset.y());
}

CameraGeometry::Location CameraGeometry::locateDirection(Vehicle* vehicle, double heightM, double rightTan,
                                                         double downTan)
{
    Location res;
    if (!vehicle || !vehicle->coordinate().isValid()) {
        return res;
    }
    const QGeoCoordinate droneCoord = vehicle->coordinate();
    if (std::abs(droneCoord.latitude()) < 1e-6 && std::abs(droneCoord.longitude()) < 1e-6) {
        return res;
    }

    // Without real camera angles any position would be a guess
    const CompanyCsvLogger *const csv = CompanyCsvLogger::instance();
    if (!csv || !csv->hasLiveGimbalAttitude() || !(heightM >= 2.0) || !std::isfinite(rightTan) ||
        !std::isfinite(downTan)) {
        return res;
    }
    const double cameraDownRad = -csv->lastGimbalPitch() * kDegToRad;

    const double rollRad = csv->lastGimbalRoll() * kDegToRad;

    // Level the picture first, then tilt the ray by the camera angle; stays correct when looking almost straight down
    const double right = rightTan * std::cos(rollRad) - downTan * std::sin(rollRad);
    const double below = rightTan * std::sin(rollRad) + downTan * std::cos(rollRad);
    const double forward = std::cos(cameraDownRad) - below * std::sin(cameraDownRad);
    const double down = std::sin(cameraDownRad) + below * std::cos(cameraDownRad);
    const double rayDownRad = std::atan2(down, std::hypot(forward, right));

    // Close to the horizon a tiny angle error moves the point by kilometres
    constexpr double kMinRayDownDeg = 3.0;
    if (!(rayDownRad * kRadToDeg >= kMinRayDownDeg)) {
        return res;
    }
    const double groundDistM = heightM / std::tan(rayDownRad);
    if (groundDistM > kMaxRangeM) {
        return res;
    }
    const double rayAzimuthDeg = std::fmod(csv->lastGimbalYaw() + std::atan2(right, forward) * kRadToDeg + 720.0, 360.0);

    const QGeoCoordinate projected = droneCoord.atDistanceAndAzimuth(groundDistM, rayAzimuthDeg);
    res.valid = projected.isValid();
    res.approximate = !currentFov().reported;
    res.coord = QGeoCoordinate(projected.latitude(), projected.longitude(), 0.0);
    res.groundDistM = groundDistM;
    res.rayAzimuthDeg = rayAzimuthDeg;
    res.rayPitchDownDeg = rayDownRad * kRadToDeg;
    return res;
}

QList<QGeoCoordinate> CameraGeometry::footprint(Vehicle* vehicle, double heightM, double halfWidthTan,
                                                double halfHeightTan)
{
    const auto pointAt = [&](double right, double down) {
        Location location = locateDirection(vehicle, heightM, right, down);
        location.valid = location.valid && location.groundDistM <= MAX_FOOTPRINT_M;
        return location;
    };
    const auto farthestOnEdge = [&](double right) {
        Location farthest = pointAt(right, -halfHeightTan);
        if (farthest.valid) {
            return farthest.coord;
        }
        // The picture's upper part shows the horizon: search along its side edge for the last usable point
        double usable = halfHeightTan;
        double tooFar = -halfHeightTan;
        farthest = pointAt(right, usable);
        for (int i = 0; i < 24; ++i) {
            const double middle = 0.5 * (usable + tooFar);
            const Location location = pointAt(right, middle);
            if (location.valid) {
                usable = middle;
                farthest = location;
            } else {
                tooFar = middle;
            }
        }
        return farthest.coord;
    };

    const Location nearRight = pointAt(halfWidthTan, halfHeightTan);
    const Location nearLeft = pointAt(-halfWidthTan, halfHeightTan);
    if (!nearRight.valid || !nearLeft.valid) {
        return {};
    }
    return {farthestOnEdge(-halfWidthTan), farthestOnEdge(halfWidthTan), nearRight.coord, nearLeft.coord};
}

bool CameraMotionWatch::moving(Vehicle* vehicle, double heightM, qint64 nowMs)
{
    const double hfovDeg = CameraGeometry::currentFov().hfovDeg;
    const CompanyCsvLogger *const csv = CompanyCsvLogger::instance();
    const bool haveGimbal = csv && csv->hasLiveGimbalAttitude();
    if (!vehicle && !haveGimbal) {
        return false;
    }
    const Pose pose{
        nowMs,
        haveGimbal ? csv->lastGimbalPitch() : 0.0,
        haveGimbal ? csv->lastGimbalYaw() : vehicle->heading()->rawValue().toDouble(),
        hfovDeg,
    };
    if (!std::isfinite(pose.pitchDeg) || !std::isfinite(pose.azimuthDeg)) {
        return false;
    }
    _history.push_back(pose);
    while (nowMs - _history.front().ms > kPoseWindowMs) {
        _history.pop_front();
    }

    // Zoomed in, the same turn shifts the picture further
    const double maxTurnDeg = std::clamp(hfovDeg * 0.035, 0.6, 1.5);
    for (const Pose &earlier : _history) {
        if (std::abs(pose.pitchDeg - earlier.pitchDeg) > maxTurnDeg
            || std::abs(std::remainder(pose.azimuthDeg - earlier.azimuthDeg, 360.0)) > maxTurnDeg
            || std::abs(pose.hfovDeg - earlier.hfovDeg) > 0.03 * earlier.hfovDeg) {
            return true;
        }
    }

    if (!vehicle) {
        return false;
    }
    // Flying shifts the picture by speed / visible width; allow about 5% of the picture per second
    const double speedMs = std::hypot(vehicle->groundSpeed()->rawValue().toDouble(), vehicle->climbRate()->rawValue().toDouble());
    const double visibleWidthM = 2.0 * heightM * std::tan(0.5 * hfovDeg * kDegToRad);
    return std::isfinite(speedMs) && speedMs > std::clamp(0.05 * visibleWidthM, 0.7, 5.0);
}
