#include "SmallSplashFinderTest.h"

#include <QtCore/QRandomGenerator>
#include <QtGui/QImage>
#include <QtGui/QPainter>

#include <functional>

#include "SmallSplashFinder.h"

UT_REGISTER_TEST(SmallSplashFinderTest, TestLabel::Unit)

namespace {
constexpr int kPictureMs = 100;
using Draw = std::function<void(QPainter&, double)>;

/// Calm sea with a fine texture that differs from picture to picture
QImage sea(quint32 seed)
{
    QImage image(1920, 1080, QImage::Format_RGB32);
    QRandomGenerator random(seed);
    for (int y = 0; y < image.height(); ++y) {
        QRgb* const row = reinterpret_cast<QRgb*>(image.scanLine(y));
        for (int x = 0; x < image.width(); ++x) {
            const int level = 145 + random.bounded(9);
            row[x] = qRgb(level, level, level - 10);
        }
    }
    return image;
}

/// Plays a scene and returns the boxes of the reported splashes
QList<QRectF> play(SmallSplashFinder& finder, double seconds, const Draw& draw)
{
    static const QList<QImage> seas{sea(1), sea(2), sea(3), sea(4)};
    QList<QRectF> found;
    for (int i = 0; i < seconds * 1000 / kPictureMs; ++i) {
        QImage image = seas.at(i % seas.size()).copy();
        QPainter painter(&image);
        painter.setPen(Qt::NoPen);
        painter.setBrush(QColor(235, 235, 235));
        draw(painter, i * kPictureMs / 1000.0);
        painter.end();
        if (const std::optional<QRectF> box = finder.process(image, i * kPictureMs)) {
            found.append(*box);
        }
    }
    return found;
}
}  // namespace

// Size and duration as in a recording of a splash 1.3 km away: 6 x 16 pixels for 0.9 seconds
void SmallSplashFinderTest::_findsSmallSplashOnce()
{
    SmallSplashFinder finder;
    const QList<QRectF> found = play(finder, 8.0, [](QPainter& painter, double t) {
        if (t >= 4.0 && t < 4.9) {
            const double height = std::min(16.0, 8.0 + 20.0 * (t - 4.0));
            painter.drawRect(QRectF(1137.0, 300.0 - height, 6.0, height));
        }
    });
    QCOMPARE(found.size(), 1);
    QCOMPARE_LT(qAbs(found.first().center().x() - 1140.0 / 1920.0), 0.005);
    QCOMPARE_LT(qAbs(found.first().bottom() - 300.0 / 1080.0), 0.005);
}

void SmallSplashFinderTest::_ignoresOtherThings_data()
{
    QTest::addColumn<Draw>("draw");
    QTest::newRow("calm sea") << Draw([](QPainter&, double) {});
    QTest::newRow("slow boat") << Draw(
        [](QPainter& painter, double t) { painter.drawRect(QRectF(300.0 + 8.0 * t, 500.0, 30.0, 12.0)); });
    QTest::newRow("bird") << Draw([](QPainter& painter, double t) {
        if (t > 3.0) {
            painter.drawRect(QRectF(100.0 + 60.0 * t, 700.0, 14.0, 8.0));
        }
    });
    QTest::newRow("glint") << Draw([](QPainter& painter, double t) {
        if (t >= 4.0 && t < 4.3) {
            painter.drawRect(QRectF(900.0, 600.0, 14.0, 10.0));
        }
    });
    QTest::newRow("white digits") << Draw([](QPainter& painter, double t) {
        painter.drawRect(QRectF(1500.0, 1000.0, 10.0, 22.0));
        if (static_cast<int>(t) % 2 == 1) {
            painter.drawRect(QRectF(1520.0, 1000.0, 10.0, 22.0));
        }
    });
    QTest::newRow("coloured text") << Draw([](QPainter& painter, double t) {
        painter.fillRect(QRectF(1500.0, 1000.0, 60.0, 4.0), QColor(40, 255, 70));
        if (t > 4.0) {
            painter.drawRect(QRectF(1520.0, 1008.0, 10.0, 14.0));
        }
    });
}

void SmallSplashFinderTest::_ignoresOtherThings()
{
    QFETCH(Draw, draw);
    SmallSplashFinder finder;
    QCOMPARE(play(finder, 12.0, draw).size(), 0);
    QVERIFY(!finder.seaTooRough());
}

// Clouds come into view as the camera tilts up
void SmallSplashFinderTest::_ignoresCameraMovement()
{
    SmallSplashFinder finder;
    const QList<QRectF> found = play(finder, 7.0, [](QPainter& painter, double t) {
        if (t > 4.0) {
            const double shift = 100.0 * (t - 4.0);
            painter.fillRect(QRectF(0.0, 0.0, 1920.0, shift), QColor(170, 175, 185));
            painter.drawRect(QRectF(1000.0, shift - 60.0, 20.0, 14.0));
        }
    });
    QCOMPARE(found.size(), 0);
}

void SmallSplashFinderTest::_reportsRoughSea()
{
    SmallSplashFinder finder;
    const auto whitecaps = [](QPainter& painter, double t) {
        for (int i = 0; i < 20; ++i) {
            const double start = 1.0 + 0.6 * i;
            if (t >= start && t < start + 1.5) {
                painter.drawRect(QRectF(100.0 + (i * 397) % 1700, 200.0 + (i * 211) % 800, 18.0, 8.0));
            }
        }
    };
    // Twenty waves break, but only the first few can be mistaken for splashes
    QCOMPARE_LE(play(finder, 12.0, whitecaps).size(), 4);
    QVERIFY(finder.seaTooRough());
}
