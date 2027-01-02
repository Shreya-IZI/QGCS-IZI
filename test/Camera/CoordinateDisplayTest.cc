#include "CoordinateDisplayTest.h"

#include <QtCore/QSettings>
#include <QtTest/QSignalSpy>
#include <QtTest/QTest>

#include "CoordinateDisplay.h"

UT_REGISTER_TEST(CoordinateDisplayTest, TestLabel::Unit)

namespace {
constexpr const char* kKey = "Company_Coordinates/system";
constexpr int kGeographic = CoordinateDisplay::Geographic;
constexpr int kUtm = CoordinateDisplay::Utm;
constexpr int kIIb = CoordinateDisplay::KalianpurIIb;
}  // namespace

void CoordinateDisplayTest::init()
{
    UnitTest::init();
    QSettings().remove(kKey);
}

void CoordinateDisplayTest::cleanup()
{
    QSettings().remove(kKey);
    UnitTest::cleanup();
}

void CoordinateDisplayTest::_keepsChoice()
{
    CoordinateDisplay display;
    QCOMPARE(display.system(), kGeographic);
    QSignalSpy spy(&display, &CoordinateDisplay::systemChanged);
    display.setSystem(kIIb);
    display.setSystem(kIIb);
    display.setSystem(7);
    QCOMPARE(spy.count(), 1);
    QCOMPARE(CoordinateDisplay().system(), kIIb);

    QSettings().setValue(kKey, 7);
    QCOMPARE(CoordinateDisplay().system(), kGeographic);
}

void CoordinateDisplayTest::_writesPositions_data()
{
    QTest::addColumn<int>("system");
    QTest::addColumn<double>("latitude");
    QTest::addColumn<double>("longitude");
    QTest::addColumn<QString>("expected");

    QTest::newRow("geographic") << kGeographic << 21.4 << 87.0 << "21.40000, 87.00000";
    QTest::newRow("UTM") << kUtm << 21.4 << 87.0 << "UTM 45N 500000 E, 2366418 N";
    QTest::newRow("UTM south") << kUtm << -33.0 << 151.0 << "UTM 56S 313153 E, 6346936 N";
    QTest::newRow("UTM pole") << kUtm << 89.0 << 0.0 << "Outside UTM";
    QTest::newRow("IIB") << kIIb << 21.4 << 87.0 << "IIB 2431839 E, 408533 N";
    QTest::newRow("IIB outside") << kIIb << 20.9 << 87.0 << "Outside Zone IIB";
    QTest::newRow("unknown") << kIIb << qQNaN() << qQNaN() << "--";
}

void CoordinateDisplayTest::_writesPositions()
{
    QFETCH(int, system);
    QFETCH(double, latitude);
    QFETCH(double, longitude);
    QFETCH(QString, expected);
    QCOMPARE(CoordinateDisplay::format(system, latitude, longitude, 5), expected);
}

void CoordinateDisplayTest::_readsTypedPositions_data()
{
    QTest::addColumn<int>("system");
    QTest::addColumn<QString>("first");
    QTest::addColumn<QString>("second");
    QTest::addColumn<QString>("zone");

    QTest::newRow("geographic") << kGeographic << " 21.4" << "87.0 " << "";
    QTest::newRow("UTM") << kUtm << "500000" << "2366417.78" << "45n";
    QTest::newRow("UTM groups") << kUtm << "500 000" << "2,366,417.78" << " 45 N ";
    QTest::newRow("IIB") << kIIb << "2431838.66" << "408533.06" << "";
    QTest::newRow("IIB groups") << kIIb << "2,431,838.66" << "408,533.06" << "";
}

void CoordinateDisplayTest::_readsTypedPositions()
{
    QFETCH(int, system);
    QFETCH(QString, first);
    QFETCH(QString, second);
    QFETCH(QString, zone);
    const QVariantMap read = CoordinateDisplay::parse(system, first, second, zone);
    QVERIFY2(!read.contains("error"), qPrintable(read["error"].toString()));
    const QGeoCoordinate coord(read["latitude"].toDouble(), read["longitude"].toDouble());
    QCOMPARE_LT(coord.distanceTo(QGeoCoordinate(21.4, 87.0)), 0.02);
}

void CoordinateDisplayTest::_refusesBadInput_data()
{
    QTest::addColumn<int>("system");
    QTest::addColumn<QString>("first");
    QTest::addColumn<QString>("second");
    QTest::addColumn<QString>("zone");

    QTest::newRow("empty latitude") << kGeographic << "" << "87.0" << "";
    QTest::newRow("latitude too large") << kGeographic << "91" << "87.0" << "";
    QTest::newRow("empty easting") << kIIb << "" << "408533" << "";
    QTest::newRow("decimal comma") << kIIb << "2431838,6" << "408533,0" << "";
    QTest::newRow("swapped IIB") << kIIb << "408533" << "2431839" << "";
    QTest::newRow("UTM typed as IIB") << kIIb << "500000" << "2366418" << "";
    QTest::newRow("swapped UTM") << kUtm << "2366418" << "500000" << "45N";
    QTest::newRow("no zone") << kUtm << "500000" << "2366418" << "";
    QTest::newRow("no hemisphere") << kUtm << "500000" << "2366418" << "45";
    QTest::newRow("MGRS band") << kUtm << "500000" << "2366418" << "45Q";
    QTest::newRow("zone 61") << kUtm << "500000" << "2366418" << "61N";
}

void CoordinateDisplayTest::_refusesBadInput()
{
    QFETCH(int, system);
    QFETCH(QString, first);
    QFETCH(QString, second);
    QFETCH(QString, zone);
    const QVariantMap read = CoordinateDisplay::parse(system, first, second, zone);
    QVERIFY(!read["error"].toString().isEmpty());
    QVERIFY(!read.contains("latitude"));
}
