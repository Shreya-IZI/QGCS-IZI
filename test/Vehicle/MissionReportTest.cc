#include "MissionReportTest.h"

#include <cmath>

#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QTemporaryDir>
#include <QtCore/QtEndian>
#include <QtGui/QImage>
#include <QtTest/QTest>

#include "CoordinateDisplay.h"
#include "MissionReport.h"

UT_REGISTER_TEST(MissionReportTest, TestLabel::Unit)

namespace {

const QDateTime kStart(QDate(2026, 12, 29), QTime(9, 50, 0), QTimeZone::UTC);

QString stamp(const QDateTime& time)
{
    return time.toUTC().toString(QStringLiteral("yyyy-MM-ddTHH:mm:ss.zzzZ"));
}

bool save(const QString& path, const QString& text)
{
    QFile file(path);
    return QDir().mkpath(QFileInfo(path).path()) && file.open(QIODevice::WriteOnly) && file.write(text.toUtf8()) > 0;
}

const QString kHeader = QStringLiteral("Timestamp,Event,FlightMode,Armed,Latitude_deg,Longitude_deg,AltAMSL_m,AltRel_m,"
                                       "GroundSpeed_mps,BatteryVoltage_V,BatteryPercent,BatteryConsumed_mAh\n");

/// One line each second, to the north
QString lines(const QDateTime& from, int seconds, bool armed, bool withReadings = true)
{
    QString text;
    for (int i = 0; i <= seconds; ++i) {
        text += withReadings ? QStringLiteral("%1,TELEMETRY,Auto,%2,%3,87.0,50,%4,8.5,%5,%6,%7\n")
                                   .arg(stamp(from.addSecs(i))).arg(armed ? 1 : 0).arg(21.5 + i * .0001, 0, 'f', 7)
                                   .arg(i).arg(50. - i * .01).arg(90 - i / 10).arg(1000 + i * 10)
                             : QStringLiteral("%1,TELEMETRY,Loiter,%2,N/A,N/A,N/A,N/A,N/A,N/A,N/A,N/A\n")
                                   .arg(stamp(from.addSecs(i))).arg(armed ? 1 : 0);
    }
    return text;
}

}  // namespace

void MissionReportTest::_findsLastFlight()
{
    const QTemporaryDir folder;
    QVERIFY(save(folder.filePath(QStringLiteral("2026-12-29_09-45-00_vehicle1_chandipur_telemetry.csv")),
                 kHeader + lines(kStart.addSecs(-60), 50, false) + lines(kStart, 60, true) +
                     lines(kStart.addSecs(61), 30, false)));
    // Later, but never flew
    QVERIFY(save(folder.filePath(QStringLiteral("2026-12-30_09-45-00_vehicle1_chandipur_telemetry.csv")),
                 kHeader + lines(kStart.addDays(1), 30, false)));

    const auto flight = MissionReport::lastFlight(folder.path());
    QVERIFY(flight);
    QCOMPARE(flight->start, kStart);
    QCOMPARE(flight->end, kStart.addSecs(60));
    QCOMPARE(flight->modes, QStringList{QStringLiteral("Auto")});
    QCOMPARE(flight->path.size(), 61);
    // 0.006 degrees to the north
    QCOMPARE_LT(std::abs(flight->distanceM - 667.), 3.);
    QCOMPARE(flight->highestM, 60.);
    QCOMPARE(flight->fastestMps, 8.5);
    QCOMPARE(flight->startPercent, 90.);
    QCOMPARE(flight->endPercent, 84.);
    QCOMPARE(flight->lowestV, 49.4);
    QCOMPARE(flight->usedMah, 600.);
}

void MissionReportTest::_separatesFlights()
{
    const QTemporaryDir folder;
    QVERIFY(!MissionReport::lastFlight(folder.path()));
    const QDateTime second = kStart.addSecs(300);
    QVERIFY(save(folder.filePath(QStringLiteral("2026-12-29_09-45-00_vehicle1_chandipur_telemetry.csv")),
                 // The last one only switched the motors on for a moment
                 kHeader + lines(kStart, 60, true) + lines(second, 20, true) + lines(second.addSecs(50), 20, true) +
                     lines(second.addSecs(600), 3, true)));
    const auto flight = MissionReport::lastFlight(folder.path());
    QVERIFY(flight);
    QCOMPARE(flight->start, second);
    QCOMPARE(flight->end, second.addSecs(70));
}

void MissionReportTest::_knowsMissingReadings()
{
    const QTemporaryDir folder;
    QVERIFY(save(folder.filePath(QStringLiteral("2026-12-29_09-45-00_vehicle1_chandipur_telemetry.csv")),
                 kHeader + lines(kStart, 60, true, false)));
    const auto flight = MissionReport::lastFlight(folder.path());
    QVERIFY(flight);
    QVERIFY(flight->path.isEmpty());
    QVERIFY(std::isnan(flight->highestM));
    QVERIFY(std::isnan(flight->lowestV));
    QVERIFY(std::isnan(flight->startPercent));
    QVERIFY(MissionReport::drawPath(*flight, {}).isNull());
}

void MissionReportTest::_findsPhotos()
{
    const QTemporaryDir folder;
    const QString columns = QStringLiteral("Timestamp,Filename,Latitude_deg,Longitude_deg\n");
    QVERIFY(save(folder.filePath(QStringLiteral("snapshots_metadata.csv")),
                 columns + stamp(kStart.addSecs(20)) + QStringLiteral(",ON_CARD,N/A,N/A\n") +
                     stamp(kStart.addSecs(10)) + QStringLiteral(",near.jpg,21.6,87.1\n") +
                     stamp(kStart.addSecs(3600)) + QStringLiteral(",later.jpg,21.6,87.1\n")));
    QVERIFY(save(folder.filePath(QStringLiteral("near.jpg")), QStringLiteral("x")));
    const QString mission = folder.filePath(QStringLiteral("Missions/One/"));
    QVERIFY(save(mission + QStringLiteral("geotags.csv"),
                 QStringLiteral("Filename,TimestampUTC,Latitude_deg,Longitude_deg,Notes\nIMG_0001.jpg,") +
                     stamp(kStart.addSecs(30)) + QStringLiteral(",0.000000,0.000000,\"a, b\"\n")));
    QVERIFY(save(mission + QStringLiteral("IMG_0001.jpg"), QStringLiteral("x")));

    MissionReport::Flight flight;
    flight.start = kStart;
    flight.end = kStart.addSecs(60);
    flight.path = {{kStart.addSecs(20), QGeoCoordinate(21.5, 87.)}};
    const QList<MissionReport::Photo> photos = MissionReport::photosOf(flight, folder.path());
    QCOMPARE(photos.size(), 3);
    QCOMPARE(photos.at(0).name, QStringLiteral("near.jpg"));
    QCOMPARE(photos.at(0).place, QGeoCoordinate(21.6, 87.1));
    QVERIFY(!photos.at(0).file.isEmpty());
    // On the camera's card: the place comes from the path
    QVERIFY(photos.at(1).file.isEmpty());
    QCOMPARE(photos.at(1).place, QGeoCoordinate(21.5, 87.));
    // Zeros are not a place
    QVERIFY(!photos.at(2).file.isEmpty());
    QVERIFY(!photos.at(2).place.isValid());
}

void MissionReportTest::_findsFiles()
{
    const QTemporaryDir folder;
    MissionReport::Flight flight;
    flight.file = folder.filePath(QStringLiteral("flight.csv"));
    flight.start = kStart;
    flight.end = kStart.addSecs(600);
    const auto add = [&folder](const QString& type, const QDateTime& started, const QDateTime& changed) {
        // The app names recordings of messages when it closes them
        const QDateTime named = type == QStringLiteral(".tlog") ? changed : started;
        QByteArray content(8, 'x');
        qToBigEndian<quint64>(started.toMSecsSinceEpoch() * 1000, content.data());
        const QString name = named.toLocalTime().toString(QStringLiteral("yyyy-MM-dd HH-mm-ss"));
        const QString path = folder.filePath(name + type);
        QFile file(path);
        return file.open(QIODevice::WriteOnly) && file.write(content) == content.size() && file.flush() &&
                       file.setFileTime(changed, QFileDevice::FileModificationTime)
                   ? path
                   : QString();
    };
    const QString telemetry = add(QStringLiteral(".tlog"), kStart.addSecs(-300), kStart.addSecs(900));
    const QString before = add(QStringLiteral(".tlog"), kStart.addSecs(-900), kStart.addSecs(-400));
    const QString onboard = add(QStringLiteral(".bin"), kStart.addSecs(5), kStart.addDays(1));
    const QString olderOnboard = add(QStringLiteral(".bin"), kStart.addDays(-1), kStart.addDays(1));
    QVERIFY(!telemetry.isEmpty() && !before.isEmpty() && !onboard.isEmpty() && !olderOnboard.isEmpty());
    QCOMPARE(MissionReport::filesOf(flight, {folder.path(), QString(), folder.path(), folder.path()}),
             (QStringList{flight.file, telemetry, onboard}));
}

void MissionReportTest::_writesPdf()
{
    const QTemporaryDir folder;
    const QString file = folder.filePath(QStringLiteral("2026-12-29_09-45-00_vehicle1_chandipur_telemetry.csv"));
    QVERIFY(save(file, kHeader + lines(kStart, 60, true)));
    QImage picture(640, 360, QImage::Format_RGB32);
    picture.fill(Qt::darkGreen);
    QVERIFY(picture.save(folder.filePath(QStringLiteral("one.jpg"))));
    QVERIFY(save(folder.filePath(QStringLiteral("snapshots_metadata.csv")),
                 QStringLiteral("Timestamp,Filename,Latitude_deg,Longitude_deg\n") + stamp(kStart.addSecs(10)) +
                     QStringLiteral(",one.jpg,21.501,87.0\n")));
    const auto flight = MissionReport::lastFlight(folder.path());
    QVERIFY(flight);
    QVERIFY(!MissionReport::drawPath(*flight, {}).isNull());
    const QString report = folder.filePath(QStringLiteral("report.pdf"));
    QVERIFY(MissionReport::write(report, *flight, {folder.path(), folder.path(), folder.path(), folder.path()},
                                 CoordinateDisplay::Utm));
    QFile pdf(report);
    QVERIFY(pdf.open(QIODevice::ReadOnly));
    QVERIFY(pdf.read(5) == "%PDF-");
    QVERIFY(!MissionReport::write(folder.filePath(QStringLiteral("none/report.pdf")), *flight, {}, 0));
}
