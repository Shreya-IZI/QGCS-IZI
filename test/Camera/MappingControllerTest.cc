#include "MappingControllerTest.h"

#include <QtCore/QFile>
#include <QtCore/QSettings>
#include <QtTest/QSignalSpy>
#include <QtTest/QTest>

#include <cmath>

#include "AppSettings.h"
#include "ImageAcquisitionManager.h"
#include "MappingController.h"
#include "SettingsManager.h"

UT_REGISTER_TEST(MappingControllerTest, TestLabel::Unit)

namespace {
using State = MappingController::State;
using Mode = MappingController::Mode;

const QGeoCoordinate kStart(21.44, 87.02, 60.0);
}  // namespace

/// Stands in for drone and camera
#define FAKE_FLIGHT(mapping)                                                                    \
    MappingController mapping;                                                                  \
    MappingController::Status status;                                                           \
    status.drone = status.payloadCamera = status.gimbal = true;                                 \
    status.position = kStart;                                                                   \
    status.heightM = 50.0;                                                                      \
    status.hfovDeg = 66.4;                                                                      \
    status.tiltDeg = 0.0;                                                                       \
    int aims = 0;                                                                               \
    int droneStops = 0;                                                                         \
    QList<QGeoCoordinate> photos;                                                               \
    QList<bool> toldDrone;                                                                      \
    mapping._readStatus = [&]() { return status; };                                             \
    mapping._pointDown = [&]() { ++aims; };                                                     \
    mapping._stopDroneTrigger = [&]() { ++droneStops; };                                        \
    mapping._takePhoto = [&](const QGeoCoordinate& position, bool droneLog) {                   \
        photos.append(position);                                                                \
        toldDrone.append(droneLog);                                                             \
        return QString();                                                                       \
    };                                                                                          \
    Q_UNUSED(aims) Q_UNUSED(droneStops)

void MappingControllerTest::init()
{
    UnitTest::init();
    QSettings().remove("Company_Mapping");
    _saveDir = std::make_unique<QTemporaryDir>();
    QVERIFY(_saveDir->isValid());
    Fact* const savePath = SettingsManager::instance()->appSettings()->savePath();
    _previousSavePath = savePath->rawValue();
    savePath->setRawValue(_saveDir->path());
}

void MappingControllerTest::cleanup()
{
    ImageAcquisitionManager::instance()->setMappingActive(false);
    SettingsManager::instance()->appSettings()->savePath()->setRawValue(_previousSavePath);
    QSettings().remove("Company_Mapping");
    UnitTest::cleanup();
}

void MappingControllerTest::_spacingFollowsHeightAndOverlap()
{
    FAKE_FLIGHT(mapping);
    mapping.refresh();
    // 2 * 50 m * tan(33.2 deg) * 9 / 16 = 36.8 m of ground, a quarter of it new
    QVERIFY2(std::abs(mapping.spacingM() - 9.2) < 0.05, qPrintable(QString::number(mapping.spacingM())));
    QVERIFY(std::abs(mapping.maxSpeedMps() - 4.6) < 0.05);
    mapping.setOverlapPct(50);
    QVERIFY(std::abs(mapping.spacingM() - 18.4) < 0.1);
    // Zoomed in
    status.hfovDeg = 22.8;
    mapping.refresh();
    QVERIFY(mapping.spacingM() < 6.0);
    status.heightM = 1.0;
    mapping.refresh();
    QVERIFY(std::isnan(mapping.spacingM()));
    mapping.setOverlapPct(500);
    QCOMPARE(mapping.overlapPct(), 95);
    mapping.setCameraPauseSec(qQNaN());
    QCOMPARE(mapping.cameraPauseSec(), 2.0);
}

void MappingControllerTest::_pointsDownThenPhotographsByDistance()
{
    FAKE_FLIGHT(mapping);
    mapping.setCameraPauseSec(0.5);
    QCOMPARE(mapping.start(), QString());
    QCOMPARE(mapping.state(), State::Aiming);
    QCOMPARE(aims, 1);
    QTest::qWait(300);
    QVERIFY(photos.isEmpty());
    status.tiltDeg = -89.5;
    QTRY_COMPARE_WITH_TIMEOUT(mapping.state(), State::Running, 1000);
    QTRY_COMPARE_WITH_TIMEOUT(photos.size(), 1, 1000);

    status.position = kStart.atDistanceAndAzimuth(8.0, 45.0);
    QTest::qWait(700);
    QCOMPARE(photos.size(), 1);
    QVERIFY(std::abs(mapping.nextPhotoM() - 1.2) < 0.1);
    status.position = kStart.atDistanceAndAzimuth(9.4, 45.0);
    QTRY_COMPARE_WITH_TIMEOUT(photos.size(), 2, 1000);
    QCOMPARE(photos.last(), status.position);
    QCOMPARE(mapping.missedCount(), 0);
    // Standing still
    QTest::qWait(700);
    QCOMPARE(photos.size(), 2);
    QCOMPARE(toldDrone, QList<bool>({true, true}));

    mapping.stop();
    QCOMPARE(mapping.state(), State::Idle);
    // The drone was never told to trigger by itself
    QCOMPARE(droneStops, 0);
    status.position = kStart.atDistanceAndAzimuth(50.0, 45.0);
    QTest::qWait(300);
    QCOMPARE(photos.size(), 2);
}

void MappingControllerTest::_countsWhatACameraMisses()
{
    FAKE_FLIGHT(mapping);
    status.tiltDeg = -90.0;
    status.speedMps = 20.0;
    mapping.setCameraPauseSec(1.0);
    QCOMPARE(mapping.start(), QString());
    QTRY_COMPARE_WITH_TIMEOUT(photos.size(), 1, 1000);
    QVERIFY(mapping.tooFast());
    QVERIFY(!mapping.message().isEmpty());
    // Three spacings while the camera is busy
    status.position = kStart.atDistanceAndAzimuth(27.8, 0.0);
    QTest::qWait(400);
    QCOMPARE(photos.size(), 1);
    QTRY_COMPARE_WITH_TIMEOUT(photos.size(), 2, 1500);
    QCOMPARE(mapping.missedCount(), 2);
    // Refused by the camera
    QCOMPARE(mapping.photoCount(), 2);
    mapping._onPhotoResult(false);
    QCOMPARE(mapping.photoCount(), 1);
    QCOMPARE(mapping.missedCount(), 3);
    mapping.stop();
}

void MappingControllerTest::_pausesWhenPhotosAreUseless()
{
    FAKE_FLIGHT(mapping);
    status.tiltDeg = -90.0;
    mapping.setCameraPauseSec(0.5);
    QCOMPARE(mapping.start(), QString());
    QTRY_COMPARE_WITH_TIMEOUT(photos.size(), 1, 1000);
    QSignalSpy notices(&mapping, &MappingController::notice);

    const MappingController::Status good = status;
    const auto checkPause = [&](bool cameraMoved) {
        QTRY_COMPARE_WITH_TIMEOUT(mapping.state(), State::Paused, 1000);
        QCOMPARE(mapping.cameraMoved(), cameraMoved);
        QVERIFY(!mapping.message().isEmpty());
        QCOMPARE(notices.count(), 1);
        const qsizetype before = photos.size();
        QTest::qWait(600);
        QCOMPARE(photos.size(), before);
        QCOMPARE(notices.count(), 1);
        status = good;
        QTRY_COMPARE_WITH_TIMEOUT(mapping.state(), State::Running, 1000);
        notices.clear();
    };
    status.tiltDeg = -60.0;
    checkPause(true);
    status.tiltDeg = qQNaN();
    checkPause(true);
    status.payloadCamera = false;
    checkPause(false);
    status.position = {};
    checkPause(false);
    status.droneLinkLost = true;
    checkPause(false);

    // Pointing down again on request
    status.tiltDeg = -60.0;
    QTRY_VERIFY_WITH_TIMEOUT(mapping.cameraMoved(), 1000);
    mapping.aimDown();
    QCOMPARE(aims, 2);
    QCOMPARE(mapping.state(), State::Aiming);

    // The other station took the camera
    status.cameraAllowed = false;
    QTRY_COMPARE_WITH_TIMEOUT(mapping.state(), State::Idle, 1000);
}

void MappingControllerTest::_followsSurveyPoints()
{
    FAKE_FLIGHT(mapping);
    status.tiltDeg = -90.0;
    mapping.setMode(Mode::Survey);
    mapping.setCameraPauseSec(0.5);
    QCOMPARE(mapping.start(), QString());
    QTRY_COMPARE_WITH_TIMEOUT(mapping.state(), State::Running, 1000);
    QTest::qWait(300);
    QVERIFY(photos.isEmpty());

    const QGeoCoordinate point = kStart.atDistanceAndAzimuth(30.0, 90.0);
    mapping._photoPoint(point);
    QCOMPARE(photos, QList<QGeoCoordinate>({point}));
    // Would make the drone report another point
    QCOMPARE(toldDrone, QList<bool>({false}));
    mapping._photoPoint(point);
    QCOMPARE(photos.size(), 1);
    QCOMPARE(mapping.missedCount(), 1);
    mapping.stop();
    QCOMPARE(droneStops, 1);
}

void MappingControllerTest::_timeModeNeedsNoPosition()
{
    FAKE_FLIGHT(mapping);
    status.tiltDeg = -90.0;
    status.position = {};
    status.drone = false;
    mapping.setMode(Mode::Time);
    mapping.setCameraPauseSec(0.5);
    mapping.setIntervalSec(0.6);
    QCOMPARE(mapping.start(), QString());
    QTRY_VERIFY_WITH_TIMEOUT(photos.size() >= 3, 3000);
    mapping.stop();
}

void MappingControllerTest::_refusesToStart()
{
    FAKE_FLIGHT(mapping);
    const MappingController::Status good = status;
    status.position = {};
    QVERIFY(!mapping.start().isEmpty());
    status = good;
    status.payloadCamera = status.drone = false;
    QVERIFY(!mapping.start().isEmpty());
    status = good;
    status.cameraAllowed = false;
    QVERIFY(!mapping.start().isEmpty());
    status = good;
    status.hfovDeg = qQNaN();
    QVERIFY(!mapping.start().isEmpty());
    status = good;
    status.heightM = 0.5;
    QVERIFY(!mapping.start().isEmpty());
    QCOMPARE(mapping.state(), State::Idle);
    QCOMPARE(aims, 0);
}

void MappingControllerTest::_listsEveryPhoto()
{
    FAKE_FLIGHT(mapping);
    status.tiltDeg = -90.0;
    mapping.setCameraPauseSec(0.5);
    QCOMPARE(mapping.start(), QString());
    for (int i = 1; i <= 3; ++i) {
        QTRY_COMPARE_WITH_TIMEOUT(photos.size(), i, 2000);
        if (i < 3) {
            mapping._onPhotoResult(i == 1);
        }
        status.position = kStart.atDistanceAndAzimuth(10.0 * i, 0.0);
    }
    mapping.stop();
    QFile list(mapping._listPath);
    QVERIFY(list.fileName().startsWith(_saveDir->path()));
    QVERIFY(list.open(QIODevice::ReadOnly));
    const QStringList lines = QString::fromUtf8(list.readAll()).trimmed().split('\n');
    QCOMPARE(lines.size(), 4);
    QVERIFY(lines.at(1).startsWith("1,") && lines.at(1).contains(",21.4400000,87.0200000,60.0,50.0,-90.0,taken,none"));
    QVERIFY(lines.at(2).startsWith("2,") && lines.at(2).contains(",NOT TAKEN,"));
    QVERIFY(lines.at(3).startsWith("3,") && lines.at(3).contains(",not confirmed,"));
}

void MappingControllerTest::_followsTheMission()
{
    FAKE_FLIGHT(mapping);
    status.tiltDeg = -90.0;
    QVERIFY(!mapping.withMission());
    mapping.setWithMission(true);
    mapping.setCameraPauseSec(0.5);
    QTest::qWait(300);
    QCOMPARE(mapping.state(), State::Idle);
    // Mission started, still on the ground
    status.armed = status.missionFlying = true;
    status.heightM = 0.2;
    QTest::qWait(300);
    QCOMPARE(aims, 0);
    status.heightM = 50.0;
    QTRY_COMPARE_WITH_TIMEOUT(photos.size(), 1, 1000);
    QCOMPARE(aims, 1);
    // Held, then continued
    status.missionFlying = false;
    QTRY_COMPARE_WITH_TIMEOUT(mapping.state(), State::Paused, 1000);
    QVERIFY(!mapping.cameraMoved());
    status.missionFlying = true;
    QTRY_COMPARE_WITH_TIMEOUT(mapping.state(), State::Running, 1000);
    // A lost link is not a landing
    status.droneLinkLost = true;
    status.armed = status.missionFlying = false;
    QTest::qWait(300);
    QCOMPARE(mapping.state(), State::Paused);
    status.droneLinkLost = false;
    QTRY_COMPARE_WITH_TIMEOUT(mapping.state(), State::Idle, 1000);
    // The next flight
    status.armed = status.missionFlying = true;
    QTRY_VERIFY_WITH_TIMEOUT(mapping.active(), 1000);
    mapping.setWithMission(false);
    QCOMPARE(mapping.state(), State::Idle);
    QTest::qWait(300);
    QCOMPARE(mapping.state(), State::Idle);
}

void MappingControllerTest::_staysStoppedForTheFlight()
{
    FAKE_FLIGHT(mapping);
    status.tiltDeg = -90.0;
    mapping.setWithMission(true);
    status.armed = status.missionFlying = true;
    QTRY_VERIFY_WITH_TIMEOUT(mapping.active(), 1000);
    mapping.stop();
    QTest::qWait(400);
    QCOMPARE(mapping.state(), State::Idle);
    status.armed = status.missionFlying = false;
    QTest::qWait(300);
    status.armed = status.missionFlying = true;
    QTRY_VERIFY_WITH_TIMEOUT(mapping.active(), 1000);
}
