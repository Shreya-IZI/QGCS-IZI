#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QRectF>
#include <QtCore/QSize>
#include <QtCore/QString>
#include <QtCore/QTimer>
#include <QtCore/QVariantList>
#include <QtCore/QVariantMap>
#include <QtMultimedia/QVideoFrame>
#include <QtMultimedia/QVideoSink>
#include <QtPositioning/QGeoCoordinate>

#include <deque>
#include <vector>

#include "SmallSplashFinder.h"

class Vehicle;

/// Real-time sea-surface splash detector & off-center pixel geolocator.
/// Analyzes live QVideoSink frames (~10 Hz) for sudden localized white-foam plumes
/// lasting 2-3 seconds, pausing while the camera or drone moves. Intersects the pixel ray with the sea plane (0 m MSL) using
/// drone GPS + altitude + VIO gimbal attitude + FOV, saves an annotated evidence photo,
/// logs to CompanyCsvLogger, and publishes map pins & HUD alerts.
class SeaSplashDetector : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QVideoSink*  videoSink       READ videoSink       WRITE setVideoSink       NOTIFY videoSinkChanged)
    Q_PROPERTY(bool         enabled         READ enabled         WRITE setEnabled         NOTIFY enabledChanged)
    Q_PROPERTY(int          sensitivity     READ sensitivity     WRITE setSensitivity     NOTIFY configChanged) // 0=Low, 1=Medium, 2=High
    Q_PROPERTY(DaylightSide daylightSide    READ daylightSide    WRITE setDaylightSide    NOTIFY daylightSideChanged)
    Q_PROPERTY(bool         splashActive    READ splashActive    NOTIFY detectionChanged)
    Q_PROPERTY(QRectF       activeBoxNorm   READ activeBoxNorm   NOTIFY detectionChanged) // normalized [0..1] bounding box
    Q_PROPERTY(QVariantMap  latestSplash    READ latestSplash    NOTIFY detectionChanged)
    Q_PROPERTY(QVariantList splashEvents    READ splashEvents    NOTIFY splashEventsChanged)
    Q_PROPERTY(QString      statusText      READ statusText      NOTIFY statusTextChanged)

public:
    /// Which half of the camera's dual split view shows the daylight picture. The maker does not document it.
    enum class DaylightSide
    {
        Unknown,
        Left,
        Right
    };
    Q_ENUM(DaylightSide)

    explicit SeaSplashDetector(QObject *parent = nullptr);
    ~SeaSplashDetector() override;

    static SeaSplashDetector *instance();

    QVideoSink*  videoSink() const { return _videoSink; }
    bool         enabled() const { return _enabled; }
    int          sensitivity() const { return _sensitivity; }
    bool         splashActive() const { return _splashActive; }
    QRectF       activeBoxNorm() const { return _activeBoxNorm; }
    QVariantMap  latestSplash() const { return _latestSplash; }
    QVariantList splashEvents() const { return _splashEvents; }
    QString      statusText() const { return _statusText; }

    void setVideoSink(QVideoSink *sink);
    void setEnabled(bool enabled);
    void setSensitivity(int level);

    DaylightSide daylightSide() const { return _daylightSide; }

    void setDaylightSide(DaylightSide side);

    Q_INVOKABLE void clearSplashEvents();
    Q_INVOKABLE void dismissActiveAlert();
    /// Shows a test event on screen without logging it or sending anything to the drone
    Q_INVOKABLE void simulateSplashEvent(double normX = 0.58, double normY = 0.62);

signals:
    void videoSinkChanged();
    void enabledChanged();
    void configChanged();
    void daylightSideChanged();
    void detectionChanged();
    void splashEventsChanged();
    void statusTextChanged();
    void splashDetected(double latitude, double longitude, double distanceM, const QString &timestampUtc);
    /// Every real splash, including those without a known location. The location keys are left out in that case.
    void splashRecorded(const QVariantMap& splash);

private slots:
    void _onVideoFrameChanged(const QVideoFrame &frame);
    void _onActiveVehicleChanged(Vehicle *vehicle);
    void _checkVideoAlive();

private:
    struct GeoResult {
        bool valid = false;
        bool approximate = false; ///< Camera field of view was not reported, so a nominal one was used
        QGeoCoordinate coord;
        double groundDistM = 0.0;
        double rayAzimuthDeg = 0.0;
        double rayPitchDownDeg = 0.0;
    };

    void _resetBackground();
    void _setStatus(const QString &text);
    struct CameraFov {
        double hfovDeg = 0.0;
        bool reported = false;
    };
    struct CameraPose {
        qint64 ms = 0;
        double pitchDeg = 0.0;
        double azimuthDeg = 0.0;
        double hfovDeg = 0.0;
    };

    /// Part of the video that is examined
    struct PictureArea
    {
        bool split = false;  ///< The camera shows its dual split view
        DaylightSide side = DaylightSide::Unknown;
        QSize frameSize;
        QRectF rect = QRectF(0.0, 0.0, 1.0, 1.0);  ///< In fractions of the frame
        bool wholePicture = true;  ///< The area shows everything the daylight camera sees, so positions can be located
    };

    /// Finds the daylight picture in the frame. Returns true if the area changed.
    bool _updatePictureArea(const QImage& frame);
    /// The text shown while watching, with the reason if splashes cannot be located
    QString _watchingText() const;
    enum class Search
    {
        Large,
        Small
    };

    /// Reports a splash unless one was reported moments ago, or the other search already reported this one.
    /// @param box Drawn around the splash, in fractions of the examined area
    /// @param splash The same without a margin
    /// @return false if it was left out
    bool _confirmSplash(Search search, const QImage& frame, const QRectF& box, const QRectF& splash, double confidence,
                        const QString& size, qint64 nowMs);
    /// Saves the unmarked daylight picture of the latest splash for training an AI model
    void _addToDataset(const QImage& frame, const QRectF& splash, double confidence);
    /// Forgets the current candidate patch
    void _resetCandidate();
    CameraFov _cameraFov() const;
    double _heightAboveSeaM() const;
    /// True while the picture shifts because of the camera, zoom or drone rather than the sea
    bool _cameraMoving(qint64 nowMs);
    /// @param normX, normY Position in the examined area, whose size in pixels is areaW x areaH
    GeoResult _geolocateNormalizedPixel(double normX, double normY, double areaW, double areaH) const;
    QString _saveAnnotatedEvidence(const QImage &frameImg, const QRectF &boxNorm, const GeoResult &geo, qint64 utcMs, const QString &utcStr) const;
    void _forwardSplashToVehicle(const GeoResult &geo, const QString &utcStr) const;
    void _logSplashEvent(const GeoResult& geo, const QString& evidencePath, double confidence, const QString& size,
                         qint64 utcMs, const QString& utcStr);
    void _recordSplashEvent(const QImage &frameImg, const QRectF &boxNorm, double confidence, const QString &size, bool simulated);

    QPointer<QVideoSink> _videoSink;
    QPointer<Vehicle>    _vehicle;

    bool   _enabled = false;
    int    _sensitivity = 1; // 1 = Medium
    bool   _splashActive = false;
    QRectF _activeBoxNorm;
    QVariantMap  _latestSplash;
    QVariantList _splashEvents;
    QString      _statusText;

    // Processing state (160x90 downsampled analysis grid)
    static constexpr int kGridW = 160;
    static constexpr int kGridH = 90;
    std::vector<float> _bgLuma;
    bool   _bgInitialized = false;
    int    _warmupFrames = 0;

    // Temporal persistence & cooldown
    QElapsedTimer _sampleClock;
    qint64 _lastProcessedMs = -1000;
    qint64 _lastConfirmedMs = -10000;
    qint64 _activeBoxExpireMs = 0;
    qint64 _candidateStartMs = 0;
    qint64 _candidateLastSeenMs = 0;
    int    _candidateHits = 0;
    bool   _candidateReported = false;
    double _candNormX = 0.5;
    double _candNormY = 0.5;
    std::deque<CameraPose> _poseHistory;
    QTimer _videoWatchdog;
    PictureArea _area;
    SmallSplashFinder _smallSplashFinder;
    QPointF _lastConfirmedPos;
    Search _lastConfirmedSearch = Search::Large;
    DaylightSide _daylightSide = DaylightSide::Unknown;
};
