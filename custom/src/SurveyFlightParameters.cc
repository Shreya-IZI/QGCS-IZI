#include "SurveyFlightParameters.h"

#include <algorithm>
#include <cmath>

#include <QtCore/QLoggingCategory>
#include <QtPositioning/QGeoCoordinate>

#include "AppSettings.h"
#include "CameraCalc.h"
#include "Fact.h"
#include "MissionController.h"
#include "MissionSettingsItem.h"
#include "ParameterManager.h"
#include "PlanMasterController.h"
#include "QGCApplication.h"
#include "QGCMapPolygon.h"
#include "QmlObjectListModel.h"
#include "SettingsManager.h"
#include "ShapeFileHelper.h"
#include "SpeedSection.h"
#include "SurveyComplexItem.h"
#include "Vehicle.h"

Q_LOGGING_CATEGORY(SurveyFlightParamsLog, "qgc.custom.surveyflightparameters")

namespace {

struct CameraPreset {
    const char* name;
    double sensorWidthMm;
    double sensorHeightMm;
    int imageWidthPx;
    int imageHeightPx;
    double focalLengthMm;
};

constexpr CameraPreset kCameraPresets[] = {
    {"Custom", 13.2, 8.8, 5472, 3648, 8.8},
    {"DJI Mavic 3E (4/3 CMOS)", 17.3, 13.0, 5280, 3956, 12.3},
    {"DJI Phantom 4 RTK (1\" CMOS)", 13.2, 8.8, 5472, 3648, 8.8},
    {"Sony A7R IV (35mm Full Frame)", 35.7, 23.8, 9504, 6336, 35.0},
    {"Sony RX1R II (35mm Full Frame)", 35.9, 24.0, 7952, 5304, 35.0},
    {"IZI EO Mapping 24MP", 23.5, 15.6, 6000, 4000, 16.0},
};

constexpr double kMinAltitudeM = 5.0;
constexpr double kMaxAltitudeM = 500.0;
constexpr double kMinSpeedMs = 1.0;
constexpr double kMaxSpeedMs = 30.0;
constexpr double kMinOverlapPct = 50.0;
constexpr double kMaxOverlapPct = 95.0;
constexpr double kDegToRad = 3.14159265358979323846 / 180.0;

} // namespace

SurveyFlightParameters::SurveyFlightParameters(QObject* parent)
    : QObject(parent)
{
    _recalculatePhotogrammetry();
    _runValidation();
}

double SurveyFlightParameters::computeFootprintWidth(double altitudeM, double sensorWidthMm, double focalLengthMm)
{
    if (altitudeM <= 0.0 || sensorWidthMm <= 0.0 || focalLengthMm <= 0.0) {
        return 0.0;
    }
    return (altitudeM * sensorWidthMm) / focalLengthMm;
}

double SurveyFlightParameters::computeFootprintHeight(double altitudeM, double sensorHeightMm, double focalLengthMm)
{
    if (altitudeM <= 0.0 || sensorHeightMm <= 0.0 || focalLengthMm <= 0.0) {
        return 0.0;
    }
    return (altitudeM * sensorHeightMm) / focalLengthMm;
}

double SurveyFlightParameters::computeLineSpacing(double footprintWidthM, double sideOverlapPct)
{
    if (footprintWidthM <= 0.0) {
        return 0.0;
    }
    const double clamped = std::clamp(sideOverlapPct, 0.0, 99.0);
    return footprintWidthM * (1.0 - clamped / 100.0);
}

double SurveyFlightParameters::computeTriggerDistance(double footprintHeightM, double frontOverlapPct)
{
    if (footprintHeightM <= 0.0) {
        return 0.0;
    }
    const double clamped = std::clamp(frontOverlapPct, 0.0, 99.0);
    return footprintHeightM * (1.0 - clamped / 100.0);
}

double SurveyFlightParameters::computeGsdCmPerPx(double altitudeM, double sensorWidthMm, int imageWidthPx,
                                                 double focalLengthMm, double pitchDeg)
{
    if (altitudeM <= 0.0 || sensorWidthMm <= 0.0 || imageWidthPx <= 0 || focalLengthMm <= 0.0) {
        return 0.0;
    }
    const double pixelSizeMm = sensorWidthMm / static_cast<double>(imageWidthPx);
    const double clampedPitch = std::clamp(pitchDeg, 15.0, 90.0);
    const double obliqueFactor = 1.0 / std::sin(clampedPitch * kDegToRad);
    return ((altitudeM * pixelSizeMm) / focalLengthMm) * 100.0 * obliqueFactor;
}

double SurveyFlightParameters::computeAltitudeForGsd(double targetGsdCmPerPx, double sensorWidthMm, int imageWidthPx,
                                                     double focalLengthMm, double pitchDeg)
{
    if (targetGsdCmPerPx <= 0.0 || sensorWidthMm <= 0.0 || imageWidthPx <= 0 || focalLengthMm <= 0.0) {
        return 0.0;
    }
    const double pixelSizeMm = sensorWidthMm / static_cast<double>(imageWidthPx);
    const double clampedPitch = std::clamp(pitchDeg, 15.0, 90.0);
    const double sinPitch = std::sin(clampedPitch * kDegToRad);
    return ((targetGsdCmPerPx / 100.0) * focalLengthMm / pixelSizeMm) * sinPitch;
}

double SurveyFlightParameters::computeImageIntervalSec(double triggerDistanceM, double flightSpeedMs)
{
    if (triggerDistanceM <= 0.0 || flightSpeedMs <= 0.05) {
        return 0.0;
    }
    return triggerDistanceM / flightSpeedMs;
}

QStringList SurveyFlightParameters::cameraProfiles() const
{
    QStringList list;
    for (const auto& preset : kCameraPresets) {
        list.append(QString::fromLatin1(preset.name));
    }
    return list;
}

bool SurveyFlightParameters::terrainAvailable() const
{
    // QGC terrain queries require network or cached elevation tiles;
    // when offline/unavailable in editor mode without vehicle elevation, allow checking setting.
    return _surveyItem != nullptr && _surveyItem->surveyAreaPolygon() != nullptr
        && _surveyItem->surveyAreaPolygon()->count() >= 3;
}

void SurveyFlightParameters::setSurveyItem(SurveyComplexItem* item)
{
    if (_surveyItem == item) {
        return;
    }
    if (_surveyItem) {
        disconnect(_surveyItem, nullptr, this, nullptr);
        if (_surveyItem->surveyAreaPolygon()) {
            disconnect(_surveyItem->surveyAreaPolygon(), nullptr, this, nullptr);
        }
    }
    _surveyItem = item;
    if (_surveyItem) {
        connect(_surveyItem, &TransectStyleComplexItem::cameraShotsChanged,
                this, &SurveyFlightParameters::_recalculateStatistics);
        connect(_surveyItem, &TransectStyleComplexItem::coveredAreaChanged,
                this, &SurveyFlightParameters::_recalculateStatistics);
        connect(_surveyItem, &TransectStyleComplexItem::visualTransectPointsChanged,
                this, &SurveyFlightParameters::_recalculateStatistics);
        connect(_surveyItem, &VisualMissionItem::readyForSaveStateChanged,
                this, &SurveyFlightParameters::_runValidation);
        if (_surveyItem->surveyAreaPolygon()) {
            connect(_surveyItem->surveyAreaPolygon(), &QGCMapPolygon::countChanged,
                    this, [this]() {
                        _recalculateStatistics();
                        _runValidation();
                    });
        }
        _syncFromSurvey();
    }
    emit surveyItemChanged();
    _recalculatePhotogrammetry();
    _recalculateStatistics();
    _runValidation();
}

void SurveyFlightParameters::setPlanMasterController(PlanMasterController* controller)
{
    if (_planMasterController == controller) {
        return;
    }
    _planMasterController = controller;
    emit planMasterControllerChanged();
    _recalculateStatistics();
    _runValidation();
}

void SurveyFlightParameters::setVehicle(Vehicle* vehicle)
{
    if (_vehicle == vehicle) {
        return;
    }
    _vehicle = vehicle;
    if (_vehicle && _vehicle->parameterManager()) {
        Fact* rtlAlt = _vehicle->parameterManager()->getParameter(ParameterManager::defaultComponentId,
                                                                  QStringLiteral("RTL_ALT"));
        if (!rtlAlt) {
            rtlAlt = _vehicle->parameterManager()->getParameter(ParameterManager::defaultComponentId,
                                                                QStringLiteral("RTL_RETURN_ALT"));
        }
        if (rtlAlt) {
            const double val = rtlAlt->rawValue().toDouble();
            // ArduPilot RTL_ALT is in cm when >= 100
            _rtlAltitudeM = (val >= 100.0) ? (val / 100.0) : val;
            emit parametersChanged();
        }
    }
    emit vehicleChanged();
    _recalculateStatistics();
    _runValidation();
}

void SurveyFlightParameters::setPatternRotationDeg(double deg)
{
    const double normalized = std::fmod(std::fmod(deg, 360.0) + 360.0, 360.0);
    if (qFuzzyCompare(_patternRotationDeg, normalized)) {
        return;
    }
    _patternRotationDeg = normalized;
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setLineSpacingM(double meters)
{
    const double clamped = std::max(1.0, meters);
    if (qFuzzyCompare(_lineSpacingM, clamped)) {
        return;
    }
    _lineSpacingM = clamped;
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setManualSpacing(bool manual)
{
    if (_manualSpacing == manual) {
        return;
    }
    _manualSpacing = manual;
    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setFlightDirection(int dir)
{
    if (_flightDirection == dir) {
        return;
    }
    _flightDirection = dir;
    switch (dir) {
        case DirectionNorthToSouth: _patternRotationDeg = 0.0; break;
        case DirectionSouthToNorth: _patternRotationDeg = 180.0; break;
        case DirectionEastToWest:   _patternRotationDeg = 90.0; break;
        case DirectionWestToEast:   _patternRotationDeg = 270.0; break;
        case DirectionAuto:
        default:
            break;
    }
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setStartPoint(int start)
{
    if (_startPoint == start) {
        return;
    }
    _startPoint = start;
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setTurnaroundDistanceM(double meters)
{
    const double clamped = std::clamp(meters, 0.0, 200.0);
    if (qFuzzyCompare(_turnaroundDistanceM, clamped)) {
        return;
    }
    _turnaroundDistanceM = clamped;
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setEntryExitExtensionM(double meters)
{
    const double clamped = std::clamp(meters, 0.0, 200.0);
    if (qFuzzyCompare(_entryExitExtensionM, clamped)) {
        return;
    }
    _entryExitExtensionM = clamped;
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setDoubleGrid(bool enabled)
{
    if (_doubleGrid == enabled) {
        return;
    }
    _doubleGrid = enabled;
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setFlightAltitudeM(double meters)
{
    const double clamped = std::clamp(meters, 1.0, 1000.0);
    if (qFuzzyCompare(_flightAltitudeM, clamped)) {
        return;
    }
    _flightAltitudeM = clamped;
    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setFlightSpeedMs(double speedMs)
{
    const double clamped = std::clamp(speedMs, 0.5, 50.0);
    if (qFuzzyCompare(_flightSpeedMs, clamped)) {
        return;
    }
    _flightSpeedMs = clamped;
    if (_planMasterController && _planMasterController->missionController()
        && _planMasterController->missionController()->visualItems()
        && _planMasterController->missionController()->visualItems()->count() > 0) {
        if (auto* settingsItem = qobject_cast<MissionSettingsItem*>(
                _planMasterController->missionController()->visualItems()->get(0))) {
            settingsItem->speedSection()->setSpecifyFlightSpeed(true);
            settingsItem->speedSection()->flightSpeed()->setRawValue(_flightSpeedMs);
        }
    }
    _recalculatePhotogrammetry();
    _recalculateStatistics();
    _runValidation();
    emit parametersChanged();
}

void SurveyFlightParameters::setTerrainFollowing(bool enabled)
{
    if (enabled && !terrainAvailable()) {
        _runValidation();
        emit parametersChanged();
        return;
    }
    if (_terrainFollowing == enabled) {
        return;
    }
    _terrainFollowing = enabled;
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setRtlAltitudeM(double meters)
{
    const double clamped = std::clamp(meters, 5.0, 500.0);
    if (qFuzzyCompare(_rtlAltitudeM, clamped)) {
        return;
    }
    _rtlAltitudeM = clamped;
    _runValidation();
    emit parametersChanged();
}

void SurveyFlightParameters::setFrontOverlapPct(double pct)
{
    const double clamped = std::clamp(pct, kMinOverlapPct, kMaxOverlapPct);
    if (qFuzzyCompare(_frontOverlapPct, clamped)) {
        return;
    }
    _frontOverlapPct = clamped;
    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setSideOverlapPct(double pct)
{
    const double clamped = std::clamp(pct, kMinOverlapPct, kMaxOverlapPct);
    if (qFuzzyCompare(_sideOverlapPct, clamped)) {
        return;
    }
    _sideOverlapPct = clamped;
    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setTriggerDistanceM(double meters)
{
    const double clamped = std::max(0.5, meters);
    if (qFuzzyCompare(_triggerDistanceM, clamped)) {
        return;
    }
    _triggerDistanceM = clamped;
    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setManualTriggerDist(bool manual)
{
    if (_manualTriggerDist == manual) {
        return;
    }
    _manualTriggerDist = manual;
    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setTriggerMode(int mode)
{
    if (_triggerMode == mode) {
        return;
    }
    _triggerMode = mode;
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setCameraProfile(const QString& profile)
{
    if (_cameraProfile == profile) {
        return;
    }
    _cameraProfile = profile;
    for (const auto& preset : kCameraPresets) {
        if (profile == QString::fromLatin1(preset.name) && profile != QStringLiteral("Custom")) {
            _sensorWidthMm = preset.sensorWidthMm;
            _sensorHeightMm = preset.sensorHeightMm;
            _imageWidthPx = preset.imageWidthPx;
            _imageHeightPx = preset.imageHeightPx;
            _focalLengthMm = preset.focalLengthMm;
            break;
        }
    }
    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setSensorWidthMm(double mm)
{
    if (qFuzzyCompare(_sensorWidthMm, mm)) {
        return;
    }
    _sensorWidthMm = std::max(0.1, mm);
    _cameraProfile = QStringLiteral("Custom");
    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setSensorHeightMm(double mm)
{
    if (qFuzzyCompare(_sensorHeightMm, mm)) {
        return;
    }
    _sensorHeightMm = std::max(0.1, mm);
    _cameraProfile = QStringLiteral("Custom");
    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setImageWidthPx(int px)
{
    if (_imageWidthPx == px) {
        return;
    }
    _imageWidthPx = std::max(100, px);
    _cameraProfile = QStringLiteral("Custom");
    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setImageHeightPx(int px)
{
    if (_imageHeightPx == px) {
        return;
    }
    _imageHeightPx = std::max(100, px);
    _cameraProfile = QStringLiteral("Custom");
    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setFocalLengthMm(double mm)
{
    if (qFuzzyCompare(_focalLengthMm, mm)) {
        return;
    }
    _focalLengthMm = std::max(0.5, mm);
    _cameraProfile = QStringLiteral("Custom");
    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setCameraOrientation(int orientation)
{
    if (_cameraOrientation == orientation) {
        return;
    }
    _cameraOrientation = orientation;
    if (orientation == OrientationNadir) {
        _customPitchDeg = 90.0;
    } else if (orientation == OrientationOblique && qFuzzyCompare(_customPitchDeg, 90.0)) {
        _customPitchDeg = 60.0;
    }
    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setCustomPitchDeg(double deg)
{
    const double clamped = std::clamp(deg, 15.0, 90.0);
    if (qFuzzyCompare(_customPitchDeg, clamped)) {
        return;
    }
    _customPitchDeg = clamped;
    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setCameraInLandscape(bool landscape)
{
    if (_cameraInLandscape == landscape) {
        return;
    }
    _cameraInLandscape = landscape;
    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::setTargetGsdCmPerPx(double targetGsdCmPerPx)
{
    if (targetGsdCmPerPx <= 0.0) {
        return;
    }
    const double effSensorW = _cameraInLandscape ? _sensorWidthMm : _sensorHeightMm;
    const int effImageW = _cameraInLandscape ? _imageWidthPx : _imageHeightPx;
    const double solvedAlt = computeAltitudeForGsd(targetGsdCmPerPx, effSensorW, effImageW, _focalLengthMm, _effectivePitchDeg());
    if (solvedAlt <= 0.0) {
        return;
    }
    setFlightAltitudeM(std::clamp(solvedAlt, kMinAltitudeM, kMaxAltitudeM));
}

void SurveyFlightParameters::setShowFlightLines(bool show)
{
    if (_showFlightLines != show) {
        _showFlightLines = show;
        emit previewOptionsChanged();
    }
}

void SurveyFlightParameters::setShowCoverageArea(bool show)
{
    if (_showCoverageArea != show) {
        _showCoverageArea = show;
        emit previewOptionsChanged();
    }
}

void SurveyFlightParameters::setShowTriggerPoints(bool show)
{
    if (_showTriggerPoints != show) {
        _showTriggerPoints = show;
        emit previewOptionsChanged();
    }
}

void SurveyFlightParameters::setShowWaypoints(bool show)
{
    if (_showWaypoints != show) {
        _showWaypoints = show;
        emit previewOptionsChanged();
    }
}

void SurveyFlightParameters::setShowSurveyBoundary(bool show)
{
    if (_showSurveyBoundary != show) {
        _showSurveyBoundary = show;
        emit previewOptionsChanged();
    }
}

void SurveyFlightParameters::setShowTurnaroundPaths(bool show)
{
    if (_showTurnaroundPaths != show) {
        _showTurnaroundPaths = show;
        emit previewOptionsChanged();
    }
}

void SurveyFlightParameters::resetToDefaults()
{
    _patternRotationDeg = 0.0;
    _manualSpacing = false;
    _flightDirection = DirectionAuto;
    _startPoint = StartAuto;
    _turnaroundDistanceM = 10.0;
    _entryExitExtensionM = 0.0;
    _doubleGrid = false;
    _flightAltitudeM = 30.0;
    _flightSpeedMs = 5.0;
    _terrainFollowing = false;
    _rtlAltitudeM = 50.0;
    _frontOverlapPct = 80.0;
    _sideOverlapPct = 70.0;
    _manualTriggerDist = false;
    _triggerMode = TriggerDistance;
    _cameraProfile = QStringLiteral("DJI Phantom 4 RTK (1\" CMOS)");
    _sensorWidthMm = 13.2;
    _sensorHeightMm = 8.8;
    _imageWidthPx = 5472;
    _imageHeightPx = 3648;
    _focalLengthMm = 8.8;
    _cameraOrientation = OrientationNadir;
    _customPitchDeg = 90.0;
    _cameraInLandscape = true;

    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::snapshotParameters()
{
    _snapshot.valid = true;
    _snapshot.patternRotationDeg = _patternRotationDeg;
    _snapshot.lineSpacingM = _lineSpacingM;
    _snapshot.manualSpacing = _manualSpacing;
    _snapshot.flightDirection = _flightDirection;
    _snapshot.startPoint = _startPoint;
    _snapshot.turnaroundDistanceM = _turnaroundDistanceM;
    _snapshot.entryExitExtensionM = _entryExitExtensionM;
    _snapshot.doubleGrid = _doubleGrid;
    _snapshot.flightAltitudeM = _flightAltitudeM;
    _snapshot.flightSpeedMs = _flightSpeedMs;
    _snapshot.terrainFollowing = _terrainFollowing;
    _snapshot.rtlAltitudeM = _rtlAltitudeM;
    _snapshot.frontOverlapPct = _frontOverlapPct;
    _snapshot.sideOverlapPct = _sideOverlapPct;
    _snapshot.triggerDistanceM = _triggerDistanceM;
    _snapshot.manualTriggerDist = _manualTriggerDist;
    _snapshot.triggerMode = _triggerMode;
    _snapshot.cameraProfile = _cameraProfile;
    _snapshot.sensorWidthMm = _sensorWidthMm;
    _snapshot.sensorHeightMm = _sensorHeightMm;
    _snapshot.imageWidthPx = _imageWidthPx;
    _snapshot.imageHeightPx = _imageHeightPx;
    _snapshot.focalLengthMm = _focalLengthMm;
    _snapshot.cameraOrientation = _cameraOrientation;
    _snapshot.customPitchDeg = _customPitchDeg;
    _snapshot.cameraInLandscape = _cameraInLandscape;
}

void SurveyFlightParameters::restoreSnapshot()
{
    if (!_snapshot.valid) {
        return;
    }
    _patternRotationDeg = _snapshot.patternRotationDeg;
    _lineSpacingM = _snapshot.lineSpacingM;
    _manualSpacing = _snapshot.manualSpacing;
    _flightDirection = _snapshot.flightDirection;
    _startPoint = _snapshot.startPoint;
    _turnaroundDistanceM = _snapshot.turnaroundDistanceM;
    _entryExitExtensionM = _snapshot.entryExitExtensionM;
    _doubleGrid = _snapshot.doubleGrid;
    _flightAltitudeM = _snapshot.flightAltitudeM;
    _flightSpeedMs = _snapshot.flightSpeedMs;
    _terrainFollowing = _snapshot.terrainFollowing;
    _rtlAltitudeM = _snapshot.rtlAltitudeM;
    _frontOverlapPct = _snapshot.frontOverlapPct;
    _sideOverlapPct = _snapshot.sideOverlapPct;
    _triggerDistanceM = _snapshot.triggerDistanceM;
    _manualTriggerDist = _snapshot.manualTriggerDist;
    _triggerMode = _snapshot.triggerMode;
    _cameraProfile = _snapshot.cameraProfile;
    _sensorWidthMm = _snapshot.sensorWidthMm;
    _sensorHeightMm = _snapshot.sensorHeightMm;
    _imageWidthPx = _snapshot.imageWidthPx;
    _imageHeightPx = _snapshot.imageHeightPx;
    _focalLengthMm = _snapshot.focalLengthMm;
    _cameraOrientation = _snapshot.cameraOrientation;
    _customPitchDeg = _snapshot.customPitchDeg;
    _cameraInLandscape = _snapshot.cameraInLandscape;

    _recalculatePhotogrammetry();
    applyToSurvey();
    emit parametersChanged();
}

void SurveyFlightParameters::applyToSurvey()
{
    if (!_surveyItem) {
        _recalculateStatistics();
        _runValidation();
        return;
    }

    if (Fact* angleFact = _surveyItem->gridAngle()) {
        angleFact->setRawValue(_patternRotationDeg);
    }
    if (Fact* turnFact = _surveyItem->turnAroundDistance()) {
        turnFact->setRawValue(_turnaroundDistanceM + _entryExitExtensionM);
    }
    if (Fact* reflyFact = _surveyItem->refly90Degrees()) {
        reflyFact->setRawValue(_doubleGrid);
    }

    if (_startPoint != StartAuto) {
        int entryLoc = SurveyComplexItem::EntryLocationTopLeft;
        switch (_startPoint) {
            case StartNorthWest: entryLoc = SurveyComplexItem::EntryLocationTopLeft; break;
            case StartNorthEast: entryLoc = SurveyComplexItem::EntryLocationTopRight; break;
            case StartSouthWest: entryLoc = SurveyComplexItem::EntryLocationBottomLeft; break;
            case StartSouthEast: entryLoc = SurveyComplexItem::EntryLocationBottomRight; break;
            default: break;
        }
        _surveyItem->setProperty("gridEntryLocation", entryLoc);
    }

    if (CameraCalc* calc = _surveyItem->cameraCalc()) {
        calc->sensorWidth()->setRawValue(_sensorWidthMm);
        calc->sensorHeight()->setRawValue(_sensorHeightMm);
        calc->imageWidth()->setRawValue(_imageWidthPx);
        calc->imageHeight()->setRawValue(_imageHeightPx);
        calc->focalLength()->setRawValue(_focalLengthMm);
        calc->landscape()->setRawValue(_cameraInLandscape);
        calc->distanceToSurface()->setRawValue(_flightAltitudeM);
        calc->frontalOverlap()->setRawValue(_frontOverlapPct);
        calc->sideOverlap()->setRawValue(_sideOverlapPct);
        calc->setDistanceMode(_terrainFollowing
            ? QGroundControlQmlGlobal::AltitudeFrameCalcAboveTerrain
            : QGroundControlQmlGlobal::AltitudeFrameRelative);

        if (_triggerMode == TriggerManual) {
            calc->adjustedFootprintFrontal()->setRawValue(0.0);
        } else if (_triggerMode == TriggerTime) {
            const double minInterval = std::max(0.5, calc->minTriggerInterval()->rawValue().toDouble());
            calc->minTriggerInterval()->setRawValue(minInterval);
            calc->adjustedFootprintFrontal()->setRawValue(std::max(1.0, _flightSpeedMs * minInterval));
        } else {
            calc->adjustedFootprintFrontal()->setRawValue(_manualTriggerDist ? _triggerDistanceM : _recommendedTriggerM);
        }

        calc->adjustedFootprintSide()->setRawValue(_manualSpacing ? _lineSpacingM : _recommendedSpacingM);
    }

    _recalculateStatistics();
    _runValidation();
}

QVariantList SurveyFlightParameters::cameraTriggerCoordinates() const
{
    QVariantList result;
    if (!_surveyItem || _triggerMode == TriggerManual) {
        return result;
    }
    const QVariantList pts = _surveyItem->visualTransectPoints();
    const double trigDist = (_triggerMode == TriggerDistance)
        ? (_manualTriggerDist ? _triggerDistanceM : _recommendedTriggerM)
        : std::max(1.0, _flightSpeedMs);
    if (pts.size() < 2 || trigDist <= 0.5) {
        return result;
    }

    // Sample camera trigger positions along each transect segment
    for (int i = 0; i + 1 < pts.size(); i += 2) {
        const QGeoCoordinate start = pts.at(i).value<QGeoCoordinate>();
        const QGeoCoordinate end = pts.at(i + 1).value<QGeoCoordinate>();
        if (!start.isValid() || !end.isValid()) {
            continue;
        }
        const double segDist = start.distanceTo(end);
        const double azimuth = start.azimuthTo(end);
        for (double d = 0.0; d <= segDist; d += trigDist) {
            result.append(QVariant::fromValue(start.atDistanceAndAzimuth(d, azimuth)));
            if (result.size() >= 1000) {
                return result;
            }
        }
    }
    return result;
}

QVariantList SurveyFlightParameters::loadKmlWaypoints(const QString& filePath) const
{
    QVariantList result;
    QString errorString;
    const ShapeFileHelper::ShapeType shapeType = ShapeFileHelper::determineShapeType(filePath, errorString);
    if (shapeType == ShapeFileHelper::ShapeType::Polygon) {
        QList<QList<QGeoCoordinate>> polygons;
        if (ShapeFileHelper::loadPolygonsFromFile(filePath, polygons, errorString) && !polygons.isEmpty()) {
            for (const QGeoCoordinate& coord : polygons.first()) {
                result.append(QVariant::fromValue(coord));
            }
        }
    } else if (shapeType == ShapeFileHelper::ShapeType::Polyline) {
        QList<QList<QGeoCoordinate>> polylines;
        if (ShapeFileHelper::loadPolylinesFromFile(filePath, polylines, errorString) && !polylines.isEmpty()) {
            for (const QGeoCoordinate& coord : polylines.first()) {
                result.append(QVariant::fromValue(coord));
            }
        }
    } else if (shapeType == ShapeFileHelper::ShapeType::Point) {
        QList<QGeoCoordinate> points;
        if (ShapeFileHelper::loadPointsFromFile(filePath, points, errorString)) {
            for (const QGeoCoordinate& coord : points) {
                result.append(QVariant::fromValue(coord));
            }
        }
    } else {
        qCWarning(SurveyFlightParamsLog) << "Failed to load KML/SHP:" << errorString;
    }
    return result;
}

void SurveyFlightParameters::_syncFromSurvey()
{
    if (!_surveyItem) {
        return;
    }
    if (Fact* angleFact = _surveyItem->gridAngle()) {
        _patternRotationDeg = std::fmod(std::fmod(angleFact->rawValue().toDouble(), 360.0) + 360.0, 360.0);
    }
    if (Fact* turnFact = _surveyItem->turnAroundDistance()) {
        _turnaroundDistanceM = std::max(0.0, turnFact->rawValue().toDouble());
    }
    if (Fact* reflyFact = _surveyItem->refly90Degrees()) {
        _doubleGrid = reflyFact->rawValue().toBool();
    }
    if (CameraCalc* calc = _surveyItem->cameraCalc()) {
        _flightAltitudeM = std::max(1.0, calc->distanceToSurface()->rawValue().toDouble());
        _frontOverlapPct = std::clamp(calc->frontalOverlap()->rawValue().toDouble(), kMinOverlapPct, kMaxOverlapPct);
        _sideOverlapPct = std::clamp(calc->sideOverlap()->rawValue().toDouble(), kMinOverlapPct, kMaxOverlapPct);
        _cameraInLandscape = calc->landscape()->rawValue().toBool();
        _terrainFollowing = (calc->distanceMode() == QGroundControlQmlGlobal::AltitudeFrameCalcAboveTerrain);
    }
    _recalculatePhotogrammetry();
    emit parametersChanged();
}

double SurveyFlightParameters::_effectivePitchDeg() const
{
    if (_cameraOrientation == OrientationNadir) {
        return 90.0;
    }
    return std::clamp(_customPitchDeg, 15.0, 90.0);
}

void SurveyFlightParameters::_recalculatePhotogrammetry()
{
    const double pitchFactor = 1.0 / std::sin(_effectivePitchDeg() * kDegToRad);
    const double effSensorW = _cameraInLandscape ? _sensorWidthMm : _sensorHeightMm;
    const double effSensorH = _cameraInLandscape ? _sensorHeightMm : _sensorWidthMm;
    const int effImageW = _cameraInLandscape ? _imageWidthPx : _imageHeightPx;

    _footprintWidthM = computeFootprintWidth(_flightAltitudeM, effSensorW, _focalLengthMm);
    _footprintHeightM = computeFootprintHeight(_flightAltitudeM, effSensorH, _focalLengthMm) * pitchFactor;
    _singlePhotoAreaSqM = _footprintWidthM * _footprintHeightM;
    _gsdCmPerPx = computeGsdCmPerPx(_flightAltitudeM, effSensorW, effImageW, _focalLengthMm, _effectivePitchDeg());
    _recommendedSpacingM = std::max(1.0, computeLineSpacing(_footprintWidthM, _sideOverlapPct));
    _recommendedTriggerM = std::max(1.0, computeTriggerDistance(_footprintHeightM, _frontOverlapPct));

    if (!_manualSpacing) {
        _lineSpacingM = _recommendedSpacingM;
    }
    if (!_manualTriggerDist) {
        _triggerDistanceM = _recommendedTriggerM;
    }

    const double activeTriggerDist = _manualTriggerDist ? _triggerDistanceM : _recommendedTriggerM;
    const double activeSpacing = _manualSpacing ? _lineSpacingM : _recommendedSpacingM;
    _imageIntervalSec = computeImageIntervalSec(activeTriggerDist, _flightSpeedMs);
    _maxSafeSpeedMs = activeTriggerDist; // max m/s for 1.0 s shutter interval
    _coverageRateHaPerMin = (_flightSpeedMs * activeSpacing * 60.0) / 10000.0;

    emit statsChanged();
}

void SurveyFlightParameters::_recalculateStatistics()
{
    if (!_surveyItem) {
        _totalDistanceM = 0.0;
        _estimatedDurationS = 0.0;
        _flightLineCount = 0;
        _waypointCount = 0;
        _cameraTriggerCount = 0;
        _surveyAreaSqM = 0.0;
        _pass1DistanceM = 0.0;
        _pass2DistanceM = 0.0;
        _estimatedBatteryPct = -1.0;
        emit statsChanged();
        return;
    }

    _totalDistanceM = std::max(0.0, _surveyItem->complexDistance());
    _flightLineCount = _surveyItem->_transectCount();
    _waypointCount = std::max(0, _surveyItem->lastSequenceNumber() - _surveyItem->sequenceNumber() + 1);
    _cameraTriggerCount = _surveyItem->cameraShots();
    _surveyAreaSqM = std::max(0.0, _surveyItem->coveredArea());
    _estimatedDurationS = (_flightSpeedMs > 0.1) ? (_totalDistanceM / _flightSpeedMs) : 0.0;

    if (_doubleGrid) {
        _pass1DistanceM = _totalDistanceM * 0.5;
        _pass2DistanceM = _totalDistanceM * 0.5;
    } else {
        _pass1DistanceM = _totalDistanceM;
        _pass2DistanceM = 0.0;
    }

    if (_vehicle && _estimatedDurationS > 0.0) {
        // Conservative estimate (~25 min nominal endurance => ~4% per minute)
        _estimatedBatteryPct = std::min(100.0, (_estimatedDurationS / 60.0) * 4.0);
    } else {
        _estimatedBatteryPct = -1.0;
    }

    emit statsChanged();
}

void SurveyFlightParameters::_runValidation()
{
    _validationErrors.clear();
    _validationWarnings.clear();

    if (!_surveyItem || !_surveyItem->surveyAreaPolygon() || _surveyItem->surveyAreaPolygon()->count() < 3) {
        _validationErrors.append(tr("Survey polygon requires at least 3 vertices."));
    }
    if (_sensorWidthMm <= 0.0 || _sensorHeightMm <= 0.0 || _focalLengthMm <= 0.0 || _imageWidthPx <= 0 || _imageHeightPx <= 0) {
        _validationErrors.append(tr("Camera sensor dimensions, resolution, and focal length must be positive."));
    }
    if (_flightAltitudeM < kMinAltitudeM || _flightAltitudeM > kMaxAltitudeM) {
        _validationErrors.append(tr("Flight altitude must be between %1 m and %2 m.").arg(kMinAltitudeM).arg(kMaxAltitudeM));
    }
    if (_flightSpeedMs < kMinSpeedMs || _flightSpeedMs > kMaxSpeedMs) {
        _validationErrors.append(tr("Flight speed must be between %1 m/s and %2 m/s.").arg(kMinSpeedMs).arg(kMaxSpeedMs));
    }
    if (_frontOverlapPct < kMinOverlapPct || _frontOverlapPct > kMaxOverlapPct
        || _sideOverlapPct < kMinOverlapPct || _sideOverlapPct > kMaxOverlapPct) {
        _validationErrors.append(tr("Front and side overlap must be between 50% and 95%."));
    }
    if (_lineSpacingM < 1.0) {
        _validationErrors.append(tr("Flight line spacing must be at least 1.0 m."));
    }
    if (_terrainFollowing && !terrainAvailable()) {
        _validationErrors.append(tr("Terrain following requires a valid survey polygon and terrain elevation data."));
    }
    if (_triggerMode == TriggerManual) {
        _validationWarnings.append(tr("Camera triggering is set to Manual; automatic photo triggers are disabled."));
    }
    if (_gsdCmPerPx > 10.0) {
        _validationWarnings.append(tr("GSD is %1 cm/px (> 10 cm/px). Lower altitude for higher detail.").arg(_gsdCmPerPx, 0, 'f', 2));
    }
    if (_triggerMode != TriggerManual && _imageIntervalSec > 0.0 && _imageIntervalSec < 1.0) {
        _validationWarnings.append(tr("Image interval is %1 s (< 1.0 s). Reduce speed below %2 m/s or increase altitude.")
            .arg(_imageIntervalSec, 0, 'f', 2)
            .arg(_maxSafeSpeedMs, 0, 'f', 1));
    }

    emit validationChanged();
}
