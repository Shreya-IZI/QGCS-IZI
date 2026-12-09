#pragma once

#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtMultimedia/QVideoFrame>
#include <QtMultimedia/QVideoSink>

/// Forwards every frame from one QVideoSink to another so a second VideoOutput (the MAP-view
/// camera PIP card) can show the live stream without a second decoding pipeline.
/// QVideoFrame is implicitly shared, so forwarding does not copy pixel data.
class VideoFrameMirror : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVideoSink *source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(QVideoSink *target READ target WRITE setTarget NOTIFY targetChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)

public:
    explicit VideoFrameMirror(QObject *parent = nullptr) : QObject(parent) {}

    QVideoSink *source() const { return _source; }
    QVideoSink *target() const { return _target; }
    bool active() const { return _active; }

    void setSource(QVideoSink *sink)
    {
        if (_source == sink) {
            return;
        }
        if (_source) {
            (void) disconnect(_source, nullptr, this, nullptr);
        }
        _source = sink;
        if (_source) {
            (void) connect(_source, &QVideoSink::videoFrameChanged, this, &VideoFrameMirror::_forward);
        }
        emit sourceChanged();
    }

    void setTarget(QVideoSink *sink)
    {
        if (_target != sink) {
            _clearTarget();
            _target = sink;
            emit targetChanged();
        }
    }

    void setActive(bool active)
    {
        if (_active != active) {
            _active = active;
            if (!_active) {
                // Drop the held frame so a stale picture is not shown when the PIP opens again
                _clearTarget();
            }
            emit activeChanged();
        }
    }

signals:
    void sourceChanged();
    void targetChanged();
    void activeChanged();

private:
    void _forward(const QVideoFrame &frame)
    {
        if (_active && _target) {
            _target->setVideoFrame(frame);
        }
    }

    void _clearTarget()
    {
        if (_target) {
            _target->setVideoFrame(QVideoFrame());
        }
    }

    QPointer<QVideoSink> _source;
    QPointer<QVideoSink> _target;
    bool _active = false;
};
