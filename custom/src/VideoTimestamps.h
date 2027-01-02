#pragma once

#include <atomic>
#include <memory>

#include <QtCore/QFile>
#include <QtCore/QHash>
#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QThreadPool>
#include <QtMultimedia/QVideoFrame>
#include <QtMultimedia/QVideoSink>

/// Drone time of video frames: its settings, the list of frame times beside every recording, and the copy of the
/// recording with the time printed into the picture.
class VideoTimestamps : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool    shown       READ shown       WRITE setShown       NOTIFY settingsChanged)
    Q_PROPERTY(bool    printedCopy READ printedCopy WRITE setPrintedCopy NOTIFY settingsChanged)
    Q_PROPERTY(int     corner      READ corner      WRITE setCorner      NOTIFY settingsChanged)
    Q_PROPERTY(int     delayMs     READ delayMs     WRITE setDelayMs     NOTIFY settingsChanged)
    Q_PROPERTY(int     maxDelayMs  READ maxDelayMs                       CONSTANT)
    Q_PROPERTY(int     copiesLeft  READ copiesLeft                       NOTIFY copiesLeftChanged)

public:
    explicit VideoTimestamps(QObject* parent = nullptr);
    ~VideoTimestamps() override;

    static VideoTimestamps* instance();

    /// Starts listening to the recordings, and finishes copies that were interrupted by closing the app
    void init();

    [[nodiscard]] bool shown() const { return _shown; }
    [[nodiscard]] bool printedCopy() const { return _printedCopy; }
    /// Qt::Corner
    [[nodiscard]] int corner() const { return _corner; }
    /// From the camera taking a picture to its arrival here
    [[nodiscard]] int delayMs() const { return _delayMs; }
    [[nodiscard]] static int maxDelayMs() { return 5000; }
    [[nodiscard]] int copiesLeft() const { return _copiesLeft; }

    void setShown(bool shown);
    void setPrintedCopy(bool printedCopy);
    void setCorner(int corner);
    void setDelayMs(int delayMs);

    /// Drone time in ms UTC at which the camera took a frame that arrived at this computer time
    [[nodiscard]] qint64 frameTimeMs(qint64 arrivalMs) const;
    /// "hh:mm:ss:ms"
    [[nodiscard]] static QString clockText(qint64 utcMs);
    /// With date and source, as in subtitles
    [[nodiscard]] QString fullText(qint64 arrivalMs) const;
    /// The drone's clock right now, without the delay of the video
    Q_INVOKABLE QString clockNow() const;

    [[nodiscard]] static QString framesFile(const QString& video);
    [[nodiscard]] static QString copyFile(const QString& video);

signals:
    void settingsChanged();
    void copiesLeftChanged();
    void copyFinished(const QString& file, const QString& problem);

private:
    friend class VideoTimestampsTest;

    void _onFrameRecorded(const QString& video, qint64 positionUs, qint64 arrivalMs);
    void _onRecordingFinished(const QString& video);
    void _makeCopy(const QString& video);
    void _resumeCopies(const QString& folder);
    void _save(const char* key, const QVariant& value);

    struct Recording
    {
        std::shared_ptr<QFile> file;
        int frames = 0;
    };

    QHash<QString, Recording> _recordings;
    QThreadPool _pool;
    std::atomic<bool> _cancel = false;
    int _copiesLeft = 0;
    bool _shown = true;
    bool _printedCopy = true;
    int _corner = Qt::TopLeftCorner;
    int _delayMs = 0;
};

/// Drone time of the picture that a video sink shows at the moment
class VideoFrameTime : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVideoSink* videoSink READ videoSink WRITE setVideoSink NOTIFY videoSinkChanged)
    Q_PROPERTY(QString     stream    MEMBER _stream NOTIFY streamChanged)
    Q_PROPERTY(QString     text      READ text      NOTIFY textChanged)
    Q_PROPERTY(QString     source    READ source    NOTIFY textChanged)

public:
    explicit VideoFrameTime(QObject* parent = nullptr) : QObject(parent) {}

    [[nodiscard]] QVideoSink* videoSink() const { return _videoSink; }
    void setVideoSink(QVideoSink* videoSink);
    [[nodiscard]] QString text() const { return _text; }
    [[nodiscard]] QString source() const { return _source; }

signals:
    void videoSinkChanged();
    void streamChanged();
    void textChanged();

private:
    void _onFrame(const QVideoFrame& frame);

    QPointer<QVideoSink> _videoSink;
    QString _stream = QStringLiteral("videoContent"); ///< name of the receiver behind the sink
    QString _text;
    QString _source;
};
