#include "TargetLocator.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QtMath>

#include <cmath>

#include "CameraGeometry.h"
#include "CompanyCsvLogger.h"
#include "MultiVehicleManager.h"
#include "Vehicle.h"

Q_APPLICATION_STATIC(TargetLocator, _targetLocatorInstance);

namespace {
double heightAboveGroundM(Vehicle* vehicle, double laserM)
{
    // Close to the horizon the laser says little about the height
    constexpr double kMinLaserDownDeg = 5.0;
    const double cameraDownDeg = -CompanyCsvLogger::instance()->lastGimbalPitch();
    if (laserM > 0.0 && cameraDownDeg >= kMinLaserDownDeg) {
        return laserM * std::sin(qDegreesToRadians(cameraDownDeg));
    }
    return vehicle->altitudeRelative()->rawValue().toDouble();
}
}  // namespace

TargetLocator* TargetLocator::instance()
{
    return _targetLocatorInstance();
}

TargetLocator::TargetLocator(QObject* parent) : QObject(parent) {}

QVariantMap TargetLocator::locate(double rightTan, double downTan, double laserM) const
{
    Vehicle* const vehicle = MultiVehicleManager::instance()->activeVehicle();
    if (!vehicle) {
        return {};
    }
    const double heightM = heightAboveGroundM(vehicle, laserM);
    const CameraGeometry::Location location =
        CameraGeometry::locateDirection(vehicle, heightM, rightTan, downTan);
    if (!location.valid) {
        return {};
    }
    return {
        {QStringLiteral("latitude"), location.coord.latitude()},
        {QStringLiteral("longitude"), location.coord.longitude()},
        {QStringLiteral("altitude"), vehicle->altitudeAMSL()->rawValue().toDouble() - heightM},
        {QStringLiteral("distanceM"), location.groundDistM},
        {QStringLiteral("approximate"), location.approximate},
    };
}

QVariantList TargetLocator::footprint(double hfovDeg, double vfovDeg, double laserM) const
{
    Vehicle* const vehicle = MultiVehicleManager::instance()->activeVehicle();
    if (!vehicle || !(hfovDeg > 0.0 && hfovDeg < 170.0) || !(vfovDeg > 0.0 && vfovDeg < 170.0)) {
        return {};
    }
    QVariantList corners;
    const QList<QGeoCoordinate> ground =
        CameraGeometry::footprint(vehicle, heightAboveGroundM(vehicle, laserM),
                                  std::tan(qDegreesToRadians(0.5 * hfovDeg)), std::tan(qDegreesToRadians(0.5 * vfovDeg)));
    for (const QGeoCoordinate& corner : ground) {
        corners.append(QVariant::fromValue(corner));
    }
    return corners;
}
