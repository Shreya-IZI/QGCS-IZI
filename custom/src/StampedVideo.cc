#include "StampedVideo.h"

#include <algorithm>

#include <QtCore/QCoreApplication>
#include <QtCore/QFile>
#include <QtCore/QFileInfo>
#include <QtCore/QTextStream>
#include <QtCore/QThread>
#include <QtGui/QFont>
#include <QtGui/QFontDatabase>
#include <QtGui/QFontMetrics>
#include <QtGui/QImage>
#include <QtGui/QPainter>

#include "QGCLoggingCategory.h"

#ifdef QGC_GST_STREAMING
#include <gst/gst.h>
#include <gst/video/video.h>
#endif

#ifdef Q_OS_LINUX
#include <sys/resource.h>
#include <sys/syscall.h>
#include <unistd.h>
#endif

QGC_LOGGING_CATEGORY(StampedVideoLog, "Company.StampedVideo")

QList<StampedVideo::Frame> StampedVideo::readFrames(const QString& csvFile)
{
    // Frame,Position_ms,Date,Time,Source
    QList<Frame> frames;
    QFile file(csvFile);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return frames;
    }
    QTextStream stream(&file);
    (void) stream.readLine();
    while (!stream.atEnd()) {
        const QStringList cells = stream.readLine().split(u',');
        if (cells.size() == 5) {
            frames.append({qRound64(cells.at(1).toDouble() * 1000.0),
                           QStringLiteral("%1  %2 UTC  %3").arg(cells.at(2), cells.at(3), cells.at(4))});
        }
    }
    return frames;
}

#ifdef QGC_GST_STREAMING

namespace {

QString errorText(const char* text)
{
    return QCoreApplication::translate("StampedVideo", text);
}

struct Stamper
{
    const QList<StampedVideo::Frame>* frames = nullptr;
    Qt::Corner corner = Qt::TopLeftCorner;
    int written = 0;
};

void drawText(QImage& image, const QString& text, Qt::Corner corner)
{
    QFont font = QFontDatabase::systemFont(QFontDatabase::FixedFont);
    font.setPixelSize(std::max(12, image.height() / 24));
    font.setBold(true);
    const QFontMetrics metrics(font);
    const int margin = font.pixelSize() / 2;
    QRect box(0, 0, metrics.horizontalAdvance(text) + (2 * margin), metrics.height() + margin);
    const bool right = (corner == Qt::TopRightCorner) || (corner == Qt::BottomRightCorner);
    const bool bottom = (corner == Qt::BottomLeftCorner) || (corner == Qt::BottomRightCorner);
    box.moveTo(right ? (image.width() - box.width() - margin) : margin,
               bottom ? (image.height() - box.height() - margin) : margin);

    QPainter painter(&image);
    painter.fillRect(box, Qt::black);
    painter.setFont(font);
    painter.setPen(Qt::white);
    painter.drawText(box, Qt::AlignCenter, text);
}

GstPadProbeReturn stampFrame(GstPad* pad, GstPadProbeInfo* info, gpointer userData)
{
    auto* const stamper = static_cast<Stamper*>(userData);
    GstBuffer* buffer = gst_buffer_make_writable(GST_PAD_PROBE_INFO_BUFFER(info));
    GST_PAD_PROBE_INFO_DATA(info) = buffer;

    qint64 positionUs = -1;
    if (GstEvent* event = gst_pad_get_sticky_event(pad, GST_EVENT_SEGMENT, 0)) {
        const GstSegment* segment = nullptr;
        gst_event_parse_segment(event, &segment);
        const guint64 position = gst_segment_to_stream_time(segment, GST_FORMAT_TIME, GST_BUFFER_PTS(buffer));
        if (GST_CLOCK_TIME_IS_VALID(position)) {
            positionUs = static_cast<qint64>(position / GST_USECOND);
        }
        gst_event_unref(event);
    }

    GstVideoInfo videoInfo;
    GstCaps* caps = gst_pad_get_current_caps(pad);
    const bool known = caps && gst_video_info_from_caps(&videoInfo, caps);
    gst_clear_caps(&caps);
    GstVideoFrame mapped;
    if (!known || (positionUs < 0) || !gst_video_frame_map(&mapped, &videoInfo, buffer, GST_MAP_READWRITE)) {
        return GST_PAD_PROBE_OK;
    }

    // Files round the positions a little, so the nearest frame is the right one
    const QList<StampedVideo::Frame>& frames = *stamper->frames;
    auto frame = std::lower_bound(frames.cbegin(), frames.cend(), positionUs,
                                  [](const StampedVideo::Frame& entry, qint64 us) { return entry.positionUs < us; });
    if ((frame == frames.cend()) ||
        ((frame != frames.cbegin()) &&
         ((positionUs - std::prev(frame)->positionUs) < (frame->positionUs - positionUs)))) {
        --frame;
    }
    QImage image(static_cast<uchar*>(GST_VIDEO_FRAME_PLANE_DATA(&mapped, 0)), GST_VIDEO_FRAME_WIDTH(&mapped),
                 GST_VIDEO_FRAME_HEIGHT(&mapped), GST_VIDEO_FRAME_PLANE_STRIDE(&mapped, 0), QImage::Format_RGB32);
    drawText(image, frame->text, stamper->corner);
    gst_video_frame_unmap(&mapped);
    ++stamper->written;
    return GST_PAD_PROBE_OK;
}

/// Everything here gives way to the live picture and the drone's data
GstBusSyncReply lowerPriority(GstBus*, GstMessage* message, gpointer)
{
#ifdef Q_OS_LINUX
    if (GST_MESSAGE_TYPE(message) == GST_MESSAGE_STREAM_STATUS) {
        GstStreamStatusType type;
        gst_message_parse_stream_status(message, &type, nullptr);
        if (type == GST_STREAM_STATUS_TYPE_ENTER) {
            constexpr int kNiceness = 15;
            (void) setpriority(PRIO_PROCESS, static_cast<id_t>(syscall(SYS_gettid)), kNiceness);
        }
    }
#else
    Q_UNUSED(message);
#endif
    return GST_BUS_PASS;
}

QString encoderDescription()
{
    static constexpr struct { const char* element; const char* properties; } kEncoders[] = {
        {"x264enc", "speed-preset=veryfast pass=quant quantizer=21 threads=2 key-int-max=60"},
        {"openh264enc", "bitrate=8000000"},
        {"vah264enc", ""},
        {"nvh264enc", ""},
        {"mfh264enc", ""},
        {"vtenc_h264", ""},
    };
    for (const auto& encoder : kEncoders) {
        if (GstElementFactory* const factory = gst_element_factory_find(encoder.element)) {
            gst_object_unref(factory);
            return QStringLiteral("%1 %2").arg(QLatin1String(encoder.element), QLatin1String(encoder.properties));
        }
    }
    return QString();
}

}  // namespace

QString StampedVideo::write(const QString& video, const QString& copy, const QList<Frame>& frames, Qt::Corner corner,
                            const std::atomic<bool>& cancel)
{
    if (frames.isEmpty()) {
        return errorText("The times of the frames are missing.");
    }
    // After a start of the app the video system may still be loading
    for (int waited = 0; !gst_is_initialized(); ++waited) {
        constexpr int kMaxWaits = 600;
        if (cancel || (waited >= kMaxWaits)) {
            return errorText("Stopped before it was complete.");
        }
        QThread::msleep(100);
    }
    const QString encoder = encoderDescription();
    if (encoder.isEmpty()) {
        return errorText("This computer has no H.264 video encoder.");
    }

    const QString partFile = copy + QStringLiteral(".part");
    const QString description = QStringLiteral(
        "filesrc name=source ! decodebin force-sw-decoders=true ! videoconvert ! video/x-raw,format=BGRx ! "
        "identity name=stamp ! videoconvert ! video/x-raw,format=I420 ! %1 ! h264parse ! mp4mux ! "
        "filesink name=target").arg(encoder);
    GError* error = nullptr;
    GstElement* pipeline = gst_parse_launch(description.toUtf8().constData(), &error);
    if (error) {
        const QString text = QString::fromUtf8(error->message);
        g_clear_error(&error);
        gst_clear_object(&pipeline);
        return text;
    }

    Stamper stamper{&frames, corner};
    const auto setLocation = [pipeline](const char* name, const QString& file) {
        GstElement* const element = gst_bin_get_by_name(GST_BIN(pipeline), name);
        g_object_set(element, "location", QFile::encodeName(file).constData(), nullptr);
        gst_object_unref(element);
    };
    setLocation("source", video);
    setLocation("target", partFile);
    GstElement* const stamp = gst_bin_get_by_name(GST_BIN(pipeline), "stamp");
    GstPad* const pad = gst_element_get_static_pad(stamp, "src");
    (void) gst_pad_add_probe(pad, GST_PAD_PROBE_TYPE_BUFFER, stampFrame, &stamper, nullptr);
    gst_object_unref(pad);
    gst_object_unref(stamp);

    GstBus* const bus = gst_element_get_bus(pipeline);
    gst_bus_set_sync_handler(bus, lowerPriority, nullptr, nullptr);
    (void) gst_element_set_state(pipeline, GST_STATE_PLAYING);

    QString problem;
    bool finished = false;
    while (!finished && problem.isEmpty()) {
        if (cancel) {
            problem = errorText("Stopped before it was complete.");
            break;
        }
        GstMessage* const message = gst_bus_timed_pop_filtered(
            bus, 200 * GST_MSECOND, static_cast<GstMessageType>(GST_MESSAGE_EOS | GST_MESSAGE_ERROR));
        if (!message) {
            continue;
        }
        if (GST_MESSAGE_TYPE(message) == GST_MESSAGE_ERROR) {
            gst_message_parse_error(message, &error, nullptr);
            problem = QString::fromUtf8(error->message);
            g_clear_error(&error);
        } else {
            finished = true;
        }
        gst_message_unref(message);
    }
    (void) gst_element_set_state(pipeline, GST_STATE_NULL);
    gst_object_unref(bus);
    gst_object_unref(pipeline);

    if (problem.isEmpty() && (stamper.written == 0)) {
        problem = errorText("The video has no pictures.");
    }
    if (problem.isEmpty()) {
        (void) QFile::remove(copy);
        if (!QFile::rename(partFile, copy)) {
            problem = errorText("The copy could not be saved.");
        }
    }
    qCDebug(StampedVideoLog) << copy << "frames" << stamper.written << problem;
    return problem;
}

#else

QString StampedVideo::write(const QString&, const QString&, const QList<Frame>&, Qt::Corner, const std::atomic<bool>&)
{
    return QCoreApplication::translate("StampedVideo", "This version of the app cannot make video copies.");
}

#endif
