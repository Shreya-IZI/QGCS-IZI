#include "GremsyVioPayloadAdapterTest.h"

#include <QtCore/QMetaObject>
#include <QtCore/QRegularExpression>
#include <QtCore/QTimer>
#include <QtCore/QtMath>
#include <QtNetwork/QNetworkDatagram>
#include <QtNetwork/QUdpSocket>
#include <QtTest/QSignalSpy>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <iterator>

#include "GremsyVioPayloadAdapter.h"
#include "MAVLinkLib.h"

UT_REGISTER_TEST(GremsyVioPayloadAdapterTest, TestLabel::Unit)

namespace {
constexpr uint8_t kEo = 1;
constexpr uint8_t kIr = 2;

bool reportFov(GremsyVioPayloadAdapter& adapter, uint8_t device, float hfov)
{
    mavlink_camera_fov_status_t fov{};
    fov.camera_device_id = device;
    fov.hfov = hfov;
    mavlink_message_t message{};
    (void) mavlink_msg_camera_fov_status_encode(1, MAV_COMP_ID_CAMERA2, &message, &fov);
    return QMetaObject::invokeMethod(&adapter, "_onMessageReceived", Qt::DirectConnection,
                                     Q_ARG(mavlink_message_t, message));
}

bool deliver(GremsyVioPayloadAdapter& adapter, const mavlink_message_t& message)
{
    return QMetaObject::invokeMethod(&adapter, "_onMessageReceived", Qt::DirectConnection,
                                     Q_ARG(mavlink_message_t, message));
}

bool reportFlags(GremsyVioPayloadAdapter& adapter, uint16_t flags, uint32_t failures,
                 uint8_t compId = MAV_COMP_ID_GIMBAL)
{
    mavlink_gimbal_device_attitude_status_t status{};
    status.q[0] = 1.0f;
    status.flags = flags;
    status.failure_flags = failures;
    mavlink_message_t message{};
    (void) mavlink_msg_gimbal_device_attitude_status_encode(1, compId, &message, &status);
    return deliver(adapter, message);
}

bool reportStatus(GremsyVioPayloadAdapter& adapter, uint16_t state, uint16_t errors,
                  uint8_t compId = MAV_COMP_ID_GIMBAL)
{
    mavlink_sys_status_t status{};
    status.errors_count1 = state;
    status.errors_count2 = errors;
    mavlink_message_t message{};
    (void) mavlink_msg_sys_status_encode(1, compId, &message, &status);
    return deliver(adapter, message);
}

/// Stands in for the VIO: turns at the commanded speed and records the tracker commands it is given.
class FakeCamera : public QObject
{
public:
    FakeCamera()
    {
        (void) _socket.bind(QHostAddress::LocalHost, 0);
        (void) connect(&_socket, &QUdpSocket::readyRead, this, &FakeCamera::_read);
        (void) connect(&_timer, &QTimer::timeout, this, &FakeCamera::_step);
        _timer.start(50);
    }

    quint16 port() const { return _socket.localPort(); }

    void reportTracking(float status)
    {
        mavlink_param_value_t param{};
        param.param_index = 7;
        param.param_value = status;
        mavlink_message_t message{};
        (void) mavlink_msg_param_value_encode(1, MAV_COMP_ID_USER2, &message, &param);
        _send(message);
    }

    bool silent = false;  ///< Connected, but does not report its angle
    float pitch = 0.0f;
    float yaw = 0.0f;
    float hfov = 60.0f;
    /// Direction of each zoom step
    QList<float> zoomSteps;
    /// Values of each C_T_ZOOM
    QList<uint32_t> thermalZooms;
    /// Values of each LRF_MODE, and the one in use: 0 is 1 Hz, 1 is 4 Hz, 2 is 10 Hz, 3 is off
    QList<uint32_t> laserModes;
    uint32_t laserMode = 3;
    bool answersLaser = true;
    bool holdLaserAcks = false;

    void acknowledgeLaser() { _acknowledge("LRF_MODE"); }

    /// param3 and param4 of each MAV_CMD_USER_4: {0, mode} or {1, x}
    QList<QPair<float, float>> trackerCommands;

private:
    void _read()
    {
        while (_socket.hasPendingDatagrams()) {
            const QNetworkDatagram datagram = _socket.receiveDatagram();
            _peerPort = datagram.senderPort();
            const QByteArray data = datagram.data();
            for (const char byte : data) {
                mavlink_message_t message{};
                mavlink_status_t status{};
                if (mavlink_frame_char_buffer(&_rxMessage, &_rxStatus, static_cast<uint8_t>(byte), &message, &status) ==
                    MAVLINK_FRAMING_OK) {
                    _handle(message);
                }
            }
        }
    }

    void _acknowledge(const char* name)
    {
        mavlink_param_ext_ack_t ack{};
        (void) qstrncpy(ack.param_id, name, sizeof(ack.param_id));
        ack.param_result = PARAM_ACK_ACCEPTED;
        mavlink_message_t reply{};
        (void) mavlink_msg_param_ext_ack_encode(1, MAV_COMP_ID_CAMERA2, &reply, &ack);
        _send(reply);
    }

    void _handle(const mavlink_message_t& message)
    {
        if (message.msgid == MAVLINK_MSG_ID_PARAM_EXT_REQUEST_READ) {
            mavlink_param_ext_request_read_t request{};
            mavlink_msg_param_ext_request_read_decode(&message, &request);
            if (answersLaser && qstrncmp(request.param_id, "LRF_MODE", sizeof(request.param_id)) == 0) {
                mavlink_param_ext_value_t value{};
                (void) qstrncpy(value.param_id, "LRF_MODE", sizeof(value.param_id));
                (void) std::memcpy(value.param_value, &laserMode, sizeof(laserMode));
                value.param_type = MAV_PARAM_EXT_TYPE_UINT32;
                mavlink_message_t reply{};
                (void) mavlink_msg_param_ext_value_encode(1, MAV_COMP_ID_CAMERA2, &reply, &value);
                _send(reply);
            }
            return;
        }
        if (message.msgid == MAVLINK_MSG_ID_PARAM_EXT_SET) {
            mavlink_param_ext_set_t param{};
            mavlink_msg_param_ext_set_decode(&message, &param);
            if (qstrncmp(param.param_id, "C_T_ZOOM", sizeof(param.param_id)) == 0) {
                uint32_t value = 0;
                (void) std::memcpy(&value, param.param_value, sizeof(value));
                thermalZooms.append(value);
            }
            if (qstrncmp(param.param_id, "LRF_MODE", sizeof(param.param_id)) == 0) {
                uint32_t value = 0;
                (void) std::memcpy(&value, param.param_value, sizeof(value));
                laserModes.append(value);
                if (!answersLaser) {
                    return;
                }
                laserMode = value;
                if (holdLaserAcks) {
                    return;
                }
            }
            mavlink_param_ext_ack_t ack{};
            (void) std::copy(std::begin(param.param_id), std::end(param.param_id), std::begin(ack.param_id));
            ack.param_result = PARAM_ACK_ACCEPTED;
            mavlink_message_t reply{};
            (void) mavlink_msg_param_ext_ack_encode(1, MAV_COMP_ID_CAMERA2, &reply, &ack);
            _send(reply);
            return;
        }
        if (message.msgid != MAVLINK_MSG_ID_COMMAND_LONG) {
            return;
        }
        mavlink_command_long_t command{};
        mavlink_msg_command_long_decode(&message, &command);
        if (command.command == MAV_CMD_DO_MOUNT_CONTROL) {
            _pitchSpeed = command.param1;
            _yawSpeed = command.param3;
        } else if (command.command == MAV_CMD_SET_CAMERA_ZOOM) {
            zoomSteps.append(command.param2);
            hfov = std::clamp(hfov * (command.param2 > 0 ? 0.8f : 1.25f), 5.0f, 60.0f);
        } else if (command.command == MAV_CMD_REQUEST_MESSAGE &&
                   qRound(command.param1) == MAVLINK_MSG_ID_CAMERA_FOV_STATUS) {
            mavlink_camera_fov_status_t fov{};
            fov.camera_device_id = kEo;
            fov.hfov = hfov;
            mavlink_message_t reply{};
            (void) mavlink_msg_camera_fov_status_encode(1, MAV_COMP_ID_CAMERA2, &reply, &fov);
            _send(reply);
        } else if (command.command == MAV_CMD_USER_4) {
            trackerCommands.append({command.param3, command.param4});
            mavlink_command_ack_t ack{};
            ack.command = command.command;
            mavlink_message_t reply{};
            (void) mavlink_msg_command_ack_encode(1, MAV_COMP_ID_USER2, &reply, &ack);
            _send(reply);
        }
    }

    void _step()
    {
        if (_peerPort == 0) {
            return;
        }
        // About ten times the speed of the real gimbal
        pitch += _pitchSpeed * 0.11f;
        yaw += _yawSpeed * 0.11f;

        mavlink_message_t message{};
        (void) mavlink_msg_heartbeat_pack(1, MAV_COMP_ID_CAMERA2, &message, MAV_TYPE_CAMERA, MAV_AUTOPILOT_INVALID, 0,
                                          0, MAV_STATE_ACTIVE);
        _send(message);
        if (silent) {
            return;
        }
        mavlink_mount_orientation_t orientation{};
        orientation.pitch = pitch;
        orientation.yaw = yaw;
        (void) mavlink_msg_mount_orientation_encode(1, MAV_COMP_ID_GIMBAL, &message, &orientation);
        _send(message);
    }

    void _send(const mavlink_message_t& message)
    {
        uint8_t buffer[MAVLINK_MAX_PACKET_LEN];
        const uint16_t length = mavlink_msg_to_send_buffer(buffer, &message);
        (void) _socket.writeDatagram(reinterpret_cast<const char*>(buffer), length, QHostAddress::LocalHost, _peerPort);
    }

    QUdpSocket _socket;
    QTimer _timer;
    quint16 _peerPort = 0;
    mavlink_message_t _rxMessage{};
    mavlink_status_t _rxStatus{};
    float _pitchSpeed = 0.0f;
    float _yawSpeed = 0.0f;
};

void connectTo(GremsyVioPayloadAdapter& adapter, const FakeCamera& camera)
{
    adapter.setCameraView(QStringLiteral("EO"));
    adapter.setVioHost(QStringLiteral("127.0.0.1"));
    adapter.setVioPort(camera.port());
    adapter.setVioLocalPort(0);
    adapter.start();
}
}  // namespace

void GremsyVioPayloadAdapterTest::_keepsSensorViewsApart()
{
    GremsyVioPayloadAdapter adapter;
    adapter.setCameraView(QStringLiteral("EO"));
    QVERIFY(reportFov(adapter, kEo, 66.4f));
    QVERIFY(reportFov(adapter, kIr, 22.8f));

    QCOMPARE(adapter.fov(), 66.4f);
    QCOMPARE(adapter.eoFov(), 66.4f);
    QCOMPARE(adapter.irFov(), 22.8f);
    QCOMPARE(adapter.zoom(), 1.0f);

    QSignalSpy zoomSpy(&adapter, &CompanyPayloadInterface::zoomChanged);
    QVERIFY(reportFov(adapter, kIr, 11.4f));
    QCOMPARE(zoomSpy.count(), 0);
    QCOMPARE(adapter.fov(), 66.4f);

    QVERIFY(reportFov(adapter, kEo, 33.2f));
    QCOMPARE(zoomSpy.count(), 1);
    QCOMPARE(adapter.zoom(), 2.0f);
    QCOMPARE(adapter.irFov(), 11.4f);
}

void GremsyVioPayloadAdapterTest::_zoomFollowsShownSensor_data()
{
    QTest::addColumn<QString>("view");
    QTest::addColumn<float>("fov");
    QTest::addColumn<float>("zoom");

    QTest::newRow("daylight") << "EO" << 33.2f << 2.0f;
    QTest::newRow("dual split") << "DUAL" << 33.2f << 2.0f;
    QTest::newRow("picture in picture") << "PIP" << 33.2f << 2.0f;
    QTest::newRow("thermal") << "IR" << 5.7f << 4.0f;
    QTest::newRow("picture in picture, thermal main") << "PIP_IR" << 5.7f << 4.0f;
}

void GremsyVioPayloadAdapterTest::_zoomFollowsShownSensor()
{
    QFETCH(QString, view);
    QFETCH(float, fov);
    QFETCH(float, zoom);

    GremsyVioPayloadAdapter adapter;
    adapter.setCameraView(view);
    QVERIFY(reportFov(adapter, kEo, 66.4f));
    QVERIFY(reportFov(adapter, kIr, 22.8f));
    QVERIFY(reportFov(adapter, kEo, 33.2f));
    QVERIFY(reportFov(adapter, kIr, 5.7f));

    QCOMPARE(adapter.fov(), fov);
    QCOMPARE(adapter.zoom(), zoom);
}

void GremsyVioPayloadAdapterTest::_ignoresInvalidFov()
{
    GremsyVioPayloadAdapter adapter;
    adapter.setCameraView(QStringLiteral("EO"));
    QVERIFY(reportFov(adapter, kEo, 66.4f));
    QVERIFY(reportFov(adapter, kEo, 0.0f));
    QVERIFY(reportFov(adapter, kEo, qQNaN()));
    QCOMPARE(adapter.fov(), 66.4f);
}

void GremsyVioPayloadAdapterTest::_reportsNothingBeforeGimbalSpeaks()
{
    const GremsyVioPayloadAdapter adapter;
    QVERIFY(adapter.gimbalMode().isEmpty());
    QVERIFY(adapter.gimbalActivity().isEmpty());
    QVERIFY(adapter.gimbalStabilization().isEmpty());
    QVERIFY(adapter.gimbalError().isEmpty());
    QVERIFY(adapter.gimbalTemperature().isEmpty());
    QVERIFY(adapter.gimbalMotorStatus().isEmpty());
    QVERIFY(adapter.gimbalTracking().isEmpty());
    QVERIFY(adapter.gimbalCalibration().isEmpty());
    QVERIFY(!adapter.gimbalFault());
}

void GremsyVioPayloadAdapterTest::_readsGimbalFlags()
{
    GremsyVioPayloadAdapter adapter;
    // Recorded from the VIO G1: roll and pitch locked, yaw in the vehicle frame
    constexpr uint16_t following = 44;
    QVERIFY(reportFlags(adapter, following, 0));
    QCOMPARE(adapter.gimbalMode(), QStringLiteral("Follow"));
    QCOMPARE(adapter.gimbalActivity(), QStringLiteral("Active"));
    QCOMPARE(adapter.gimbalStabilization(), QStringLiteral("On"));
    QCOMPARE(adapter.gimbalError(), QStringLiteral("None"));
    QCOMPARE(adapter.gimbalMotorStatus(), QStringLiteral("No fault"));
    QCOMPARE(adapter.gimbalCalibration(), QStringLiteral("Not running"));

    QVERIFY(reportFlags(adapter, following | GIMBAL_DEVICE_FLAGS_YAW_LOCK, GIMBAL_DEVICE_ERROR_FLAGS_AT_PITCH_LIMIT));
    QCOMPARE(adapter.gimbalMode(), QStringLiteral("Lock"));
    QVERIFY(!adapter.gimbalFault());

    QVERIFY(reportFlags(adapter, following, GIMBAL_DEVICE_ERROR_FLAGS_MOTOR_ERROR));
    QVERIFY(adapter.gimbalFault());
    QCOMPARE(adapter.gimbalError(), QStringLiteral("Motor (0x20)"));
    QCOMPARE(adapter.gimbalMotorStatus(), QStringLiteral("Fault"));

    QVERIFY(reportFlags(adapter, following, GIMBAL_DEVICE_ERROR_FLAGS_CALIBRATION_RUNNING));
    QVERIFY(!adapter.gimbalFault());
    QCOMPARE(adapter.gimbalCalibration(), QStringLiteral("Calibrating"));
}

void GremsyVioPayloadAdapterTest::_readsGremsyStatus()
{
    GremsyVioPayloadAdapter adapter;
    QVERIFY(reportFlags(adapter, 44, 0));
    // Motors on, with only the bootloader bit in the error counter
    QVERIFY(reportStatus(adapter, 0x0011, 0x8000));
    QCOMPARE(adapter.gimbalMotorStatus(), QStringLiteral("On, no fault"));
    QVERIFY(!adapter.gimbalFault());

    QVERIFY(reportStatus(adapter, 0x0011, 0x0002));
    QVERIFY(adapter.gimbalFault());
    QCOMPARE(adapter.gimbalMotorStatus(), QStringLiteral("Fault: pitch"));

    QVERIFY(reportStatus(adapter, 0x0000, 0));
    QCOMPARE(adapter.gimbalMode(), QStringLiteral("Free (motors off)"));
    QCOMPARE(adapter.gimbalActivity(), QStringLiteral("Inactive"));
    QCOMPARE(adapter.gimbalStabilization(), QStringLiteral("Off"));
    QCOMPARE(adapter.gimbalMotorStatus(), QStringLiteral("Off"));
}

void GremsyVioPayloadAdapterTest::_ignoresAutopilotStatus()
{
    GremsyVioPayloadAdapter adapter;
    QVERIFY(reportFlags(adapter, 12, GIMBAL_DEVICE_ERROR_FLAGS_POWER_ERROR, MAV_COMP_ID_AUTOPILOT1));
    QVERIFY(reportStatus(adapter, 0, 0x0002, MAV_COMP_ID_AUTOPILOT1));
    QVERIFY(adapter.gimbalError().isEmpty());
    QVERIFY(!adapter.gimbalFault());
}

void GremsyVioPayloadAdapterTest::_readsTracking()
{
    GremsyVioPayloadAdapter adapter;
    const auto report = [&adapter](float value) {
        mavlink_param_value_t param{};
        param.param_index = 7;
        param.param_value = value;
        mavlink_message_t message{};
        (void) mavlink_msg_param_value_encode(1, MAV_COMP_ID_USER2, &message, &param);
        return deliver(adapter, message);
    };
    QVERIFY(report(0.0f));
    QCOMPARE(adapter.gimbalTracking(), QStringLiteral("Not tracking"));
    QVERIFY(report(256.0f + 1.0f));
    QCOMPARE(adapter.gimbalTracking(), QStringLiteral("Tracking"));
    QVERIFY(report(256.0f + 2.0f));
    QCOMPARE(adapter.gimbalTracking(), QStringLiteral("Target lost"));
}

void GremsyVioPayloadAdapterTest::_followsOperatorTarget()
{
    const QPair<float, float> trackerOn{0.0f, 1.0f};
    const QPair<float, float> trackerOff{0.0f, 0.0f};

    FakeCamera camera;
    camera.hfov = 22.8f;
    GremsyVioPayloadAdapter adapter;
    adapter.setCameraView(QStringLiteral("EO"));
    QVERIFY(!adapter.trackTarget(-10.0f, 15.0f));

    adapter.setVioHost(QStringLiteral("127.0.0.1"));
    adapter.setVioPort(camera.port());
    adapter.setVioLocalPort(0);
    adapter.start();
    QTRY_VERIFY_WITH_TIMEOUT(adapter.isStabilized(), 5000);
    QSignalSpy failedSpy(&adapter, &CompanyPayloadInterface::targetTrackingFailed);

    QVERIFY(reportFov(adapter, kEo, 22.8f));
    QVERIFY(adapter.trackTarget(-10.0f, 15.0f));
    QCOMPARE(adapter.targetTracking(), QStringLiteral("AIMING"));
    QVERIFY(camera.trackerCommands.isEmpty());

    // The camera is asked to follow only once the target is in the middle of the picture
    QTRY_VERIFY_WITH_TIMEOUT(camera.trackerCommands.size() >= 2, 8000);
    QVERIFY(std::abs(camera.pitch + 10.0f) < 1.5f);
    QVERIFY(std::abs(camera.yaw - 15.0f) < 1.5f);
    QCOMPARE(camera.trackerCommands.at(0), trackerOn);
    // It locks where the target is, not where the gimbal happened to stop
    const float offset = 960.0f * std::tan(qDegreesToRadians(15.0f - camera.yaw)) / std::tan(qDegreesToRadians(11.4f));
    QCOMPARE(camera.trackerCommands.at(1).first, 1.0f);
    QVERIFY(std::abs(camera.trackerCommands.at(1).second - (960.0f + offset)) < 5.0f);

    QTimer reports;
    float status = 257.0f;
    (void) connect(&reports, &QTimer::timeout, &camera, [&]() { camera.reportTracking(status); });
    reports.start(100);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.targetTracking(), QStringLiteral("TRACKING"), 4000);

    // Sent when the camera view loses focus: not a manual move
    adapter.setGimbalRate(0.0f, 0.0f);
    QCOMPARE(adapter.targetTracking(), QStringLiteral("TRACKING"));

    adapter.setGimbalRate(5.0f, 0.0f);
    QVERIFY(adapter.targetTracking().isEmpty());
    QTRY_COMPARE_WITH_TIMEOUT(camera.trackerCommands.last(), trackerOff, 2000);
    QCOMPARE(failedSpy.count(), 0);
    adapter.setGimbalRate(0.0f, 0.0f);

    QVERIFY(adapter.trackTarget(camera.pitch, camera.yaw));
    QTRY_COMPARE_WITH_TIMEOUT(adapter.targetTracking(), QStringLiteral("TRACKING"), 8000);
    status = 258.0f;
    QTRY_COMPARE_WITH_TIMEOUT(failedSpy.count(), 1, 2000);
    QVERIFY(adapter.targetTracking().isEmpty());
    QTRY_COMPARE_WITH_TIMEOUT(camera.trackerCommands.last(), trackerOff, 2000);

    adapter.setCameraView(QStringLiteral("DUAL"));
    QVERIFY(!adapter.trackTarget(0.0f, 0.0f));
}

void GremsyVioPayloadAdapterTest::_holdsCompassDirection()
{
    FakeCamera camera;
    GremsyVioPayloadAdapter adapter;
    float heading = 350.0f;
    adapter._droneHeading = [&heading]() { return heading; };
    QVERIFY(!adapter.holdDirection(-20.0f, 30.0f));
    connectTo(adapter, camera);
    QTRY_VERIFY_WITH_TIMEOUT(adapter.isStabilized(), 5000);
    const auto off = [&]() { return std::abs(std::remainder(heading + camera.yaw - 30.0f, 360.0f)); };

    QVERIFY(adapter.holdDirection(-20.0f, 390.0f));
    QCOMPARE(adapter.heldDirection(), 30.0f);
    QTRY_VERIFY_WITH_TIMEOUT(off() < 1.0f && std::abs(camera.pitch + 20.0f) < 1.0f, 5000);
    QVERIFY(std::abs(camera.yaw - 40.0f) < 1.5f);

    // The drone turns steadily, past north
    QTimer turning;
    (void) connect(&turning, &QTimer::timeout, &camera, [&]() { heading = std::fmod(heading + 1.0f, 360.0f); });
    turning.start(100);
    QTest::qWait(1500);
    QVERIFY2(off() < 3.0f, qPrintable(QString::number(off())));
    turning.stop();
    QTRY_VERIFY_WITH_TIMEOUT(off() < 1.0f, 3000);

    // Sent when the camera view loses focus: not a manual move
    adapter.setGimbalRate(0.0f, 0.0f);
    QCOMPARE(adapter.heldDirection(), 30.0f);
    adapter.setGimbalRate(0.0f, 5.0f);
    QVERIFY(std::isnan(adapter.heldDirection()));
    adapter.setGimbalRate(0.0f, 0.0f);

    QVERIFY(adapter.holdDirection(0.0f, 0.0f));
    adapter.setPitchYaw(0.0f, 0.0f);
    QVERIFY(std::isnan(adapter.heldDirection()));
    QTRY_VERIFY_WITH_TIMEOUT(std::abs(camera.yaw) < 1.5f, 5000);

    QVERIFY(adapter.holdDirection(0.0f, heading));
    adapter.endHold();
    heading += 30.0f;
    QTest::qWait(500);
    QVERIFY(std::abs(camera.yaw) < 1.5f);
}

void GremsyVioPayloadAdapterTest::_holdDoesNotSwingRoundBehindDrone()
{
    FakeCamera camera;
    GremsyVioPayloadAdapter adapter;
    float heading = 0.0f;
    adapter._droneHeading = [&heading]() { return heading; };
    connectTo(adapter, camera);
    QTRY_VERIFY_WITH_TIMEOUT(adapter.isStabilized(), 5000);
    QVERIFY(adapter.holdDirection(0.0f, 178.0f));
    QTRY_VERIFY_WITH_TIMEOUT(std::abs(camera.yaw - 178.0f) < 1.5f, 5000);

    // The heading wanders around the point where the other way round is shorter
    float least = 360.0f;
    for (int i = 0; i < 12; ++i) {
        heading = (i % 2) ? 1.0f : 355.0f;
        QTest::qWait(150);
        least = std::min(least, camera.yaw);
    }
    QVERIFY2(least > 170.0f, qPrintable(QString::number(least)));

    // Too far: turns back past the nose
    heading = 330.0f;
    QTRY_VERIFY_WITH_TIMEOUT(std::abs(camera.yaw + 152.0f) < 1.5f, 8000);
}

void GremsyVioPayloadAdapterTest::_holdEndsWithoutHeadingOrAngle()
{
    FakeCamera camera;
    GremsyVioPayloadAdapter adapter;
    float heading = 0.0f;
    adapter._droneHeading = [&heading]() { return heading; };
    connectTo(adapter, camera);
    QTRY_VERIFY_WITH_TIMEOUT(adapter.isStabilized(), 5000);
    QSignalSpy failed(&adapter, &CompanyPayloadInterface::directionHoldFailed);

    QVERIFY(adapter.holdDirection(0.0f, 90.0f));
    heading = std::numeric_limits<float>::quiet_NaN();
    QTRY_COMPARE_WITH_TIMEOUT(failed.count(), 1, 1000);
    QVERIFY(std::isnan(adapter.heldDirection()));
    QVERIFY(!adapter.holdDirection(0.0f, 90.0f));

    heading = 0.0f;
    QVERIFY(adapter.holdDirection(0.0f, 170.0f));
    camera.silent = true;
    QTRY_COMPARE_WITH_TIMEOUT(failed.count(), 2, 3000);
    // The gimbal was told to stop
    QTest::qWait(500);
    const float stopped = camera.yaw;
    QTest::qWait(300);
    QCOMPARE(camera.yaw, stopped);
}

void GremsyVioPayloadAdapterTest::_zoomsToFieldOfView_data()
{
    QTest::addColumn<float>("from");
    QTest::addColumn<float>("to");
    QTest::addColumn<int>("steps");

    QTest::newRow("in") << 60.0f << 30.72f << 3;
    QTest::newRow("out") << 30.72f << 60.0f << 3;
    QTest::newRow("already there") << 30.72f << 31.0f << 0;
    // Stops one step past it rather than going back and forth
    QTest::newRow("between two steps") << 60.0f << 42.0f << 2;
}

void GremsyVioPayloadAdapterTest::_zoomsToFieldOfView()
{
    QFETCH(float, from);
    QFETCH(float, to);
    QFETCH(int, steps);

    FakeCamera camera;
    camera.hfov = from;
    GremsyVioPayloadAdapter adapter;
    QVERIFY(!adapter.zoomToFov(to));
    connectTo(adapter, camera);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.fov(), from, 5000);

    QVERIFY(adapter.zoomToFov(to));
    QTRY_COMPARE_WITH_TIMEOUT(camera.zoomSteps.size(), steps, 5000);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.fov(), camera.hfov, 2000);
    // Any further step would come within one interval
    QSignalSpy zoomSpy(&adapter, &CompanyPayloadInterface::zoomChanged);
    QVERIFY(!zoomSpy.wait(1000));
    QCOMPARE(camera.zoomSteps.size(), steps);
}

void GremsyVioPayloadAdapterTest::_manualZoomEndsZoomToFieldOfView()
{
    FakeCamera camera;
    GremsyVioPayloadAdapter adapter;
    connectTo(adapter, camera);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.fov(), 60.0f, 5000);

    QVERIFY(adapter.zoomToFov(6.0f));
    QTRY_VERIFY_WITH_TIMEOUT(camera.zoomSteps.size() >= 2, 5000);
    adapter.stepZoom(-1);
    QTRY_COMPARE_WITH_TIMEOUT(camera.zoomSteps.last(), -1.0f, 2000);
    const qsizetype steps = camera.zoomSteps.size();
    QTRY_COMPARE_WITH_TIMEOUT(adapter.fov(), camera.hfov, 2000);
    QSignalSpy zoomSpy(&adapter, &CompanyPayloadInterface::zoomChanged);
    QVERIFY(!zoomSpy.wait(1000));
    QCOMPARE(camera.zoomSteps.size(), steps);
}

void GremsyVioPayloadAdapterTest::_thermalZoomsAlongInPictureInPicture()
{
    FakeCamera camera;
    GremsyVioPayloadAdapter adapter;
    connectTo(adapter, camera);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.fov(), 60.0f, 5000);

    // Only where both pictures are shown and the camera zooms just one of them
    adapter.stepZoom(1);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.fov(), 48.0f, 2000);
    adapter.stepZoom(-1);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.fov(), 60.0f, 2000);
    adapter.setCameraView(QStringLiteral("PIP"));
    QTest::qWait(300);
    QVERIFY(camera.thermalZooms.isEmpty());

    // 1.25x, 1.56x, 1.95x, 2.44x, 3.05x
    for (const float hfov : {48.0f, 38.4f, 30.72f, 24.576f, 19.6608f}) {
        adapter.stepZoom(1);
        QTRY_VERIFY_WITH_TIMEOUT(std::abs(adapter.fov() - hfov) < 0.01f, 2000);
    }
    QTRY_COMPARE_WITH_TIMEOUT(camera.thermalZooms, QList<uint32_t>({0, 1, 2}), 2000);
    adapter.stepZoom(-1);
    QTRY_COMPARE_WITH_TIMEOUT(camera.thermalZooms.last(), 1u, 2000);

    // 60 / 5 is more than the thermal camera can do
    QVERIFY(adapter.zoomToFov(5.0f));
    QTRY_COMPARE_WITH_TIMEOUT(camera.thermalZooms.last(), 7u, 8000);

    adapter.setCameraView(QStringLiteral("EO"));
    const qsizetype sent = camera.thermalZooms.size();
    adapter.stepZoom(-1);
    QTest::qWait(500);
    QCOMPARE(camera.thermalZooms.size(), sent);
}

void GremsyVioPayloadAdapterTest::_laserStaysAsItIsUntilAsked()
{
    FakeCamera camera;
    camera.laserMode = 1;
    GremsyVioPayloadAdapter adapter;
    QVERIFY(adapter.laserSwitchable());
    QCOMPARE(adapter.laserRateHz(), -1);
    connectTo(adapter, camera);

    // Left on by another program: shown, but not touched
    QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 4, 5000);
    QVERIFY(adapter.laserMayBeOn());
    QVERIFY(camera.laserModes.isEmpty());
}

void GremsyVioPayloadAdapterTest::_switchesLaser()
{
    FakeCamera camera;
    GremsyVioPayloadAdapter adapter;
    connectTo(adapter, camera);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 0, 5000);
    QVERIFY(!adapter.laserMayBeOn());

    adapter.setLaserRate(1);
    QVERIFY(adapter.laserPending());
    QVERIFY(adapter.laserMayBeOn());
    QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 1, 2000);
    adapter.setLaserRate(10);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 10, 2000);
    adapter.setLaserRate(0);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 0, 2000);
    QVERIFY(!adapter.laserPending());
    QVERIFY(!adapter.laserMayBeOn());
    QCOMPARE(camera.laserModes, QList<uint32_t>({0, 2, 3}));

    expectLogMessage("Company.Payload", QtWarningMsg, QRegularExpression(QStringLiteral("Unknown laser rate")));
    adapter.setLaserRate(7);
    verifyExpectedLogMessage();
    QVERIFY(!adapter.laserPending());
}

void GremsyVioPayloadAdapterTest::_quickLaserOffIsNotMistakenForOn()
{
    FakeCamera camera;
    GremsyVioPayloadAdapter adapter;
    connectTo(adapter, camera);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 0, 5000);

    camera.holdLaserAcks = true;
    adapter.setLaserRate(1);
    adapter.setLaserRate(0);
    QTRY_COMPARE_WITH_TIMEOUT(camera.laserModes, QList<uint32_t>({0, 3}), 900);
    // The answer to the first press says nothing about the second
    camera.acknowledgeLaser();
    QTRY_COMPARE_WITH_TIMEOUT(camera.laserModes, QList<uint32_t>({0, 3, 3}), 900);
    QVERIFY(adapter.laserPending());
    QVERIFY(adapter.laserMayBeOn());
    camera.acknowledgeLaser();
    QTRY_VERIFY_WITH_TIMEOUT(!adapter.laserPending(), 900);
    QCOMPARE(adapter.laserRateHz(), 0);
    QVERIFY(!adapter.laserMayBeOn());
}

void GremsyVioPayloadAdapterTest::_unansweredLaserOffIsNotShownAsOff()
{
    FakeCamera camera;
    GremsyVioPayloadAdapter adapter;
    connectTo(adapter, camera);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 0, 5000);
    adapter.setLaserRate(4);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 4, 2000);

    camera.answersLaser = false;
    expectLogMessage("Company.GremsyVioLink", QtWarningMsg, QRegularExpression(QStringLiteral("No acknowledgement")));
    expectLogMessage("Company.Payload", QtWarningMsg, QRegularExpression(QStringLiteral("may still be on")));
    adapter.setLaserRate(0);
    QTRY_VERIFY_WITH_TIMEOUT(!adapter.laserPending(), 6000);
    verifyExpectedLogMessage();
    verifyExpectedLogMessage();
    QCOMPARE(adapter.laserRateHz(), -1);
    QVERIFY(adapter.laserMayBeOn());

    // Reported again: on, as the camera never got the request
    camera.answersLaser = true;
    QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 4, 3000);
}

void GremsyVioPayloadAdapterTest::_laserGoesOffWithTheApp()
{
    FakeCamera camera;
    {
        GremsyVioPayloadAdapter adapter;
        connectTo(adapter, camera);
        QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 0, 5000);
        adapter.setLaserRate(1);
        QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 1, 2000);
    }
    QTRY_COMPARE_WITH_TIMEOUT(camera.laserMode, 3u, 2000);

    // Not the one another program switched on
    camera.laserMode = 0;
    camera.laserModes.clear();
    {
        GremsyVioPayloadAdapter adapter;
        connectTo(adapter, camera);
        QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 1, 5000);
    }
    QVERIFY(camera.laserModes.isEmpty());
}

void GremsyVioPayloadAdapterTest::_laserGoesOffByItself()
{
    FakeCamera camera;
    GremsyVioPayloadAdapter adapter;
    adapter.setLaserLimit(std::chrono::seconds(2));
    connectTo(adapter, camera);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 0, 5000);
    QCOMPARE(adapter.laserSecondsLeft(), -1);
    adapter.setLaserRate(4);
    QCOMPARE(adapter.laserSecondsLeft(), 2);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 4, 1500);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 0, 5000);
    QCOMPARE(camera.laserModes, QList<uint32_t>({1, 3}));
    QCOMPARE(adapter.laserSecondsLeft(), -1);
    QVERIFY(!adapter.laserMayBeOn());
}

void GremsyVioPayloadAdapterTest::_laserStaysOnWhenAskedAgain()
{
    FakeCamera camera;
    GremsyVioPayloadAdapter adapter;
    adapter.setLaserLimit(std::chrono::seconds(4));
    connectTo(adapter, camera);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.laserRateHz(), 0, 5000);
    adapter.setLaserRate(4);
    QTRY_COMPARE_WITH_TIMEOUT(adapter.laserSecondsLeft(), 2, 3500);
    adapter.setLaserRate(4);
    QCOMPARE(adapter.laserSecondsLeft(), 4);
    QCOMPARE(camera.laserModes.count(3u), 0);
}
