#include "CrewStationTest.h"

#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QRegularExpression>
#include <QtNetwork/QUdpSocket>
#include <QtTest/QSignalSpy>
#include <QtTest/QTest>

#include <algorithm>

#include "CrewStation.h"
#include "LinkInterface.h"
#include "MAVLinkProtocol.h"
#include "MockLink.h"
#include "StationMessagePolicy.h"
#include "Vehicle.h"
#include "VehicleLinkManager.h"

UT_REGISTER_TEST(CrewStationTest, TestLabel::Integration, TestLabel::Vehicle)

namespace {
using Kind = StationMessagePolicy::Kind;

mavlink_message_t commandLong(uint16_t command)
{
    mavlink_command_long_t content{};
    content.command = command;
    mavlink_message_t message{};
    (void) mavlink_msg_command_long_encode(255, 190, &message, &content);
    return message;
}

mavlink_message_t messageOfType(uint32_t id)
{
    mavlink_message_t message{};
    message.msgid = id;
    return message;
}

mavlink_message_t fileTransfer(uint8_t opcode)
{
    mavlink_file_transfer_protocol_t content{};
    content.payload[3] = opcode;
    mavlink_message_t message{};
    (void) mavlink_msg_file_transfer_protocol_encode(255, 190, &message, &content);
    return message;
}
}  // namespace

void CrewStationTest::cleanup()
{
    _pilot.reset();
    _payload.reset();
    _useRole(static_cast<int>(CrewStation::Role::Combined));
    VehicleTestManualConnect::cleanup();
}

void CrewStationTest::_useRole(int role)
{
    CrewStation* const station = CrewStation::instance();
    station->start();
    station->_role = static_cast<CrewStation::Role>(role);
    station->_pilotAddress = QStringLiteral("127.0.0.1");
    station->_port = 14790;
    station->_applyRole();
}

void CrewStationTest::_connectStations()
{
    _pilot = std::make_unique<CrewStation>();
    _payload = std::make_unique<CrewStation>();
    _pilot->_role = CrewStation::Role::Pilot;
    _pilot->_port = 14791;
    _pilot->_applyRole();
    _payload->_role = CrewStation::Role::Payload;
    _payload->_pilotAddress = QStringLiteral("127.0.0.1");
    _payload->_port = 14791;
    _payload->_applyRole();
    // Both share this process's system ID
    MAVLinkProtocol::instance()->setSecondaryStation(0);

    QVERIFY2(_pilot->error().isEmpty(), qPrintable(_pilot->error()));
    QTRY_VERIFY_WITH_TIMEOUT(_pilot->connected() && _payload->connected(), TestTimeout::mediumMs());
    QVERIFY(_pilot->cameraAllowed());
    QVERIFY(!_payload->cameraAllowed());
}

void CrewStationTest::_giveCameraToPayload()
{
    _payload->requestCamera();
    QTRY_VERIFY_WITH_TIMEOUT(_pilot->requestPending(), TestTimeout::mediumMs());
    QVERIFY(_pilot->cameraAllowed());
    _pilot->giveCamera();
    QVERIFY(!_pilot->cameraAllowed());
    QTRY_VERIFY_WITH_TIMEOUT(_payload->cameraAllowed(), TestTimeout::mediumMs());
}

void CrewStationTest::_sortsMessages()
{
    for (const uint16_t command :
         {MAV_CMD_COMPONENT_ARM_DISARM, MAV_CMD_NAV_TAKEOFF, MAV_CMD_NAV_LAND, MAV_CMD_NAV_RETURN_TO_LAUNCH,
          MAV_CMD_DO_SET_MODE, MAV_CMD_DO_REPOSITION, MAV_CMD_DO_SET_MISSION_CURRENT, MAV_CMD_MISSION_START,
          MAV_CMD_DO_FLIGHTTERMINATION, MAV_CMD_DO_CHANGE_SPEED, MAV_CMD_DO_SET_HOME, MAV_CMD_DO_SET_SERVO,
          MAV_CMD_DO_MOTOR_TEST, MAV_CMD_DO_PARACHUTE, MAV_CMD_DO_GRIPPER, MAV_CMD_PREFLIGHT_REBOOT_SHUTDOWN,
          MAV_CMD_PREFLIGHT_CALIBRATION, MAV_CMD_REQUEST_OPERATOR_CONTROL, MAV_CMD_USER_4}) {
        QVERIFY2(StationMessagePolicy::classify(commandLong(command)) == Kind::Flight, qPrintable(QString::number(command)));
    }
    for (const uint32_t id :
         {MAVLINK_MSG_ID_SET_MODE, MAVLINK_MSG_ID_PARAM_SET, MAVLINK_MSG_ID_MISSION_COUNT, MAVLINK_MSG_ID_MISSION_ITEM_INT,
          MAVLINK_MSG_ID_MISSION_CLEAR_ALL, MAVLINK_MSG_ID_MISSION_SET_CURRENT, MAVLINK_MSG_ID_SETUP_SIGNING,
          MAVLINK_MSG_ID_SET_POSITION_TARGET_GLOBAL_INT, MAVLINK_MSG_ID_SERIAL_CONTROL}) {
        QVERIFY2(StationMessagePolicy::classify(messageOfType(id)) == Kind::Flight, qPrintable(QString::number(id)));
    }
    // Sent continuously or on the app's own account: refused as well, but without telling the operator
    for (const uint32_t id : {MAVLINK_MSG_ID_MANUAL_CONTROL, MAVLINK_MSG_ID_RC_CHANNELS_OVERRIDE,
                              MAVLINK_MSG_ID_GPS_RTCM_DATA, MAVLINK_MSG_ID_NAMED_VALUE_FLOAT}) {
        QVERIFY2(StationMessagePolicy::classify(messageOfType(id)) == Kind::Background, qPrintable(QString::number(id)));
    }
    for (const uint16_t command : {MAV_CMD_DO_GIMBAL_MANAGER_PITCHYAW, MAV_CMD_DO_MOUNT_CONTROL, MAV_CMD_SET_CAMERA_ZOOM,
                                   MAV_CMD_IMAGE_START_CAPTURE, MAV_CMD_VIDEO_START_CAPTURE}) {
        QVERIFY2(StationMessagePolicy::classify(commandLong(command)) == Kind::Camera, qPrintable(QString::number(command)));
    }
    QVERIFY(StationMessagePolicy::classify(commandLong(MAV_CMD_DO_SET_ROI_LOCATION)) == Kind::CameraAndFlight);
    QVERIFY(StationMessagePolicy::classify(commandLong(MAV_CMD_REQUEST_MESSAGE)) == Kind::Harmless);
    QVERIFY(StationMessagePolicy::classify(fileTransfer(MAV_FTP_OPCODE_READFILE)) == Kind::Harmless);
    QVERIFY(StationMessagePolicy::classify(fileTransfer(MAV_FTP_OPCODE_WRITEFILE)) == Kind::Flight);
    QVERIFY(StationMessagePolicy::classify(fileTransfer(MAV_FTP_OPCODE_REMOVEFILE)) == Kind::Flight);
}

void CrewStationTest::_handsCameraOver()
{
    _connectStations();
    bool stoppable = false;
    (void) connect(_pilot.get(), &CrewStation::cameraControlEnding, this,
                   [&] { stoppable = _pilot->cameraAllowed(); });
    QSignalSpy gained(_payload.get(), &CrewStation::cameraControlGained);
    _giveCameraToPayload();
    QVERIFY(stoppable);
    QCOMPARE(gained.count(), 1);

    // Longer than a grant lasts without being confirmed
    QTest::qWait(3500);
    QVERIFY(_payload->cameraAllowed() && !_pilot->cameraAllowed());

    // After the computer was busy for so long that the pilot may have the camera again
    const qint64 confirmed = _payload->_confirmedMs;
    _payload->_confirmedMs = _payload->_clock.elapsed() - 4500;
    QVERIFY(!_payload->maySend(commandLong(MAV_CMD_DO_MOUNT_CONTROL)));
    QVERIFY(!_payload->maySendToCamera(commandLong(MAV_CMD_DO_MOUNT_CONTROL)));
    _payload->_confirmedMs = confirmed;
    QVERIFY(_payload->maySend(commandLong(MAV_CMD_DO_MOUNT_CONTROL)));

    _payload->releaseCamera();
    QVERIFY(!_payload->cameraAllowed());
    QTRY_VERIFY_WITH_TIMEOUT(_pilot->cameraAllowed(), TestTimeout::mediumMs());
    // And once more
    _giveCameraToPayload();
}

void CrewStationTest::_pilotTakesCameraBack()
{
    _connectStations();
    _giveCameraToPayload();
    bool stoppable = false;
    (void) connect(_payload.get(), &CrewStation::cameraControlEnding, this,
                   [&] { stoppable = _payload->cameraAllowed(); });
    _pilot->takeCamera();
    QVERIFY(_pilot->cameraAllowed());
    QTRY_VERIFY_WITH_TIMEOUT(!_payload->cameraAllowed(), TestTimeout::mediumMs());
    QVERIFY(stoppable);
    // Not asked for again by itself
    QTest::qWait(1000);
    QVERIFY(!_payload->requestPending() && !_pilot->requestPending());
    QVERIFY(_pilot->cameraAllowed());
}

void CrewStationTest::_pilotDeclines()
{
    _connectStations();
    _payload->requestCamera();
    QTRY_VERIFY_WITH_TIMEOUT(_pilot->requestPending(), TestTimeout::mediumMs());
    _pilot->declineCamera();
    QTRY_VERIFY_WITH_TIMEOUT(!_payload->requestPending(), TestTimeout::mediumMs());
    QVERIFY(!_payload->cameraAllowed() && _pilot->cameraAllowed() && !_pilot->requestPending());
    _giveCameraToPayload();
}

void CrewStationTest::_neverBothWhenConnectionBreaks()
{
    _connectStations();
    _giveCameraToPayload();
    bool both = false;
    const auto check = [&] { both = both || (_pilot->cameraAllowed() && _payload->cameraAllowed()); };
    (void) connect(_pilot.get(), &CrewStation::changed, this, check);
    (void) connect(_pilot.get(), &CrewStation::cameraControlGained, this, check);
    QSignalSpy lost(_payload.get(), &CrewStation::cameraControlEnding);

    // Nothing arrives at the pilot's station any more, though the payload station still hears it
    _payload->_peerPort = 9;
    QTRY_VERIFY_WITH_TIMEOUT(!_payload->cameraAllowed(), 4500);
    QVERIFY(!_pilot->cameraAllowed());
    QTRY_VERIFY_WITH_TIMEOUT(_pilot->cameraAllowed(), 4500);
    QCOMPARE(lost.count(), 1);
    QVERIFY(!both);
    QVERIFY(!_pilot->connected());

    // Connected again, the camera stays with the pilot
    _payload->_peerPort = 14791;
    QTRY_VERIFY_WITH_TIMEOUT(_pilot->connected() && _payload->connected(), TestTimeout::mediumMs());
    QVERIFY(_pilot->cameraAllowed() && !_payload->cameraAllowed() && !_pilot->requestPending());
}

void CrewStationTest::_onlyOnePayloadStation()
{
    _connectStations();
    _giveCameraToPayload();
    // Same computer, new session: counts as a restarted payload station, which must ask again
    _payload->_applyRole();
    MAVLinkProtocol::instance()->setSecondaryStation(0);
    QTRY_VERIFY_WITH_TIMEOUT(_pilot->cameraAllowed(), TestTimeout::mediumMs());
    QVERIFY(!_payload->cameraAllowed());
    QTRY_VERIFY_WITH_TIMEOUT(_payload->connected(), TestTimeout::mediumMs());
    _giveCameraToPayload();
}

void CrewStationTest::_ignoresForeignData()
{
    _connectStations();
    QUdpSocket stranger;
    QVERIFY(stranger.bind(QHostAddress::LocalHost));
    for (const QByteArray& data : {QByteArray("rubbish"), QByteArray(3000, 'x'), QByteArray("[1,2]"),
                                   QByteArray(R"({"izi":1,"from":"payload"})"),
                                   QByteArray(R"({"izi":2,"from":"payload","session":5,"seq":1,"want":1})"),
                                   QByteArray(R"({"izi":1,"from":"pilot","session":5,"seq":9,"granted":1})")}) {
        (void) stranger.writeDatagram(data, QHostAddress::LocalHost, 14791);
        (void) stranger.writeDatagram(data, QHostAddress::LocalHost, _payload->_socket->localPort());
    }
    // Old messages arriving late change nothing either
    const QJsonObject old{{"izi", 1}, {"from", "payload"}, {"session", qint64(_payload->_session)}, {"seq", 1}, {"want", 7}};
    (void) stranger.writeDatagram(QJsonDocument(old).toJson(), QHostAddress::LocalHost, 14791);
    QTest::qWait(800);
    QVERIFY(_pilot->connected() && _payload->connected());
    QVERIFY(!_pilot->requestPending() && _pilot->cameraAllowed() && !_payload->cameraAllowed());
}

void CrewStationTest::_sharesPins()
{
    _connectStations();
    QSignalSpy received(_pilot.get(), &CrewStation::pinReceived);
    QSignalSpy cleared(_pilot.get(), &CrewStation::pinCleared);
    const QGeoCoordinate target(21.44, 87.02, 5.0);
    _payload->sharePin(target);
    QTRY_COMPARE_WITH_TIMEOUT(received.count(), 1, TestTimeout::mediumMs());
    QVERIFY(received.first().first().value<QGeoCoordinate>().distanceTo(target) < 0.01);
    QTest::qWait(700);
    QCOMPARE(received.count(), 1);
    _payload->clearPin();
    QTRY_COMPARE_WITH_TIMEOUT(cleared.count(), 1, TestTimeout::mediumMs());
}

void CrewStationTest::_payloadStationCannotFly()
{
    _connectMockLink();
    QVERIFY(vehicle());
    _useRole(static_cast<int>(CrewStation::Role::Payload));
    CrewStation* const station = CrewStation::instance();
    QSignalSpy notices(station, &CrewStation::notice);
    QSignalSpy results(vehicle(), &Vehicle::mavCommandResult);
    mockLink()->clearReceivedMavCommandCounts();

    vehicle()->sendMavCommand(MAV_COMP_ID_AUTOPILOT1, MAV_CMD_COMPONENT_ARM_DISARM, true, 1.0f);
    vehicle()->sendMavCommand(MAV_COMP_ID_AUTOPILOT1, MAV_CMD_NAV_RETURN_TO_LAUNCH, true);
    vehicle()->sendMavCommand(MAV_COMP_ID_AUTOPILOT1, MAV_CMD_DO_MOUNT_CONTROL, true);
    // The app's own requests for data are answered in between
    const auto denied = [&results](int command) {
        return std::any_of(results.cbegin(), results.cend(), [command](const QList<QVariant>& result) {
            return result.at(2).toInt() == command && result.at(3).toInt() == MAV_RESULT_DENIED;
        });
    };
    QTRY_VERIFY_WITH_TIMEOUT(denied(MAV_CMD_COMPONENT_ARM_DISARM) && denied(MAV_CMD_NAV_RETURN_TO_LAUNCH) &&
                                 denied(MAV_CMD_DO_MOUNT_CONTROL),
                             TestTimeout::mediumMs());
    QCOMPARE(mockLink()->receivedMavCommandCount(MAV_CMD_COMPONENT_ARM_DISARM), 0);
    QCOMPARE(mockLink()->receivedMavCommandCount(MAV_CMD_NAV_RETURN_TO_LAUNCH), 0);
    QCOMPARE(mockLink()->receivedMavCommandCount(MAV_CMD_DO_MOUNT_CONTROL), 0);
    QVERIFY(!vehicle()->armed());
    QVERIFY(notices.count() >= 1);

    // Messages sent past the command queue
    const SharedLinkInterfacePtr link = vehicle()->vehicleLinkManager()->primaryLink().lock();
    QVERIFY(link);
    for (const uint32_t id : {MAVLINK_MSG_ID_MANUAL_CONTROL, MAVLINK_MSG_ID_MISSION_CLEAR_ALL, MAVLINK_MSG_ID_PARAM_SET}) {
        QVERIFY(!vehicle()->sendMessageOnLinkThreadSafe(link.get(), messageOfType(id)));
    }

    // Asking for data still works
    vehicle()->sendMavCommand(MAV_COMP_ID_AUTOPILOT1, MAV_CMD_REQUEST_MESSAGE, false, MAVLINK_MSG_ID_HOME_POSITION);
    QTRY_VERIFY_WITH_TIMEOUT(mockLink()->receivedMavCommandCount(MAV_CMD_REQUEST_MESSAGE) > 0, TestTimeout::mediumMs());

    // Must not look like the pilot's station to the drone
    QCOMPARE(MAVLinkProtocol::instance()->getSystemId(), CrewStation::kPayloadSystemId);
    QVERIFY(MAVLinkProtocol::instance()->isSecondaryStation());
}

void CrewStationTest::_pilotKeepsFlyingWithoutCamera()
{
    _connectMockLink();
    QVERIFY(vehicle());
    _useRole(static_cast<int>(CrewStation::Role::Pilot));
    CrewStation* const station = CrewStation::instance();
    QVERIFY(station->maySend(commandLong(MAV_CMD_DO_MOUNT_CONTROL)));

    CrewStation other;
    other._role = CrewStation::Role::Payload;
    other._pilotAddress = QStringLiteral("127.0.0.1");
    other._port = station->port();
    other._applyRole();
    MAVLinkProtocol::instance()->setSecondaryStation(0);
    QTRY_VERIFY_WITH_TIMEOUT(other.connected(), TestTimeout::mediumMs());
    other.requestCamera();
    QTRY_VERIFY_WITH_TIMEOUT(station->requestPending(), TestTimeout::mediumMs());
    station->giveCamera();

    QVERIFY(!station->maySend(commandLong(MAV_CMD_DO_MOUNT_CONTROL)));
    QVERIFY(!station->maySend(commandLong(MAV_CMD_DO_SET_ROI_LOCATION)));
    QVERIFY(!station->maySendToCamera(commandLong(MAV_CMD_USER_4)));
    QVERIFY(station->maySendToCamera(commandLong(MAV_CMD_REQUEST_MESSAGE)));
    for (const uint16_t command : {MAV_CMD_COMPONENT_ARM_DISARM, MAV_CMD_NAV_RETURN_TO_LAUNCH, MAV_CMD_DO_REPOSITION}) {
        QVERIFY(station->maySend(commandLong(command)));
    }
    QVERIFY(station->maySend(messageOfType(MAVLINK_MSG_ID_MANUAL_CONTROL)));

    station->takeCamera();
    QVERIFY(station->maySend(commandLong(MAV_CMD_DO_MOUNT_CONTROL)));
}

void CrewStationTest::_roleFixedWhileArmed()
{
    _connectMockLink();
    QVERIFY(vehicle());
    CrewStation* const station = CrewStation::instance();
    vehicle()->setArmed(true, false);
    QTRY_VERIFY_WITH_TIMEOUT(vehicle()->armed(), TestTimeout::mediumMs());
    QVERIFY(!station->setRole(CrewStation::Role::Payload).isEmpty());
    QCOMPARE(station->role(), CrewStation::Role::Combined);
    vehicle()->setArmed(false, false);
    QTRY_VERIFY_WITH_TIMEOUT(!vehicle()->armed(), TestTimeout::mediumMs());

    QVERIFY(!station->setPilotStation(QStringLiteral("pilot"), 14700));
    QVERIFY(!station->setPilotStation(QStringLiteral("10.0.0.1"), 80));
}
