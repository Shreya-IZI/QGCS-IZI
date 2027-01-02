#include "CompanyCsvLoggerTest.h"

#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QScopeGuard>
#include <QtTest/QTest>

#include "CompanyCsvLogger.h"
#include "MockLink.h"
#include "SimulatedPayloadAdapter.h"
#include "Vehicle.h"

UT_REGISTER_TEST(CompanyCsvLoggerTest, TestLabel::Integration, TestLabel::Vehicle)

QList<QStringList> CompanyCsvLoggerTest::_rows() const
{
    const CompanyCsvLogger* const logger = CompanyCsvLogger::instance();
    QFile file(QDir(logger->logSavePath()).filePath(logger->currentLogFileName()));
    QList<QStringList> rows;
    if (file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        for (const QString& line : QString::fromUtf8(file.readAll()).split(u'\n', Qt::SkipEmptyParts)) {
            if (!line.startsWith(u'#')) {
                rows.append(line.split(u','));
            }
        }
    }
    return rows;
}

namespace {

/// A camera on its own network, as the adapters of real ones present it
class NetworkCamera : public SimulatedPayloadAdapter
{
public:
    bool isSimulation() const override { return false; }
    float pitch() const override { return -12.345f; }
    float yaw() const override { return 20.0f; }
    float roll() const override { return 0.5f; }
    qint64 gimbalAgeMs() const override { return ageMs; }
    float zoom() const override { return 4.0f; }
    bool cameraConnected() const override { return connected; }
    float lrfDistance() const override { return 812.0f; }
    bool lrfValid() const override { return connected; }
    QString gimbalError() const override { return QStringLiteral("Motor, Power (0x3)"); }
    QString gimbalTemperature() const override { return QStringLiteral("36.5 °C"); }
    QString gimbalMotorStatus() const override { return QStringLiteral("On, no fault"); }

    qint64 ageMs = 40;
    bool connected = true;
};

const QString kNone = QStringLiteral("N/A");

}  // namespace

QString CompanyCsvLoggerTest::_cell(const QList<QStringList>& rows, const QStringList& row, const char* column)
{
    return row.value(rows.first().indexOf(QLatin1String(column)), QStringLiteral("no column"));
}

QString CompanyCsvLoggerTest::_newest(const char* column) const
{
    const QList<QStringList> rows = _rows();
    return rows.isEmpty() ? QString() : _cell(rows, rows.last(), column);
}

void CompanyCsvLoggerTest::_connect()
{
    (void) CompanyCsvLogger::instance();
    _connectMockLink(MAV_AUTOPILOT_ARDUPILOTMEGA);
    QVERIFY(vehicle());
    QTRY_VERIFY_WITH_TIMEOUT(vehicle()->isInitialConnectComplete(), TestTimeout::longMs());
    QTRY_VERIFY_WITH_TIMEOUT(_rows().size() > 5, TestTimeout::mediumMs());
}

void CompanyCsvLoggerTest::_sendGimbal(float pitchDeg, float yawDeg)
{
    mavlink_gimbal_device_attitude_status_t status{};
    status.flags = GIMBAL_DEVICE_FLAGS_YAW_IN_VEHICLE_FRAME;
    mavlink_euler_to_quaternion(0.0f, qDegreesToRadians(pitchDeg), qDegreesToRadians(yawDeg), status.q);
    status.angular_velocity_y = qDegreesToRadians(5.0f);
    mavlink_message_t message{};
    (void) mavlink_msg_gimbal_device_attitude_status_encode_chan(vehicle()->id(), MAV_COMP_ID_GIMBAL,
                                                                 mockLink()->mavlinkChannel(), &message, &status);
    mockLink()->respondWithMavlinkMessage(message);
}

void CompanyCsvLoggerTest::_sendDistance(uint8_t component, uint8_t orientation, uint16_t centimetres)
{
    mavlink_distance_sensor_t sensor{};
    sensor.orientation = orientation;
    sensor.current_distance = centimetres;
    mavlink_message_t message{};
    (void) mavlink_msg_distance_sensor_encode_chan(vehicle()->id(), component, mockLink()->mavlinkChannel(), &message,
                                                   &sensor);
    mockLink()->respondWithMavlinkMessage(message);
}

void CompanyCsvLoggerTest::_writesOnlyRecentGimbalAndLaserValues()
{
    _connect();
    // Only a simulated camera so far. The drone's obstacle sensors look forward too, but are no laser.
    for (const char* const column : {"GimbalPitch_deg", "GimbalRoll_deg", "GimbalYaw_deg", "GimbalRelYaw_deg",
                                     "GimbalPitchRate_dps", "GimbalStabilized", "Zoom_x", "GimbalDataAge_ms",
                                     "TargetLat_deg", "LRF_Distance_m", "GimbalError", "GimbalTemp_C",
                                     "GimbalMotorStatus"}) {
        QVERIFY2(_newest(column) == kNone, qPrintable(QLatin1String(column) + u' ' + _newest(column)));
    }

    _sendGimbal(-30.25f, 10.0f);
    _sendDistance(MAV_COMP_ID_USER1, MAV_SENSOR_ROTATION_NONE, 12345);
    _sendDistance(MAV_COMP_ID_AUTOPILOT1, MAV_SENSOR_ROTATION_PITCH_270, 750);
    QTRY_COMPARE_WITH_TIMEOUT(_newest("DownwardDistance_m"), QStringLiteral("7.50"), 1500);
    const QList<QStringList> rows = _rows();
    const auto cell = [&rows](const char* column) { return _cell(rows, rows.last(), column); };
    QCOMPARE(cell("GimbalPitch_deg"), QStringLiteral("-30.25"));
    QCOMPARE(cell("GimbalRelYaw_deg"), QStringLiteral("10.00"));
    QCOMPARE(cell("GimbalPitchRate_dps"), QStringLiteral("5.00"));
    QCOMPARE(cell("LRF_Distance_m").contains(QStringLiteral("7.50")), false);
    QVERIFY(cell("GimbalDataAge_ms").toInt() < 1000);

    // The drone keeps talking while its gimbal and sensors have gone silent
    QTest::qWait(3400);
    CompanyCsvLogger::instance()->logVehicleSnapshot(QStringLiteral("b.jpg"));
    const QList<QStringList> later = _rows();
    QCOMPARE(later.last().at(1), QStringLiteral("SNAPSHOT"));
    for (const QStringList& row : later.last(2)) {
        QCOMPARE(row.size(), later.first().size());
        for (const char* const column : {"GimbalPitch_deg", "GimbalRoll_deg", "GimbalYaw_deg", "GimbalRelYaw_deg",
                                         "GimbalPitchRate_dps", "GimbalYawRate_dps", "LRF_Distance_m",
                                         "DownwardDistance_m"}) {
            QVERIFY2(_cell(later, row, column) == kNone, qPrintable(QLatin1String(column) + u' ' + row.join(u',')));
        }
        QVERIFY(_cell(later, row, "GimbalDataAge_ms").toInt() >= 3000);
        QVERIFY(_cell(later, row, "DroneDataAge_ms").toInt() < 1500);
    }

    _sendGimbal(-45.0f, 0.0f);
    QTRY_COMPARE_WITH_TIMEOUT(_newest("GimbalPitch_deg"), QStringLiteral("-45.00"), 1500);
}

void CompanyCsvLoggerTest::_writesPayloadGimbal()
{
    CompanyPayloadInterface* const before = CompanyPayloadInterface::instance();
    NetworkCamera camera;
    CompanyPayloadInterface::setInstance(&camera);
    const auto restore = qScopeGuard([before]() { CompanyPayloadInterface::setInstance(before); });
    _connect();

    QTRY_COMPARE_WITH_TIMEOUT(_newest("GimbalPitch_deg"), QStringLiteral("-12.35"), 1500);
    QCOMPARE(_newest("GimbalRelYaw_deg"), QStringLiteral("20.00"));
    QCOMPARE(_newest("GimbalDataAge_ms"), QStringLiteral("40"));
    QCOMPARE(_newest("Zoom_x"), QStringLiteral("4.00"));
    QCOMPARE(_newest("LRF_Distance_m"), QStringLiteral("812.00"));
    // A comma would move everything behind it into the wrong column
    QCOMPARE(_newest("GimbalError"), QStringLiteral("Motor; Power (0x3)"));
    QCOMPARE(_newest("GimbalTemp_C"), QStringLiteral("36.5"));
    QCOMPARE(_newest("GimbalMotorStatus"), QStringLiteral("On; no fault"));
    const QList<QStringList> rows = _rows();
    QCOMPARE(rows.last().size(), rows.first().size());

    // Still connected, but the angles no longer arrive
    camera.ageMs = 5000;
    QTRY_COMPARE_WITH_TIMEOUT(_newest("GimbalPitch_deg"), kNone, 1500);
    QCOMPARE(_newest("GimbalDataAge_ms"), QStringLiteral("5000"));
    QCOMPARE(_newest("Zoom_x"), QStringLiteral("4.00"));
    camera.connected = false;
    QTRY_COMPARE_WITH_TIMEOUT(_newest("Zoom_x"), kNone, 1500);
    QCOMPARE(_newest("LRF_Distance_m"), kNone);
}

void CompanyCsvLoggerTest::_noSeaLevelHeightWithoutFix()
{
    _connect();
    QTRY_VERIFY_WITH_TIMEOUT(_newest("AltAMSL_m") != kNone, TestTimeout::mediumMs());

    // The simulated drone reports its own fix in between
    mavlink_gps_raw_int_t gps{};
    gps.fix_type = GPS_FIX_TYPE_NO_FIX;
    for (int i = 0; i < 100 && _newest("GPSFixType") != QStringLiteral("No Fix"); ++i) {
        mavlink_message_t message{};
        (void) mavlink_msg_gps_raw_int_encode_chan(vehicle()->id(), MAV_COMP_ID_AUTOPILOT1,
                                                   mockLink()->mavlinkChannel(), &message, &gps);
        mockLink()->respondWithMavlinkMessage(message);
        QTest::qWait(20);
    }
    int without = 0;
    const QList<QStringList> rows = _rows();
    for (const QStringList& row : rows.mid(1)) {
        const bool noFix = _cell(rows, row, "GPSFixType") == QStringLiteral("No Fix");
        if (noFix) {
            ++without;
            QCOMPARE(_cell(rows, row, "AltAMSL_m"), kNone);
            QVERIFY(_cell(rows, row, "AltRel_m") != kNone);
        }
    }
    QVERIFY(without > 0);
}

void CompanyCsvLoggerTest::_ageGrowsWhileDroneIsSilent()
{
    CompanyCsvLogger* const logger = CompanyCsvLogger::instance();
    _connect();

    const QStringList columns = _rows().first();
    // Columns are only ever added behind the older ones
    QCOMPARE(columns.mid(columns.indexOf(QStringLiteral("EventDetails"))),
             QStringList({"EventDetails", "DroneDataAge_ms", "GimbalDataAge_ms", "GimbalError", "GimbalTemp_C",
                          "GimbalMotorStatus", "PressureAlt_m", "DownwardDistance_m"}));
    QVERIFY(_newest("DroneDataAge_ms").toInt() < 1000);

    mockLink()->setCommLost(true);
    QTest::qWait(2000);
    logger->logRecordStartEvent(QStringLiteral("a.mkv"));
    logger->logRecordStopEvent(QStringLiteral("a.mkv"), 1);
    logger->logVehicleSnapshot(QStringLiteral("a.jpg"));
    QTest::qWait(300);
    const QList<QStringList> silent = _rows();
    QVERIFY(_cell(silent, silent.last(), "DroneDataAge_ms").toInt() >= 2000);
    QStringList kinds;
    for (const QStringList& row : silent.mid(1)) {
        QVERIFY2(row.size() == columns.size(), qPrintable(row.join(u',')));
        if (row.at(1) != QStringLiteral("TELEMETRY")) {
            kinds.append(row.at(1));
            QVERIFY2(_cell(silent, row, "DroneDataAge_ms").toInt() >= 1900, qPrintable(row.join(u',')));
        }
    }
    QCOMPARE(kinds, QStringList({"RECORD_START", "RECORD_STOP", "SNAPSHOT"}));

    mockLink()->setCommLost(false);
    QTRY_VERIFY_WITH_TIMEOUT(_newest("DroneDataAge_ms").toInt() < 1000, TestTimeout::mediumMs());
}

void CompanyCsvLoggerTest::_droneClockIsSteadyAndHeld()
{
    CompanyCsvLogger* const logger = CompanyCsvLogger::instance();
    logger->_forgetDroneTime();
    const auto offset = [logger]() { return logger->droneTimeAt(0); };
    QCOMPARE(logger->timeSource(), QStringLiteral("PC"));
    QCOMPARE(offset(), 0);

    // An hour ahead of the computer, with messages that take up to 90 ms longer than the fastest
    constexpr qint64 kAheadMs = 3600 * 1000;
    const auto send = [logger](qint64 delayMs) {
        logger->_noteDroneTime(QDateTime::currentMSecsSinceEpoch() + kAheadMs - delayMs);
    };
    send(20);
    for (const qint64 delayMs : {90, 40, 70, 25, 60}) {
        send(delayMs);
        QVERIFY2(qAbs(offset() - (kAheadMs - 20)) <= 2, qPrintable(QString::number(offset())));
    }
    QCOMPARE(logger->timeSource(), QStringLiteral("DRONE"));

    // Held up by a dropout
    for (const qint64 delayMs : {4000, 3000, 2000, 1000}) {
        send(delayMs);
        QVERIFY(qAbs(offset() - (kAheadMs - 20)) <= 2);
    }

    // Contact is lost: the clock goes on as before
    logger->_disconnectVehicle();
    QCOMPARE(logger->timeSource(), QStringLiteral("DRONE (held)"));
    QVERIFY(qAbs(logger->currentDroneTimeMs() - (QDateTime::currentMSecsSinceEpoch() + kAheadMs - 20)) <= 5);
    logger->_forgetDroneTime();
}

void CompanyCsvLoggerTest::_droneClockFollowsARealChange()
{
    CompanyCsvLogger* const logger = CompanyCsvLogger::instance();
    logger->_forgetDroneTime();
    const auto send = [logger](qint64 offsetMs) {
        logger->_noteDroneTime(QDateTime::currentMSecsSinceEpoch() + offsetMs);
    };
    send(0);
    send(60000);
    QVERIFY(qAbs(logger->droneTimeAt(0) - 60000) <= 2);
    for (int i = 0; i < 25; ++i) {
        send(-5000);
    }
    QVERIFY(qAbs(logger->droneTimeAt(0) + 5000) <= 2);
    logger->_forgetDroneTime();
}
