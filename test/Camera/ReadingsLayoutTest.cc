#include "ReadingsLayoutTest.h"

#include <QtCore/QSettings>
#include <QtQml/QQmlComponent>
#include <QtQml/QQmlEngine>
#include <QtTest/QTest>

#include <memory>

#include "ReadingsLayout.h"

UT_REGISTER_TEST(ReadingsLayoutTest, TestLabel::Unit)

namespace {
constexpr const char* kKey = "Company_Readings/layout";
}

void ReadingsLayoutTest::init()
{
    UnitTest::init();
    QSettings().remove(kKey);
}

void ReadingsLayoutTest::cleanup()
{
    QSettings().remove(kKey);
    UnitTest::cleanup();
}

void ReadingsLayoutTest::_keepsChoices()
{
    {
        ReadingsLayout layout;
        QVERIFY(layout.isDefault());
        QCOMPARE(layout.tiles(), QStringList({"altitude", "speed", "battery", "homeDistance"}));
        QVERIFY(layout.setTile(1, "climb"));
        QVERIFY(layout.setTile(4, "zoom"));
        // Already in another tile: they trade places
        QVERIFY(layout.setTile(0, "battery"));
        QVERIFY(layout.removeStripValue(0));
        layout.setShown("drone.climb", false);
        layout.setShown("mag", false);
        layout.setCollapsed("camera", true);
        QVERIFY(layout.moveSection("splash", -1));
        QVERIFY(!layout.moveSection("tether", -1));
        QCOMPARE(layout.setLimits("altitude", false, "100", "120"), QString());
    }
    ReadingsLayout layout;
    QVERIFY(!layout.isDefault());
    QCOMPARE(layout.tiles(), QStringList({"battery", "climb", "altitude", "homeDistance", "zoom"}));
    QCOMPARE(layout.strip().first(), QString("speed"));
    QCOMPARE(layout.hidden(), QStringList({"drone.climb", "mag"}));
    QCOMPARE(layout.collapsed(), QStringList({"camera"}));
    QCOMPARE(layout.sectionOrder().last(), QString("change"));
    const QVariantMap limits = layout.limits()["altitude"].toMap();
    QCOMPARE(limits["amber"].toDouble(), 100.0);
    QVERIFY(!limits["below"].toBool() && !limits["outdated"].toBool());

    layout.reset();
    QVERIFY(layout.isDefault() && ReadingsLayout().isDefault());
}

void ReadingsLayoutTest::_limitsNumberOfTiles()
{
    ReadingsLayout layout;
    QVERIFY(!layout.setTile(4, "speed"));
    QVERIFY(!layout.setTile(5, "zoom"));
    QVERIFY(!layout.setTile(0, "unknown"));
    for (const char* const value : {"zoom", "laser", "gps", "link"}) {
        QVERIFY(layout.setTile(static_cast<int>(layout.tiles().size()), value));
    }
    QVERIFY(!layout.setTile(8, "climb"));
    while (layout.removeTile(0)) {
    }
    QCOMPARE(layout.tiles().size(), 2);
    while (layout.removeStripValue(0)) {
    }
    QCOMPARE(layout.strip().size(), 1);
}

void ReadingsLayoutTest::_checksLimits()
{
    ReadingsLayout layout;
    QVERIFY(!layout.setLimits("battery", true, "20", "30").isEmpty());
    QVERIFY(!layout.setLimits("altitude", false, "120", "100").isEmpty());
    QVERIFY(!layout.setLimits("battery", true, "", " ").isEmpty());
    QVERIFY(!layout.setLimits("battery", true, "abc", "10").isEmpty());
    QVERIFY(!layout.setLimits("battery", true, "nan", "inf").isEmpty());
    QVERIFY(!layout.setLimits("gps", true, "3", "2").isEmpty());
    QVERIFY(layout.isDefault());
    QCOMPARE(layout.setLimits("batteryVoltage", true, "22,5", ""), QString());
    QCOMPARE(layout.limits()["batteryVoltage"].toMap()["amber"].toDouble(), 22.5);
    QVERIFY(!layout.limits()["batteryVoltage"].toMap().contains("red"));
    layout.clearLimits("batteryVoltage");
    QVERIFY(layout.isDefault());
}

void ReadingsLayoutTest::_survivesDamagedSettings_data()
{
    QTest::addColumn<QString>("saved");
    QTest::newRow("text") << "rubbish";
    QTest::newRow("list") << "[1, 2]";
    QTest::newRow("types") << R"({"tiles": 5, "strip": {}, "sectionOrder": "x", "hidden": [1, null], "collapsed": 7})";
    QTest::newRow("unknown") << R"({"tiles": ["a", "b", "c"], "strip": ["x"], "sectionOrder": ["y"], "hidden": ["z.q"]})";
    QTest::newRow("too few") << R"({"tiles": ["speed", "speed"], "strip": []})";
}

void ReadingsLayoutTest::_survivesDamagedSettings()
{
    QFETCH(const QString, saved);
    QSettings().setValue(kKey, saved);
    QVERIFY(ReadingsLayout().isDefault());
}

void ReadingsLayoutTest::_ignoresLimitsInOtherUnits()
{
    QSettings().setValue(kKey, R"({"limits": {"altitude": {"below": false, "red": 400, "units": "other"},
                                              "battery": {"below": true, "red": 20, "units": ""}}})");
    const QVariantMap limits = ReadingsLayout().limits();
    QVERIFY(limits["altitude"].toMap()["outdated"].toBool());
    QVERIFY(!limits["battery"].toMap()["outdated"].toBool());
}

void ReadingsLayoutTest::_namesEveryValue()
{
    QQmlEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/qml"));
    QQmlComponent component(&engine);
    component.setData(R"(import QtQuick
        import Company.UI
        QtObject {
            property var values: ReadingsCatalog.values.map(value => value.key)
            property var sections: ReadingsCatalog.sections.map(section => section.key)
        })", QUrl());
    const std::unique_ptr<QObject> names(component.create());
    QVERIFY2(names, qPrintable(component.errorString()));
    QCOMPARE(names->property("values").toStringList(), ReadingsLayout::knownValues());
    QCOMPARE(names->property("sections").toStringList(), ReadingsLayout::knownSections());
}

void ReadingsLayoutTest::_colorLevels()
{
    QQmlEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/qml"));
    QQmlComponent component(&engine);
    component.setData(R"(import QtQuick
        import Company.UI
        QtObject {
            property var low: ({ below: true, amber: 30, red: 20 })
            property var high: ({ below: false, red: 120 })
            property var old: ({ below: true, amber: 30, outdated: true })
            property var levels: [31, 30, 21, 20, NaN].map(n => ReadingsCatalog.levelFor(low, n))
                .concat([119, 120].map(n => ReadingsCatalog.levelFor(high, n)),
                        [ReadingsCatalog.levelFor(old, 1), ReadingsCatalog.levelFor(undefined, 1)])
        })", QUrl());
    const std::unique_ptr<QObject> result(component.create());
    QVERIFY2(result, qPrintable(component.errorString()));
    QCOMPARE(result->property("levels").toStringList().join(","), QString("0,1,1,2,0,0,2,0,0"));
}
