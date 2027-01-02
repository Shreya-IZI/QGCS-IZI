#pragma once

#include <QtCore/QObject>
#include <QtCore/QVariantMap>
#include <QtPositioning/QGeoCoordinate>

/// How positions are written on the screen of this computer. The drone, missions, logs and data output always use
/// WGS 84 latitude and longitude.
class CoordinateDisplay : public QObject
{
    Q_OBJECT
    Q_PROPERTY(int system READ system WRITE setSystem NOTIFY systemChanged)

public:
    enum System
    {
        Geographic,
        Utm,
        KalianpurIIb,
    };
    Q_ENUM(System)

    explicit CoordinateDisplay(QObject* parent = nullptr);

    static CoordinateDisplay* instance();

    [[nodiscard]] int system() const { return _system; }
    void setSystem(int system);

    [[nodiscard]] QString text(const QGeoCoordinate& coord) const;

    /// @param decimals For latitude and longitude. Grids are in whole metres.
    Q_INVOKABLE static QString format(int system, double latitude, double longitude, int decimals);

    /// { easting, northing, zone, name }, empty where the system is not a grid or does not cover the position.
    /// The zone is for UTM only, such as "45N".
    Q_INVOKABLE static QVariantMap toGrid(int system, double latitude, double longitude);

    /// Reads what the operator typed: { latitude, longitude } or { error }.
    /// @param first Latitude or easting
    /// @param second Longitude or northing
    Q_INVOKABLE static QVariantMap parse(int system, const QString& first, const QString& second, const QString& zone);

signals:
    void systemChanged();

private:
    int _system = Geographic;
};
