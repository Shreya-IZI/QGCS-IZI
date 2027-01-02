#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QString>
#include <QtCore/QTimer>
#include <QtCore/QVariantList>
#include <QtCore/QVariantMap>
#include <QtPositioning/QGeoCoordinate>

class QModelIndex;
class QVideoSink;
class Vehicle;

/// Manages mission-based image acquisition:
/// 1. Automatic image triggering (distance-based, time-interval, manual)
/// 2. Live & batch EXIF GPS geotagging (using ExifParser / ExifUtility)
/// 3. Automated image quality validation (blur/sharpness, exposure, resolution, EXIF GPS)
/// 4. Mission-based folder organization with manifest.json & geotags.csv
class ImageAcquisitionManager : public QObject
{
    Q_OBJECT

    // Auto-trigger configuration & state
    Q_PROPERTY(bool    autoTriggerActive   READ autoTriggerActive   NOTIFY triggerStateChanged)
    Q_PROPERTY(int     triggerMode         READ triggerMode         WRITE setTriggerMode         NOTIFY triggerConfigChanged)
    Q_PROPERTY(double  triggerDistanceM    READ triggerDistanceM    WRITE setTriggerDistanceM    NOTIFY triggerConfigChanged)
    Q_PROPERTY(double  triggerIntervalSec  READ triggerIntervalSec  WRITE setTriggerIntervalSec  NOTIFY triggerConfigChanged)
    Q_PROPERTY(bool    autoGeotagEnabled   READ autoGeotagEnabled   WRITE setAutoGeotagEnabled   NOTIFY triggerConfigChanged)
    Q_PROPERTY(bool    autoValidateEnabled READ autoValidateEnabled WRITE setAutoValidateEnabled NOTIFY triggerConfigChanged)
    Q_PROPERTY(int     sessionShotCount    READ sessionShotCount    NOTIFY triggerStateChanged)
    Q_PROPERTY(double  distanceSinceShotM  READ distanceSinceShotM  NOTIFY triggerStateChanged)
    Q_PROPERTY(QString statusMessage       READ statusMessage       NOTIFY statusMessageChanged)

    // Mission-based organization
    Q_PROPERTY(QString      missionsRootPath   READ missionsRootPath   CONSTANT)
    Q_PROPERTY(QString      activeMissionName  READ activeMissionName  NOTIFY activeMissionChanged)
    Q_PROPERTY(QString      activeMissionPath  READ activeMissionPath  NOTIFY activeMissionChanged)
    Q_PROPERTY(QVariantList missions           READ missions           NOTIFY missionsChanged)

    // Current mission images & quality summary
    Q_PROPERTY(QVariantList missionImages      READ missionImages      NOTIFY missionImagesChanged)
    Q_PROPERTY(QVariantMap  qualitySummary     READ qualitySummary     NOTIFY missionImagesChanged)

public:
    enum TriggerMode {
        TriggerDistance = 0,
        TriggerTime = 1,
        TriggerManual = 2,
    };
    Q_ENUM(TriggerMode)

    explicit ImageAcquisitionManager(QObject *parent = nullptr);
    ~ImageAcquisitionManager() override;

    static ImageAcquisitionManager *instance();

    bool    autoTriggerActive() const { return _autoTriggerActive; }
    int     triggerMode() const { return _triggerMode; }
    double  triggerDistanceM() const { return _triggerDistanceM; }
    double  triggerIntervalSec() const { return _triggerIntervalSec; }
    bool    autoGeotagEnabled() const { return _autoGeotagEnabled; }
    bool    autoValidateEnabled() const { return _autoValidateEnabled; }
    int     sessionShotCount() const { return _sessionShotCount; }
    double  distanceSinceShotM() const { return _distanceSinceShotM; }
    QString statusMessage() const { return _statusMessage; }

    QString      missionsRootPath() const;
    QString      activeMissionName() const { return _activeMissionName; }
    QString      activeMissionPath() const { return _activeMissionPath; }
    QVariantList missions() const { return _missions; }
    QVariantList missionImages() const { return _missionImages; }
    QVariantMap  qualitySummary() const { return _qualitySummary; }

    void setTriggerMode(int mode);
    void setTriggerDistanceM(double meters);
    void setTriggerIntervalSec(double seconds);
    void setAutoGeotagEnabled(bool enabled);
    void setAutoValidateEnabled(bool enabled);

    // Triggering controls
    Q_INVOKABLE void startAutoTrigger();
    Q_INVOKABLE void stopAutoTrigger();
    Q_INVOKABLE void triggerSingleShot();
    /// Takes one photo with the camera and saves the live picture on this PC.
    /// @param tellDrone Also have the drone record the photo in its log
    /// @return name of the copy on this PC, empty without live video
    QString capturePhoto(const QGeoCoordinate& position, bool tellDrone);
    /// While mapping, photos reported by the drone are handled by MappingController
    void setMappingActive(bool active) { _mappingActive = active; }

    // Mission-based organization
    Q_INVOKABLE QString createMission(const QString &missionName);
    Q_INVOKABLE void    selectMission(const QString &missionFolderPath);
    Q_INVOKABLE void    refreshMissions();
    /// Embeds the capture position and time into one JPEG
    Q_INVOKABLE bool geotagImage(const QString &filePath, const QGeoCoordinate &coord, qint64 captureUtcMs);
    Q_INVOKABLE int     importImagesToActiveMission(const QStringList &fileUrls);
    Q_INVOKABLE void    openMissionFolder(const QString &folderPath = QString());

    // Geotagging & Quality Validation
    Q_INVOKABLE int  geotagActiveMission();
    Q_INVOKABLE void validateActiveMission();
    Q_INVOKABLE bool exportMissionGeotagCsv(const QString &destPath = QString()) const;

signals:
    void triggerStateChanged();
    void triggerConfigChanged();
    void statusMessageChanged();
    void activeMissionChanged();
    void missionsChanged();
    void missionImagesChanged();

private slots:
    void _onActiveVehicleChanged(Vehicle *vehicle);
    void _onVehicleCoordinateChanged();
    void _onTimeTriggerTimeout();
    void _onVideoImageFileChanged(const QString &imageFile);
    void _onDronePhotoReported(const QModelIndex& parent, int first, int last);
    void _onVideoSinkChanged();

private:
    void _connectVehicle(Vehicle *vehicle);
    void _disconnectVehicle();
    void _setStatus(const QString &msg);
    void _ensureActiveMission();
    void _executeCapture();
    /// Saves the current live video frame into the active mission folder.
    /// @return the file name, empty without live video
    QString _saveVideoFrame(const QGeoCoordinate& coord, qint64 utcMs);
    void _registerMissionImage(const QString& filePath, const QGeoCoordinate& coord, qint64 utcMs);
    [[nodiscard]] QGeoCoordinate _vehiclePosition() const;
    void _updateQualitySummary();

    QVariantMap _analyzeImageQuality(const QString &filePath) const;
    bool _hasExifGps(const QString &filePath, double *latOut = nullptr, double *lonOut = nullptr, double *altOut = nullptr) const;
    bool _writeExifCaptureTime(const QString &filePath, qint64 captureUtcMs) const;
    bool _writeExifGps(const QString &filePath, const QGeoCoordinate &coord, qint64 utcMs, uint32_t seqNum) const;
    void _appendGeotagCsvRow(const QString &missionDir, const QString &fileName, const QGeoCoordinate &coord,
                             qint64 utcMs, const QVariantMap &quality) const;
    void _loadMissionImages();
    void _saveMissionManifest() const;
    QString _nextSequentialImagePath(const QString &missionDir, const QString &ext) const;
    static QString _sanitizeFolderName(const QString &name);
    static double _haversineMeters(double lat1, double lon1, double lat2, double lon2);

    QPointer<Vehicle> _vehicle;
    QPointer<QVideoSink> _videoSink;
    QElapsedTimer _videoFrameAge;
    QTimer            _intervalTimer;
    bool              _autoTriggerActive = false;
    bool              _mappingActive = false;
    int               _triggerMode = TriggerDistance;
    double            _triggerDistanceM = 8.0;
    double            _triggerIntervalSec = 2.0;
    bool              _autoGeotagEnabled = true;
    bool              _autoValidateEnabled = true;
    int               _sessionShotCount = 0;
    double            _distanceSinceShotM = 0.0;
    QGeoCoordinate    _lastShotCoord;
    QString           _statusMessage;

    QString      _activeMissionName;
    QString      _activeMissionPath;
    QVariantList _missions;
    QVariantList _missionImages;
    QVariantMap  _qualitySummary;
};
