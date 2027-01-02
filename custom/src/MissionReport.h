#pragma once

#include <optional>

#include <QtCore/QDateTime>
#include <QtCore/QList>
#include <QtCore/QObject>
#include <QtCore/QStringList>
#include <QtCore/QThreadPool>
#include <QtGui/QImage>
#include <QtPositioning/QGeoCoordinate>

/// Makes a PDF of the last flight from the files this app has saved: the path, the readings, the photos and the logs
class MissionReport : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)

public:
    struct Point
    {
        QDateTime time;
        QGeoCoordinate place;   ///< Invalid without a GPS position
    };

    struct Flight
    {
        QString file;
        QDateTime start;
        QDateTime end;
        QList<Point> path;
        QStringList modes;
        double distanceM = 0.;
        // NaN if the drone did not send it
        double highestM = qQNaN();
        double fastestMps = qQNaN();
        double startPercent = qQNaN();
        double endPercent = qQNaN();
        double lowestV = qQNaN();
        double usedMah = qQNaN();
    };

    struct Photo
    {
        QString name;
        QString file;           ///< Empty if the photo is not on this computer
        QDateTime time;
        QGeoCoordinate place;
    };

    struct Folders
    {
        QString telemetry;
        QString photos;
        QString videos;
        QString logs;
    };

    explicit MissionReport(QObject* parent = nullptr);
    ~MissionReport() override;

    static MissionReport* instance();

    [[nodiscard]] bool busy() const { return _busy; }

    /// Makes the report of the last flight in the background, then emits finished()
    Q_INVOKABLE void make();
    Q_INVOKABLE static void open(const QString& file);

    [[nodiscard]] static std::optional<Flight> lastFlight(const QString& telemetryFolder);
    [[nodiscard]] static QList<Photo> photosOf(const Flight& flight, const QString& photoFolder);
    /// Logs and videos of this computer from the time of the flight
    [[nodiscard]] static QStringList filesOf(const Flight& flight, const Folders& folders);
    [[nodiscard]] static QImage drawPath(const Flight& flight, const QList<Photo>& photos);
    /// @param system CoordinateDisplay::System
    [[nodiscard]] static bool write(const QString& file, const Flight& flight, const Folders& folders, int system);

signals:
    void busyChanged();
    /// @param file Empty if there is no report, then the text says why
    void finished(const QString& file, const QString& error);

private:
    QThreadPool _pool;
    bool _busy = false;
};
