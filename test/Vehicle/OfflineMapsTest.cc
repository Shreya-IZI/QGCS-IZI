#include "OfflineMapsTest.h"

#include <algorithm>

#include <QtCore/QBuffer>
#include <QtCore/QRegularExpression>
#include <QtCore/QScopeGuard>
#include <QtCore/QTemporaryDir>
#include <QtGui/QImage>
#include <QtNetwork/QNetworkAccessManager>
#include <QtNetwork/QNetworkReply>
#include <QtNetwork/QTcpServer>
#include <QtNetwork/QTcpSocket>
#include <QtSql/QSqlDatabase>
#include <QtSql/QSqlQuery>
#include <QtTest/QSignalSpy>

#include "OfflineMaps.h"
#include "QGCCacheTile.h"
#include "QGCMapUrlEngine.h"
#include "QGCNetworkHelper.h"
#include "QGCSqlHelper.h"
#include "QGCTileCacheDatabase.h"

namespace {

const QString kSatellite = QStringLiteral("Google Satellite");
const QGeoCoordinate kRange(21.44, 87.02);
constexpr int kZoom = 16;

/// A file with the pictures around a place, 3 x 3 at one zoom level
bool writeMbTiles(const QString& path, const QGeoCoordinate& place, const QByteArray& picture)
{
    const QGCSqlHelper::ScopedConnection file(path);
    QSqlQuery query(file.database());
    bool ok = file.isValid() && query.exec("CREATE TABLE metadata(name TEXT, value TEXT)") &&
              query.exec("INSERT INTO metadata VALUES('name', 'Supplier map')") &&
              query.exec("CREATE TABLE tiles(zoom_level INTEGER, tile_column INTEGER, tile_row INTEGER, tile_data BLOB)");
    const int x = UrlFactory::long2tileX(kSatellite, place.longitude(), kZoom);
    const int y = UrlFactory::lat2tileY(kSatellite, place.latitude(), kZoom);
    for (int dx = -1; dx <= 1; ++dx) {
        for (int dy = -1; dy <= 1; ++dy) {
            ok = ok && query.prepare("INSERT INTO tiles VALUES(?, ?, ?, ?)");
            query.addBindValue(kZoom);
            query.addBindValue(x + dx);
            query.addBindValue((1 << kZoom) - 1 - (y + dy));
            query.addBindValue(picture);
            ok = ok && query.exec();
        }
    }
    return ok;
}

QByteArray jpeg()
{
    return QByteArray("\xFF\xD8\xFF\xE0", 4) + QByteArray(100, 'a');
}

}  // namespace

void OfflineMapsTest::_knowsLocalAddresses_data()
{
    QTest::addColumn<QString>("host");
    QTest::addColumn<bool>("local");
    const QStringList local{"localhost", "127.0.0.1", "::1", "[::1]", "192.168.168.11", "10.1.2.3", "172.16.0.5",
                            "169.254.3.4", "239.1.1.1", "255.255.255.255", "fe80::1", "fd12::1", "ff02::1",
                            "::ffff:192.168.1.2", "camera", "camera.local", "Camera.LOCAL."};
    const QStringList internet{"8.8.8.8", "172.32.0.1", "11.0.0.1", "mt0.google.com", "api.open-meteo.com",
                               "2606:4700::1111", "::ffff:8.8.8.8", "support.ardupilot.org", "local.example.com"};
    for (const QString& host : local) {
        QTest::newRow(qPrintable(host)) << host << true;
    }
    for (const QString& host : internet) {
        QTest::newRow(qPrintable(host)) << host << false;
    }
}

void OfflineMapsTest::_knowsLocalAddresses()
{
    QFETCH(const QString, host);
    QFETCH(const bool, local);
    QCOMPARE(QGCNetworkHelper::isLocalNetworkHost(host), local);
}

void OfflineMapsTest::_blocksInternetOnly()
{
    const bool before = QGCNetworkHelper::isOfflineOnlyMode();
    const auto restore = qScopeGuard([before]() { QGCNetworkHelper::setOfflineOnlyMode(before); });
    QGCNetworkHelper::setOfflineOnlyMode(true);

    QTcpServer server;
    QVERIFY(server.listen(QHostAddress::LocalHost));
    (void) connect(&server, &QTcpServer::newConnection, this, [&server]() {
        QTcpSocket* const socket = server.nextPendingConnection();
        (void) connect(socket, &QTcpSocket::readyRead, socket, [socket]() {
            socket->write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok");
            socket->disconnectFromHost();
        });
    });

    QNetworkAccessManager manager;
    QGCNetworkHelper::configureProxy(&manager);
    const auto errorOf = [&manager](const QString& url) {
        QNetworkReply* const reply = manager.get(QNetworkRequest(QUrl(url)));
        QSignalSpy finished(reply, &QNetworkReply::finished);
        (void) finished.wait(5000);
        reply->deleteLater();
        return reply->error();
    };
    QCOMPARE(errorOf(QStringLiteral("http://127.0.0.1:%1/").arg(server.serverPort())), QNetworkReply::NoError);
    // The name does not exist: the answer must not come from looking it up
    QCOMPARE(errorOf(QStringLiteral("http://blocked-one.invalid/")), QNetworkReply::ProxyConnectionRefusedError);
    QCOMPARE(errorOf(QStringLiteral("https://blocked-one.invalid/")), QNetworkReply::ProxyConnectionRefusedError);

    // Sockets that are not web requests, like links to a drone or corrections
    QTcpSocket socket;
    socket.connectToHost(QStringLiteral("blocked-two.invalid"), 2101);
    QVERIFY(!socket.waitForConnected(5000));
    QCOMPARE(socket.error(), QAbstractSocket::ProxyConnectionRefusedError);

    QStringList blocked;
    for (const QGCNetworkHelper::BlockedHost& entry : QGCNetworkHelper::blockedHosts()) {
        blocked.append(entry.host);
        QVERIFY(entry.count > 0);
    }
    QVERIFY(blocked.contains(QStringLiteral("blocked-one.invalid")));
    QVERIFY(blocked.contains(QStringLiteral("blocked-two.invalid")));
    QVERIFY(!blocked.contains(QStringLiteral("127.0.0.1")));

    QGCNetworkHelper::setOfflineOnlyMode(false);
    QVERIFY(!QGCNetworkHelper::isBlocked(QStringLiteral("blocked-one.invalid")));
}

void OfflineMapsTest::_importsMbTiles()
{
    const QTemporaryDir folder;
    const QString store = folder.filePath(QStringLiteral("store.db"));
    const QString file = folder.filePath(QStringLiteral("supplier.mbtiles"));
    QVERIFY(writeMbTiles(file, kRange, jpeg()));

    QGCTileCacheDatabase database(store);
    QVERIFY(database.init());
    QVERIFY(database.connectDB());
    QVERIFY(QGCTileCacheDatabase::isMbTiles(file));
    QVERIFY(!QGCTileCacheDatabase::isMbTiles(store));

    // An older picture of the same place is replaced
    const QString hash = UrlFactory::getTileHash(kSatellite, UrlFactory::long2tileX(kSatellite, kRange.longitude(), kZoom),
                                                 UrlFactory::lat2tileY(kSatellite, kRange.latitude(), kZoom), kZoom);
    QVERIFY(database.saveTile(hash, QStringLiteral("png"), QByteArray(20, 'x'), kSatellite,
                              QGCTileCacheDatabase::kInvalidTileSet));

    int progress = 0;
    const DatabaseResult result = database.importMbTiles(file, kSatellite, [&progress](int now) { progress = now; });
    QVERIFY2(result.success, qPrintable(result.errorString));
    QCOMPARE(progress, 100);
    const auto tile = database.getTile(hash);
    QVERIFY(tile);
    QCOMPARE(tile->img, jpeg());

    const QList<TileSetRecord> sets = database.getTileSets();
    const auto set = std::ranges::find_if(sets, [](const TileSetRecord& record) { return !record.defaultSet; });
    QVERIFY(set != sets.end());
    QCOMPARE(set->name, QStringLiteral("Supplier map"));
    QCOMPARE(set->mapTypeStr, kSatellite);
    QCOMPARE(set->numTiles, 9U);
    QCOMPARE(set->maxZoom, kZoom);
    QVERIFY((set->topleftLat > kRange.latitude()) && (set->bottomRightLat < kRange.latitude()));
    QVERIFY((set->topleftLon < kRange.longitude()) && (set->bottomRightLon > kRange.longitude()));
    QVERIFY(set->topleftLat - set->bottomRightLat < 0.03);

    QCOMPARE(OfflineMaps::savedZoom(store, kSatellite, kRange), kZoom);
    QCOMPARE(OfflineMaps::savedZoom(store, QStringLiteral("Google Street Map"), kRange), 0);
    QCOMPARE(OfflineMaps::savedZoom(store, kSatellite, QGeoCoordinate(12.97, 77.59)), 0);
}

void OfflineMapsTest::_enlargesSavedPictures()
{
    const QTemporaryDir folder;
    QGCTileCacheDatabase database(folder.filePath(QStringLiteral("store.db")));
    QVERIFY(database.init());
    QVERIFY(database.connectDB());

    // A quarter of its own colour in each corner
    QImage picture(256, 256, QImage::Format_RGB32);
    picture.fill(Qt::black);
    for (int x = 128; x < 256; ++x) {
        for (int y = 0; y < 128; ++y) {
            picture.setPixelColor(x, y, Qt::red);
        }
    }
    QByteArray data;
    QBuffer buffer(&data);
    QVERIFY(buffer.open(QIODevice::WriteOnly));
    QVERIFY(picture.save(&buffer, "PNG"));
    QVERIFY(database.saveTile(UrlFactory::getTileHash(kSatellite, 100, 200, 10), QStringLiteral("png"), data, kSatellite,
                              QGCTileCacheDatabase::kInvalidTileSet));

    const auto colorAt = [&database](int x, int y, int zoom) {
        const auto tile = database.getEnlargedTile(UrlFactory::getTileHash(kSatellite, x, y, zoom));
        const QImage image = tile ? QImage::fromData(tile->img) : QImage();
        return (image.size() == QSize(256, 256)) ? image.pixelColor(128, 128) : QColor();
    };
    QVERIFY(colorAt(201, 400, 11).red() > 240);
    QVERIFY(colorAt(200, 400, 11).isValid());
    QVERIFY(colorAt(200, 400, 11).red() < 15);
    QVERIFY(colorAt(807, 1600, 13).red() > 240);
    QVERIFY(colorAt(807, 1607, 13).red() < 15);
    QVERIFY(!colorAt(202, 400, 11).isValid());
}

void OfflineMapsTest::_refusesUnusableMbTiles()
{
    const QTemporaryDir folder;
    QGCTileCacheDatabase database(folder.filePath(QStringLiteral("store.db")));
    QVERIFY(database.init());
    QVERIFY(database.connectDB());

    // Vector maps are compressed data, not pictures
    const QString vector = folder.filePath(QStringLiteral("vector.mbtiles"));
    QVERIFY(writeMbTiles(vector, kRange, QByteArray("\x1F\x8B\x08\x00", 4) + QByteArray(50, 'v')));
    const DatabaseResult result = database.importMbTiles(vector, kSatellite, nullptr);
    QVERIFY(!result.success);
    QVERIFY(result.errorString.contains(QStringLiteral("Vector")));
    // Nothing of it stays
    QCOMPARE(database.getTileSets().size(), 1);

    const QString good = folder.filePath(QStringLiteral("good.mbtiles"));
    QVERIFY(writeMbTiles(good, kRange, jpeg()));
    ignoreLogMessage("QtLocationPlugin.QGCMapUrlEngine", QtWarningMsg, QRegularExpression("type not found"));
    QVERIFY(!database.importMbTiles(good, QStringLiteral("No such map"), nullptr).success);
}

void OfflineMapsTest::_keepsPacksThroughExportAndPruning()
{
    const QTemporaryDir folder;
    const QString file = folder.filePath(QStringLiteral("supplier.mbtiles"));
    const QString pack = folder.filePath(QStringLiteral("stick.qgctiledb"));
    QVERIFY(writeMbTiles(file, kRange, jpeg()));
    {
        QGCTileCacheDatabase source(folder.filePath(QStringLiteral("source.db")));
        QVERIFY(source.init());
        QVERIFY(source.connectDB());
        QVERIFY(source.importMbTiles(file, kSatellite, nullptr).success);
        QList<TileSetRecord> sets = source.getTileSets();
        sets.removeIf([](const TileSetRecord& record) { return record.defaultSet; });
        QCOMPARE(sets.size(), 1);
        QVERIFY(source.exportSets(sets, pack, nullptr).success);
    }

    const QString store = folder.filePath(QStringLiteral("other.db"));
    QGCTileCacheDatabase target(store);
    QVERIFY(target.init());
    QVERIFY(target.connectDB());
    const QString seen = UrlFactory::getTileHash(kSatellite, 1, 1, 5);
    QVERIFY(target.saveTile(seen, QStringLiteral("jpg"), jpeg(), kSatellite, QGCTileCacheDatabase::kInvalidTileSet));
    const DatabaseResult result = target.importSetsMerge(pack, nullptr);
    QVERIFY2(result.success, qPrintable(result.errorString));
    QCOMPARE(target.getTileSets().size(), 2);
    QCOMPARE(OfflineMaps::savedZoom(store, kSatellite, kRange), kZoom);

    // Making room removes places that were only looked at
    QVERIFY(target.pruneCache(1000000));
    QVERIFY(!target.findTile(seen).has_value());
    QCOMPARE(OfflineMaps::savedZoom(store, kSatellite, kRange), kZoom);
}

void OfflineMapsTest::_estimatesAndRefusesDownload()
{
    const QVariantMap area = OfflineMaps::area(kRange, 20, 20);
    const QGeoCoordinate north(area["north"].toDouble(), kRange.longitude());
    QVERIFY(qAbs(kRange.distanceTo(north) - 10000.) < 5.);
    const quint64 one = OfflineMaps::estimate({kSatellite}, area, 16)["count"].toULongLong();
    // 20 km at 610 m x 0.93 for each picture, and a third more for the levels above
    QVERIFY2((one > 1600) && (one < 2300), qPrintable(QString::number(one)));
    QCOMPARE(OfflineMaps::estimate({kSatellite, kSatellite}, area, 16)["count"].toULongLong(), one * 2);

    const bool before = QGCNetworkHelper::isOfflineOnlyMode();
    const auto restore = qScopeGuard([before]() { QGCNetworkHelper::setOfflineOnlyMode(before); });
    QGCNetworkHelper::setOfflineOnlyMode(true);
    QVERIFY(!OfflineMaps::download(QStringLiteral("Range"), {kSatellite}, area, 16, true).isEmpty());
}

UT_REGISTER_TEST(OfflineMapsTest, TestLabel::Integration, TestLabel::Vehicle)
