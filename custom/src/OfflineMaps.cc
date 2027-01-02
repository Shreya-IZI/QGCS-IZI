#include "OfflineMaps.h"

#include <algorithm>

#include <QtCore/QApplicationStatic>
#include <QtCore/QFile>
#include <QtCore/QFileInfo>
#include <QtSql/QSqlDatabase>
#include <QtSql/QSqlQuery>

#include "FlightMapSettings.h"
#include "GeoTiff.h"
#include "MultiVehicleManager.h"
#include "QGCGeoBoundingCube.h"
#include "QGCLoggingCategory.h"
#include "QGCMapEngineManager.h"
#include "QGCMapUrlEngine.h"
#include "QGCNetworkHelper.h"
#include "QGCSqlHelper.h"
#include "QGeoFileTileCacheQGC.h"
#include "QmlObjectListModel.h"
#include "SettingsManager.h"
#include "Vehicle.h"
#include "VisualMissionItem.h"

QGC_LOGGING_CATEGORY(OfflineMapsLog, "Company.OfflineMaps")

Q_APPLICATION_STATIC(OfflineMaps, _offlineMapsInstance);

namespace {

constexpr int kMinZoom = 3;
constexpr int kMaxZoom = 20;

int savedZoomIn(QSqlQuery& query, const QString& map, const QGeoCoordinate& place)
{
    for (int zoom = kMaxZoom; zoom >= kMinZoom; --zoom) {
        query.addBindValue(UrlFactory::getTileHash(map, UrlFactory::long2tileX(map, place.longitude(), zoom),
                                                   UrlFactory::lat2tileY(map, place.latitude(), zoom), zoom));
        if (query.exec() && query.next()) {
            query.finish();
            return zoom;
        }
    }
    return 0;
}

bool prepare(QSqlQuery& query)
{
    return query.prepare(QStringLiteral("SELECT 1 FROM Tiles WHERE hash = ?"));
}

}  // namespace

OfflineMaps* OfflineMaps::instance()
{
    return _offlineMapsInstance();
}

OfflineMaps::OfflineMaps(QObject* parent) : QObject(parent)
{
    _pool.setMaxThreadCount(1);
    _picturePool.setMaxThreadCount(1);
}

OfflineMaps::~OfflineMaps()
{
    _stop = true;
    (void) _pool.waitForDone();
    (void) _picturePool.waitForDone();
}

QStringList OfflineMaps::kinds()
{
    return {QStringLiteral("Google Street Map"), QStringLiteral("Google Satellite"), QStringLiteral("Google Hybrid")};
}

QString OfflineMaps::warning() const
{
    if (!QGCNetworkHelper::isOfflineOnlyMode()) {
        return QString();
    }
    QStringList parts;
    if ((_droneZoom >= 0) && (_droneZoom < neededZoom())) {
        parts.append(tr("where the drone is"));
    }
    if (_missionMissing > 0) {
        parts.append(tr("for %1 of %2 places of the mission").arg(_missionMissing).arg(_missionPlaces));
    }
    return parts.isEmpty() ? QString() : tr("No detailed map saved %1").arg(parts.join(tr(" and ")));
}

int OfflineMaps::savedZoom(const QString& database, const QString& map, const QGeoCoordinate& place)
{
    const QGCSqlHelper::ScopedConnection connection(database, true, QStringLiteral("OfflineMaps"));
    if (!connection.isValid()) {
        return 0;
    }
    QSqlQuery query(connection.database());
    return prepare(query) ? savedZoomIn(query, map, place) : 0;
}

QList<QGeoCoordinate> OfflineMaps::placesOf(QmlObjectListModel* missionItems)
{
    QList<QGeoCoordinate> places;
    QGeoCoordinate last;
    const auto flyTo = [&places, &last](const QGeoCoordinate& next) {
        if (!next.isValid() || (next == last)) {
            return;
        }
        constexpr double kStepM = 500.;
        constexpr double kFarthestM = 200000.;
        const double distance = last.isValid() ? last.distanceTo(next) : 0.;
        if (distance < kFarthestM) {
            for (double done = kStepM; done < distance; done += kStepM) {
                places.append(last.atDistanceAndAzimuth(done, last.azimuthTo(next)));
            }
        }
        places.append(next);
        last = next;
    };
    for (int i = 0; missionItems && (i < missionItems->count()); ++i) {
        auto* const item = missionItems->value<VisualMissionItem*>(i);
        // The first item holds the settings of the mission
        if (!item || (i == 0) || !item->specifiesCoordinate()) {
            continue;
        }
        flyTo(item->coordinate());
        if (!item->isSimpleItem()) {
            const QGCGeoBoundingCube* const bounds = item->boundingCube();
            if (bounds && bounds->isValid()) {
                const QGeoCoordinate northWest = bounds->pointNW;
                const QGeoCoordinate southEast = bounds->pointSE;
                flyTo(QGeoCoordinate(northWest.latitude(), northWest.longitude()));
                flyTo(QGeoCoordinate(northWest.latitude(), southEast.longitude()));
                flyTo(QGeoCoordinate(southEast.latitude(), southEast.longitude()));
                flyTo(QGeoCoordinate(southEast.latitude(), northWest.longitude()));
            }
        }
        flyTo(item->exitCoordinate());
    }
    return places;
}

void OfflineMaps::check(QmlObjectListModel* missionItems)
{
    if (_checking) {
        return;
    }
    _checking = true;
    FlightMapSettings* const settings = SettingsManager::instance()->flightMapSettings();
    const QString map = settings->mapProvider()->rawValue().toString() + QLatin1Char(' ') +
                        settings->mapType()->rawValue().toString();
    Vehicle* const vehicle = MultiVehicleManager::instance()->activeVehicle();
    const QGeoCoordinate drone = vehicle ? vehicle->coordinate() : QGeoCoordinate();
    const QList<QGeoCoordinate> places = placesOf(missionItems);
    const QString database = QGeoFileTileCacheQGC::getDatabaseFilePath();

    _pool.start([this, map, drone, places, database]() {
        int droneZoom = drone.isValid() ? 0 : -1;
        int missing = static_cast<int>(places.size());
        if (QFile::exists(database)) {
            const QGCSqlHelper::ScopedConnection connection(database, true, QStringLiteral("OfflineMaps"));
            QSqlQuery query(connection.database());
            if (connection.isValid() && prepare(query)) {
                if (drone.isValid()) {
                    droneZoom = savedZoomIn(query, map, drone);
                }
                missing = static_cast<int>(std::ranges::count_if(places, [&query, &map](const QGeoCoordinate& place) {
                    return savedZoomIn(query, map, place) < neededZoom();
                }));
            }
        }
        (void) QMetaObject::invokeMethod(this, [this, map, droneZoom, missing, count = places.size()]() {
            _checking = false;
            _currentMap = map;
            _droneZoom = droneZoom;
            _missionPlaces = static_cast<int>(count);
            _missionMissing = missing;
            emit checked();
        }, Qt::QueuedConnection);
    });
}

QVariantMap OfflineMaps::area(const QGeoCoordinate& centre, double widthKm, double heightKm)
{
    constexpr double kHalfKmToM = 500.;
    return {{QStringLiteral("north"), centre.atDistanceAndAzimuth(heightKm * kHalfKmToM, 0).latitude()},
            {QStringLiteral("east"), centre.atDistanceAndAzimuth(widthKm * kHalfKmToM, 90).longitude()},
            {QStringLiteral("south"), centre.atDistanceAndAzimuth(heightKm * kHalfKmToM, 180).latitude()},
            {QStringLiteral("west"), centre.atDistanceAndAzimuth(widthKm * kHalfKmToM, 270).longitude()}};
}

QVariantMap OfflineMaps::estimate(const QStringList& maps, const QVariantMap& area, int maxZoom)
{
    QGCTileSet total;
    for (const QString& map : maps) {
        for (int zoom = kMinZoom; zoom <= maxZoom; ++zoom) {
            total += UrlFactory::getTileCount(zoom, area[QStringLiteral("west")].toDouble(),
                                              area[QStringLiteral("north")].toDouble(),
                                              area[QStringLiteral("east")].toDouble(),
                                              area[QStringLiteral("south")].toDouble(), map);
        }
    }
    return {{QStringLiteral("count"), total.tileCount}, {QStringLiteral("bytes"), total.tileSize}};
}

QString OfflineMaps::download(const QString& name, const QStringList& maps, const QVariantMap& area, int maxZoom,
                              bool heights)
{
    if (QGCNetworkHelper::isOfflineOnlyMode()) {
        return tr("The internet lock is on. Save maps on a computer that may use the internet.");
    }
    if (name.trimmed().isEmpty() || maps.isEmpty()) {
        return tr("Enter a name and choose at least one map.");
    }
    QGCMapEngineManager* const manager = QGCMapEngineManager::instance();
    QStringList names;
    for (const QString& map : maps) {
        names.append(name.trimmed() + QStringLiteral(" - ") + map.section(QLatin1Char(' '), 1));
        if (manager->findName(names.last()) || manager->findName(names.last() + QStringLiteral(" Elevation"))) {
            return tr("A map with this name is already saved. Choose another name.");
        }
    }
    for (qsizetype i = 0; i < maps.size(); ++i) {
        // The heights are the same for every map
        (void) manager->setProperty("fetchElevation", heights && (i == 0));
        manager->updateForCurrentView(area[QStringLiteral("west")].toDouble(), area[QStringLiteral("north")].toDouble(),
                                      area[QStringLiteral("east")].toDouble(), area[QStringLiteral("south")].toDouble(),
                                      kMinZoom, maxZoom, maps.at(i));
        manager->startDownload(names.at(i), maps.at(i));
    }
    return QString();
}

void OfflineMaps::_setPictureProgress(int percent)
{
    if (percent != _pictureProgress) {
        _pictureProgress = percent;
        emit pictureProgressChanged();
    }
}

void OfflineMaps::importGeoTiff(const QString& file, const QString& map)
{
    if (_pictureProgress >= 0) {
        return;
    }
    _pictureFolder = std::make_unique<QTemporaryDir>();
    if (!_pictureFolder->isValid()) {
        emit pictureFinished(tr("The map cannot be saved. Is the disk full?"));
        return;
    }
    _setPictureProgress(0);
    const QString result = _pictureFolder->filePath(QStringLiteral("picture.mbtiles"));
    const QString saved = QGeoFileTileCacheQGC::getDatabaseFilePath();

    _picturePool.start([this, file, map, result, saved]() {
        QString error;
        {
            std::unique_ptr<QGCSqlHelper::ScopedConnection> connection;
            if (QFile::exists(saved)) {
                connection = std::make_unique<QGCSqlHelper::ScopedConnection>(saved, true, QStringLiteral("GeoTiff"));
            }
            QSqlQuery query(connection ? connection->database() : QSqlDatabase());
            const bool hasSaved = connection && connection->isValid() &&
                                  query.prepare(QStringLiteral("SELECT tile FROM Tiles WHERE hash = ?"));
            const auto background = [&query, &map, hasSaved](int x, int y, int zoom) {
                QByteArray picture;
                if (hasSaved) {
                    query.addBindValue(UrlFactory::getTileHash(map, x, y, zoom));
                    if (query.exec() && query.next()) {
                        picture = query.value(0).toByteArray();
                    }
                    query.finish();
                }
                return picture;
            };
            const auto progress = [this, last = -1](int percent) mutable {
                if (percent != last) {
                    last = percent;
                    (void) QMetaObject::invokeMethod(this, [this, percent]() {
                        _setPictureProgress(percent);
                    }, Qt::QueuedConnection);
                }
                return !_stop;
            };
            error = GeoTiff(file).writeMbTiles(result, QFileInfo(file).completeBaseName(), background, progress);
        }
        (void) QMetaObject::invokeMethod(this, [this, error, result, map]() {
            _setPictureProgress(-1);
            if (error.isEmpty()) {
                QGCMapEngineManager* const manager = QGCMapEngineManager::instance();
                manager->resetAction();
                (void) manager->importSets(result, map);
            }
            emit pictureFinished(error);
        }, Qt::QueuedConnection);
    });
}
