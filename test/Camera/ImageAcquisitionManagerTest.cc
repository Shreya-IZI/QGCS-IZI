#include "ImageAcquisitionManagerTest.h"

#include <QtCore/QRegularExpression>
#include <QtGui/QImage>
#include <QtMultimedia/QVideoFrame>
#include <QtMultimedia/QVideoSink>

#include "AppSettings.h"
#include "ImageAcquisitionManager.h"
#include "MockLink.h"
#include "SeaSplashDetector.h"
#include "SettingsManager.h"
#include "Vehicle.h"

UT_REGISTER_TEST(ImageAcquisitionManagerTest, TestLabel::Integration, TestLabel::Vehicle)

void ImageAcquisitionManagerTest::init()
{
    VehicleTestManualConnect::init();
    // No payload camera is attached, and frames are converted without a GPU
    ignoreLogMessage("Company.Payload", QtWarningMsg, QRegularExpression("Camera not connected"));
    ignoreLogMessage("default", QtWarningMsg, QRegularExpression("No RHI backend"));
    _saveDir = std::make_unique<QTemporaryDir>();
    QVERIFY(_saveDir->isValid());
    Fact* savePath = SettingsManager::instance()->appSettings()->savePath();
    _previousSavePath = savePath->rawValue();
    savePath->setRawValue(_saveDir->path());
}

void ImageAcquisitionManagerTest::cleanup()
{
    SeaSplashDetector::instance()->setVideoSink(nullptr);
    SettingsManager::instance()->appSettings()->savePath()->setRawValue(_previousSavePath);
    VehicleTestManualConnect::cleanup();
}

void ImageAcquisitionManagerTest::_connect()
{
    _connectMockLink(MAV_AUTOPILOT_ARDUPILOTMEGA);
    QVERIFY(vehicle());
    QTRY_VERIFY_WITH_TIMEOUT(vehicle()->isInitialConnectComplete(), TestTimeout::longMs());
}

void ImageAcquisitionManagerTest::_sendCameraFeedback()
{
    mavlink_message_t message{};
    mavlink_camera_feedback_t feedback{};
    feedback.lat = 473977000;
    feedback.lng = 85456000;
    feedback.alt_msl = 500.0f;
    (void) mavlink_msg_camera_feedback_encode_chan(vehicle()->id(), MAV_COMP_ID_AUTOPILOT1,
                                                   mockLink()->mavlinkChannel(), &message, &feedback);
    mockLink()->respondWithMavlinkMessage(message);
}

namespace {
QVideoFrame testFrame()
{
    QImage image(1280, 720, QImage::Format_RGB32);
    image.fill(Qt::darkGreen);
    return QVideoFrame(image);
}
}  // namespace

void ImageAcquisitionManagerTest::_autoTriggerSavesLiveFrame()
{
    QVideoSink sink;
    SeaSplashDetector::instance()->setVideoSink(&sink);
    ImageAcquisitionManager manager;
    sink.setVideoFrame(testFrame());

    manager.setTriggerMode(ImageAcquisitionManager::TriggerTime);
    manager.setTriggerIntervalSec(0.5);
    manager.startAutoTrigger();
    QTRY_VERIFY_WITH_TIMEOUT(manager.missionImages().size() >= 2, TestTimeout::mediumMs());
    manager.stopAutoTrigger();

    const QString filePath = manager.missionImages().first().toMap().value(QStringLiteral("filePath")).toString();
    QVERIFY(filePath.startsWith(_saveDir->path()));
    QCOMPARE(QImage(filePath).size(), QSize(1280, 720));
    QCOMPARE(manager.qualitySummary().value(QStringLiteral("total")).toInt(), manager.missionImages().size());
}

void ImageAcquisitionManagerTest::_dronePhotoSavesLiveFrame()
{
    _connect();
    QVideoSink sink;
    SeaSplashDetector::instance()->setVideoSink(&sink);
    ImageAcquisitionManager manager;
    sink.setVideoFrame(testFrame());

    // An earlier test may have requested a photo moments ago, which this one must not be mistaken for
    QTRY_VERIFY_WITH_TIMEOUT(
        [&]() {
            sink.setVideoFrame(testFrame());
            _sendCameraFeedback();
            return !manager.missionImages().isEmpty();
        }(),
        TestTimeout::mediumMs());

    const QVariantMap photo = manager.missionImages().first().toMap();
    QVERIFY(photo.value(QStringLiteral("geotagged")).toBool());
    QVERIFY(qAbs(photo.value(QStringLiteral("latitude")).toDouble() - 47.3977) < 0.0001);
    QVERIFY(qAbs(photo.value(QStringLiteral("longitude")).toDouble() - 8.5456) < 0.0001);
}

void ImageAcquisitionManagerTest::_noVideoSavesNothing()
{
    QVideoSink sink;
    SeaSplashDetector::instance()->setVideoSink(&sink);
    ImageAcquisitionManager manager;
    manager.triggerSingleShot();
    QVERIFY(manager.missionImages().isEmpty());
}

void ImageAcquisitionManagerTest::_tellsDroneOncePerPhoto()
{
    _connect();
    // The simulated drone counts the photo command but does not know it
    ignoreLogMessage("API.QGCApplication.AppMessage", QtDebugMsg, QRegularExpression("DO_DIGICAM_CONTROL"));
    QVideoSink sink;
    SeaSplashDetector::instance()->setVideoSink(&sink);
    ImageAcquisitionManager manager;
    for (const bool video : {false, true}) {
        if (video) {
            sink.setVideoFrame(testFrame());
        }
        mockLink()->clearReceivedMavCommandCounts();
        manager.setTriggerMode(ImageAcquisitionManager::TriggerDistance);
        manager.startAutoTrigger();
        (void) manager.capturePhoto(vehicle()->coordinate(), true);
        QTRY_COMPARE_WITH_TIMEOUT(mockLink()->receivedMavCommandCount(MAV_CMD_DO_DIGICAM_CONTROL), 1,
                                  TestTimeout::mediumMs());
        manager.stopAutoTrigger();
        // The drone must not also trigger by itself
        QTest::qWait(300);
        QCOMPARE(mockLink()->receivedMavCommandCount(MAV_CMD_DO_SET_CAM_TRIGG_DIST), 0);

        mockLink()->clearReceivedMavCommandCounts();
        (void) manager.capturePhoto(vehicle()->coordinate(), false);
        QTest::qWait(500);
        QCOMPARE(mockLink()->receivedMavCommandCount(MAV_CMD_DO_DIGICAM_CONTROL), 0);
    }
}
