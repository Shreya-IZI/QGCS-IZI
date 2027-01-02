#include "ChangeFinderTest.h"

#include <QtCore/QRandomGenerator>
#include <QtGui/QImage>
#include <QtGui/QPainter>

#include <cmath>
#include <functional>

#include "ChangeFinder.h"

UT_REGISTER_TEST(ChangeFinderTest, TestLabel::Unit)

namespace {
constexpr int kPictureMs = 100;
/// Draws the scene at a time in seconds, on a 640 x 360 picture
using Draw = std::function<void(QPainter&, double)>;

QImage ground(quint32 seed)
{
    QImage image(640, 360, QImage::Format_RGB32);
    QRandomGenerator random(seed);
    for (int y = 0; y < image.height(); ++y) {
        QRgb* const row = reinterpret_cast<QRgb*>(image.scanLine(y));
        for (int x = 0; x < image.width(); ++x) {
            const int level = 100 + ((x / 40 + y / 40) % 2) * 15 + random.bounded(9);
            row[x] = qRgb(level, level, level);
        }
    }
    return image;
}

struct Seen
{
    int changes = 0;
    QList<QRectF> lastBoxes;
};

Seen play(ChangeFinder& finder, double fromSeconds, double toSeconds, const Draw& draw)
{
    static const QList<QImage> grounds{ground(1), ground(2), ground(3), ground(4)};
    Seen seen;
    for (int ms = qRound(fromSeconds * 1000); ms < qRound(toSeconds * 1000); ms += kPictureMs) {
        QImage image = grounds.at((ms / kPictureMs) % grounds.size()).copy();
        QPainter painter(&image);
        draw(painter, ms / 1000.0);
        painter.end();
        const ChangeFinder::Result result = finder.process(image, ms);
        seen.changes += result.newChanges;
        if (!result.boxes.isEmpty()) {
            seen.lastBoxes = result.boxes;
        }
    }
    return seen;
}

const QRectF kObject(400.0, 200.0, 24.0, 24.0);
const QColor kDark(30, 30, 30);
}  // namespace

void ChangeFinderTest::_findsChange_data()
{
    QTest::addColumn<QString>("what");
    QTest::addColumn<QPointF>("where");

    QTest::newRow("appears") << "appears" << QPointF(412.0, 212.0);
    QTest::newRow("disappears") << "disappears" << QPointF(412.0, 212.0);
    QTest::newRow("moves through") << "moves" << QPointF(588.0, 212.0);
}

void ChangeFinderTest::_findsChange()
{
    QFETCH(QString, what);
    QFETCH(QPointF, where);

    ChangeFinder finder;
    const Seen seen = play(finder, 0.0, 12.0, [&what](QPainter& painter, double t) {
        const bool later = t >= 5.0;
        if ((what == "appears" && later) || (what == "disappears" && !later)) {
            painter.fillRect(kObject, kDark);
        } else if (what == "moves" && later && t < 10.0) {
            painter.fillRect(QRectF(100.0 + 100.0 * (t - 5.0), 200.0, 24.0, 24.0), kDark);
        }
    });
    QCOMPARE(seen.changes, 1);
    QCOMPARE(seen.lastBoxes.size(), 1);
    const QPointF centre = seen.lastBoxes.first().center();
    QCOMPARE_LT(std::abs(centre.x() * 640.0 - where.x()), 20.0);
    QCOMPARE_LT(std::abs(centre.y() * 360.0 - where.y()), 6.0);
}

void ChangeFinderTest::_sensitivityDecidesFaintChanges()
{
    for (const int level : {0, 1, 2}) {
        ChangeFinder finder;
        finder.setSensitivity(level);
        const Seen seen = play(finder, 0.0, 7.0, [](QPainter& painter, double t) {
            if (t >= 5.0) {
                painter.fillRect(kObject, QColor(147, 147, 147));
            }
        });
        QCOMPARE(seen.changes, level == 0 ? 0 : 1);
    }
}

void ChangeFinderTest::_ignoresRestlessScene_data()
{
    QTest::addColumn<QString>("what");

    QTest::newRow("nothing happens") << "nothing";
    QTest::newRow("the light changes") << "light";
    QTest::newRow("something always flickers") << "flicker";
    QTest::newRow("a brief flash") << "flash";
    QTest::newRow("the view changes completely") << "view";
    QTest::newRow("the drone sways slightly") << "sway";
}

void ChangeFinderTest::_ignoresRestlessScene()
{
    QFETCH(QString, what);

    ChangeFinder finder;
    finder.setSensitivity(2);
    const Seen seen = play(finder, 0.0, 15.0, [&what](QPainter& painter, double t) {
        if (what == "light" && t >= 5.0) {
            painter.fillRect(QRectF(0, 0, 640, 360), QColor(0, 0, 0, qMin(60, qRound((t - 5.0) * 30.0))));
        } else if (what == "flicker" && qRound(t * 10.0) % 7 < 3) {
            painter.fillRect(kObject, kDark);
        } else if (what == "flash" && t >= 5.0 && t < 5.3) {
            painter.fillRect(kObject, Qt::white);
        } else if (what == "sway") {
            painter.fillRect(kObject.translated(2.0 * std::sin(t), 2.0 * std::cos(t)), kDark);
        } else if (what == "view" && t >= 5.0) {
            painter.fillRect(QRectF(0, 0, 640, 170), QColor(220, 220, 220));
            painter.fillRect(QRectF(0, 170, 640, 190), QColor(20, 20, 20));
        }
    });
    QCOMPARE(seen.changes, 0);
    QCOMPARE(finder.state(), ChangeFinder::State::Watching);
}

void ChangeFinderTest::_forgetsSceneOnReset()
{
    const Draw nothing = [](QPainter&, double) {};
    const Draw object = [](QPainter& painter, double) { painter.fillRect(kObject, kDark); };

    ChangeFinder finder;
    QCOMPARE(play(finder, 0.0, 5.0, nothing).changes, 0);
    finder.reset();
    QCOMPARE(finder.state(), ChangeFinder::State::Learning);
    QCOMPARE(play(finder, 5.0, 12.0, object).changes, 0);
    QCOMPARE(play(finder, 12.0, 14.0, nothing).changes, 1);
}
