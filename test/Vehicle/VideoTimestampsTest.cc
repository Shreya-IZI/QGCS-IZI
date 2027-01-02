#include "VideoTimestampsTest.h"

#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QTemporaryDir>
#include <QtTest/QSignalSpy>
#include <QtTest/QTest>

#include "CompanyCsvLogger.h"
#include "StampedVideo.h"
#include "SubtitleWriter.h"
#include "VideoTimestamps.h"

#ifdef QGC_GST_STREAMING
#include <gst/gst.h>
#endif

UT_REGISTER_TEST(VideoTimestampsTest, TestLabel::Integration, TestLabel::Vehicle)

namespace {

constexpr int kFrames = 60;

QByteArray contents(const QString& file)
{
    QFile input(file);
    return input.open(QIODevice::ReadOnly) ? input.readAll() : QByteArray();
}

#ifdef QGC_GST_STREAMING
/// Runs to the end. Returns the number of buffers that reached "sink".
int runPipeline(const QString& description)
{
    GError* error = nullptr;
    GstElement* const pipeline = gst_parse_launch(description.toUtf8().constData(), &error);
    if (error) {
        qWarning() << error->message;
        g_clear_error(&error);
        return -1;
    }
    int buffers = 0;
    if (GstElement* const sink = gst_bin_get_by_name(GST_BIN(pipeline), "sink")) {
        GstPad* const pad = gst_element_get_static_pad(sink, "sink");
        (void) gst_pad_add_probe(pad, GST_PAD_PROBE_TYPE_BUFFER, [](GstPad*, GstPadProbeInfo*, gpointer count) {
            ++*static_cast<int*>(count);
            return GST_PAD_PROBE_OK;
        }, &buffers, nullptr);
        gst_object_unref(pad);
        gst_object_unref(sink);
    }
    (void) gst_element_set_state(pipeline, GST_STATE_PLAYING);
    GstBus* const bus = gst_element_get_bus(pipeline);
    GstMessage* const message = gst_bus_timed_pop_filtered(
        bus, 20 * GST_SECOND, static_cast<GstMessageType>(GST_MESSAGE_EOS | GST_MESSAGE_ERROR));
    const bool finished = message && (GST_MESSAGE_TYPE(message) == GST_MESSAGE_EOS);
    if (message) {
        gst_message_unref(message);
    }
    gst_object_unref(bus);
    (void) gst_element_set_state(pipeline, GST_STATE_NULL);
    gst_object_unref(pipeline);
    return finished ? buffers : -1;
}
#endif

}  // namespace

void VideoTimestampsTest::init()
{
    UnitTest::init();
    CompanyCsvLogger::instance()->_forgetDroneTime();
#ifdef QGC_GST_STREAMING
    (void) gst_init_check(nullptr, nullptr, nullptr);
#endif
}

void VideoTimestampsTest::cleanup()
{
    CompanyCsvLogger::instance()->_forgetDroneTime();
    UnitTest::cleanup();
}

void VideoTimestampsTest::_makeVideo(const QString& file)
{
#ifdef QGC_GST_STREAMING
    if (!gst_element_factory_find("x264enc")) {
        QSKIP("No encoder for the test video");
    }
    // B-frames, so that the pictures are not stored in the order they are shown
    QVERIFY(runPipeline(QStringLiteral("videotestsrc num-buffers=%1 pattern=solid-color foreground-color=0xff808080 ! "
                                       "video/x-raw,width=640,height=360,framerate=30/1 ! x264enc bframes=2 ! "
                                       "h264parse ! mp4mux ! filesink location=%2").arg(kFrames).arg(file)) >= 0);
    VideoTimestamps times;
    times._printedCopy = false;
    for (int i = 0; i < kFrames; ++i) {
        times._onFrameRecorded(file, i * 1000000LL / 30, 1000000000000LL + (i * 1000LL / 30));
    }
    times._onRecordingFinished(file);
#else
    Q_UNUSED(file);
    QSKIP("Needs GStreamer");
#endif
}

void VideoTimestampsTest::_subtractsDelay()
{
    // 2001-09-09 01:46:40 UTC
    constexpr qint64 kArrivalMs = 1000000000000LL;
    VideoTimestamps times;
    times._delayMs = 0;
    QCOMPARE(times.fullText(kArrivalMs + 7), QStringLiteral("2001-09-09 01:46:40:007 UTC PC"));
    times._delayMs = 150;
    QCOMPARE(times.fullText(kArrivalMs), QStringLiteral("2001-09-09 01:46:39:850 UTC PC"));

    CompanyCsvLogger::instance()->_noteDroneTime(QDateTime::currentMSecsSinceEpoch() + 2000);
    const qint64 difference = times.frameTimeMs(kArrivalMs) - (kArrivalMs - 150 + 2000);
    QVERIFY2(qAbs(difference) <= 2, qPrintable(QString::number(difference)));
    QVERIFY(times.fullText(kArrivalMs).endsWith(QStringLiteral(" UTC DRONE")));

    QCOMPARE(VideoTimestamps::framesFile(QStringLiteral("/v/2026-12-30_10.20.30.mp4")),
             QStringLiteral("/v/2026-12-30_10.20.30_frames.csv"));
    QCOMPARE(VideoTimestamps::copyFile(QStringLiteral("/v/2026-12-30_10.20.30.thermalVideo.mkv")),
             QStringLiteral("/v/2026-12-30_10.20.30.thermalVideo_time.mp4"));
}

void VideoTimestampsTest::_subtitlesChangeWithEveryFrame()
{
    QTemporaryDir dir;
    ignoreLogMessage("Video.SubtitleWriter", QtWarningMsg, QRegularExpression(".*"));
    ignoreLogMessage("default", QtCriticalMsg, QRegularExpression("FactValueGrid::_initForNewVehicle"));
    SubtitleWriter writer;
    writer.startCapturingTelemetry(dir.filePath(QStringLiteral("a.mp4")), QSize(640, 360));
    writer.addFrameTime(0, QStringLiteral("first"));
    writer.addFrameTime(33333, QStringLiteral("second"));
    writer.addFrameTime(66666, QStringLiteral("third"));
    writer.stopCapturingTelemetry();

    const QByteArray text = contents(dir.filePath(QStringLiteral("a.ass")));
    QVERIFY2(text.contains("Dialogue: 0,0:00:00.00,0:00:00.03,Default,,0,0,0,,{\\pos(10,35)}first\n"),
             text.constData());
    QVERIFY(text.contains("Dialogue: 0,0:00:00.03,0:00:00.06,Default,,0,0,0,,{\\pos(10,35)}second\n"));
    QVERIFY(text.contains("Dialogue: 0,0:00:00.06,0:00:00.16,Default,,0,0,0,,{\\pos(10,35)}third\n"));
}

void VideoTimestampsTest::_listsEveryFrame()
{
    QTemporaryDir dir;
    const QString video = dir.filePath(QStringLiteral("a.mp4"));
    VideoTimestamps times;
    times._printedCopy = false;
    times._delayMs = 0;
    times._onFrameRecorded(video, 0, 1000000000000LL);
    times._onFrameRecorded(video, 33333, 1000000000033LL);
    times._onRecordingFinished(video);

    QCOMPARE(contents(VideoTimestamps::framesFile(video)),
             QByteArray("Frame,Position_ms,DroneDate,DroneTime_UTC,TimeSource\n"
                        "1,0.000,2001-09-09,01:46:40:000,PC\n"
                        "2,33.333,2001-09-09,01:46:40:033,PC\n"));
    const QList<StampedVideo::Frame> frames = StampedVideo::readFrames(VideoTimestamps::framesFile(video));
    QCOMPARE(frames.size(), 2);
    QCOMPARE(frames.at(1).positionUs, 33333);
    QCOMPARE(frames.at(1).text, QStringLiteral("2001-09-09  01:46:40:033 UTC  PC"));
}

void VideoTimestampsTest::_printsTimeIntoCopy()
{
    QTemporaryDir dir;
    const QString video = dir.filePath(QStringLiteral("a.mp4"));
    _makeVideo(video);
    const QByteArray original = contents(video);
    QVERIFY(!original.isEmpty());

    VideoTimestamps times;
    QSignalSpy finished(&times, &VideoTimestamps::copyFinished);
    times._makeCopy(video);
    QCOMPARE(times.copiesLeft(), 1);
    QVERIFY(finished.wait(30000));
    QCOMPARE(finished.first().at(1).toString(), QString());
    QCOMPARE(times.copiesLeft(), 0);
    QCOMPARE(contents(video), original);
    QCOMPARE(QDir(dir.path()).entryList({QStringLiteral("*.part")}), QStringList());
#ifdef QGC_GST_STREAMING
    QCOMPARE(runPipeline(QStringLiteral("filesrc location=%1 ! decodebin force-sw-decoders=true ! "
                                        "fakesink name=sink sync=false")
                             .arg(VideoTimestamps::copyFile(video))), kFrames);
#endif
}

void VideoTimestampsTest::_finishesInterruptedCopies()
{
    QTemporaryDir dir;
    const QString video = dir.filePath(QStringLiteral("a.mp4"));
    _makeVideo(video);
    {
        VideoTimestamps times;
        times._makeCopy(video);
        // Closing the app stops the copy
    }
    QVERIFY(QFile::exists(video));
    if (!QFile::exists(VideoTimestamps::copyFile(video))) {
        QVERIFY(QFile::exists(VideoTimestamps::copyFile(video) + QStringLiteral(".part")));
        VideoTimestamps times;
        QSignalSpy finished(&times, &VideoTimestamps::copyFinished);
        times._resumeCopies(dir.path());
        QVERIFY(finished.wait(30000));
    }
    QVERIFY(QFile::exists(VideoTimestamps::copyFile(video)));
    QCOMPARE(QDir(dir.path()).entryList({QStringLiteral("*.part")}), QStringList());
}

void VideoTimestampsTest::_reportsBrokenVideo()
{
    QTemporaryDir dir;
    const QString video = dir.filePath(QStringLiteral("a.mp4"));
    QFile file(video);
    QVERIFY(file.open(QIODevice::WriteOnly));
    file.close();
    const std::atomic<bool> cancel = false;
    const QString copy = VideoTimestamps::copyFile(video);
    QVERIFY(!StampedVideo::write(video, copy, {}, Qt::TopLeftCorner, cancel).isEmpty());
#ifdef QGC_GST_STREAMING
    QVERIFY(!StampedVideo::write(video, copy, {{0, QStringLiteral("x")}}, Qt::TopLeftCorner, cancel).isEmpty());
#endif
    QVERIFY(!QFile::exists(copy));
}
