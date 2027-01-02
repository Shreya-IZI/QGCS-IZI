#include "GeoTiff.h"

#include <algorithm>
#include <array>
#include <bit>
#include <cmath>
#include <limits>

#include <QtCore/QBuffer>
#include <QtCore/QFile>
#include <QtCore/QList>
#include <QtCore/QMap>
#include <QtCore/QScopeGuard>
#include <QtCore/QtMath>
#include <QtGui/QImage>
#include <QtGui/QImageReader>
#include <QtGui/QPainter>
#include <QtPositioning/QGeoCoordinate>
#include <QtSql/QSqlQuery>

#include <GeographicLib/TransverseMercator.hpp>

#include "QGCGeo.h"
#include "QGCSqlHelper.h"

namespace {

constexpr int kGeographic = 4326;
constexpr int kWebMercator = 3857;
constexpr int kKalianpurIIb = 24380;
constexpr int kUtmNorth = 32600;
constexpr int kUtmSouth = 32700;
constexpr int kUtmZones = 60;

constexpr double kEarthRadiusM = 6378137.;
constexpr double kNaN = std::numeric_limits<double>::quiet_NaN();

constexpr int kTile = 256;
constexpr int kFinestZoom = 20;
/// 4 bytes for each point
constexpr qint64 kMostPoints = 500'000'000;

bool isUtm(int epsg)
{
    return (epsg > kUtmNorth && epsg <= kUtmNorth + kUtmZones) || (epsg > kUtmSouth && epsg <= kUtmSouth + kUtmZones);
}

bool isKnown(int epsg)
{
    return epsg == kGeographic || epsg == kWebMercator || epsg == kKalianpurIIb || isUtm(epsg);
}

double utmLongitude(int epsg)
{
    constexpr double kZoneWidth = 6.;
    constexpr double kFirstZone = -183.;
    return kFirstZone + kZoneWidth * (epsg % 100);
}

double utmNorthing(int epsg)
{
    return epsg > kUtmSouth ? 10'000'000. : 0.;
}

constexpr double kUtmEasting = 500'000.;

QPointF toModel(int epsg, double latitude, double longitude)
{
    if (epsg == kGeographic) {
        return {longitude, latitude};
    }
    if (epsg == kWebMercator) {
        return {kEarthRadiusM * qDegreesToRadians(longitude),
                kEarthRadiusM * std::asinh(std::tan(qDegreesToRadians(latitude)))};
    }
    double x = kNaN;
    double y = kNaN;
    if (epsg == kKalianpurIIb) {
        return QGCGeo::convertGeoToKalianpurIIb(QGeoCoordinate(latitude, longitude), x, y) ? QPointF(x, y)
                                                                                          : QPointF(kNaN, kNaN);
    }
    // The zone of the file, also where the picture reaches into the next one
    GeographicLib::TransverseMercator::UTM().Forward(utmLongitude(epsg), latitude, longitude, x, y);
    return {x + kUtmEasting, y + utmNorthing(epsg)};
}

QPointF fromModel(int epsg, const QPointF& point)
{
    if (epsg == kGeographic) {
        return point;
    }
    if (epsg == kWebMercator) {
        return {qRadiansToDegrees(point.x() / kEarthRadiusM),
                qRadiansToDegrees(std::atan(std::sinh(point.y() / kEarthRadiusM)))};
    }
    if (epsg == kKalianpurIIb) {
        QGeoCoordinate coord;
        return QGCGeo::convertKalianpurIIbToGeo(point.x(), point.y(), coord)
                   ? QPointF(coord.longitude(), coord.latitude())
                   : QPointF(kNaN, kNaN);
    }
    double latitude = kNaN;
    double longitude = kNaN;
    GeographicLib::TransverseMercator::UTM().Reverse(utmLongitude(epsg), point.x() - kUtmEasting,
                                                     point.y() - utmNorthing(epsg), latitude, longitude);
    return {longitude, latitude};
}

/// Numbers of the first picture in a TIFF or BigTIFF file
class TiffTags
{
public:
    explicit TiffTags(const QString& path) : _file(path)
    {
        if (!_file.open(QIODevice::ReadOnly)) {
            return;
        }
        const QByteArray order = _file.read(2);
        _bigEndian = order == "MM";
        if (!_bigEndian && order != "II") {
            return;
        }
        constexpr quint64 kClassic = 42;
        constexpr quint64 kBig = 43;
        const quint64 version = _number(2, 2);
        if (version != kClassic && version != kBig) {
            return;
        }
        _big = version == kBig;
        const quint64 directory = _big ? _number(8, 8) : _number(4, 4);
        const quint64 count = _number(directory, _big ? 8 : 2);
        constexpr quint64 kMostTags = 4096;
        if (directory == 0 || count > kMostTags) {
            return;
        }
        const quint64 first = directory + (_big ? 8 : 2);
        const int size = _big ? 20 : 12;
        for (quint64 i = 0; i < count; ++i) {
            const quint64 at = first + i * size;
            _entries.insert(static_cast<int>(_number(at, 2)), at);
        }
    }

    [[nodiscard]] QList<double> values(int tag)
    {
        const auto entry = _entries.constFind(tag);
        if (entry == _entries.cend()) {
            return {};
        }
        const int type = static_cast<int>(_number(*entry + 2, 2));
        const quint64 count = _number(*entry + 4, _big ? 8 : 4);
        constexpr int kShort = 3;
        constexpr int kLong = 4;
        constexpr int kDouble = 12;
        const int size = type == kShort ? 2 : type == kLong ? 4 : type == kDouble ? 8 : 0;
        constexpr quint64 kMostValues = 65536;
        if (size == 0 || count == 0 || count > kMostValues) {
            return {};
        }
        const int room = _big ? 8 : 4;
        quint64 at = *entry + (_big ? 12 : 8);
        if (count * size > static_cast<quint64>(room)) {
            at = _number(at, room);
        }
        QList<double> result;
        for (quint64 i = 0; i < count; ++i) {
            const quint64 bits = _number(at + i * size, size);
            result.append(type == kDouble ? std::bit_cast<double>(bits) : static_cast<double>(bits));
        }
        return _ok ? result : QList<double>();
    }

private:
    quint64 _number(quint64 at, int size)
    {
        QByteArray bytes;
        if (_file.seek(static_cast<qint64>(at))) {
            bytes = _file.read(size);
        }
        if (bytes.size() != size) {
            _ok = false;
            return 0;
        }
        quint64 value = 0;
        for (int i = 0; i < size; ++i) {
            value = (value << 8) | static_cast<quint8>(bytes.at(_bigEndian ? i : size - 1 - i));
        }
        return value;
    }

    QFile _file;
    QMap<int, quint64> _entries;
    bool _bigEndian = false;
    bool _big = false;
    bool _ok = true;
};

double longitudeOf(double x, int zoom)
{
    return x / std::exp2(zoom) * 360. - 180.;
}

double latitudeOf(double y, int zoom)
{
    return qRadiansToDegrees(std::atan(std::sinh(M_PI * (1. - 2. * y / std::exp2(zoom)))));
}

QPointF squareOf(double latitude, double longitude, int zoom)
{
    const double size = std::exp2(zoom);
    return {(longitude + 180.) / 360. * size,
            (1. - std::asinh(std::tan(qDegreesToRadians(latitude))) / M_PI) / 2. * size};
}

QRgb pointOf(const QImage& image, double x, double y)
{
    // The middle of a point counts, not its corner
    x -= .5;
    y -= .5;
    if (!(x >= -.5 && y >= -.5 && x <= image.width() - .5 && y <= image.height() - .5)) {
        return 0;
    }
    const int left = std::clamp(static_cast<int>(std::floor(x)), 0, image.width() - 1);
    const int top = std::clamp(static_cast<int>(std::floor(y)), 0, image.height() - 1);
    const int right = std::min(left + 1, image.width() - 1);
    const int bottom = std::min(top + 1, image.height() - 1);
    const double dx = std::clamp(x - left, 0., 1.);
    const double dy = std::clamp(y - top, 0., 1.);
    const auto* const upper = reinterpret_cast<const QRgb*>(image.constScanLine(top));
    const auto* const lower = reinterpret_cast<const QRgb*>(image.constScanLine(bottom));
    const auto mix = [dx, dy, a = upper[left], b = upper[right], c = lower[left], d = lower[right]](int (*part)(QRgb)) {
        return qRound((part(a) * (1. - dx) + part(b) * dx) * (1. - dy) + (part(c) * (1. - dx) + part(d) * dx) * dy);
    };
    return qRgba(mix(qRed), mix(qGreen), mix(qBlue), mix(qAlpha));
}

/// Cuts one picture into map squares, the finest first: the others are made from those
class Cutter
{
public:
    Cutter(const GeoTiff& tiff, const QImage& image, double scale, QSqlQuery& query,
           const GeoTiff::Background& background, const GeoTiff::Progress& progress)
        : _tiff(tiff), _image(image), _scale(scale), _query(query), _background(background), _progress(progress)
    {
    }

    /// @param squares The ones at the finest zoom that the picture touches
    bool run(int coarsest, int finest, const QRect& squares)
    {
        _coarsest = coarsest;
        _finest = finest;
        _squares = squares;
        const int up = finest - coarsest;
        for (int y = squares.top() >> up; y <= squares.bottom() >> up; ++y) {
            for (int x = squares.left() >> up; x <= squares.right() >> up; ++x) {
                (void) _make(x, y, coarsest);
            }
        }
        return _ok;
    }

    [[nodiscard]] bool stopped() const { return _stopped; }

private:
    QImage _make(int x, int y, int zoom)
    {
        const int down = _finest - zoom;
        const QRect covered(QPoint(x << down, y << down), QSize(1 << down, 1 << down));
        if (!_ok || !covered.intersects(_squares)) {
            return {};
        }
        QImage square;
        if (zoom == _finest) {
            square = _cut(x, y);
            ++_done;
            if (!_progress(static_cast<int>(_done * 100 / (qint64(_squares.width()) * _squares.height())))) {
                _ok = false;
                _stopped = true;
            }
        } else {
            QImage four(2 * kTile, 2 * kTile, QImage::Format_ARGB32_Premultiplied);
            four.fill(Qt::transparent);
            bool any = false;
            for (int i = 0; i < 4; ++i) {
                const QImage part = _make(2 * x + i % 2, 2 * y + i / 2, zoom + 1);
                if (!part.isNull()) {
                    QPainter(&four).drawImage((i % 2) * kTile, (i / 2) * kTile, part);
                    any = true;
                }
            }
            if (any) {
                square = four.scaled(kTile, kTile, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
            }
        }
        if (_ok && !square.isNull()) {
            _ok = _save(square, x, y, zoom);
        }
        return square;
    }

    /// Null where the picture has nothing
    [[nodiscard]] QImage _cut(int x, int y) const
    {
        // Exact at some points and straight lines in between
        constexpr int kSteps = 8;
        std::array<std::array<QPointF, kSteps + 1>, kSteps + 1> exact;
        for (int row = 0; row <= kSteps; ++row) {
            for (int column = 0; column <= kSteps; ++column) {
                exact.at(row).at(column) =
                    _tiff.toPixel(latitudeOf(y + double(row) / kSteps, _finest),
                                  longitudeOf(x + double(column) / kSteps, _finest)) * _scale;
            }
        }
        QImage square(kTile, kTile, QImage::Format_ARGB32_Premultiplied);
        bool any = false;
        for (int row = 0; row < kTile; ++row) {
            auto* const line = reinterpret_cast<QRgb*>(square.scanLine(row));
            const double v = (row + .5) * kSteps / kTile;
            const int top = static_cast<int>(v);
            for (int column = 0; column < kTile; ++column) {
                const double u = (column + .5) * kSteps / kTile;
                const int left = static_cast<int>(u);
                const double dx = u - left;
                const double dy = v - top;
                const QPointF at = (exact.at(top).at(left) * (1. - dx) + exact.at(top).at(left + 1) * dx) * (1. - dy) +
                                   (exact.at(top + 1).at(left) * (1. - dx) + exact.at(top + 1).at(left + 1) * dx) * dy;
                line[column] = pointOf(_image, at.x(), at.y());
                any = any || qAlpha(line[column]) > 0;
            }
        }
        return any ? square : QImage();
    }

    bool _save(QImage square, int x, int y, int zoom)
    {
        const auto isOpaque = [](const QImage& image) {
            for (int row = 0; row < image.height(); ++row) {
                const auto* const line = reinterpret_cast<const QRgb*>(image.constScanLine(row));
                if (!std::all_of(line, line + image.width(), [](QRgb point) { return qAlpha(point) == 255; })) {
                    return false;
                }
            }
            return true;
        };
        bool opaque = isOpaque(square);
        if (!opaque && _background) {
            const QImage saved = QImage::fromData(_background(x, y, zoom));
            if (!saved.isNull()) {
                QImage both = saved.scaled(kTile, kTile).convertToFormat(QImage::Format_ARGB32_Premultiplied);
                QPainter(&both).drawImage(0, 0, square);
                square = both;
                opaque = isOpaque(square);
            }
        }
        QByteArray data;
        QBuffer buffer(&data);
        constexpr int kQuality = 88;
        if (!buffer.open(QIODevice::WriteOnly) ||
            !square.save(&buffer, opaque ? "JPG" : "PNG", opaque ? kQuality : -1)) {
            return false;
        }
        _query.addBindValue(zoom);
        _query.addBindValue(x);
        _query.addBindValue((1 << zoom) - 1 - y);   // This format counts from the south
        _query.addBindValue(data);
        return _query.exec();
    }

    const GeoTiff& _tiff;
    const QImage& _image;
    const double _scale;
    QSqlQuery& _query;
    const GeoTiff::Background& _background;
    const GeoTiff::Progress& _progress;
    QRect _squares;
    int _coarsest = 0;
    int _finest = 0;
    qint64 _done = 0;
    bool _ok = true;
    bool _stopped = false;
};

}  // namespace

GeoTiff::GeoTiff(const QString& path) : _path(path)
{
    _error = _readTags();
}

QString GeoTiff::_readTags()
{
    enum Tag { Width = 256, Height = 257, BitsPerSample = 258, PixelScale = 33550, TiePoint = 33922,
               Transformation = 34264, GeoKeys = 34735 };
    TiffTags tags(_path);
    const QList<double> width = tags.values(Width);
    const QList<double> height = tags.values(Height);
    if (width.isEmpty() || height.isEmpty()) {
        return tr("This is not a TIFF picture.");
    }
    if (width.first() < 1 || height.first() < 1 || width.first() * height.first() > kMostPoints) {
        return tr("The picture is too large for this app. Ask for it in several smaller files.");
    }
    _width = static_cast<int>(width.first());
    _height = static_cast<int>(height.first());
    const QList<double> bits = tags.values(BitsPerSample);
    if (std::ranges::any_of(bits, [](double value) { return value > 8; })) {
        return tr("This file has measured values, such as heights, not a normal picture. "
                  "Ask for a picture with 8 bits per colour.");
    }

    const QList<double> scale = tags.values(PixelScale);
    const QList<double> tie = tags.values(TiePoint);
    const QList<double> matrix = tags.values(Transformation);
    if (matrix.size() >= 16) {
        _toModel = QTransform(matrix.at(0), matrix.at(4), matrix.at(1), matrix.at(5), matrix.at(3), matrix.at(7));
    } else if (scale.size() >= 2 && tie.size() >= 6) {
        _toModel = QTransform(scale.at(0), 0., 0., -scale.at(1), tie.at(3) - tie.at(0) * scale.at(0),
                              tie.at(4) + tie.at(1) * scale.at(1));
    } else {
        return tr("The file does not say where the picture is. Ask for a GeoTIFF with its position inside.");
    }

    enum Key { RasterType = 1025, GeographicType = 2048, ProjectedType = 3072 };
    const QList<double> keys = tags.values(GeoKeys);
    int geographic = 0;
    int projected = 0;
    bool middle = false;
    for (qsizetype i = 4; i + 3 < keys.size(); i += 4) {
        const int value = static_cast<int>(keys.at(i + 3));
        switch (static_cast<int>(keys.at(i))) {
        case RasterType:
            middle = value == 2;
            break;
        case GeographicType:
            geographic = value;
            break;
        case ProjectedType:
            projected = value;
            break;
        default:
            break;
        }
    }
    if (middle) {
        _toModel = QTransform::fromTranslate(-.5, -.5) * _toModel;
    }
    _epsg = projected ? projected : geographic;
    if (!isKnown(_epsg)) {
        return tr("The coordinate system of this file (%1) is not supported. Ask for WGS 84 latitude and longitude, "
                  "UTM or Web Mercator.").arg(_epsg ? QStringLiteral("EPSG:%1").arg(_epsg) : tr("not given"));
    }
    bool invertible = false;
    _fromModel = _toModel.inverted(&invertible);
    const QPointF centre = toLonLat(QPointF(_width / 2., _height / 2.));
    if (!invertible || !(std::abs(centre.x()) <= 180.) || !(std::abs(centre.y()) <= 85.)) {
        return tr("The position in this file cannot be used.");
    }
    return QString();
}

QPointF GeoTiff::toPixel(double latitude, double longitude) const
{
    const QPointF model = toModel(_epsg, latitude, longitude);
    return std::isfinite(model.x()) && std::isfinite(model.y()) ? _fromModel.map(model) : QPointF(kNaN, kNaN);
}

QPointF GeoTiff::toLonLat(const QPointF& pixel) const
{
    return fromModel(_epsg, _toModel.map(pixel));
}

QString GeoTiff::writeMbTiles(const QString& path, const QString& name, const Background& background,
                              const Progress& progress) const
{
    if (!_error.isEmpty()) {
        return _error;
    }

    double north = -90.;
    double south = 90.;
    double west = 180.;
    double east = -180.;
    constexpr int kSteps = 16;
    for (int i = 0; i <= kSteps; ++i) {
        const double x = double(_width) * i / kSteps;
        const double y = double(_height) * i / kSteps;
        for (const QPointF& edge : {QPointF(x, 0), QPointF(x, _height), QPointF(0, y), QPointF(_width, y)}) {
            const QPointF place = toLonLat(edge);
            if (!std::isfinite(place.x()) || !std::isfinite(place.y())) {
                return tr("Part of the picture is outside of its coordinate system.");
            }
            north = std::max(north, place.y());
            south = std::min(south, place.y());
            west = std::min(west, place.x());
            east = std::max(east, place.x());
        }
    }
    constexpr double kMapEnd = 85.;
    north = std::min(north, kMapEnd);
    south = std::max(south, -kMapEnd);

    const QPointF middle(_width / 2., _height / 2.);
    const QPointF here = toLonLat(middle);
    const QPointF next = toLonLat(middle + QPointF(1., 0.));
    const double metres = QGeoCoordinate(here.y(), here.x()).distanceTo(QGeoCoordinate(next.y(), next.x()));
    if (!(metres > 0.)) {
        return tr("The position in this file cannot be used.");
    }
    const double metresAtZero = 2. * M_PI * kEarthRadiusM * std::cos(qDegreesToRadians(here.y())) / kTile;
    const int finest = std::clamp(static_cast<int>(std::ceil(std::log2(metresAtZero / metres) - .1)), 0, kFinestZoom);
    int coarsest = finest;
    const auto squaresAt = [&](int zoom) {
        const int last = (1 << zoom) - 1;
        const QPointF first = squareOf(north, west, zoom);
        const QPointF end = squareOf(south, east, zoom);
        return QRect(QPoint(std::clamp(int(first.x()), 0, last), std::clamp(int(first.y()), 0, last)),
                     QPoint(std::clamp(int(end.x()), 0, last), std::clamp(int(end.y()), 0, last)));
    };
    // Up to where the whole picture is small, so that it does not disappear at the first zoom out
    while (coarsest > 0 && (squaresAt(coarsest).width() > 2 || squaresAt(coarsest).height() > 2)) {
        --coarsest;
    }
    constexpr int kFurtherOut = 2;
    coarsest = std::max(0, coarsest - kFurtherOut);

    QImage image;
    {
        // The limit is for the whole program and too low for maps
        const int before = QImageReader::allocationLimit();
        const auto restore = qScopeGuard([before]() { QImageReader::setAllocationLimit(before); });
        constexpr int kLimitMb = 2048;
        QImageReader::setAllocationLimit(std::max(before, kLimitMb));
        QImageReader reader(_path);
        reader.setAutoTransform(false);
        image = reader.read();
        if (image.isNull()) {
            return tr("The picture cannot be read: %1").arg(reader.errorString());
        }
    }
    if (image.width() != _width || image.height() != _height) {
        return tr("The picture cannot be read: %1").arg(tr("its size does not match"));
    }
    // Finer than the maps can show
    const double finestMetres = metresAtZero / std::exp2(finest);
    const double scale = std::min(1., 1.5 * metres / finestMetres);
    if (scale < 1.) {
        image = image.scaled(std::max(1, qRound(_width * scale)), std::max(1, qRound(_height * scale)),
                             Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    }
    image.convertTo(QImage::Format_ARGB32_Premultiplied);
    if (image.isNull()) {
        return tr("There is not enough memory for this picture.");
    }

    const QGCSqlHelper::ScopedConnection file(path);
    QSqlQuery query(file.database());
    if (!file.isValid() || !query.exec(QStringLiteral("CREATE TABLE metadata(name TEXT, value TEXT)")) ||
        !query.exec(QStringLiteral("CREATE TABLE tiles(zoom_level INTEGER, tile_column INTEGER, tile_row INTEGER, "
                                   "tile_data BLOB)")) ||
        !query.prepare(QStringLiteral("INSERT INTO metadata VALUES('name', ?)"))) {
        return tr("The map cannot be saved. Is the disk full?");
    }
    query.addBindValue(name);
    QSqlDatabase database = file.database();
    if (!query.exec() || !database.transaction() ||
        !query.prepare(QStringLiteral("INSERT INTO tiles VALUES(?, ?, ?, ?)"))) {
        return tr("The map cannot be saved. Is the disk full?");
    }
    Cutter cutter(*this, image, double(image.width()) / _width, query, background, progress);
    if (!cutter.run(coarsest, finest, squaresAt(finest)) || !database.commit()) {
        (void) database.rollback();
        return cutter.stopped() ? tr("Stopped.") : tr("The map cannot be saved. Is the disk full?");
    }
    return QString();
}
