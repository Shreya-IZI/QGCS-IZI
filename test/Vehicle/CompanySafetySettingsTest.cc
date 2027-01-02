#include "CompanySafetySettingsTest.h"

#include <QtCore/QSettings>
#include <QtTest/QSignalSpy>
#include <QtTest/QTest>

#include "CompanyNetworkSettings.h"
#include "FactMetaData.h"
#include "SettingsManager.h"
#include "UnitsSettings.h"

UT_REGISTER_TEST(CompanySafetySettingsTest, TestLabel::Unit)

namespace {
constexpr const char* kSettingsGroup = "Company_Safety";
}

void CompanySafetySettingsTest::init()
{
    UnitTest::init();
    QSettings().remove(kSettingsGroup);
}

void CompanySafetySettingsTest::cleanup()
{
    QSettings().remove(kSettingsGroup);
    UnitTest::cleanup();
}

void CompanySafetySettingsTest::_keepsHighWindSettings()
{
    CompanyNetworkSettings settings;
    QVERIFY(settings.highWindRtlEnabled());
    QCOMPARE(settings.highWindLimitMs(), 15.0);

    QSignalSpy spy(&settings, &CompanyNetworkSettings::highWindChanged);
    settings.setHighWindRtlEnabled(false);
    settings.setHighWindLimitMs(12.0);
    settings.setHighWindLimitMs(12.0);
    QCOMPARE(spy.count(), 2);

    CompanyNetworkSettings restarted;
    QVERIFY(!restarted.highWindRtlEnabled());
    QCOMPARE(restarted.highWindLimitMs(), 12.0);
}

void CompanySafetySettingsTest::_limitsHighWindLimit()
{
    CompanyNetworkSettings settings;
    settings.setHighWindLimitMs(1.0);
    QCOMPARE(settings.highWindLimitMs(), 5.0);
    settings.setHighWindLimitMs(90.0);
    QCOMPARE(settings.highWindLimitMs(), 25.0);
    settings.setHighWindLimitMs(qQNaN());
    QCOMPARE(settings.highWindLimitMs(), 25.0);

    QSettings().setValue("Company_Safety/highWindLimitMs", "nan");
    QCOMPARE(CompanyNetworkSettings().highWindLimitMs(), 15.0);
}

void CompanySafetySettingsTest::_usesMetricUnits()
{
    UnitsSettings* const units = SettingsManager::instance()->unitsSettings();
    // Independent of the computer's language, and of what an earlier version saved
    for (const Fact* const fact :
         {units->horizontalDistanceUnits(), units->verticalDistanceUnits(), units->speedUnits()}) {
        QVERIFY(!fact->property("userVisible").toBool());
    }
    QCOMPARE(units->horizontalDistanceUnits()->rawDefaultValue().toUInt(),
             static_cast<uint>(UnitsSettings::HorizontalDistanceUnitsMeters));
    QCOMPARE(units->verticalDistanceUnits()->rawDefaultValue().toUInt(),
             static_cast<uint>(UnitsSettings::VerticalDistanceUnitsMeters));
    QCOMPARE(units->speedUnits()->rawDefaultValue().toUInt(),
             static_cast<uint>(UnitsSettings::SpeedUnitsMetersPerSecond));
}
