#pragma once

#include <atomic>
#include <memory>

#include <QtCore/QObject>
#include <QtCore/QTemporaryDir>
#include <QtCore/QThreadPool>
#include <QtCore/QVariantMap>
#include <QtPositioning/QGeoCoordinate>

class QmlObjectListModel;

/// Tells which places have saved maps, and saves the maps of an area while the internet is allowed.
class OfflineMaps : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QStringList kinds            READ kinds            CONSTANT)
    Q_PROPERTY(int         neededZoom       READ neededZoom       CONSTANT)
    Q_PROPERTY(QString     currentMap       READ currentMap       NOTIFY checked)
    Q_PROPERTY(int         droneZoom        READ droneZoom        NOTIFY checked)
    Q_PROPERTY(int         missionPlaces    READ missionPlaces    NOTIFY checked)
    Q_PROPERTY(int         missionMissing   READ missionMissing   NOTIFY checked)
    Q_PROPERTY(QString     warning          READ warning          NOTIFY checked)
    Q_PROPERTY(int         pictureProgress  READ pictureProgress  NOTIFY pictureProgressChanged)

public:
    explicit OfflineMaps(QObject* parent = nullptr);
    ~OfflineMaps() override;

    static OfflineMaps* instance();

    /// Maps that the map screens can show
    [[nodiscard]] static QStringList kinds();
    /// From this detail on (about 5 m per point), streets and buildings can be told apart
    [[nodiscard]] static int neededZoom() { return 15; }

    [[nodiscard]] QString currentMap() const { return _currentMap; }
    /// Best detail saved where the drone is, 0 if there is none, -1 without a position
    [[nodiscard]] int droneZoom() const { return _droneZoom; }
    [[nodiscard]] int missionPlaces() const { return _missionPlaces; }
    [[nodiscard]] int missionMissing() const { return _missionMissing; }
    /// Empty if all is saved or the internet may be used
    [[nodiscard]] QString warning() const;

    /// Looks up the drone and the items of a mission in the background, then emits checked()
    Q_INVOKABLE void check(QmlObjectListModel* missionItems = nullptr);

    /// { north, west, south, east }
    Q_INVOKABLE static QVariantMap area(const QGeoCoordinate& centre, double widthKm, double heightKm);
    /// { count, bytes } of the pictures for these maps, from the whole world down to this detail
    Q_INVOKABLE static QVariantMap estimate(const QStringList& maps, const QVariantMap& area, int maxZoom);
    /// Returns an empty string or why it did not start. The sets appear in QGCMapEngineManager.
    Q_INVOKABLE static QString download(const QString& name, const QStringList& maps, const QVariantMap& area,
                                        int maxZoom, bool heights);

    /// Percentage while a GeoTIFF is cut into map squares, otherwise -1
    [[nodiscard]] int pictureProgress() const { return _pictureProgress; }
    /// Makes a GeoTIFF part of this map. The import of QGCMapEngineManager follows if it worked.
    Q_INVOKABLE void importGeoTiff(const QString& file, const QString& map);

    /// Best detail of this map saved for a place, 0 if there is none
    [[nodiscard]] static int savedZoom(const QString& database, const QString& map, const QGeoCoordinate& place);
    /// The items and points on the way between them
    [[nodiscard]] static QList<QGeoCoordinate> placesOf(QmlObjectListModel* missionItems);

signals:
    void checked();
    void pictureProgressChanged();
    /// @param error Empty if it worked
    void pictureFinished(const QString& error);

private:
    void _setPictureProgress(int percent);

    QThreadPool _pool;
    QThreadPool _picturePool;
    std::unique_ptr<QTemporaryDir> _pictureFolder;  ///< Kept until the next one: the import reads from it later
    std::atomic_bool _stop = false;
    int _pictureProgress = -1;
    bool _checking = false;
    QString _currentMap;
    int _droneZoom = -1;
    int _missionPlaces = 0;
    int _missionMissing = 0;
};
