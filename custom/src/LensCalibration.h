#pragma once

#include <QtCore/QJsonObject>
#include <QtCore/QObject>
#include <QtCore/QPointF>
#include <QtCore/QString>

/// Turns a position in the daylight camera's picture into a direction. Uses the lens calibration imported from
/// tools/calibrate_lens.py while it fits the picture being shown, and an ideal (pinhole) lens otherwise.
class LensCalibration : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool loaded READ loaded NOTIFY changed)
    Q_PROPERTY(double hfovDeg READ hfovDeg NOTIFY changed)
    Q_PROPERTY(QString summary READ summary NOTIFY changed)

public:
    explicit LensCalibration(QObject* parent = nullptr);

    static LensCalibration* instance();

    bool loaded() const { return _model.fx > 0.0; }

    /// Horizontal field of view the lens had when it was calibrated
    double hfovDeg() const { return _hfovDeg; }

    QString summary() const;

    /// Replaces the calibration and remembers it. Returns the reason if the file cannot be used, otherwise nothing.
    Q_INVOKABLE QString importFile(const QString& filePath);
    Q_INVOKABLE void remove();

    /// Whether the calibration applies to the picture now shown. A lens bends the picture differently at every zoom.
    Q_INVOKABLE bool fits(double hfovDeg, bool hfovReported) const;

    /// Direction of a picture position (0..1 from the top left) relative to the picture centre, as tangents:
    /// x to the right and y down, per unit ahead.
    /// @param aspect Picture height divided by its width
    Q_INVOKABLE QPointF offsetAt(double normX, double normY, double aspect, double hfovDeg, bool hfovReported) const;

signals:
    void changed();

private:
    /// OpenCV's lens model, with lengths as a fraction of the picture width
    struct Model
    {
        double fx = 0.0;
        double fy = 0.0;
        double cx = 0.0;
        double cy = 0.0;
        double k1 = 0.0;
        double k2 = 0.0;
        double p1 = 0.0;
        double p2 = 0.0;
        double k3 = 0.0;
        double aspect = 0.0;

        /// Direction of a point given in picture widths. Returns false where the model does not hold.
        bool directionAt(double x, double y, QPointF& direction) const;
    };

    QString _load(const QJsonObject& json);

    Model _model;
    QPointF _centre;
    double _hfovDeg = 0.0;
    double _errorPx = 0.0;
    QString _calibratedAt;
};
