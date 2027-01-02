#include "WaypointGoToTest.h"

#include <QtCore/QRegularExpression>
#include <QtTest/QSignalSpy>

#include <cmath>

#include "MissionItem.h"
#include "MissionManager.h"
#include "MockLink.h"
#include "ParameterManager.h"
#include "Vehicle.h"
#include "WaypointGoTo.h"

UT_REGISTER_TEST(WaypointGoToTest, TestLabel::Integration, TestLabel::MissionManager)

namespace {
const QString kIndex = QStringLiteral("index");
const QString kNumber = QStringLiteral("number");

int finishTimeoutMs()
{
    return (WaypointGoTo::TARGET_CHECKS * WaypointGoTo::TARGET_CHECK_MS) + TestTimeout::longMs();
}
}  // namespace

void WaypointGoToTest::_connect(MAV_AUTOPILOT autopilot)
{
    // Test computers have no pressure sensor
    ignoreLogMessage("Utilities.QGCSensors", QtWarningMsg, QRegularExpression("[Pp]ressure"));
    _connectMockLink(autopilot);
    QVERIFY(vehicle());
    QTRY_VERIFY_WITH_TIMEOUT(vehicle()->isInitialConnectComplete(), TestTimeout::longMs());
    QTRY_VERIFY_WITH_TIMEOUT(vehicle()->coordinate().isValid(), TestTimeout::longMs());
}

void WaypointGoToTest::_fly(const QString& flightMode)
{
    vehicle()->sendMavCommand(vehicle()->defaultComponentId(), MAV_CMD_NAV_TAKEOFF, true, 0, 0, 0, 0, 0, 0, 40.0f);
    QTRY_VERIFY_WITH_TIMEOUT(vehicle()->armed() && vehicle()->flying(), TestTimeout::longMs());
    if (vehicle()->flightMode() != flightMode) {
        vehicle()->setFlightMode(flightMode);
    }
    QTRY_COMPARE_WITH_TIMEOUT(vehicle()->flightMode(), flightMode, TestTimeout::longMs());
}

void WaypointGoToTest::_writeMission(double firstDistanceM)
{
    QList<MissionItem*> items;
    for (int i = 0; i < 5; ++i) {
        auto* const item = new MissionItem(this);
        const QGeoCoordinate at = vehicle()->coordinate().atDistanceAndAzimuth(firstDistanceM + (i * 30.0), 0.0);
        item->setSequenceNumber(i);
        item->setCommand(i == 4 ? MAV_CMD_NAV_RETURN_TO_LAUNCH : MAV_CMD_NAV_WAYPOINT);
        item->setFrame(i == 3 ? MAV_FRAME_GLOBAL_TERRAIN_ALT : MAV_FRAME_GLOBAL_RELATIVE_ALT);
        item->setParam5(i == 4 ? 0.0 : at.latitude());
        item->setParam6(i == 4 ? 0.0 : at.longitude());
        item->setParam7(20.0 + i);
        items.append(item);
    }
    QSignalSpy spyWritten(vehicle()->missionManager(), &MissionManager::sendComplete);
    vehicle()->missionManager()->writeMissionItems(items);
    QTRY_COMPARE_WITH_TIMEOUT(spyWritten.count(), 1, TestTimeout::longMs());
    QCOMPARE(spyWritten.first().first().toBool(), false);
}

void WaypointGoToTest::_listsWaypoints_data()
{
    QTest::addColumn<int>("autopilot");
    QTest::addColumn<int>("firstIndex");
    // PX4 does not store the home position, so its indices are one lower than the planner's numbers
    QTest::newRow("PX4") << int(MAV_AUTOPILOT_PX4) << 0;
    QTest::newRow("ArduPilot") << int(MAV_AUTOPILOT_ARDUPILOTMEGA) << 1;
}

void WaypointGoToTest::_listsWaypoints()
{
    QFETCH(int, autopilot);
    QFETCH(int, firstIndex);
    WaypointGoTo goTo;
    _connect(static_cast<MAV_AUTOPILOT>(autopilot));
    _writeMission();

    // Without home and return to launch
    QCOMPARE(goTo.waypoints().size(), 3);
    for (int i = 0; i < 3; ++i) {
        const QVariantMap waypoint = goTo.waypoints().at(i).toMap();
        QCOMPARE(waypoint.value(kIndex).toInt(), firstIndex + i);
        QCOMPARE(waypoint.value(kNumber).toInt(), i + 1);
    }
    QCOMPARE(goTo.waypoints().first().toMap().value(QStringLiteral("heightM")).toDouble(), 21.0);
    // Stored as height above the ground, so the height above home is not known
    QVERIFY(std::isnan(goTo.waypoints().last().toMap().value(QStringLiteral("heightM")).toDouble()));

    // Reading back the same mission is not a change
    QSignalSpy spyChanged(&goTo, &WaypointGoTo::waypointsChanged);
    QSignalSpy spyRead(vehicle()->missionManager(), &MissionManager::newMissionItemsAvailable);
    vehicle()->missionManager()->loadFromVehicle();
    QTRY_COMPARE_WITH_TIMEOUT(spyRead.count(), 1, TestTimeout::longMs());
    QCOMPARE(spyChanged.count(), 0);
}

void WaypointGoToTest::_continuesMission_data()
{
    _listsWaypoints_data();
}

void WaypointGoToTest::_continuesMission()
{
    QFETCH(int, autopilot);
    QFETCH(int, firstIndex);
    WaypointGoTo goTo;
    _connect(static_cast<MAV_AUTOPILOT>(autopilot));
    _writeMission();
    _fly(vehicle()->gotoFlightMode());
    mockLink()->setMissionCurrentResult(MAV_RESULT_ACCEPTED);

    QSignalSpy spyFinished(&goTo, &WaypointGoTo::finished);
    // The last one has no known height, which must not stop it
    const QVariantMap waypoint = goTo.waypoints().at(2).toMap();
    QCOMPARE(goTo.blockReason(waypoint, false), QString());
    QVERIFY(goTo.continueFrom(waypoint));
    QVERIFY(goTo.busy());
    // A second click must not send a second command
    QVERIFY(!goTo.continueFrom(goTo.waypoints().first().toMap()));

    QTRY_COMPARE_WITH_TIMEOUT(spyFinished.count(), 1, finishTimeoutMs());
    QVERIFY2(spyFinished.first().first().toBool(), qPrintable(spyFinished.first().last().toString()));
    QCOMPARE(goTo.currentIndex(), firstIndex + 2);
    QCOMPARE(vehicle()->flightMode(), vehicle()->missionFlightMode());
    QCOMPARE(mockLink()->receivedMavCommandCount(MAV_CMD_DO_SET_MISSION_CURRENT), 1);
    QVERIFY(!goTo.busy());
}

void WaypointGoToTest::_continuesWithoutModeChange()
{
    WaypointGoTo goTo;
    _connect(MAV_AUTOPILOT_PX4);
    _writeMission();
    _fly(vehicle()->missionFlightMode());
    mockLink()->setMissionCurrentResult(MAV_RESULT_ACCEPTED);
    mockLink()->sendMissionCurrent(2);
    QTRY_COMPARE_WITH_TIMEOUT(goTo.currentIndex(), 2, TestTimeout::longMs());
    mockLink()->clearReceivedMavlinkMessageCounts();

    // Back to an earlier waypoint
    QSignalSpy spyFinished(&goTo, &WaypointGoTo::finished);
    mockLink()->clearReceivedMavCommandCounts();
    QVERIFY(goTo.continueFrom(goTo.waypoints().first().toMap()));
    QTRY_COMPARE_WITH_TIMEOUT(spyFinished.count(), 1, finishTimeoutMs());
    QVERIFY(spyFinished.first().first().toBool());
    QCOMPARE(goTo.currentIndex(), 0);
    QCOMPARE(mockLink()->receivedMavCommandCount(MAV_CMD_DO_SET_MODE), 0);
    QCOMPARE(mockLink()->receivedMavlinkMessageCount(MAVLINK_MSG_ID_SET_MODE), 0);
}

void WaypointGoToTest::_oldFirmwareWithoutAnswer()
{
    WaypointGoTo goTo;
    _connect(MAV_AUTOPILOT_PX4);
    _writeMission();
    _fly(vehicle()->gotoFlightMode());

    QSignalSpy spyFinished(&goTo, &WaypointGoTo::finished);
    QVERIFY(goTo.continueFrom(goTo.waypoints().at(1).toMap()));
    QTRY_COMPARE_WITH_TIMEOUT(mockLink()->receivedMavlinkMessageCount(MAVLINK_MSG_ID_MISSION_SET_CURRENT), 1,
                              TestTimeout::longMs());
    // Nothing happens until the drone reports the new waypoint
    QCOMPARE(vehicle()->flightMode(), vehicle()->gotoFlightMode());
    mockLink()->sendMissionCurrent(1);
    QTRY_COMPARE_WITH_TIMEOUT(spyFinished.count(), 1, finishTimeoutMs());
    QVERIFY(spyFinished.first().first().toBool());
    QCOMPARE(vehicle()->flightMode(), vehicle()->missionFlightMode());
}

void WaypointGoToTest::_refusalKeepsFlightMode()
{
    WaypointGoTo goTo;
    _connect(MAV_AUTOPILOT_PX4);
    _writeMission();
    _fly(vehicle()->gotoFlightMode());
    mockLink()->setMissionCurrentResult(MAV_RESULT_FAILED);

    QSignalSpy spyFinished(&goTo, &WaypointGoTo::finished);
    mockLink()->clearReceivedMavCommandCounts();
    mockLink()->clearReceivedMavlinkMessageCounts();
    QVERIFY(goTo.continueFrom(goTo.waypoints().at(1).toMap()));
    QTRY_COMPARE_WITH_TIMEOUT(spyFinished.count(), 1, TestTimeout::longMs());
    QVERIFY(!spyFinished.first().first().toBool());
    QCOMPARE(vehicle()->flightMode(), vehicle()->gotoFlightMode());
    QCOMPARE(mockLink()->receivedMavCommandCount(MAV_CMD_DO_SET_MODE), 0);
    QCOMPARE(mockLink()->receivedMavlinkMessageCount(MAVLINK_MSG_ID_SET_MODE), 0);
}

void WaypointGoToTest::_pilotTakesOver()
{
    WaypointGoTo goTo;
    _connect(MAV_AUTOPILOT_PX4);
    _writeMission();
    _fly(vehicle()->gotoFlightMode());

    // Still waiting for the drone to take the waypoint when it starts to return
    QSignalSpy spyFinished(&goTo, &WaypointGoTo::finished);
    QVERIFY(goTo.continueFrom(goTo.waypoints().at(1).toMap()));
    QTRY_COMPARE_WITH_TIMEOUT(mockLink()->receivedMavlinkMessageCount(MAVLINK_MSG_ID_MISSION_SET_CURRENT), 1,
                              TestTimeout::longMs());
    vehicle()->setFlightMode(vehicle()->rtlFlightMode());
    QTRY_COMPARE_WITH_TIMEOUT(spyFinished.count(), 1, TestTimeout::longMs());
    QVERIFY(!spyFinished.first().first().toBool());

    // A late report of the waypoint must not pull it out of the return
    mockLink()->sendMissionCurrent(1);
    QTRY_COMPARE_WITH_TIMEOUT(goTo.currentIndex(), 1, TestTimeout::longMs());
    QCOMPARE(vehicle()->flightMode(), vehicle()->rtlFlightMode());
    QCOMPARE(spyFinished.count(), 1);
}

void WaypointGoToTest::_reportsWrongTarget()
{
    WaypointGoTo goTo;
    _connect(MAV_AUTOPILOT_PX4);
    _writeMission();
    _fly(vehicle()->gotoFlightMode());
    mockLink()->setMissionCurrentResult(MAV_RESULT_ACCEPTED);

    QSignalSpy spyFinished(&goTo, &WaypointGoTo::finished);
    QVERIFY(goTo.continueFrom(goTo.waypoints().at(2).toMap()));
    QTRY_COMPARE_WITH_TIMEOUT(vehicle()->flightMode(), vehicle()->missionFlightMode(), TestTimeout::longMs());
    // Starts the mission from the beginning instead
    mockLink()->sendMissionCurrent(0);
    QTRY_COMPARE_WITH_TIMEOUT(spyFinished.count(), 1, finishTimeoutMs());
    QVERIFY(!spyFinished.first().first().toBool());
}

void WaypointGoToTest::_holdsAtWaypoint()
{
    ignoreLogMessage("API.QGCApplication.AppMessage", QtDebugMsg, QRegularExpression("command not supported"));
    WaypointGoTo goTo;
    _connect(MAV_AUTOPILOT_PX4);
    _writeMission();
    _fly(vehicle()->missionFlightMode());
    mockLink()->clearReceivedMavCommandCounts();

    QSignalSpy spyFinished(&goTo, &WaypointGoTo::finished);
    QVERIFY(goTo.flyAndHold(goTo.waypoints().at(1).toMap()));
    QTRY_COMPARE_WITH_TIMEOUT(mockLink()->receivedMavCommandCount(MAV_CMD_DO_REPOSITION), 1, TestTimeout::longMs());
    QCOMPARE(spyFinished.count(), 0);
    // The simulated drone does not act on the command by itself
    vehicle()->setFlightMode(vehicle()->gotoFlightMode());
    QTRY_COMPARE_WITH_TIMEOUT(spyFinished.count(), 1, TestTimeout::longMs());
    QVERIFY(spyFinished.first().first().toBool());
    QCOMPARE(mockLink()->receivedMavCommandCount(MAV_CMD_DO_SET_MISSION_CURRENT), 0);
}

void WaypointGoToTest::_holdRespectsDistanceLimit()
{
    WaypointGoTo goTo;
    _connect(MAV_AUTOPILOT_PX4);
    _writeMission(5000.0);
    _fly(vehicle()->missionFlightMode());
    mockLink()->clearReceivedMavCommandCounts();
    const QVariantMap waypoint = goTo.waypoints().first().toMap();
    QVERIFY(!goTo.blockReason(waypoint, true).isEmpty());
    QVERIFY(!goTo.flyAndHold(waypoint));
    QCOMPARE(mockLink()->receivedMavCommandCount(MAV_CMD_DO_REPOSITION), 0);
    QCOMPARE(goTo.blockReason(waypoint, false), QString());
}

void WaypointGoToTest::_blockedOnGround()
{
    WaypointGoTo goTo;
    QVERIFY(!goTo.blockReason({}, false).isEmpty());
    _connect(MAV_AUTOPILOT_PX4);
    _writeMission();
    mockLink()->clearReceivedMavCommandCounts();
    const QVariantMap waypoint = goTo.waypoints().first().toMap();
    QVERIFY(!goTo.continueFrom(waypoint));
    QVERIFY(!goTo.flyAndHold(waypoint));
    QVERIFY(!vehicle()->armed());
    QCOMPARE(mockLink()->receivedMavCommandCount(MAV_CMD_DO_SET_MISSION_CURRENT), 0);
    QCOMPARE(mockLink()->receivedMavCommandCount(MAV_CMD_DO_REPOSITION), 0);
}

void WaypointGoToTest::_blockedAfterMissionChange()
{
    WaypointGoTo goTo;
    _connect(MAV_AUTOPILOT_PX4);
    _writeMission();
    _fly(vehicle()->gotoFlightMode());
    const QVariantMap waypoint = goTo.waypoints().at(1).toMap();
    QCOMPARE(goTo.blockReason(waypoint, false), QString());

    QSignalSpy spyChanged(&goTo, &WaypointGoTo::waypointsChanged);
    _writeMission(200.0);
    QCOMPARE(spyChanged.count(), 1);
    // The same number is now somewhere else
    QVERIFY(!goTo.continueFrom(waypoint));
    QVERIFY(!goTo.flyAndHold(waypoint));
}

void WaypointGoToTest::_blockedWhenMissionRestarts()
{
    WaypointGoTo goTo;
    _connect(MAV_AUTOPILOT_ARDUPILOTMEGA);
    _writeMission();
    _fly(vehicle()->gotoFlightMode());
    const QVariantMap waypoint = goTo.waypoints().at(1).toMap();
    const QString name = QStringLiteral("MIS_RESTART");
    QVERIFY(vehicle()->parameterManager()->parameterExists(ParameterManager::defaultComponentId, name));
    vehicle()->parameterManager()->getParameter(ParameterManager::defaultComponentId, name)
        ->containerSetRawValue(1);

    QVERIFY(goTo.blockReason(waypoint, false).contains(name));
    QVERIFY(!goTo.continueFrom(waypoint));
    // Holding does not use the mission
    QCOMPARE(goTo.blockReason(waypoint, true), QString());
}
