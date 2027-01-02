#include "SeaSplashDetectorTest.h"

#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QFileInfo>
#include <QtCore/QRegularExpression>
#include <QtCore/QtMath>
#include <QtGui/QImage>
#include <QtGui/QPainter>
#include <QtMultimedia/QVideoFrame>
#include <QtMultimedia/QVideoSink>
#include <QtPositioning/QGeoCoordinate>

#include <cmath>

#include "AppSettings.h"
#include "CameraGeometry.h"
#include "CompanyCsvLogger.h"
#include "CompanyPayloadInterface.h"
#include "LensCalibration.h"
#include "LensCalibrationTest.h"
#include "MockLink.h"
#include "SeaSplashDetector.h"
#include "SettingsManager.h"
#include "TargetLocator.h"
#include "Vehicle.h"

UT_REGISTER_TEST(SeaSplashDetectorTest, TestLabel::Integration, TestLabel::Vehicle)

namespace {
constexpr double kNominalHfovDeg = 67.4;
constexpr double kAspect = 9.0 / 16.0;
constexpr QPointF kSplash(0.8, 0.7);         ///< In the daylight picture
constexpr QPointF kThermalSplash(0.3, 0.3);  ///< In the thermal picture, larger than the real one

/// The camera's split view with each picture 960 x 540, or filling the height if there are no bars
QImage splitFrame(bool daylightLeft, bool bars, bool splash)
{
    QImage frame(1920, 1080, QImage::Format_RGB32);
    frame.fill(Qt::black);
    QPainter painter(&frame);
    const double top = bars ? 270.0 : 0.0;
    const double height = bars ? 540.0 : 1080.0;
    const QRectF daylight(daylightLeft ? 0.0 : 960.0, top, 960.0, height);
    const QRectF thermal(daylightLeft ? 960.0 : 0.0, top, 960.0, height);
    painter.fillRect(daylight, QColor(40, 70, 90));
    painter.fillRect(thermal, QColor(70, 70, 70));
    if (splash) {
        const auto draw = [&painter](const QRectF& picture, const QPointF& at, double size) {
            painter.fillRect(QRectF(picture.x() + at.x() * 960.0 - size / 2.0,
                                    picture.y() + at.y() * picture.height() - size / 2.0, size, size),
                             Qt::white);
        };
        draw(daylight, kSplash, 60.0);
        draw(thermal, kThermalSplash, 120.0);
    }
    return frame;
}
}  // namespace

void SeaSplashDetectorTest::init()
{
    VehicleTestManualConnect::init();
    _saveDir = std::make_unique<QTemporaryDir>();
    QVERIFY(_saveDir->isValid());
    Fact* const savePath = SettingsManager::instance()->appSettings()->savePath();
    _previousSavePath = savePath->rawValue();
    savePath->setRawValue(_saveDir->path());
    // Frames are converted without a GPU
    ignoreLogMessage("default", QtWarningMsg, QRegularExpression("No RHI backend"));
    _previousCameraView = CompanyPayloadInterface::instance()->cameraView();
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
    SeaSplashDetector* const detector = SeaSplashDetector::instance();
    detector->setEnabled(false);
    detector->setVideoSink(nullptr);
    detector->setDaylightSide(SeaSplashDetector::DaylightSide::Unknown);
    detector->clearSplashEvents();
    CompanyPayloadInterface::instance()->setCameraView(_previousCameraView);
    SettingsManager::instance()->appSettings()->savePath()->setRawValue(_previousSavePath);
    VehicleTestManualConnect::cleanup();
}

void SeaSplashDetectorTest::_pointGimbal(double pitchDeg, double yawDeg, bool yawFromNose, double rollDeg)
{
    mavlink_gimbal_device_attitude_status_t status{};
    mavlink_euler_to_quaternion(static_cast<float>(qDegreesToRadians(rollDeg)), static_cast<float>(qDegreesToRadians(pitchDeg)),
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
            qAbs(csv->lastGimbalRoll() - rollDeg) < 0.01 &&
            qAbs(std::remainder((yawFromNose ? csv->lastGimbalBodyYaw() : csv->lastGimbalYaw()) - yawDeg, 360.0)) <
                0.01,
        TestTimeout::mediumMs());
}

void SeaSplashDetectorTest::_compareWithExpected(double right, double down, double pitchDeg, double yawDeg)
{
    const QVariantMap splash = SeaSplashDetector::instance()->latestSplash();
    QVERIFY(splash.value("hasGeo").toBool());
    _compareWithExpected(splash, vehicle()->altitudeAMSL()->rawValue().toDouble(), right, down, pitchDeg, yawDeg, 0.0);
}

// Builds the ray from the camera's own axes in north/east/down, unlike the detector's in-plane trigonometry
void SeaSplashDetectorTest::_compareWithExpected(const QVariantMap& location, double heightM, double right, double down,
                                                 double pitchDeg, double yawDeg, double rollDeg)
{
    const double pitch = qDegreesToRadians(pitchDeg);
    const double yaw = qDegreesToRadians(yawDeg);
    const double roll = qDegreesToRadians(rollDeg);
    const double ahead[3] = {std::cos(pitch) * std::cos(yaw), std::cos(pitch) * std::sin(yaw), -std::sin(pitch)};
    const double side[3] = {-std::sin(yaw), std::cos(yaw), 0.0};
    const double below[3] = {ahead[1] * side[2] - ahead[2] * side[1], ahead[2] * side[0] - ahead[0] * side[2],
                             ahead[0] * side[1] - ahead[1] * side[0]};
    double ray[3];
    for (int i = 0; i < 3; ++i) {
        // Rolled to the right, the camera's right side dips and its lower side swings left
        const double rolledSide = std::cos(roll) * side[i] + std::sin(roll) * below[i];
        const double rolledBelow = std::cos(roll) * below[i] - std::sin(roll) * side[i];
        ray[i] = ahead[i] + right * rolledSide + down * rolledBelow;
    }
    const double north = heightM * ray[0] / ray[2];
    const double east = heightM * ray[1] / ray[2];

    const QGeoCoordinate found(location.value("latitude").toDouble(), location.value("longitude").toDouble());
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

void SeaSplashDetectorTest::_locatesAnyPointWithTiltedCamera_data()
{
    QTest::addColumn<double>("pitchDeg");
    QTest::addColumn<double>("rollDeg");
    QTest::newRow("level") << -45.0 << 0.0;
    QTest::newRow("rolled right") << -45.0 << 12.0;
    QTest::newRow("rolled left, steep") << -75.0 << -20.0;
}

void SeaSplashDetectorTest::_locatesAnyPointWithTiltedCamera()
{
    QFETCH(double, pitchDeg);
    QFETCH(double, rollDeg);
    constexpr double kYawDeg = 130.0;
    constexpr double kFlyingHeightM = 60.0;
    // Taking off creates QGCPressure, which warns on computers without a pressure sensor
    ignoreLogMessage("Utilities.QGCSensors", QtWarningMsg, QRegularExpression("[Pp]ressure"));
    vehicle()->sendMavCommand(vehicle()->defaultComponentId(), MAV_CMD_NAV_TAKEOFF, true, 0, 0, 0, 0, 0, 0,
                              static_cast<float>(kFlyingHeightM));
    QTRY_VERIFY_WITH_TIMEOUT(qAbs(vehicle()->altitudeRelative()->rawValue().toDouble() - kFlyingHeightM) < 0.5,
                             TestTimeout::longMs());
    _pointGimbal(pitchDeg, kYawDeg, false, rollDeg);

    const TargetLocator* const locator = TargetLocator::instance();
    // The ground in view is 40 m below the drone, although the takeoff point is 60 m below
    constexpr double kLaserHeightM = 40.0;
    const double laserM = kLaserHeightM / std::sin(qDegreesToRadians(-pitchDeg));
    for (const QPointF& direction : {QPointF(0, 0), QPointF(0.5, 0.3), QPointF(-0.5, 0.3), QPointF(0.4, -0.3)}) {
        const QVariantMap byHeight = locator->locate(direction.x(), direction.y(), qQNaN());
        QVERIFY(!byHeight.isEmpty());
        _compareWithExpected(byHeight, vehicle()->altitudeRelative()->rawValue().toDouble(), direction.x(),
                             direction.y(), pitchDeg, kYawDeg, rollDeg);
        const QVariantMap byLaser = locator->locate(direction.x(), direction.y(), laserM);
        QVERIFY(!byLaser.isEmpty());
        _compareWithExpected(byLaser, kLaserHeightM, direction.x(), direction.y(), pitchDeg, kYawDeg, rollDeg);
        QVERIFY(qAbs(vehicle()->altitudeAMSL()->rawValue().toDouble() - byLaser.value("altitude").toDouble() -
                     kLaserHeightM) < 0.01);
    }
    // Above the horizon
    QVERIFY(locator->locate(0.0, -10.0, qQNaN()).isEmpty());

    // The corners of the ground in view are where the corners of the picture point
    const double halfWidth = std::tan(qDegreesToRadians(0.5 * 50.0));
    const double halfHeight = std::tan(qDegreesToRadians(0.5 * 30.0));
    const QVariantList corners = locator->footprint(50.0, 30.0, qQNaN());
    QCOMPARE(corners.size(), 4);
    const QList<QPointF> pictureCorners{QPointF(-halfWidth, -halfHeight), QPointF(halfWidth, -halfHeight),
                                        QPointF(halfWidth, halfHeight), QPointF(-halfWidth, halfHeight)};
    for (int i = 0; i < corners.size(); ++i) {
        const auto corner = corners.at(i).value<QGeoCoordinate>();
        const QVariantMap location{{"latitude", corner.latitude()}, {"longitude", corner.longitude()}};
        _compareWithExpected(location, vehicle()->altitudeRelative()->rawValue().toDouble(), pictureCorners.at(i).x(),
                             pictureCorners.at(i).y(), pitchDeg, kYawDeg, rollDeg);
    }

    // Level: only the picture's lower part shows ground, from 60 m / tan(15 deg) = 224 m ahead to the horizon limit
    _pointGimbal(0.0, kYawDeg, false);
    const QVariantList level = locator->footprint(50.0, 30.0, qQNaN());
    QCOMPARE(level.size(), 4);
    const auto distanceTo = [&](int i) { return vehicle()->coordinate().distanceTo(level.at(i).value<QGeoCoordinate>()); };
    const double nearM = kFlyingHeightM / halfHeight * std::hypot(1.0, halfWidth);
    QVERIFY(qAbs(distanceTo(2) - nearM) < 5.0 && qAbs(distanceTo(3) - nearM) < 5.0);
    QVERIFY(distanceTo(0) > 1000.0 && distanceTo(0) <= CameraGeometry::MAX_FOOTPRINT_M + 5.0);
    QVERIFY(qAbs(distanceTo(0) - distanceTo(1)) < 5.0);

    // Looking at the sky there is no ground to draw
    _pointGimbal(20.0, kYawDeg, false);
    QVERIFY(locator->footprint(50.0, 30.0, qQNaN()).isEmpty());
}

void SeaSplashDetectorTest::_splitViewFindsAndLocatesSplash_data()
{
    QTest::addColumn<bool>("daylightLeft");
    QTest::newRow("daylight left") << true;
    QTest::newRow("daylight right") << false;
}

void SeaSplashDetectorTest::_splitViewFindsAndLocatesSplash()
{
    QFETCH(bool, daylightLeft);
    _pointGimbal(-45.0, 30.0, false);
    CompanyPayloadInterface::instance()->setCameraView("DUAL");
    SeaSplashDetector* const detector = SeaSplashDetector::instance();
    detector->setDaylightSide(daylightLeft ? SeaSplashDetector::DaylightSide::Left
                                           : SeaSplashDetector::DaylightSide::Right);
    QVideoSink sink;
    detector->setVideoSink(&sink);
    detector->setEnabled(true);

    QTRY_VERIFY_WITH_TIMEOUT(
        [&]() {
            sink.setVideoFrame(QVideoFrame(splitFrame(daylightLeft, true, false)));
            return detector->statusText().contains("ACTIVE");
        }(),
        TestTimeout::longMs());
    QVERIFY(!detector->statusText().contains("no locations"));
    QTRY_VERIFY_WITH_TIMEOUT(
        [&]() {
            sink.setVideoFrame(QVideoFrame(splitFrame(daylightLeft, true, true)));
            return !detector->splashEvents().isEmpty();
        }(),
        TestTimeout::longMs());

    // The dataset gets the daylight picture alone, without marks, and a box that fits the 60 pixel splash
    const QDir dataset(_saveDir->filePath("Sea Splash Detector"));
    const QStringList photos = QDir(dataset.filePath("images")).entryList(QDir::Files);
    QCOMPARE(photos.size(), 1);
    const QImage photo(dataset.filePath("images/" + photos.first()));
    QCOMPARE(photo.size(), QSize(960, 540));
    QCOMPARE_LT(qAbs(qRed(photo.pixel(photo.rect().center())) - 40), 6);
    QFile label(dataset.filePath("labels/" + QFileInfo(photos.first()).baseName() + ".txt"));
    QVERIFY(label.open(QIODevice::ReadOnly));
    const QStringList box = QString::fromUtf8(label.readAll()).simplified().split(' ');
    QCOMPARE(box.size(), 5);
    QCOMPARE_LT(qAbs(box[1].toDouble() - kSplash.x()), 0.01);
    QCOMPARE_LT(qAbs(box[2].toDouble() - kSplash.y()), 0.01);
    QCOMPARE_LT(qAbs(box[3].toDouble() - 60.0 / 960.0), 0.015);
    QFile datasheet(dataset.filePath("datasheet.csv"));
    QVERIFY(datasheet.open(QIODevice::ReadOnly));
    const QStringList rows = QString::fromUtf8(datasheet.readAll()).trimmed().split('\n');
    QCOMPARE(rows.size(), 2);
    QCOMPARE(rows[1].count(','), rows[0].count(','));
    QVERIFY(rows[1].startsWith(photos.first() + ",,"));  // Not checked by a person yet

    // The box is drawn over the whole frame, on the daylight picture
    const QPointF centre = detector->activeBoxNorm().center();
    QCOMPARE_LT(qAbs(centre.x() - ((daylightLeft ? 0.0 : 0.5) + 0.5 * kSplash.x())), 0.01);
    QCOMPARE_LT(qAbs(centre.y() - (0.25 + 0.5 * kSplash.y())), 0.01);

    const QRectF picture(daylightLeft ? 0.0 : 0.5, 0.25, 0.5, 0.5);
    const double x = (centre.x() - picture.x()) / picture.width();
    const double y = (centre.y() - picture.y()) / picture.height();
    const double tanHalfH = std::tan(qDegreesToRadians(0.5 * kNominalHfovDeg));
    _compareWithExpected((2.0 * x - 1.0) * tanHalfH, (2.0 * y - 1.0) * tanHalfH * kAspect, -45.0, 30.0);
}

void SeaSplashDetectorTest::_splitViewWithoutKnownLayoutGivesNoLocation()
{
    _pointGimbal(-45.0, 30.0, false);
    CompanyPayloadInterface::instance()->setCameraView("DUAL");
    SeaSplashDetector* const detector = SeaSplashDetector::instance();
    QVideoSink sink;
    detector->setVideoSink(&sink);
    const auto located = [&](bool bars) {
        sink.setVideoFrame(QVideoFrame(splitFrame(true, bars, false)));
        detector->simulateSplashEvent();
        return detector->latestSplash().value("hasGeo").toBool();
    };

    QVERIFY(!located(true));
    detector->setDaylightSide(SeaSplashDetector::DaylightSide::Left);
    QVERIFY(!located(false));
    QVERIFY(located(true));
    CompanyPayloadInterface::instance()->setCameraView("EO");
    detector->setDaylightSide(SeaSplashDetector::DaylightSide::Unknown);
    QVERIFY(located(false));
}
