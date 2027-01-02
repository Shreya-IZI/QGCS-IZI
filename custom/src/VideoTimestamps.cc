#include "VideoTimestamps.h"

#include <algorithm>

#include <QtCore/QApplicationStatic>
#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QFileInfo>
#include <QtCore/QSettings>
#include <QtCore/QTextStream>
#include <QtCore/QTimeZone>

#include "AppMessages.h"
#include "AppSettings.h"
#include "CompanyCsvLogger.h"
#include "QGCLoggingCategory.h"
#include "SettingsManager.h"
#include "StampedVideo.h"
#include "VideoManager.h"

QGC_LOGGING_CATEGORY(VideoTimestampsLog, "Company.VideoTimestamps")

Q_APPLICATION_STATIC(VideoTimestamps, _videoTimestampsInstance);

namespace {

const QString kSettingsGroup = QStringLiteral("Company_VideoTime/");
const QString kCopySuffix = QStringLiteral("_time.mp4");
const QString kPartSuffix = QStringLiteral(".part");

QString withoutExtension(const QString& video)
{
    const QFileInfo info(video);
    return info.dir().filePath(info.completeBaseName());
}

}  // namespace

VideoTimestamps* VideoTimestamps::instance()
{
    return _videoTimestampsInstance();
}

VideoTimestamps::VideoTimestamps(QObject* parent) : QObject(parent)
{
    // One after the other, so that the live picture keeps the computer to itself
    _pool.setMaxThreadCount(1);
    const QSettings settings;
    _shown = settings.value(kSettingsGroup + QStringLiteral("shown"), _shown).toBool();
    _printedCopy = settings.value(kSettingsGroup + QStringLiteral("printedCopy"), _printedCopy).toBool();
    _corner = std::clamp(settings.value(kSettingsGroup + QStringLiteral("corner"), _corner).toInt(), 0, 3);
    _delayMs = std::clamp(settings.value(kSettingsGroup + QStringLiteral("delayMs"), _delayMs).toInt(), 0, maxDelayMs());
}

VideoTimestamps::~VideoTimestamps()
{
    _cancel = true;
    _pool.clear();
    (void) _pool.waitForDone();
}

void VideoTimestamps::init()
{
    VideoManager* const videoManager = VideoManager::instance();
    (void) connect(videoManager, &VideoManager::frameRecorded, this, &VideoTimestamps::_onFrameRecorded);
    (void) connect(videoManager, &VideoManager::recordingFinished, this, &VideoTimestamps::_onRecordingFinished);
    _resumeCopies(SettingsManager::instance()->appSettings()->videoSavePath());
}

void VideoTimestamps::_save(const char* key, const QVariant& value)
{
    QSettings().setValue(kSettingsGroup + QLatin1String(key), value);
    emit settingsChanged();
}

void VideoTimestamps::setShown(bool shown)
{
    if (_shown != shown) {
        _shown = shown;
        _save("shown", shown);
    }
}

void VideoTimestamps::setPrintedCopy(bool printedCopy)
{
    if (_printedCopy != printedCopy) {
        _printedCopy = printedCopy;
        _save("printedCopy", printedCopy);
    }
}

void VideoTimestamps::setCorner(int corner)
{
    corner = std::clamp(corner, 0, 3);
    if (_corner != corner) {
        _corner = corner;
        _save("corner", corner);
    }
}

void VideoTimestamps::setDelayMs(int delayMs)
{
    delayMs = std::clamp(delayMs, 0, maxDelayMs());
    if (_delayMs != delayMs) {
        _delayMs = delayMs;
        _save("delayMs", delayMs);
    }
}

qint64 VideoTimestamps::frameTimeMs(qint64 arrivalMs) const
{
    return CompanyCsvLogger::instance()->droneTimeAt(arrivalMs - _delayMs);
}

QString VideoTimestamps::clockText(qint64 utcMs)
{
    return QDateTime::fromMSecsSinceEpoch(utcMs, QTimeZone::UTC).toString(QStringLiteral("HH:mm:ss:zzz"));
}

QString VideoTimestamps::fullText(qint64 arrivalMs) const
{
    return QDateTime::fromMSecsSinceEpoch(frameTimeMs(arrivalMs), QTimeZone::UTC)
               .toString(QStringLiteral("yyyy-MM-dd HH:mm:ss:zzz 'UTC' ")) + CompanyCsvLogger::instance()->timeSource();
}

QString VideoTimestamps::clockNow() const
{
    return clockText(CompanyCsvLogger::instance()->currentDroneTimeMs());
}

QString VideoTimestamps::framesFile(const QString& video)
{
    return withoutExtension(video) + QStringLiteral("_frames.csv");
}

QString VideoTimestamps::copyFile(const QString& video)
{
    return withoutExtension(video) + kCopySuffix;
}

void VideoTimestamps::_onFrameRecorded(const QString& video, qint64 positionUs, qint64 arrivalMs)
{
    if (!_recordings.contains(video)) {
        Recording recording{std::make_shared<QFile>(framesFile(video))};
        if (recording.file->open(QIODevice::WriteOnly | QIODevice::Text)) {
            (void) recording.file->write("Frame,Position_ms,DroneDate,DroneTime_UTC,TimeSource\n");
        } else {
            qCWarning(VideoTimestampsLog) << "Cannot write" << recording.file->fileName();
        }
        _recordings.insert(video, recording);
    }
    Recording& recording = _recordings[video];
    if (!recording.file->isOpen()) {
        return;
    }
    const QDateTime time = QDateTime::fromMSecsSinceEpoch(frameTimeMs(arrivalMs), QTimeZone::UTC);
    QTextStream(recording.file.get()) << ++recording.frames << ','
                                      << QString::number(static_cast<double>(positionUs) / 1000.0, 'f', 3) << ','
                                      << time.toString(QStringLiteral("yyyy-MM-dd,HH:mm:ss:zzz,"))
                                      << CompanyCsvLogger::instance()->timeSource() << '\n';
}

void VideoTimestamps::_onRecordingFinished(const QString& video)
{
    const Recording recording = _recordings.take(video);
    if (!recording.file || !recording.file->isOpen()) {
        return;
    }
    recording.file->close();
    if (_printedCopy) {
        _makeCopy(video);
    }
}

void VideoTimestamps::_makeCopy(const QString& video)
{
    const QString copy = copyFile(video);
    // Says that this copy is still to be made, in case the app is closed before
    QFile part(copy + kPartSuffix);
    if (!part.open(QIODevice::WriteOnly)) {
        QGC::showAppMessage(tr("The copy of the video with the time cannot be written to %1.").arg(part.fileName()));
        return;
    }
    part.close();

    ++_copiesLeft;
    emit copiesLeftChanged();
    const auto corner = static_cast<Qt::Corner>(_corner);
    _pool.start([this, video, copy, corner]() {
        const QString problem = StampedVideo::write(video, copy, StampedVideo::readFrames(framesFile(video)), corner,
                                                    _cancel);
        if (_cancel) {
            return;
        }
        (void) QMetaObject::invokeMethod(this, [this, copy, problem]() {
            --_copiesLeft;
            emit copiesLeftChanged();
            if (!problem.isEmpty()) {
                (void) QFile::remove(copy + kPartSuffix);
                qCWarning(VideoTimestampsLog) << "No copy" << copy << problem;
                QGC::showAppMessage(tr("The copy of the video with the time could not be made: %1 The original "
                                               "video and its subtitles are complete.").arg(problem));
            }
            emit copyFinished(copy, problem);
        }, Qt::QueuedConnection);
    });
}

void VideoTimestamps::_resumeCopies(const QString& folder)
{
    const QDir dir(folder);
    const QStringList parts = dir.entryList({QStringLiteral("*") + kCopySuffix + kPartSuffix}, QDir::Files);
    for (const QString& part : parts) {
        const QString base = part.chopped(kCopySuffix.size() + kPartSuffix.size());
        bool found = false;
        for (const QString& extension : {QStringLiteral(".mp4"), QStringLiteral(".mkv"), QStringLiteral(".mov"),
                                         QStringLiteral(".avi")}) {
            if (!found && dir.exists(base + extension)) {
                found = true;
                _makeCopy(dir.filePath(base + extension));
            }
        }
        if (!found) {
            (void) QFile::remove(dir.filePath(part));
        }
    }
}

void VideoFrameTime::setVideoSink(QVideoSink* videoSink)
{
    if (_videoSink == videoSink) {
        return;
    }
    if (_videoSink) {
        (void) disconnect(_videoSink, nullptr, this, nullptr);
    }
    _videoSink = videoSink;
    if (_videoSink) {
        (void) connect(_videoSink, &QVideoSink::videoFrameChanged, this, &VideoFrameTime::_onFrame);
    }
    emit videoSinkChanged();
}

void VideoFrameTime::_onFrame(const QVideoFrame& frame)
{
    if (!frame.isValid()) {
        return;
    }
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    const qint64 arrivalMs = VideoManager::instance()->frameArrivalMs(_stream, frame.startTime());
    _text = VideoTimestamps::clockText(
        VideoTimestamps::instance()->frameTimeMs((arrivalMs < 0) ? nowMs : arrivalMs));
    _source = CompanyCsvLogger::instance()->timeSource();
    emit textChanged();
}
