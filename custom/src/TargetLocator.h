#pragma once

#include <QtCore/QObject>
#include <QtCore/QVariantList>
#include <QtCore/QVariantMap>

/// Gives the operator the position of any point in the picture, not only its centre.
class TargetLocator : public QObject
{
    Q_OBJECT

public:
    explicit TargetLocator(QObject* parent = nullptr);

    static TargetLocator* instance();

    /// Where the line of sight in this direction meets the ground, taken as level.
    /// @param rightTan, downTan Direction relative to the camera axis, as tangents
    /// @param laserM Laser distance along the camera axis, or NaN. It gives the height above the ground in view; without
    ///               it the ground is taken to be level with the takeoff point.
    /// @return latitude, longitude, altitude above sea level, distanceM along the ground and approximate, or empty if
    ///         there is no usable position
    Q_INVOKABLE QVariantMap locate(double rightTan, double downTan, double laserM) const;

    /// Corners of the ground in view (far left, far right, near right, near left), or empty if there is none or the
    /// camera angle is not known. The ground is taken as in locate().
    Q_INVOKABLE QVariantList footprint(double hfovDeg, double vfovDeg, double laserM) const;
};
