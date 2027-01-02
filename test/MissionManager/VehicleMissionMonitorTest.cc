#include "VehicleMissionMonitorTest.h"

#include <QtCore/QRegularExpression>
#include <QtTest/QSignalSpy>

#include "MissionItem.h"
#include "MissionManager.h"
#include "MockLink.h"
#include "Vehicle.h"
#include "VehicleMissionMonitor.h"

UT_REGISTER_TEST(VehicleMissionMonitorTest, TestLabel::Integration, TestLabel::MissionManager)

void VehicleMissionMonitorTest::_connect()
{
    _connectMockLink(MAV_AUTOPILOT_PX4);
    QVERIFY(vehicle());
    QTRY_VERIFY_WITH_TIMEOUT(vehicle()->isInitialConnectComplete(), TestTimeout::longMs());
}

void VehicleMissionMonitorTest::_sendMissionCurrent(quint16 total)
{
    mavlink_message_t message{};
    (void) mavlink_msg_mission_current_pack_chan(vehicle()->id(), MAV_COMP_ID_AUTOPILOT1, mockLink()->mavlinkChannel(),
                                                 &message, 0, total, 0, 0, 0, 0, 0);
    mockLink()->respondWithMavlinkMessage(message);
}

void VehicleMissionMonitorTest::_writeOwnMission(double latitude)
{
    QList<MissionItem*> items;
    // Item 0 is the home position, which is not sent to PX4
    for (int i = 0; i < 3; ++i) {
        auto* item = new MissionItem(this);
        item->setSequenceNumber(i);
        item->setCommand(MAV_CMD_NAV_WAYPOINT);
        item->setFrame(MAV_FRAME_GLOBAL_RELATIVE_ALT);
        item->setParam5(latitude + (i * 0.001));
        item->setParam6(8.5);
        item->setParam7(30.0);
        items.append(item);
    }
    QSignalSpy spyWritten(vehicle()->missionManager(), &MissionManager::sendComplete);
    vehicle()->missionManager()->writeMissionItems(items);
    QTRY_COMPARE_WITH_TIMEOUT(spyWritten.count(), 1, TestTimeout::longMs());
    QCOMPARE(spyWritten.first().first().toBool(), false);
}

void VehicleMissionMonitorTest::_findsMissionFromOtherProgram()
{
    VehicleMissionMonitor monitor;
    QSignalSpy spyExternal(&monitor, &VehicleMissionMonitor::externalMissionFound);
    _connect();
    QVERIFY(monitor.waypoints().isEmpty());

    _sendMissionCurrent(1);
    mockLink()->loadSimpleMultirotorMission();
    _sendMissionCurrent(3);

    QTRY_COMPARE_WITH_TIMEOUT(spyExternal.count(), 1, VehicleMissionMonitor::CHANGE_SETTLE_MS + TestTimeout::longMs());
    // The return-to-launch item has no position
    QCOMPARE(monitor.waypoints().size(), 2);
    QCOMPARE(monitor.waypoints().first().toMap().value(QStringLiteral("command")).toString(),
             QStringLiteral("TAKEOFF"));
    QCOMPARE(spyExternal.first().first().toList(), monitor.waypoints());
}

void VehicleMissionMonitorTest::_ignoresOwnUpload()
{
    VehicleMissionMonitor monitor;
    QSignalSpy spyExternal(&monitor, &VehicleMissionMonitor::externalMissionFound);
    QSignalSpy spyReloaded(&monitor, &VehicleMissionMonitor::reloaded);
    _connect();
    _sendMissionCurrent(5);

    // A seventh decimal place is the most a vehicle stores
    _writeOwnMission(47.12345678912);
    _sendMissionCurrent(2);
    QCOMPARE(monitor.waypoints().size(), 2);

    monitor.reload();
    QTRY_COMPARE_WITH_TIMEOUT(spyReloaded.count(), 1, TestTimeout::longMs());
    QCOMPARE(spyExternal.count(), 0);
}

void VehicleMissionMonitorTest::_reloadFindsReplacementOfSameSize()
{
    VehicleMissionMonitor monitor;
    _connect();
    _writeOwnMission(47.0);
    QCOMPARE(monitor.waypoints().size(), 2);

    // Holds as many positions as the uploaded mission, so the size gives nothing away
    mockLink()->loadSimpleMultirotorMission();
    QSignalSpy spyExternal(&monitor, &VehicleMissionMonitor::externalMissionFound);
    QSignalSpy spyReloaded(&monitor, &VehicleMissionMonitor::reloaded);
    monitor.reload();
    QTRY_COMPARE_WITH_TIMEOUT(spyReloaded.count(), 1, TestTimeout::longMs());
    QCOMPARE(spyExternal.count(), 1);
    QCOMPARE(monitor.waypoints().first().toMap().value(QStringLiteral("command")).toString(),
             QStringLiteral("TAKEOFF"));
}

void VehicleMissionMonitorTest::_failedReadKeepsKnownMission()
{
    ignoreLogMessage("API.QGCApplication.AppMessage", QtDebugMsg, QRegularExpression("Mission transfer failed"));
    VehicleMissionMonitor monitor;
    _connect();
    _writeOwnMission(47.0);
    const QVariantList known = monitor.waypoints();

    mockLink()->setMissionItemFailureMode(MockLinkMissionItemHandler::FailReadRequest0ErrorAck, MAV_MISSION_ERROR);
    QSignalSpy spyRead(vehicle()->missionManager(), &MissionManager::newMissionItemsAvailable);
    QSignalSpy spyExternal(&monitor, &VehicleMissionMonitor::externalMissionFound);
    QSignalSpy spyReloaded(&monitor, &VehicleMissionMonitor::reloaded);
    monitor.reload();
    QTRY_COMPARE_WITH_TIMEOUT(spyRead.count(), 1, TestTimeout::longMs());
    QCOMPARE(spyReloaded.count(), 0);
    QCOMPARE(spyExternal.count(), 0);
    QCOMPARE(monitor.waypoints(), known);
}
