#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QRectF>
#include <QtCore/QString>
#include <QtCore/QVariantList>
#include <QtCore/QVariantMap>
#include <QtMultimedia/QVideoFrame>
#include <QtMultimedia/QVideoSink>
#include <QtPositioning/QGeoCoordinate>

#include <vector>

class Vehicle;

/// Real-time sea-surface splash detector & off-center pixel geolocator.
/// Analyzes live QVideoSink frames (~10 Hz) for sudden localized white-foam plumes
/// lasting 2-3 seconds, intersects the pixel ray with the sea plane (0 m MSL) using
/// drone GPS + altitude + VIO gimbal attitude + FOV, saves an annotated evidence photo,
/// logs to CompanyCsvLogger, and publishes map pins & HUD alerts.
class SeaSplashDetector : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QVideoSink*  videoSink       READ videoSink       WRITE setVideoSink       NOTIFY videoSinkChanged)
    Q_PROPERTY(bool         enabled         READ enabled         WRITE setEnabled         NOTIFY enabledChanged)
    Q_PROPERTY(int          sensitivity     READ sensitivity     WRITE setSensitivity     NOTIFY configChanged) // 0=Low, 1=Medium, 2=High
    Q_PROPERTY(bool         splashActive    READ splashActive    NOTIFY detectionChanged)
    Q_PROPERTY(QRectF       activeBoxNorm   READ activeBoxNorm   NOTIFY detectionChanged) // normalized [0..1] bounding box
    Q_PROPERTY(QVariantMap  latestSplash    READ latestSplash    NOTIFY detectionChanged)
    Q_PROPERTY(QVariantList splashEvents    READ splashEvents    NOTIFY splashEventsChanged)
    Q_PROPERTY(QString      statusText      READ statusText      NOTIFY statusTextChanged)

public:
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

    Q_INVOKABLE void clearSplashEvents();
    Q_INVOKABLE void dismissActiveAlert();
    Q_INVOKABLE void simulateSplashEvent(double normX = 0.58, double normY = 0.62);

signals:
    void videoSinkChanged();
    void enabledChanged();
    void configChanged();
    void detectionChanged();
    void splashEventsChanged();
    void statusTextChanged();
    void splashDetected(double latitude, double longitude, double distanceM, const QString &timestampUtc);

private slots:
    void _onVideoFrameChanged(const QVideoFrame &frame);
    void _onActiveVehicleChanged(Vehicle *vehicle);

private:
    struct GeoResult {
        bool valid = false;
        QGeoCoordinate coord;
        double groundDistM = 0.0;
        double rayAzimuthDeg = 0.0;
        double rayPitchDownDeg = 0.0;
    };

    void _resetBackground();
    void _setStatus(const QString &text);
    GeoResult _geolocateNormalizedPixel(double normX, double normY, int frameW, int frameH) const;
    QString _saveAnnotatedEvidence(const QImage &frameImg, const QRectF &boxNorm, const GeoResult &geo, const QString &utcStr) const;
    void _forwardSplashToVehicle(const GeoResult &geo, const QString &utcStr) const;
    void _recordSplashEvent(const QImage &frameImg, const QRectF &boxNorm, double confidence, bool simulated);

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
    int    _consecutiveHits = 0;
    double _candNormX = 0.5;
    double _candNormY = 0.5;
    float  _lastGimbalPitch = 0.0f;
    float  _lastGimbalYaw = 0.0f;
    bool   _haveLastGimbal = false;
};
