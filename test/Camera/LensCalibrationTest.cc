#include "LensCalibrationTest.h"

#include <QtCore/QJsonArray>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QTemporaryDir>
#include <QtCore/QtMath>

#include "LensCalibration.h"

UT_REGISTER_TEST(LensCalibrationTest, TestLabel::Unit)

namespace {
constexpr double kAspect = LensCalibrationTest::kHeight / LensCalibrationTest::kWidth;
constexpr double kFx = 1400.0;
constexpr double kFy = 1398.0;
constexpr double kCx = 978.0;
constexpr double kCy = 529.0;
constexpr double kK1 = -0.28;
constexpr double kK2 = 0.09;
constexpr double kP1 = 0.0006;
constexpr double kP2 = -0.0004;
}  // namespace

void LensCalibrationTest::cleanup()
{
    LensCalibration::instance()->remove();
    UnitTest::cleanup();
}

QString LensCalibrationTest::importTestLens(double k1)
{
    const QJsonObject json{
        {"imageWidth", kWidth},
        {"imageHeight", kHeight},
        {"fx", kFx},
        {"fy", kFy},
        {"cx", kCx},
        {"cy", kCy},
        {"distortion", QJsonArray{k1, kK2, kP1, kP2, 0.0}},
        {"errorPx", 0.4},
        {"calibratedAt", "2026-12-29"},
    };
    const QTemporaryDir dir;
    QFile file(dir.filePath("lens.json"));
    if (!file.open(QIODevice::WriteOnly)) {
        return file.errorString();
    }
    (void) file.write(QJsonDocument(json).toJson());
    file.close();
    return LensCalibration::instance()->importFile(file.fileName());
}

QPointF LensCalibrationTest::pictureOf(double right, double down)
{
    const double r2 = right * right + down * down;
    const double radial = 1.0 + kK1 * r2 + kK2 * r2 * r2;
    const double x = right * radial + 2.0 * kP1 * right * down + kP2 * (r2 + 2.0 * right * right);
    const double y = down * radial + kP1 * (r2 + 2.0 * down * down) + 2.0 * kP2 * right * down;
    return {(kFx * x + kCx) / kWidth, (kFy * y + kCy) / kHeight};
}

QPointF LensCalibrationTest::centreDirection()
{
    // Close to the lens axis the distortion hardly changes the first estimate
    QPointF direction((0.5 * kWidth - kCx) / kFx, (0.5 * kHeight - kCy) / kFy);
    for (int i = 0; i < 20; ++i) {
        const QPointF shown = pictureOf(direction.x(), direction.y());
        direction += QPointF((0.5 - shown.x()) * kWidth / kFx, (0.5 - shown.y()) * kHeight / kFy);
    }
    return direction;
}

void LensCalibrationTest::_withoutCalibrationUsesPinhole()
{
    const LensCalibration* const lens = LensCalibration::instance();
    QVERIFY(!lens->loaded());
    const QPointF corner = lens->offsetAt(1.0, 0.0, kAspect, 90.0, true);
    QCOMPARE_LT(qAbs(corner.x() - 1.0), 1e-9);
    QCOMPARE_LT(qAbs(corner.y() + kAspect), 1e-9);
    QCOMPARE_LT(lens->offsetAt(0.5, 0.5, kAspect, 90.0, true).manhattanLength(), 1e-9);
}

void LensCalibrationTest::_undoesDistortion()
{
    QCOMPARE(importTestLens(), QString());
    const LensCalibration* const lens = LensCalibration::instance();
    const double hfov = lens->hfovDeg();
    const QPointF centre = centreDirection();
    double worstPinholeDeg = 0.0;
    int checked = 0;
    for (double right = -0.8; right <= 0.8; right += 0.1) {
        for (double down = -0.45; down <= 0.45; down += 0.09) {
            const QPointF shown = pictureOf(right, down);
            if (shown.x() < 0.0 || shown.x() > 1.0 || shown.y() < 0.0 || shown.y() > 1.0) {
                continue;
            }
            const QPointF expected = QPointF(right, down) - centre;
            const QPointF offset = lens->offsetAt(shown.x(), shown.y(), kAspect, hfov, true);
            QCOMPARE_LT((offset - expected).manhattanLength(), 1e-6);
            const double pinhole = (2.0 * shown.x() - 1.0) * std::tan(qDegreesToRadians(hfov / 2.0));
            worstPinholeDeg = std::max(worstPinholeDeg, qRadiansToDegrees(qAbs(pinhole - expected.x())));
            ++checked;
        }
    }
    QCOMPARE_GT(checked, 100);
    // Proves that the test lens needs the correction
    QCOMPARE_GT(worstPinholeDeg, 1.0);
}

void LensCalibrationTest::_onlyUsedAtCalibratedZoom()
{
    QCOMPARE(importTestLens(), QString());
    const LensCalibration* const lens = LensCalibration::instance();
    const double hfov = lens->hfovDeg();
    QVERIFY(lens->fits(hfov, true));
    QVERIFY(lens->fits(20.0, false));
    QVERIFY(!lens->fits(hfov / 2.0, true));
    const QPointF zoomed = lens->offsetAt(1.0, 0.5, kAspect, hfov / 2.0, true);
    QCOMPARE_LT(qAbs(zoomed.x() - std::tan(qDegreesToRadians(hfov / 4.0))), 1e-9);
    // A cropped picture is no longer the one that was calibrated
    const QPointF cropped = lens->offsetAt(1.0, 0.5, 0.75, hfov, true);
    QCOMPARE_LT(qAbs(cropped.x() - std::tan(qDegreesToRadians(hfov / 2.0))), 1e-9);
}

void LensCalibrationTest::_rejectsUnusableFiles()
{
    LensCalibration* const lens = LensCalibration::instance();
    QVERIFY(!lens->importFile("/nonexistent.json").isEmpty());
    QCOMPARE(importTestLens(), QString());
    // A failed import keeps the calibration in use
    QVERIFY(!importTestLens(-2.5).isEmpty());
    QVERIFY(lens->loaded());

    // Remembered after a restart
    const LensCalibration restarted;
    QCOMPARE(restarted.hfovDeg(), lens->hfovDeg());
    lens->remove();
    const LensCalibration afterRemoval;
    QVERIFY(!afterRemoval.loaded());
}
