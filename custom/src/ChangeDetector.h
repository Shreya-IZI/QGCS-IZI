#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QString>
#include <QtCore/QTimer>
#include <QtCore/QVariantList>
#include <QtCore/QVariantMap>
#include <QtMultimedia/QVideoFrame>
#include <QtMultimedia/QVideoSink>

#include "CameraGeometry.h"
#include "ChangeFinder.h"

/// Watches the live video for anything that appears, disappears or moves while the view is steady. Marks it on
/// screen, saves a photo and works out where it is. Nothing is sent to the drone or the cloud.
class ChangeDetector : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QVideoSink* videoSink READ videoSink WRITE setVideoSink NOTIFY videoSinkChanged)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(int sensitivity READ sensitivity WRITE setSensitivity NOTIFY sensitivityChanged)  // 0=Low .. 2=High
    Q_PROPERTY(QVariantList boxes READ boxes NOTIFY boxesChanged)  ///< QRectF in fractions of the picture
    Q_PROPERTY(QVariantMap latestChange READ latestChange NOTIFY latestChangeChanged)
    Q_PROPERTY(QString statusText READ statusText NOTIFY statusTextChanged)

public:
    explicit ChangeDetector(QObject* parent = nullptr);
    ~ChangeDetector() override;

    static ChangeDetector* instance();

    QVideoSink* videoSink() const { return _videoSink; }

    bool enabled() const { return _enabled; }

    int sensitivity() const { return _sensitivity; }

    QVariantList boxes() const { return _boxes; }

    /// Empty, or: timestampUtc, hasGeo, latitude, longitude, distanceM, photoPath (empty if it was not saved)
    QVariantMap latestChange() const { return _latestChange; }

    QString statusText() const { return _statusText; }

    void setVideoSink(QVideoSink* sink);
    void setEnabled(bool enabled);
    void setSensitivity(int level);

signals:
    void videoSinkChanged();
    void enabledChanged();
    void sensitivityChanged();
    void boxesChanged();
    void latestChangeChanged();
    void statusTextChanged();
    void changeDetected(const QVariantMap& change);

private slots:
    void _onVideoFrameChanged(const QVideoFrame& frame);
    void _checkVideoAlive();

private:
    void _reset();
    void _setBoxes(const QList<QRectF>& boxes);
    void _setStatus(const QString& text);
    void _record(const QImage& picture, const QRectF& box);
    [[nodiscard]] static QString _savePhoto(const QImage& picture, const QList<QRectF>& boxes, const QString& label,
                                            qint64 utcMs);
    /// Changes when the camera is told to show a different picture
    [[nodiscard]] static QString _viewKey();
    /// False while the camera combines two pictures into one, where a position has no single direction
    [[nodiscard]] static bool _singlePicture();

    QPointer<QVideoSink> _videoSink;
    bool _enabled = false;
    int _sensitivity = 1;
    QVariantList _boxes;
    QList<QRectF> _boxRects;
    QVariantMap _latestChange;
    QString _statusText;

    ChangeFinder _finder;
    CameraMotionWatch _motionWatch;
    QString _shownView;
    QSize _pictureSize;
    QElapsedTimer _clock;
    QTimer _videoWatchdog;
    qint64 _lastProcessedMs = -1000;
    qint64 _lastRecordedMs = -10000;
    bool _unrecorded = false;  ///< A change was confirmed too soon after the previous photo
};
