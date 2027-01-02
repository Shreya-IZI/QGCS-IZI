#include "MeasureOverlayTest.h"

#include <QtCore/QtMath>
#include <QtGui/QImage>
#include <QtQml/QQmlComponent>
#include <QtQml/QQmlEngine>
#include <QtQuick/QQuickItem>
#include <QtQuick/QQuickWindow>
#include <QtTest/QSignalSpy>
#include <QtTest/QTest>

#include <cmath>
#include <memory>

namespace {
constexpr double kWidth = 1000.0;
constexpr double kHeight = 600.0;
constexpr double kHeightM = 50.0;
constexpr double kFeetPerMeter = 3.28084;

// The camera faces north, half as wide as it is far away: tan(hfov / 2) = 0.5
constexpr const char* kScene = R"(
    import QtQuick
    import Company.UI
    MeasureOverlay {
        property real downDeg: 90
        property real heightM: 50
        property real eastM: 0
        property bool video: true
        width: 1000; height: 600
        directionAt: function(x, y) {
            if (!video || x < 0 || y < 0 || x > width || y > height) return null
            return { right: (x - width / 2) / width, down: (y - height / 2) / width }
        }
        locateToward: function(right, down) {
            var tilt = downDeg * Math.PI / 180
            var forward = Math.cos(tilt) - down * Math.sin(tilt)
            var below = Math.sin(tilt) + down * Math.cos(tilt)
            if (below < 0.05) return null
            var north = heightM * forward / below
            var east = heightM * right / below + eastM
            var degPerM = 180 / Math.PI / 6371007.2
            return { latitude: north * degPerM, longitude: east * degPerM, distanceM: Math.hypot(north, east) }
        }
        missingReason: function() { return video ? "too low" : "no video" }
        rangeSource: "Range from laser"
    }
)";

struct Scene
{
    QQmlEngine engine;
    std::unique_ptr<QQuickItem> overlay;

    Scene()
    {
        engine.addImportPath(QStringLiteral("qrc:/qml"));
        QQmlComponent component(&engine);
        component.setData(kScene, QUrl());
        overlay.reset(qobject_cast<QQuickItem*>(component.create()));
        if (!overlay) {
            qWarning() << component.errorString();
        }
    }

    bool addPoint(double x, double y)
    {
        QVariant added;
        return QMetaObject::invokeMethod(overlay.get(), "addPoint", Q_RETURN_ARG(QVariant, added),
                                         Q_ARG(QVariant, x), Q_ARG(QVariant, y)) &&
               added.toBool();
    }

    void refresh() { QMetaObject::invokeMethod(overlay.get(), "refresh"); }

    int pointCount() const { return overlay->property("points").toList().size(); }

    QString note(const char* name) const
    {
        return overlay->findChild<QQuickItem*>(QString::fromLatin1(name))->property("text").toString();
    }
};

// North and east of the drone, from the ray's angles rather than the scene's vectors
QPointF groundAt(double downDeg, double x, double y)
{
    const double right = (x - kWidth / 2) / kWidth;
    const double pictureDown = std::atan((y - kHeight / 2) / kWidth);
    const double planeAngle = qDegreesToRadians(downDeg) + pictureDown;
    const double north = kHeightM / std::tan(planeAngle);
    const double alongPlane = kHeightM / std::sin(planeAngle);
    return {north, alongPlane * std::cos(pictureDown) * right};
}
}  // namespace

void MeasureOverlayTest::_measuresBetweenTwoPoints_data()
{
    QTest::addColumn<double>("downDeg");
    QTest::addColumn<QPointF>("from");
    QTest::addColumn<QPointF>("to");
    QTest::newRow("straight down, across") << 90.0 << QPointF(300, 300) << QPointF(700, 300);
    QTest::newRow("straight down, diagonal") << 90.0 << QPointF(700, 500) << QPointF(200, 100);
    QTest::newRow("tilted, across") << 45.0 << QPointF(100, 450) << QPointF(900, 450);
    QTest::newRow("tilted, away") << 45.0 << QPointF(500, 500) << QPointF(520, 100);
    QTest::newRow("shallow") << 25.0 << QPointF(200, 550) << QPointF(800, 200);
}

void MeasureOverlayTest::_measuresBetweenTwoPoints()
{
    QFETCH(double, downDeg);
    QFETCH(QPointF, from);
    QFETCH(QPointF, to);
    Scene scene;
    QVERIFY(scene.overlay);
    scene.overlay->setProperty("downDeg", downDeg);

    QVERIFY(scene.addPoint(from.x(), from.y()));
    QVERIFY(!scene.overlay->property("hasLine").toBool());
    QVERIFY(scene.addPoint(to.x(), to.y()));
    QVERIFY(scene.overlay->property("hasLine").toBool());

    const QPointF way = groundAt(downDeg, to.x(), to.y()) - groundAt(downDeg, from.x(), from.y());
    const double expectedM = std::hypot(way.x(), way.y());
    const double lengthM = scene.overlay->property("lengthM").toDouble();
    QVERIFY2(qAbs(lengthM - expectedM) < 0.01 * expectedM,
             qPrintable(QStringLiteral("%1 m instead of %2 m").arg(lengthM).arg(expectedM)));
    const double bearing = qRadiansToDegrees(std::atan2(way.y(), way.x()));
    QVERIFY(qAbs(std::remainder(scene.overlay->property("bearingDeg").toDouble() - bearing, 360.0)) < 0.5);

    // The third click starts over
    QVERIFY(scene.addPoint(400, 400));
    QCOMPARE(scene.pointCount(), 1);
    QVERIFY(!scene.overlay->property("hasLine").toBool());
}

void MeasureOverlayTest::_scaleMarksGroundDistance_data()
{
    QTest::addColumn<double>("downDeg");
    QTest::addColumn<double>("unitsPerMeter");
    QTest::newRow("straight down, metres") << 90.0 << 1.0;
    QTest::newRow("tilted, metres") << 45.0 << 1.0;
    QTest::newRow("shallow, feet") << 25.0 << kFeetPerMeter;
}

void MeasureOverlayTest::_scaleMarksGroundDistance()
{
    QFETCH(double, downDeg);
    QFETCH(double, unitsPerMeter);
    Scene scene;
    QVERIFY(scene.overlay);
    scene.overlay->setProperty("downDeg", downDeg);
    scene.overlay->setProperty("unitsPerMeter", unitsPerMeter);
    scene.overlay->setProperty("unitName", unitsPerMeter > 1.0 ? "ft" : "m");
    scene.refresh();

    const QPointF centre = groundAt(downDeg, kWidth / 2, kHeight / 2);
    const QVariantList marks = scene.overlay->property("marks").toList();
    int labels = 0;
    for (const QVariant& entry : marks) {
        const QVariantMap mark = entry.toMap();
        if (mark.value("label").toString().isEmpty()) {
            continue;
        }
        ++labels;
        const QPointF away = groundAt(downDeg, mark.value("x").toDouble(), mark.value("y").toDouble()) - centre;
        const double units = std::hypot(away.x(), away.y()) * unitsPerMeter;
        const double shown = mark.value("label").toString().toDouble();
        QVERIFY2(qAbs(units - shown) < 0.02 * shown,
                 qPrintable(QStringLiteral("mark %1 is at %2").arg(shown).arg(units)));
    }
    QVERIFY(labels >= 8);

    // For looking at the drawing: MEASURE_OVERLAY_PICTURES names a folder
    const QString folder = qEnvironmentVariable("MEASURE_OVERLAY_PICTURES");
    if (!folder.isEmpty()) {
        QQuickWindow window;
        window.setColor(QColor(90, 100, 90));
        window.resize(int(kWidth), int(kHeight));
        scene.overlay->setParentItem(window.contentItem());
        window.show();
        QVERIFY(scene.addPoint(250, 480));
        QVERIFY(scene.addPoint(720, 390));
        QVERIFY(window.grabWindow().save(QStringLiteral("%1/measure%2.png").arg(folder).arg(downDeg)));
        scene.overlay->setParentItem(nullptr);
    }
}

void MeasureOverlayTest::_clearsWhenPictureMoves()
{
    Scene scene;
    QVERIFY(scene.overlay);
    scene.overlay->setProperty("downDeg", 60.0);
    QSignalSpy lost(scene.overlay.get(), SIGNAL(pointsLost()));
    const auto measure = [&] { return scene.addPoint(300, 300) && scene.addPoint(700, 400); };

    // What a hovering drone and its gimbal report anyway
    QVERIFY(measure());
    scene.overlay->setProperty("downDeg", 60.1);
    scene.overlay->setProperty("eastM", 0.4);
    scene.refresh();
    QCOMPARE(scene.pointCount(), 2);
    QCOMPARE(lost.count(), 0);

    scene.overlay->setProperty("eastM", 5.0);
    scene.refresh();
    QCOMPARE(scene.pointCount(), 0);
    QCOMPARE(lost.count(), 1);

    QVERIFY(measure());
    scene.overlay->setProperty("downDeg", 65.0);
    scene.refresh();
    QCOMPARE(scene.pointCount(), 0);
    QCOMPARE(lost.count(), 2);

    // Resized, the points would lie elsewhere in the picture
    QVERIFY(measure());
    scene.overlay->setWidth(800);
    QCOMPARE(scene.pointCount(), 0);
    QCOMPARE(lost.count(), 3);
}

void MeasureOverlayTest::_saysWhenItCannotMeasure()
{
    Scene scene;
    QVERIFY(scene.overlay);
    QVERIFY(scene.note("centerNote").contains(QStringLiteral("0.0 m from drone")));
    QVERIFY(scene.note("centerNote").contains(QStringLiteral("Range from laser")));

    // Towards the horizon: nothing at the centre, but the lower part of the picture still works
    scene.overlay->setProperty("downDeg", 0.0);
    scene.refresh();
    QVERIFY(scene.note("centerNote").contains(QStringLiteral("too low")));
    QVERIFY(scene.overlay->property("marks").toList().isEmpty());
    QVERIFY(!scene.addPoint(500, 300));
    QCOMPARE(scene.pointCount(), 0);
    QVERIFY(scene.addPoint(500, 580));

    // The first point's position is lost before the second click
    scene.overlay->setProperty("video", false);
    QVERIFY(!scene.addPoint(600, 580));
    scene.refresh();
    QCOMPARE(scene.pointCount(), 0);
    QVERIFY(scene.note("centerNote").contains(QStringLiteral("no video")));

    // Estimated lengths are marked
    scene.overlay->setProperty("video", true);
    scene.overlay->setProperty("downDeg", 45.0);
    scene.overlay->setProperty("approximate", true);
    scene.refresh();
    QVERIFY(scene.note("centerNote").contains(QStringLiteral("~50.0 m from drone")));
}

UT_REGISTER_TEST(MeasureOverlayTest, TestLabel::Unit)
