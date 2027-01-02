#pragma once

#include <functional>

#include <QtCore/QByteArray>
#include <QtCore/QCoreApplication>
#include <QtCore/QString>
#include <QtCore/QPointF>
#include <QtGui/QTransform>

/// A picture of the ground whose file says where it was taken from (GeoTIFF)
class GeoTiff
{
    Q_DECLARE_TR_FUNCTIONS(GeoTiff)

public:
    /// Reads the size and position only
    explicit GeoTiff(const QString& path);

    /// Empty if the file can be used
    [[nodiscard]] QString error() const { return _error; }
    [[nodiscard]] int epsg() const { return _epsg; }
    [[nodiscard]] int width() const { return _width; }
    [[nodiscard]] int height() const { return _height; }

    /// @return Position in the picture, counted from its top left corner. NaN where the coordinate system ends.
    [[nodiscard]] QPointF toPixel(double latitude, double longitude) const;
    /// @return x is the longitude, y the latitude. NaN where the coordinate system ends.
    [[nodiscard]] QPointF toLonLat(const QPointF& pixel) const;

    /// Returns the saved map picture of a place, to fill what this picture does not cover. May be empty.
    using Background = std::function<QByteArray(int x, int y, int zoom)>;
    /// Called with the percentage. Returns false to stop.
    using Progress = std::function<bool(int percent)>;

    /// Cuts the picture into the squares of the maps.
    /// @return Empty, or why it failed
    [[nodiscard]] QString writeMbTiles(const QString& path, const QString& name, const Background& background,
                                       const Progress& progress) const;

private:
    [[nodiscard]] QString _readTags();

    QString _path;
    QString _error;
    int _width = 0;
    int _height = 0;
    int _epsg = 0;
    QTransform _toModel;    ///< From the picture to the coordinate system of the file
    QTransform _fromModel;
};
