#include "SeaSplashDetectorTest.h"

#include <QtCore/QtMath>
#include <QtPositioning/QGeoCoordinate>
#include <cmath>

#include "AppSettings.h"
#include "CompanyCsvLogger.h"
#include "LensCalibration.h"
#include "LensCalibrationTest.h"
#include "MockLink.h"
#include "SeaSplashDetector.h"
#include "SettingsManager.h"
#include "Vehicle.h"

UT_REGISTER_TEST(SeaSplashDetectorTest, TestLabel::Integration, TestLabel::Vehicle)

namespace {
constexpr double kNominalHfovDeg = 67.4;
constexpr double kAspect = 9.0 / 16.0;
}  // namespace

void SeaSplashDetectorTest::init()
{
    VehicleTestManualConnect::init();
    _saveDir = std::make_unique<QTemporaryDir>();
    QVERIFY(_saveDir->isValid());
    Fact* const savePath = SettingsManager::instance()->appSettings()->savePath();
    _previousSavePath = savePath->rawValue();
    savePath->setRawValue(_saveDir->path());
    // Both follow the active vehicle from the moment they exist
    (void) CompanyCsvLogger::instance();
    (void) SeaSplashDetector::instance();
    _connectMockLink(MAV_AUTOPILOT_ARDUPILOTMEGA);
    QVERIFY(vehicle());
    QTRY_VERIFY_WITH_TIMEOUT(vehicle()->isInitialConnectComplete(), TestTimeout::longMs());
    QTRY_VERIFY_WITH_TIMEOUT(vehicle()->coordinate().isValid(), TestTimeout::mediumMs());
}

void SeaSplashDetectorTest::cleanup()
{
    LensCalibration::instance()->remove();
    SeaSplashDetector::instance()->clearSplashEvents();
    SettingsManager::instance()->appSettings()->savePath()->setRawValue(_previousSavePath);
    VehicleTestManualConnect::cleanup();
}

void SeaSplashDetectorTest::_pointGimbal(double pitchDeg, double yawDeg, bool yawFromNose)
{
    mavlink_gimbal_device_attitude_status_t status{};
    mavlink_euler_to_quaternion(0.0f, static_cast<float>(qDegreesToRadians(pitchDeg)),
                                static_cast<float>(qDegreesToRadians(yawDeg)), status.q);
    status.flags =
        yawFromNose ? GIMBAL_DEVICE_FLAGS_YAW_IN_VEHICLE_FRAME : GIMBAL_DEVICE_FLAGS_YAW_IN_EARTH_FRAME;
    mavlink_message_t message{};
    (void) mavlink_msg_gimbal_device_attitude_status_encode_chan(vehicle()->id(), MAV_COMP_ID_GIMBAL,
                                                                 mockLink()->mavlinkChannel(), &message, &status);
    mockLink()->respondWithMavlinkMessage(message);
    const CompanyCsvLogger* const csv = CompanyCsvLogger::instance();
    QTRY_VERIFY_WITH_TIMEOUT(
        csv->hasLiveGimbalAttitude() && qAbs(csv->lastGimbalPitch() - pitchDeg) < 0.01 &&
            qAbs(std::remainder((yawFromNose ? csv->lastGimbalBodyYaw() : csv->lastGimbalYaw()) - yawDeg, 360.0)) <
                0.01,
        TestTimeout::mediumMs());
}

// Builds the ray from the camera's own axes in north/east/down, unlike the detector's in-plane trigonometry
void SeaSplashDetectorTest::_compareWithExpected(double right, double down, double pitchDeg, double yawDeg)
{
    const double pitch = qDegreesToRadians(pitchDeg);
    const double yaw = qDegreesToRadians(yawDeg);
    const double ahead[3] = {std::cos(pitch) * std::cos(yaw), std::cos(pitch) * std::sin(yaw), -std::sin(pitch)};
    const double side[3] = {-std::sin(yaw), std::cos(yaw), 0.0};
    const double below[3] = {ahead[1] * side[2] - ahead[2] * side[1], ahead[2] * side[0] - ahead[0] * side[2],
                             ahead[0] * side[1] - ahead[1] * side[0]};
    double ray[3];
    for (int i = 0; i < 3; ++i) {
        ray[i] = ahead[i] + right * side[i] + down * below[i];
    }
    const double height = vehicle()->altitudeAMSL()->rawValue().toDouble();
    const double north = height * ray[0] / ray[2];
    const double east = height * ray[1] / ray[2];

    const QVariantMap splash = SeaSplashDetector::instance()->latestSplash();
    QVERIFY(splash.value("hasGeo").toBool());
    const QGeoCoordinate found(splash.value("latitude").toDouble(), splash.value("longitude").toDouble());
    const QGeoCoordinate drone = vehicle()->coordinate();
    constexpr double kEarthRadiusM = 6371000.0;
    const double foundNorth = qDegreesToRadians(found.latitude() - drone.latitude()) * kEarthRadiusM;
    const double foundEast = qDegreesToRadians(found.longitude() - drone.longitude()) * kEarthRadiusM *
                             std::cos(qDegreesToRadians(0.5 * (found.latitude() + drone.latitude())));
    const double errorM = std::hypot(foundNorth - north, foundEast - east);
    QVERIFY2(errorM < 0.1 + 0.002 * std::hypot(north, east),
             qPrintable(QStringLiteral("off by %1 m at %2 m").arg(errorM).arg(std::hypot(north, east))));
}

void SeaSplashDetectorTest::_locatesSplash_data()
{
    QTest::addColumn<double>("pitchDeg");
    QTest::addColumn<double>("yawDeg");
    QTest::addColumn<bool>("yawFromNose");
    QTest::newRow("shallow, north-east") << -35.0 << 40.0 << false;
    QTest::newRow("45 down, south-west") << -45.0 << -130.0 << false;
    QTest::newRow("steep, across north") << -70.0 << 359.0 << false;
    QTest::newRow("almost straight down") << -89.0 << 100.0 << false;
    QTest::newRow("yaw from the nose") << -50.0 << 60.0 << true;
}

void SeaSplashDetectorTest::_locatesSplash()
{
    QFETCH(double, pitchDeg);
    QFETCH(double, yawDeg);
    QFETCH(bool, yawFromNose);
    _pointGimbal(pitchDeg, yawDeg, yawFromNose);

    const double tanHalfH = std::tan(qDegreesToRadians(0.5 * kNominalHfovDeg));
    for (const double x : {0.1, 0.5, 0.9}) {
        for (const double y : {0.1, 0.35, 0.5, 0.9}) {
            SeaSplashDetector::instance()->simulateSplashEvent(x, y);
            _compareWithExpected((2.0 * x - 1.0) * tanHalfH, (2.0 * y - 1.0) * tanHalfH * kAspect, pitchDeg,
                                 CompanyCsvLogger::instance()->lastGimbalYaw());
        }
    }
}

void SeaSplashDetectorTest::_correctsLensDistortion()
{
    QCOMPARE(LensCalibrationTest::importTestLens(), QString());
    _pointGimbal(-45.0, 75.0, false);
    const QPointF centre = LensCalibrationTest::centreDirection();
    for (const QPointF& direction : {QPointF(0.5, 0.25), QPointF(-0.5, -0.2), QPointF(0.45, -0.25), QPointF(0, 0)}) {
        const QPointF shown = LensCalibrationTest::pictureOf(direction.x(), direction.y());
        SeaSplashDetector::instance()->simulateSplashEvent(shown.x(), shown.y());
        _compareWithExpected(direction.x() - centre.x(), direction.y() - centre.y(), -45.0, 75.0);
    }
}

void SeaSplashDetectorTest::_noLocationNearHorizon()
{
    _pointGimbal(-10.0, 0.0, false);
    SeaSplashDetector::instance()->simulateSplashEvent(0.5, 0.1);
    QVERIFY(!SeaSplashDetector::instance()->latestSplash().value("hasGeo").toBool());
}
