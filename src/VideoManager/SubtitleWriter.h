#pragma once

#include <QtCore/QFile>
#include <QtCore/QObject>
#include <QtCore/QSize>
#include <QtCore/QTime>
#include <QtCore/QTimer>

class Fact;

class SubtitleWriter : public QObject
{
    Q_OBJECT

public:
    explicit SubtitleWriter(QObject *parent = nullptr);
    ~SubtitleWriter();

    void startCapturingTelemetry(const QString &videoFile, QSize size);
    /// Shows this text from the position in the video on, until the next frame. Call in the order of the positions.
    void addFrameTime(qint64 positionUs, const QString &text);
    void stopCapturingTelemetry();

private slots:
    void _captureTelemetry();

private:
    QFile _file;
    QList<Fact*> _facts;
    QSize _size;
    QTime _lastEndTime;
    QTimer _timer;
    QString _frameTimeText;
    qint64 _frameTimeMs = 0;

    void _writeFrameTime(qint64 endMs);

    static constexpr int _kSampleRate = 1; ///< Sample rate in Hz for getting telemetry data, most players do weird stuff when > 1Hz
};
