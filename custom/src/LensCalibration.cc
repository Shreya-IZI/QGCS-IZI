#include "LensCalibration.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QFile>
#include <QtCore/QJsonArray>
#include <QtCore/QJsonDocument>
#include <QtCore/QSettings>
#include <QtCore/QUrl>
#include <QtCore/QtMath>

#include <cmath>

#include "CompanyPayloadInterface.h"
#include "QGCLoggingCategory.h"

QGC_LOGGING_CATEGORY(LensCalibrationLog, "custom.lenscalibration")

Q_APPLICATION_STATIC(LensCalibration, _lensCalibrationInstance);

namespace {
constexpr auto kSettingsKey = "LensCalibration/data";
constexpr qint64 kMaxFileSize = 1024 * 1024;
constexpr double kMaxAspectDifference = 0.02;
constexpr double kMaxHfovDifference = 0.05;  ///< Reported values are rounded and differ slightly between cameras
}  // namespace

LensCalibration* LensCalibration::instance()
{
    return _lensCalibrationInstance();
}

LensCalibration::LensCalibration(QObject* parent) : QObject(parent)
{
    const QByteArray stored = QSettings().value(kSettingsKey).toByteArray();
    if (!stored.isEmpty()) {
        const QString error = _load(QJsonDocument::fromJson(stored).object());
        if (!error.isEmpty()) {
            qCWarning(LensCalibrationLog) << "Stored lens calibration ignored:" << error;
        }
    }
}

QString LensCalibration::summary() const
{
    if (!loaded()) {
        return QString();
    }
    return tr("Calibrated %1, %2° wide, typical error %3 px")
        .arg(_calibratedAt)
        .arg(_hfovDeg, 0, 'f', 1)
        .arg(_errorPx, 0, 'f', 2);
}

QString LensCalibration::importFile(const QString& filePath)
{
    const QUrl url(filePath);
    QFile file(url.isLocalFile() ? url.toLocalFile() : filePath);
    if (!file.open(QIODevice::ReadOnly) || file.size() > kMaxFileSize) {
        return tr("The file could not be read.");
    }
    const QJsonDocument document = QJsonDocument::fromJson(file.readAll());
    const QString error = _load(document.object());
    if (error.isEmpty()) {
        QSettings().setValue(kSettingsKey, document.toJson(QJsonDocument::Compact));
        emit changed();
    }
    return error;
}

void LensCalibration::remove()
{
    _model = Model();
    QSettings().remove(kSettingsKey);
    emit changed();
}

QString LensCalibration::_load(const QJsonObject& json)
{
    const double width = json.value(QStringLiteral("imageWidth")).toDouble();
    const double height = json.value(QStringLiteral("imageHeight")).toDouble();
    const QJsonArray distortion = json.value(QStringLiteral("distortion")).toArray();
    if (width <= 0.0 || height <= 0.0 || distortion.size() != 5) {
        return tr("This is not a lens calibration file.");
    }

    Model model;
    model.fx = json.value(QStringLiteral("fx")).toDouble() / width;
    model.fy = json.value(QStringLiteral("fy")).toDouble() / width;
    model.cx = json.value(QStringLiteral("cx")).toDouble() / width;
    model.cy = json.value(QStringLiteral("cy")).toDouble() / width;
    model.k1 = distortion.at(0).toDouble();
    model.k2 = distortion.at(1).toDouble();
    model.p1 = distortion.at(2).toDouble();
    model.p2 = distortion.at(3).toDouble();
    model.k3 = distortion.at(4).toDouble();
    model.aspect = height / width;

    // A poor calibration can fold the picture over near its edges
    QPointF centre;
    QPointF left;
    QPointF right;
    bool usable = model.fx > 0.0 && model.fy > 0.0 && model.directionAt(0.5, 0.5 * model.aspect, centre) &&
                  model.directionAt(0.0, 0.5 * model.aspect, left) && model.directionAt(1.0, 0.5 * model.aspect, right);
    constexpr int kSteps = 20;
    for (int i = 0; usable && i <= kSteps * kSteps + 2 * kSteps; ++i) {
        const double x = static_cast<double>(i % (kSteps + 1)) / kSteps;
        const double y = model.aspect * (i / (kSteps + 1)) / kSteps;
        QPointF direction;
        usable = model.directionAt(x, y, direction);
    }
    if (!usable) {
        return tr(
            "This calibration does not describe the whole picture. Take new pictures, some with the board in "
            "the corners.");
    }

    _model = model;
    _centre = centre;
    _hfovDeg = qRadiansToDegrees(std::atan(right.x()) - std::atan(left.x()));
    _errorPx = json.value(QStringLiteral("errorPx")).toDouble();
    _calibratedAt = json.value(QStringLiteral("calibratedAt")).toString();
    return QString();
}

bool LensCalibration::fits(double hfovDeg, bool hfovReported) const
{
    if (!loaded()) {
        return false;
    }
    const CompanyPayloadInterface* const payload = CompanyPayloadInterface::instance();
    if (payload && payload->cameraConnected() &&
        (payload->activeSensor() != QStringLiteral("EO") || payload->cameraView() == QStringLiteral("DUAL"))) {
        return false;
    }
    return !hfovReported || std::abs(hfovDeg - _hfovDeg) <= kMaxHfovDifference * _hfovDeg;
}

QPointF LensCalibration::offsetAt(double normX, double normY, double aspect, double hfovDeg, bool hfovReported) const
{
    if (fits(hfovDeg, hfovReported) && std::abs(aspect - _model.aspect) <= kMaxAspectDifference * _model.aspect) {
        QPointF direction;
        if (_model.directionAt(normX, normY * _model.aspect, direction)) {
            // Relative to the picture centre, which is where the gimbal angles are taken to point
            return direction - _centre;
        }
    }
    const double tanHalfH = std::tan(qDegreesToRadians(0.5 * hfovDeg));
    return {(2.0 * normX - 1.0) * tanHalfH, (2.0 * normY - 1.0) * tanHalfH * aspect};
}

bool LensCalibration::Model::directionAt(double x, double y, QPointF& direction) const
{
    const double bentX = (x - cx) / fx;
    const double bentY = (y - cy) / fy;

    // The model gives the bent position for a direction, so the direction is found with Newton's method
    double u = bentX;
    double v = bentY;
    constexpr int kMaxIterations = 30;
    for (int i = 0; i < kMaxIterations; ++i) {
        const double r2 = u * u + v * v;
        const double radial = 1.0 + r2 * (k1 + r2 * (k2 + r2 * k3));
        const double slope = 2.0 * (k1 + r2 * (2.0 * k2 + 3.0 * r2 * k3));
        const double errorX = u * radial + 2.0 * p1 * u * v + p2 * (r2 + 2.0 * u * u) - bentX;
        const double errorY = v * radial + p1 * (r2 + 2.0 * v * v) + 2.0 * p2 * u * v - bentY;
        const double xu = radial + u * u * slope + 2.0 * p1 * v + 6.0 * p2 * u;
        const double xv = u * v * slope + 2.0 * p1 * u + 2.0 * p2 * v;
        const double yv = radial + v * v * slope + 6.0 * p1 * v + 2.0 * p2 * u;
        const double determinant = xu * yv - xv * xv;
        // Zero or less means the picture folds back on itself here
        if (!(determinant > 1e-6) || !(radial > 0.0)) {
            return false;
        }
        if (std::hypot(errorX, errorY) < 1e-10) {
            direction = QPointF(u, v);
            return true;
        }
        u -= (yv * errorX - xv * errorY) / determinant;
        v -= (xu * errorY - xv * errorX) / determinant;
    }
    return false;
}
