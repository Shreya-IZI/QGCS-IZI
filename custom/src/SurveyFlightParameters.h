#pragma once

#include <QtCore/QObject>
#include <QtCore/QString>
#include <QtCore/QStringList>
#include <QtCore/QVariantList>
#include <QtQmlIntegration/QtQmlIntegration>

class PlanMasterController;
class SurveyComplexItem;
class Vehicle;

/// Photogrammetry calculations, parameter synchronization, live statistics,
/// and pre-flight validation for SurveyComplexItem in the custom Survey Planner.
class SurveyFlightParameters : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_MOC_INCLUDE("PlanMasterController.h")
    Q_MOC_INCLUDE("SurveyComplexItem.h")
    Q_MOC_INCLUDE("Vehicle.h")

    Q_PROPERTY(SurveyComplexItem*    surveyItem             READ surveyItem             WRITE setSurveyItem             NOTIFY surveyItemChanged)
    Q_PROPERTY(PlanMasterController* planMasterController   READ planMasterController   WRITE setPlanMasterController   NOTIFY planMasterControllerChanged)
    Q_PROPERTY(Vehicle*              vehicle                READ vehicle                WRITE setVehicle                NOTIFY vehicleChanged)

    // Flight Geometry
    Q_PROPERTY(double  patternRotationDeg   READ patternRotationDeg   WRITE setPatternRotationDeg   NOTIFY parametersChanged)
    Q_PROPERTY(double  lineSpacingM         READ lineSpacingM         WRITE setLineSpacingM         NOTIFY parametersChanged)
    Q_PROPERTY(bool    manualSpacing        READ manualSpacing        WRITE setManualSpacing        NOTIFY parametersChanged)
    Q_PROPERTY(int     flightDirection      READ flightDirection      WRITE setFlightDirection      NOTIFY parametersChanged)
    Q_PROPERTY(int     startPoint           READ startPoint           WRITE setStartPoint           NOTIFY parametersChanged)
    Q_PROPERTY(double  turnaroundDistanceM  READ turnaroundDistanceM  WRITE setTurnaroundDistanceM  NOTIFY parametersChanged)
    Q_PROPERTY(double  entryExitExtensionM  READ entryExitExtensionM  WRITE setEntryExitExtensionM  NOTIFY parametersChanged)
    Q_PROPERTY(bool    doubleGrid           READ doubleGrid           WRITE setDoubleGrid           NOTIFY parametersChanged)

    // Flight Performance
    Q_PROPERTY(double  flightAltitudeM      READ flightAltitudeM      WRITE setFlightAltitudeM      NOTIFY parametersChanged)
    Q_PROPERTY(double  flightSpeedMs        READ flightSpeedMs        WRITE setFlightSpeedMs        NOTIFY parametersChanged)
    Q_PROPERTY(bool    terrainFollowing     READ terrainFollowing     WRITE setTerrainFollowing     NOTIFY parametersChanged)
    Q_PROPERTY(bool    terrainAvailable     READ terrainAvailable     NOTIFY parametersChanged)
    Q_PROPERTY(double  rtlAltitudeM         READ rtlAltitudeM         WRITE setRtlAltitudeM         NOTIFY parametersChanged)

    // Image Overlap & Triggering
    Q_PROPERTY(double  frontOverlapPct      READ frontOverlapPct      WRITE setFrontOverlapPct      NOTIFY parametersChanged)
    Q_PROPERTY(double  sideOverlapPct       READ sideOverlapPct       WRITE setSideOverlapPct       NOTIFY parametersChanged)
    Q_PROPERTY(double  triggerDistanceM     READ triggerDistanceM     WRITE setTriggerDistanceM     NOTIFY parametersChanged)
    Q_PROPERTY(bool    manualTriggerDist    READ manualTriggerDist    WRITE setManualTriggerDist    NOTIFY parametersChanged)
    Q_PROPERTY(int     triggerMode          READ triggerMode          WRITE setTriggerMode          NOTIFY parametersChanged)

    // Camera Configuration
    Q_PROPERTY(QString cameraProfile        READ cameraProfile        WRITE setCameraProfile        NOTIFY parametersChanged)
    Q_PROPERTY(QStringList cameraProfiles   READ cameraProfiles       CONSTANT)
    Q_PROPERTY(double  sensorWidthMm        READ sensorWidthMm        WRITE setSensorWidthMm        NOTIFY parametersChanged)
    Q_PROPERTY(double  sensorHeightMm       READ sensorHeightMm       WRITE setSensorHeightMm       NOTIFY parametersChanged)
    Q_PROPERTY(int     imageWidthPx         READ imageWidthPx         WRITE setImageWidthPx         NOTIFY parametersChanged)
    Q_PROPERTY(int     imageHeightPx        READ imageHeightPx        WRITE setImageHeightPx        NOTIFY parametersChanged)
    Q_PROPERTY(double  focalLengthMm        READ focalLengthMm        WRITE setFocalLengthMm        NOTIFY parametersChanged)
    Q_PROPERTY(int     cameraOrientation    READ cameraOrientation    WRITE setCameraOrientation    NOTIFY parametersChanged)
    Q_PROPERTY(double  customPitchDeg       READ customPitchDeg       WRITE setCustomPitchDeg       NOTIFY parametersChanged)
    Q_PROPERTY(bool    cameraInLandscape    READ cameraInLandscape    WRITE setCameraInLandscape    NOTIFY parametersChanged)
    Q_PROPERTY(double  effectivePitchDeg    READ effectivePitchDeg    NOTIFY parametersChanged)

    // Calculated Photogrammetry Outputs
    Q_PROPERTY(double  footprintWidthM      READ footprintWidthM      NOTIFY statsChanged)
    Q_PROPERTY(double  footprintHeightM     READ footprintHeightM     NOTIFY statsChanged)
    Q_PROPERTY(double  singlePhotoAreaSqM   READ singlePhotoAreaSqM   NOTIFY statsChanged)
    Q_PROPERTY(double  gsdCmPerPx           READ gsdCmPerPx           NOTIFY statsChanged)
    Q_PROPERTY(double  recommendedSpacingM  READ recommendedSpacingM  NOTIFY statsChanged)
    Q_PROPERTY(double  recommendedTriggerM  READ recommendedTriggerM  NOTIFY statsChanged)
    Q_PROPERTY(double  imageIntervalSec     READ imageIntervalSec     NOTIFY statsChanged)
    Q_PROPERTY(double  maxSafeSpeedMs       READ maxSafeSpeedMs       NOTIFY statsChanged)
    Q_PROPERTY(double  coverageRateHaPerMin READ coverageRateHaPerMin NOTIFY statsChanged)

    // Live Mission Statistics
    Q_PROPERTY(double  totalDistanceM       READ totalDistanceM       NOTIFY statsChanged)
    Q_PROPERTY(double  estimatedDurationS   READ estimatedDurationS   NOTIFY statsChanged)
    Q_PROPERTY(int     flightLineCount      READ flightLineCount      NOTIFY statsChanged)
    Q_PROPERTY(int     waypointCount        READ waypointCount        NOTIFY statsChanged)
    Q_PROPERTY(int     cameraTriggerCount   READ cameraTriggerCount   NOTIFY statsChanged)
    Q_PROPERTY(double  surveyAreaSqM        READ surveyAreaSqM        NOTIFY statsChanged)
    Q_PROPERTY(double  estimatedBatteryPct  READ estimatedBatteryPct  NOTIFY statsChanged)
    Q_PROPERTY(double  pass1DistanceM       READ pass1DistanceM       NOTIFY statsChanged)
    Q_PROPERTY(double  pass2DistanceM       READ pass2DistanceM       NOTIFY statsChanged)

    // Map Preview Layer Toggles
    Q_PROPERTY(bool    showFlightLines      READ showFlightLines      WRITE setShowFlightLines      NOTIFY previewOptionsChanged)
    Q_PROPERTY(bool    showCoverageArea     READ showCoverageArea     WRITE setShowCoverageArea     NOTIFY previewOptionsChanged)
    Q_PROPERTY(bool    showTriggerPoints    READ showTriggerPoints    WRITE setShowTriggerPoints    NOTIFY previewOptionsChanged)
    Q_PROPERTY(bool    showWaypoints        READ showWaypoints        WRITE setShowWaypoints        NOTIFY previewOptionsChanged)
    Q_PROPERTY(bool    showSurveyBoundary   READ showSurveyBoundary   WRITE setShowSurveyBoundary   NOTIFY previewOptionsChanged)
    Q_PROPERTY(bool    showTurnaroundPaths  READ showTurnaroundPaths  WRITE setShowTurnaroundPaths  NOTIFY previewOptionsChanged)

    // Validation
    Q_PROPERTY(bool        isValid              READ isValid              NOTIFY validationChanged)
    Q_PROPERTY(QStringList validationErrors     READ validationErrors     NOTIFY validationChanged)
    Q_PROPERTY(QStringList validationWarnings   READ validationWarnings   NOTIFY validationChanged)

public:
    enum FlightDirection {
        DirectionAuto = 0,
        DirectionNorthToSouth,
        DirectionSouthToNorth,
        DirectionEastToWest,
        DirectionWestToEast,
    };
    Q_ENUM(FlightDirection)

    enum StartPoint {
        StartAuto = 0,
        StartNorthWest,
        StartNorthEast,
        StartSouthWest,
        StartSouthEast,
    };
    Q_ENUM(StartPoint)

    enum TriggerMode {
        TriggerDistance = 0,
        TriggerTime,
        TriggerManual,
    };
    Q_ENUM(TriggerMode)

    enum CameraOrientation {
        OrientationNadir = 0,
        OrientationOblique,
        OrientationCustom,
    };
    Q_ENUM(CameraOrientation)

    explicit SurveyFlightParameters(QObject* parent = nullptr);

    // Pure calculation helpers (also unit-tested directly)
    [[nodiscard]] static double computeFootprintWidth(double altitudeM, double sensorWidthMm, double focalLengthMm);
    [[nodiscard]] static double computeFootprintHeight(double altitudeM, double sensorHeightMm, double focalLengthMm);
    [[nodiscard]] static double computeLineSpacing(double footprintWidthM, double sideOverlapPct);
    [[nodiscard]] static double computeTriggerDistance(double footprintHeightM, double frontOverlapPct);
    [[nodiscard]] static double computeGsdCmPerPx(double altitudeM, double sensorWidthMm, int imageWidthPx,
                                                  double focalLengthMm, double pitchDeg = 90.0);
    [[nodiscard]] static double computeAltitudeForGsd(double targetGsdCmPerPx, double sensorWidthMm, int imageWidthPx,
                                                      double focalLengthMm, double pitchDeg = 90.0);
    [[nodiscard]] static double computeImageIntervalSec(double triggerDistanceM, double flightSpeedMs);

    SurveyComplexItem*    surveyItem() const { return _surveyItem; }
    PlanMasterController* planMasterController() const { return _planMasterController; }
    Vehicle*              vehicle() const { return _vehicle; }

    void setSurveyItem(SurveyComplexItem* item);
    void setPlanMasterController(PlanMasterController* controller);
    void setVehicle(Vehicle* vehicle);

    double  patternRotationDeg() const { return _patternRotationDeg; }
    double  lineSpacingM() const { return _lineSpacingM; }
    bool    manualSpacing() const { return _manualSpacing; }
    int     flightDirection() const { return _flightDirection; }
    int     startPoint() const { return _startPoint; }
    double  turnaroundDistanceM() const { return _turnaroundDistanceM; }
    double  entryExitExtensionM() const { return _entryExitExtensionM; }
    bool    doubleGrid() const { return _doubleGrid; }

    double  flightAltitudeM() const { return _flightAltitudeM; }
    double  flightSpeedMs() const { return _flightSpeedMs; }
    bool    terrainFollowing() const { return _terrainFollowing; }
    bool    terrainAvailable() const;
    double  rtlAltitudeM() const { return _rtlAltitudeM; }

    double  frontOverlapPct() const { return _frontOverlapPct; }
    double  sideOverlapPct() const { return _sideOverlapPct; }
    double  triggerDistanceM() const { return _triggerDistanceM; }
    bool    manualTriggerDist() const { return _manualTriggerDist; }
    int     triggerMode() const { return _triggerMode; }

    QString     cameraProfile() const { return _cameraProfile; }
    QStringList cameraProfiles() const;
    double      sensorWidthMm() const { return _sensorWidthMm; }
    double      sensorHeightMm() const { return _sensorHeightMm; }
    int         imageWidthPx() const { return _imageWidthPx; }
    int         imageHeightPx() const { return _imageHeightPx; }
    double      focalLengthMm() const { return _focalLengthMm; }
    int         cameraOrientation() const { return _cameraOrientation; }
    double      customPitchDeg() const { return _customPitchDeg; }
    bool        cameraInLandscape() const { return _cameraInLandscape; }
    double      effectivePitchDeg() const { return _effectivePitchDeg(); }

    double  footprintWidthM() const { return _footprintWidthM; }
    double  footprintHeightM() const { return _footprintHeightM; }
    double  singlePhotoAreaSqM() const { return _singlePhotoAreaSqM; }
    double  gsdCmPerPx() const { return _gsdCmPerPx; }
    double  recommendedSpacingM() const { return _recommendedSpacingM; }
    double  recommendedTriggerM() const { return _recommendedTriggerM; }
    double  imageIntervalSec() const { return _imageIntervalSec; }
    double  maxSafeSpeedMs() const { return _maxSafeSpeedMs; }
    double  coverageRateHaPerMin() const { return _coverageRateHaPerMin; }

    double  totalDistanceM() const { return _totalDistanceM; }
    double  estimatedDurationS() const { return _estimatedDurationS; }
    int     flightLineCount() const { return _flightLineCount; }
    int     waypointCount() const { return _waypointCount; }
    int     cameraTriggerCount() const { return _cameraTriggerCount; }
    double  surveyAreaSqM() const { return _surveyAreaSqM; }
    double  estimatedBatteryPct() const { return _estimatedBatteryPct; }
    double  pass1DistanceM() const { return _pass1DistanceM; }
    double  pass2DistanceM() const { return _pass2DistanceM; }

    bool showFlightLines() const { return _showFlightLines; }
    bool showCoverageArea() const { return _showCoverageArea; }
    bool showTriggerPoints() const { return _showTriggerPoints; }
    bool showWaypoints() const { return _showWaypoints; }
    bool showSurveyBoundary() const { return _showSurveyBoundary; }
    bool showTurnaroundPaths() const { return _showTurnaroundPaths; }

    bool        isValid() const { return _validationErrors.isEmpty(); }
    QStringList validationErrors() const { return _validationErrors; }
    QStringList validationWarnings() const { return _validationWarnings; }

    void setPatternRotationDeg(double deg);
    void setLineSpacingM(double meters);
    void setManualSpacing(bool manual);
    void setFlightDirection(int dir);
    void setStartPoint(int start);
    void setTurnaroundDistanceM(double meters);
    void setEntryExitExtensionM(double meters);
    void setDoubleGrid(bool enabled);

    void setFlightAltitudeM(double meters);
    void setFlightSpeedMs(double speedMs);
    void setTerrainFollowing(bool enabled);
    void setRtlAltitudeM(double meters);

    void setFrontOverlapPct(double pct);
    void setSideOverlapPct(double pct);
    void setTriggerDistanceM(double meters);
    void setManualTriggerDist(bool manual);
    void setTriggerMode(int mode);

    void setCameraProfile(const QString& profile);
    void setSensorWidthMm(double mm);
    void setSensorHeightMm(double mm);
    void setImageWidthPx(int px);
    void setImageHeightPx(int px);
    void setFocalLengthMm(double mm);
    void setCameraOrientation(int orientation);
    void setCustomPitchDeg(double deg);
    void setCameraInLandscape(bool landscape);

    void setShowFlightLines(bool show);
    void setShowCoverageArea(bool show);
    void setShowTriggerPoints(bool show);
    void setShowWaypoints(bool show);
    void setShowSurveyBoundary(bool show);
    void setShowTurnaroundPaths(bool show);

    Q_INVOKABLE void resetToDefaults();
    Q_INVOKABLE void setTargetGsdCmPerPx(double targetGsdCmPerPx);
    Q_INVOKABLE void snapshotParameters();
    Q_INVOKABLE void restoreSnapshot();
    Q_INVOKABLE void applyToSurvey();
    Q_INVOKABLE QVariantList cameraTriggerCoordinates() const;
    Q_INVOKABLE QVariantList loadKmlWaypoints(const QString& filePath) const;

signals:
    void surveyItemChanged();
    void planMasterControllerChanged();
    void vehicleChanged();
    void parametersChanged();
    void statsChanged();
    void previewOptionsChanged();
    void validationChanged();

private:
    void _syncFromSurvey();
    void _recalculatePhotogrammetry();
    void _recalculateStatistics();
    void _runValidation();
    double _effectivePitchDeg() const;

    SurveyComplexItem*    _surveyItem = nullptr;
    PlanMasterController* _planMasterController = nullptr;
    Vehicle*              _vehicle = nullptr;

    double  _patternRotationDeg = 0.0;
    double  _lineSpacingM = 12.0;
    bool    _manualSpacing = false;
    int     _flightDirection = DirectionAuto;
    int     _startPoint = StartAuto;
    double  _turnaroundDistanceM = 10.0;
    double  _entryExitExtensionM = 0.0;
    bool    _doubleGrid = false;

    double  _flightAltitudeM = 30.0;
    double  _flightSpeedMs = 5.0;
    bool    _terrainFollowing = false;
    double  _rtlAltitudeM = 50.0;

    double  _frontOverlapPct = 80.0;
    double  _sideOverlapPct = 70.0;
    double  _triggerDistanceM = 8.0;
    bool    _manualTriggerDist = false;
    int     _triggerMode = TriggerDistance;

    QString _cameraProfile = QStringLiteral("Custom");
    double  _sensorWidthMm = 13.2;
    double  _sensorHeightMm = 8.8;
    int     _imageWidthPx = 5472;
    int     _imageHeightPx = 3648;
    double  _focalLengthMm = 8.8;
    int     _cameraOrientation = OrientationNadir;
    double  _customPitchDeg = 90.0;
    bool    _cameraInLandscape = true;

    double  _footprintWidthM = 0.0;
    double  _footprintHeightM = 0.0;
    double  _singlePhotoAreaSqM = 0.0;
    double  _gsdCmPerPx = 0.0;
    double  _recommendedSpacingM = 0.0;
    double  _recommendedTriggerM = 0.0;
    double  _imageIntervalSec = 0.0;
    double  _maxSafeSpeedMs = 0.0;
    double  _coverageRateHaPerMin = 0.0;

    double  _totalDistanceM = 0.0;
    double  _estimatedDurationS = 0.0;
    int     _flightLineCount = 0;
    int     _waypointCount = 0;
    int     _cameraTriggerCount = 0;
    double  _surveyAreaSqM = 0.0;
    double  _estimatedBatteryPct = -1.0;
    double  _pass1DistanceM = 0.0;
    double  _pass2DistanceM = 0.0;

    bool    _showFlightLines = true;
    bool    _showCoverageArea = true;
    bool    _showTriggerPoints = true;
    bool    _showWaypoints = true;
    bool    _showSurveyBoundary = true;
    bool    _showTurnaroundPaths = true;

    QStringList _validationErrors;
    QStringList _validationWarnings;

    struct Snapshot {
        bool valid = false;
        double patternRotationDeg = 0.0;
        double lineSpacingM = 12.0;
        bool manualSpacing = false;
        int flightDirection = DirectionAuto;
        int startPoint = StartAuto;
        double turnaroundDistanceM = 10.0;
        double entryExitExtensionM = 0.0;
        bool doubleGrid = false;
        double flightAltitudeM = 30.0;
        double flightSpeedMs = 5.0;
        bool terrainFollowing = false;
        double rtlAltitudeM = 50.0;
        double frontOverlapPct = 80.0;
        double sideOverlapPct = 70.0;
        double triggerDistanceM = 8.0;
        bool manualTriggerDist = false;
        int triggerMode = TriggerDistance;
        QString cameraProfile;
        double sensorWidthMm = 13.2;
        double sensorHeightMm = 8.8;
        int imageWidthPx = 5472;
        int imageHeightPx = 3648;
        double focalLengthMm = 8.8;
        int cameraOrientation = OrientationNadir;
        double customPitchDeg = 90.0;
        bool cameraInLandscape = true;
    };
    Snapshot _snapshot;
};
