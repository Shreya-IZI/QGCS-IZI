#include "GeoTiffTest.h"

#include <bit>
#include <cmath>

#include <QtCore/QBuffer>
#include <QtCore/QFile>
#include <QtCore/QTemporaryDir>
#include <QtGui/QImage>
#include <QtSql/QSqlQuery>
#include <QtTest/QTest>

#include "GeoTiff.h"
#include "QGCMapUrlEngine.h"
#include "QGCSqlHelper.h"

UT_REGISTER_TEST(GeoTiffTest, TestLabel::Unit)

namespace {

const QString kSatellite = QStringLiteral("Google Satellite");

struct Place
{
    int epsg = 4326;
    double x = 87.;         ///< Of the top left corner
    double y = 21.5;
    double step = .0001;    ///< Size of a point
};

/// Red on the left and blue on the right, without compression
bool writeTiff(const QString& path, const Place& place, int width = 200, int height = 100, int bits = 8,
               bool withPosition = true)
{
    QByteArray tags;
    QByteArray extra;
    quint16 count = 0;
    const auto put = [](QByteArray& to, quint64 value, int size) {
        for (int i = 0; i < size; ++i) {
            to.append(static_cast<char>(value >> (8 * i)));
        }
    };
    const int tagCount = withPosition ? 12 : 9;
    const int extraAt = 8 + 2 + tagCount * 12 + 4;
    const auto tag = [&](int id, int type, const QList<double>& values) {
        const int size = type == 3 ? 2 : type == 4 ? 4 : 8;
        QByteArray data;
        for (const double value : values) {
            put(data, type == 12 ? std::bit_cast<quint64>(value) : static_cast<quint64>(value), size);
        }
        put(tags, id, 2);
        put(tags, type, 2);
        put(tags, values.size(), 4);
        if (data.size() > 4) {
            put(tags, extraAt + extra.size(), 4);
            extra += data;
        } else {
            tags += data.leftJustified(4, '\0');
        }
        ++count;
    };
    // The numbers after the tags take 6 bytes for the bits and, with a position, 24 + 48 + 40 more
    const int pixelsAt = extraAt + 6 + (withPosition ? 24 + 48 + 40 : 0);
    const bool degrees = place.epsg == 4326;
    tag(256, 4, {double(width)});
    tag(257, 4, {double(height)});
    tag(258, 3, {double(bits), double(bits), double(bits)});
    tag(259, 3, {1});
    tag(262, 3, {2});
    tag(273, 4, {double(pixelsAt)});
    tag(277, 3, {3});
    tag(278, 4, {double(height)});
    tag(279, 4, {double(width * height * 3 * bits / 8)});
    if (withPosition) {
        tag(33550, 12, {place.step, place.step, 0});
        tag(33922, 12, {0, 0, 0, place.x, place.y, 0});
        tag(34735, 3, {1, 1, 0, 4, 1024, 0, 1, degrees ? 2. : 1., 1025, 0, 1, 1,
                       degrees ? 2048. : 3072., 0, 1, double(place.epsg), 0, 0, 0, 0});
    }
    QByteArray file("II");
    put(file, 42, 2);
    put(file, 8, 4);
    put(file, count, 2);
    file += tags;
    put(file, 0, 4);
    file += extra;
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            const QByteArray color = x < width / 2 ? QByteArray("\xFF\x00\x00", 3) : QByteArray("\x00\x00\xFF", 3);
            file += bits == 8 ? color : color + color;
        }
    }
    QFile out(path);
    return out.open(QIODevice::WriteOnly) && out.write(file) == file.size() && file.size() >= pixelsAt;
}

QImage square(const QString& path, double latitude, double longitude, int zoom)
{
    const QGCSqlHelper::ScopedConnection file(path, true);
    QSqlQuery query(file.database());
    (void) query.prepare("SELECT tile_data FROM tiles WHERE zoom_level = ? AND tile_column = ? AND tile_row = ?");
    query.addBindValue(zoom);
    query.addBindValue(UrlFactory::long2tileX(kSatellite, longitude, zoom));
    query.addBindValue((1 << zoom) - 1 - UrlFactory::lat2tileY(kSatellite, latitude, zoom));
    return query.exec() && query.next() ? QImage::fromData(query.value(0).toByteArray()) : QImage();
}

int finestZoom(const QString& path)
{
    const QGCSqlHelper::ScopedConnection file(path, true);
    QSqlQuery query(file.database());
    return query.exec("SELECT MAX(zoom_level) FROM tiles") && query.next() ? query.value(0).toInt() : -1;
}

/// The color that the squares show at a place
QColor colorAt(const QString& path, double latitude, double longitude, int zoom)
{
    const QImage image = square(path, latitude, longitude, zoom);
    const double size = std::exp2(zoom);
    const double x = (longitude + 180.) / 360. * size;
    const double y = (1. - std::asinh(std::tan(qDegreesToRadians(latitude))) / M_PI) / 2. * size;
    return image.isNull() ? QColor(Qt::transparent)
                          : image.pixelColor(int((x - std::floor(x)) * 256), int((y - std::floor(y)) * 256));
}

const GeoTiff::Progress kGoOn = [](int) { return true; };

}  // namespace

void GeoTiffTest::_findsPlaces_data()
{
    QTest::addColumn<int>("epsg");
    QTest::addColumn<double>("x");
    QTest::addColumn<double>("y");
    QTest::addColumn<double>("step");
    QTest::addColumn<double>("longitude");
    QTest::addColumn<double>("latitude");
    // From gdaltransform -s_srs EPSG:<epsg> -t_srs EPSG:4326
    QTest::newRow("degrees") << 4326 << 87. << 21.5 << .0001 << 87. << 21.5;
    QTest::newRow("UTM 45N") << 32645 << 500000. << 2377000. << .5 << 87. << 21.4956121603;
    QTest::newRow("UTM 45N past its edge") << 32645 << 100000. << 2377000. << .5 << 83.1416463029 << 21.4510638081;
    QTest::newRow("UTM 33S") << 32733 << 500000. << 7000000. << .5 << 15. << -27.1224696416;
    QTest::newRow("Web Mercator") << 3857 << 9684795.7 << 2452000. << .5 << 87.0000000089 << 21.5033508225;
}

void GeoTiffTest::_findsPlaces()
{
    QFETCH(const int, epsg);
    QFETCH(const double, x);
    QFETCH(const double, y);
    QFETCH(const double, step);
    QFETCH(const double, longitude);
    QFETCH(const double, latitude);
    const QTemporaryDir folder;
    const QString file = folder.filePath(QStringLiteral("map.tif"));
    QVERIFY(writeTiff(file, {epsg, x, y, step}));

    const GeoTiff tiff(file);
    QCOMPARE(tiff.error(), QString());
    QCOMPARE(tiff.epsg(), epsg);
    QCOMPARE(tiff.width(), 200);
    QCOMPARE(tiff.height(), 100);
    constexpr double kTenthOfMetre = 1e-6;
    QCOMPARE_LT(std::abs(tiff.toLonLat({0, 0}).x() - longitude), kTenthOfMetre);
    QCOMPARE_LT(std::abs(tiff.toLonLat({0, 0}).y() - latitude), kTenthOfMetre);
    const QPointF place = tiff.toLonLat({150, 40});
    const QPointF back = tiff.toPixel(place.y(), place.x());
    QCOMPARE_LT(std::abs(back.x() - 150), .01);
    QCOMPARE_LT(std::abs(back.y() - 40), .01);
}

void GeoTiffTest::_cutsIntoMapSquares()
{
    const QTemporaryDir folder;
    const QString file = folder.filePath(QStringLiteral("map.tif"));
    const QString map = folder.filePath(QStringLiteral("map.mbtiles"));
    // 0.0001 degrees are about 10 m: zoom 14 shows that
    QVERIFY(writeTiff(file, {}));
    QCOMPARE(GeoTiff(file).writeMbTiles(map, QStringLiteral("Range"), nullptr, kGoOn), QString());
    const int zoom = finestZoom(map);
    QCOMPARE(zoom, 14);
    // Two points left and right of the middle, where the color changes
    QCOMPARE_GT(colorAt(map, 21.495, 87.0098, zoom).red(), 200);
    QCOMPARE_GT(colorAt(map, 21.495, 87.0102, zoom).blue(), 200);
    QCOMPARE_GT(colorAt(map, 21.495, 87.005, zoom - 1).red(), 200);
    // Outside of the picture
    QCOMPARE(colorAt(map, 21.5008, 87.005, zoom).alpha(), 0);
}

void GeoTiffTest::_keepsSavedMapAround()
{
    const QTemporaryDir folder;
    const QString file = folder.filePath(QStringLiteral("map.tif"));
    const QString map = folder.filePath(QStringLiteral("map.mbtiles"));
    QVERIFY(writeTiff(file, {}));
    QImage green(256, 256, QImage::Format_RGB32);
    green.fill(Qt::green);
    QByteArray saved;
    QBuffer buffer(&saved);
    QVERIFY(buffer.open(QIODevice::WriteOnly) && green.save(&buffer, "PNG"));
    QCOMPARE(GeoTiff(file).writeMbTiles(map, QStringLiteral("Range"), [&saved](int, int, int) { return saved; }, kGoOn),
             QString());
    const int zoom = finestZoom(map);
    QCOMPARE_GT(colorAt(map, 21.5008, 87.005, zoom).green(), 200);
    QCOMPARE_GT(colorAt(map, 21.495, 87.005, zoom).red(), 200);
}

void GeoTiffTest::_stops()
{
    const QTemporaryDir folder;
    const QString file = folder.filePath(QStringLiteral("map.tif"));
    QVERIFY(writeTiff(file, {}));
    int calls = 0;
    const QString error = GeoTiff(file).writeMbTiles(folder.filePath(QStringLiteral("map.mbtiles")), QString(), nullptr,
                                                     [&calls](int) { ++calls; return false; });
    QVERIFY(!error.isEmpty());
    QCOMPARE(calls, 1);
}

void GeoTiffTest::_refusesUnusableFiles()
{
    const QTemporaryDir folder;
    const QString file = folder.filePath(QStringLiteral("map.tif"));
    const auto isRefused = [&file]() { return !GeoTiff(file).error().isEmpty(); };
    QVERIFY(isRefused());
    QVERIFY(writeTiff(file, {}, 200, 100, 8, false));
    QVERIFY(isRefused());
    QVERIFY(writeTiff(file, {27700, 1000, 1000, 1}));
    QVERIFY(isRefused());
    QVERIFY(writeTiff(file, {}, 200, 100, 16));
    QVERIFY(isRefused());

    // Cut off in the middle, such as by a full USB stick
    QVERIFY(writeTiff(file, {}));
    for (const qint64 size : {5, 60, 200}) {
        QVERIFY(QFile::resize(file, size));
        QVERIFY(isRefused());
        QVERIFY(writeTiff(file, {}));
    }
}
