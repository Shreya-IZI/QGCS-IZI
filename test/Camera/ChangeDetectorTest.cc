#include "ChangeDetectorTest.h"

#include <QtCore/QRegularExpression>
#include <QtCore/QTimer>
#include <QtGui/QImage>
#include <QtGui/QPainter>
#include <QtMultimedia/QVideoFrame>
#include <QtMultimedia/QVideoSink>
#include <QtTest/QSignalSpy>

#include "AppSettings.h"
#include "ChangeDetector.h"
#include "SettingsManager.h"

UT_REGISTER_TEST(ChangeDetectorTest, TestLabel::Unit)

void ChangeDetectorTest::init()
{
    UnitTest::init();
    _saveDir = std::make_unique<QTemporaryDir>();
    QVERIFY(_saveDir->isValid());
    Fact* const savePath = SettingsManager::instance()->appSettings()->savePath();
    _previousSavePath = savePath->rawValue();
    savePath->setRawValue(_saveDir->path());
    // Frames are converted without a GPU
    ignoreLogMessage("default", QtWarningMsg, QRegularExpression("No RHI backend"));
}

void ChangeDetectorTest::cleanup()
{
    SettingsManager::instance()->appSettings()->savePath()->setRawValue(_previousSavePath);
    UnitTest::cleanup();
}

void ChangeDetectorTest::_announcesAndSavesChange()
{
    QImage picture(1280, 720, QImage::Format_RGB32);
    picture.fill(QColor(110, 110, 110));

    QVideoSink sink;
    ChangeDetector detector;
    detector.setVideoSink(&sink);
    detector.setEnabled(true);
    QSignalSpy changeSpy(&detector, &ChangeDetector::changeDetected);

    QTimer video;
    (void) connect(&video, &QTimer::timeout, &sink, [&]() { sink.setVideoFrame(QVideoFrame(picture)); });
    video.start(50);
    QTRY_COMPARE_WITH_TIMEOUT(detector.statusText(), ChangeDetector::tr("Watching for changes"), 10000);
    QCOMPARE(changeSpy.count(), 0);

    {
        QPainter painter(&picture);
        painter.fillRect(QRect(600, 340, 60, 40), Qt::white);
    }
    QTRY_COMPARE_WITH_TIMEOUT(changeSpy.count(), 1, 5000);
    QCOMPARE(detector.boxes().size(), 1);
    const QPointF centre = detector.boxes().first().toRectF().center();
    QCOMPARE_LT(qAbs(centre.x() - 630.0 / 1280.0), 0.01);
    QCOMPARE_LT(qAbs(centre.y() - 0.5), 0.01);

    const QVariantMap change = detector.latestChange();
    QVERIFY(!change.value("hasGeo").toBool());
    const QString photo = change.value("photoPath").toString();
    QVERIFY(photo.startsWith(_saveDir->path()));
    QCOMPARE(QImage(photo).size(), picture.size());

    detector.setEnabled(false);
    QVERIFY(detector.boxes().isEmpty());
}

void ChangeDetectorTest::_reportsMissingVideo()
{
    QVideoSink sink;
    ChangeDetector detector;
    detector.setVideoSink(&sink);
    detector.setEnabled(true);
    QTRY_COMPARE_WITH_TIMEOUT(detector.statusText(), ChangeDetector::tr("No video - not watching"), 5000);
}
