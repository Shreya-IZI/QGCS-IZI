#include "CompanyDataOutputTest.h"

#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtTest/QTest>

#include <cmath>

#include "CompanyCsvLogger.h"
#include "CompanyDataOutput.h"
#include "MockLink.h"
#include "Vehicle.h"

UT_REGISTER_TEST(CompanyDataOutputTest, TestLabel::Integration, TestLabel::Vehicle)

QJsonObject CompanyDataOutputTest::_group(CompanyDataOutput& output, const char* name)
{
    return QJsonDocument::fromJson(output._buildTelemetryPayload(vehicle())).object().value(QLatin1String(name)).toObject();
}

void CompanyDataOutputTest::_connect()
{
    (void) CompanyCsvLogger::instance();
    _connectMockLink(MAV_AUTOPILOT_ARDUPILOTMEGA);
    QVERIFY(vehicle());
    QTRY_VERIFY_WITH_TIMEOUT(vehicle()->isInitialConnectComplete(), TestTimeout::longMs());
}

void CompanyDataOutputTest::_sendImu(uint8_t component, int16_t mag)
{
    mavlink_raw_imu_t imu{};
    imu.xmag = imu.ymag = imu.zmag = mag;
    mavlink_message_t message{};
    (void) mavlink_msg_raw_imu_encode_chan(vehicle()->id(), component, mockLink()->mavlinkChannel(), &message, &imu);
    mockLink()->respondWithMavlinkMessage(message);
}

void CompanyDataOutputTest::_sendPressure()
{
    mavlink_scaled_pressure_t pressure{};
    pressure.press_abs = 954.61f;
    mavlink_message_t message{};
    (void) mavlink_msg_scaled_pressure_encode_chan(vehicle()->id(), MAV_COMP_ID_AUTOPILOT1,
                                                   mockLink()->mavlinkChannel(), &message, &pressure);
    mockLink()->respondWithMavlinkMessage(message);
}

void CompanyDataOutputTest::_sendGps(uint8_t fix)
{
    mavlink_gps_raw_int_t gps{};
    gps.fix_type = fix;
    gps.satellites_visible = fix > 1 ? 14 : 0;
    gps.eph = fix > 1 ? 90 : UINT16_MAX;
    gps.epv = fix > 1 ? 120 : UINT16_MAX;
    mavlink_message_t message{};
    (void) mavlink_msg_gps_raw_int_encode_chan(vehicle()->id(), MAV_COMP_ID_AUTOPILOT1, mockLink()->mavlinkChannel(),
                                               &message, &gps);
    mockLink()->respondWithMavlinkMessage(message);
}

void CompanyDataOutputTest::_pressureAltitude()
{
    QVERIFY(std::abs(CompanyDataOutput::pressureAltitudeM(1013.25)) < 0.01);
    // Standard atmosphere tables: 500 m and 1000 m
    QVERIFY(std::abs(CompanyDataOutput::pressureAltitudeM(954.61) - 500.0) < 1.0);
    QVERIFY(std::abs(CompanyDataOutput::pressureAltitudeM(898.75) - 1000.0) < 1.0);
    QVERIFY(std::isnan(CompanyDataOutput::pressureAltitudeM(0.0)));
}

void CompanyDataOutputTest::_nothingKnownWithoutDrone()
{
    CompanyDataOutput output;
    for (const char* const group : {"gps", "autopilot", "barometer", "magnetometer", "lrf"}) {
        const QJsonObject object = _group(output, group);
        QCOMPARE(object["status"].toString(), QStringLiteral("none"));
        QVERIFY(object["age_ms"].isNull());
    }
    QVERIFY(_group(output, "gps")["latitude_deg"].isNull());
    QVERIFY(_group(output, "autopilot")["pitch_deg"].isNull());
    QVERIFY(_group(output, "barometer")["pressure_hpa"].isNull());
    QVERIFY(_group(output, "magnetometer")["mag_x_mg"].isNull());
    QVERIFY(_group(output, "lrf")["distance_m"].isNull());
    QCOMPARE(_group(output, "gps")["valid"].toBool(true), false);
}

void CompanyDataOutputTest::_usesOnlyAutopilotSensors()
{
    _connect();
    CompanyDataOutput output;
    // Another device alone is not the drone's magnetometer
    _sendImu(MAV_COMP_ID_GIMBAL, 0);
    QTest::qWait(300);
    QCOMPARE(_group(output, "magnetometer")["status"].toString(), QStringLiteral("none"));

    _sendImu(MAV_COMP_ID_AUTOPILOT1, 123);
    QTRY_COMPARE_WITH_TIMEOUT(_group(output, "magnetometer")["mag_x_mg"].toDouble(), 123.0,
                              TestTimeout::mediumMs());
    _sendImu(MAV_COMP_ID_GIMBAL, 0);
    QTest::qWait(300);
    const QJsonObject mag = _group(output, "magnetometer");
    QCOMPARE(mag["mag_x_mg"].toDouble(), 123.0);
    QCOMPARE(mag["status"].toString(), QStringLiteral("live"));
    QCOMPARE(CompanyCsvLogger::instance()->lastMagZ(), 123.0);
}

void CompanyDataOutputTest::_marksOldData()
{
    _connect();
    CompanyDataOutput output;
    _sendPressure();
    QTRY_COMPARE_WITH_TIMEOUT(_group(output, "barometer")["status"].toString(), QStringLiteral("live"),
                              TestTimeout::mediumMs());
    QVERIFY(std::abs(_group(output, "barometer")["pressure_altitude_m"].toDouble() - 500.0) < 1.0);

    // Not sent again, while the drone keeps talking
    QTest::qWait(3300);
    const QJsonObject baro = _group(output, "barometer");
    QCOMPARE(baro["status"].toString(), QStringLiteral("old"));
    QCOMPARE(baro["available"].toBool(true), false);
    QVERIFY(baro["age_ms"].toInt() >= 3300);
    // The last value is still there for whoever wants it
    QVERIFY(std::abs(baro["pressure_hpa"].toDouble() - 954.61) < 0.01);
}

void CompanyDataOutputTest::_hidesPositionWithoutFix()
{
    _connect();
    CompanyDataOutput output;
    QTRY_VERIFY_WITH_TIMEOUT(_group(output, "gps")["valid"].toBool(), TestTimeout::mediumMs());
    QVERIFY(!_group(output, "gps")["latitude_deg"].isNull());

    // The simulated drone keeps reporting its own fix in between, so look at a packet built right after this one
    QJsonObject gps;
    for (int i = 0; i < 100 && gps["fix_type"].toInt(-1) != GPS_FIX_TYPE_NO_FIX; ++i) {
        _sendGps(GPS_FIX_TYPE_NO_FIX);
        QTest::qWait(20);
        gps = _group(output, "gps");
    }
    QCOMPARE(gps["fix_type"].toInt(-1), static_cast<int>(GPS_FIX_TYPE_NO_FIX));
    QCOMPARE(gps["valid"].toBool(true), false);
    QVERIFY(gps["latitude_deg"].isNull());
    QVERIFY(gps["longitude_deg"].isNull());
    QVERIFY(gps["alt_amsl_m"].isNull());
    QVERIFY(gps["hdop"].isNull());
    QCOMPARE(gps["satellites"].toInt(-1), 0);
}
