#include "PpkGpsLoggerTest.h"

#include <QtCore/QRegularExpression>
#include <QtTest/QSignalSpy>
#include <QtTest/QTest>

#include "Fact.h"
#include "ParameterManager.h"
#include "PpkGpsLogger.h"
#include "Vehicle.h"

UT_REGISTER_TEST(PpkGpsLoggerTest, TestLabel::Integration, TestLabel::Vehicle)

void PpkGpsLoggerTest::_connect()
{
    _connectMockLink(MAV_AUTOPILOT_ARDUPILOTMEGA);
    QVERIFY(vehicle());
    QTRY_VERIFY_WITH_TIMEOUT(vehicle()->isInitialConnectComplete(), TestTimeout::longMs());
}

Fact* PpkGpsLoggerTest::_reported(const char* name, int value)
{
    ParameterManager* const parameters = vehicle()->parameterManager();
    if (!parameters->parameterExists(ParameterManager::defaultComponentId, QLatin1String(name))) {
        return nullptr;
    }
    Fact* const fact = parameters->getParameter(ParameterManager::defaultComponentId, QLatin1String(name));
    fact->containerSetRawValue(value);
    return fact;
}

// MockLink does not decode ArduPilot's integer parameters, so these look at the writes the app asks for

void PpkGpsLoggerTest::_enablesOnlyRawGnssData()
{
    _connect();
    Fact* const rawData = _reported("GPS_RAW_DATA", 0);
    Fact* const logBitmask = _reported("LOG_BITMASK", 180222);
    QVERIFY(rawData);
    QVERIFY(logBitmask);
    PpkGpsLogger logger;
    logger.init();
    QSignalSpy rawDataWrites(rawData, &Fact::containerRawValueChanged);
    QSignalSpy logBitmaskWrites(logBitmask, &Fact::containerRawValueChanged);

    // The test ends before the write is answered
    ignoreLogMessage("Utilities.QGCStateMachine", QtWarningMsg,
                     QRegularExpression(QStringLiteral("No active link available to send MAVLink message")));
    ignoreLogMessage("API.QGCApplication.AppMessage", QtDebugMsg,
                     QRegularExpression(QStringLiteral("Parameter (write|read) failed: param: GPS_RAW_DATA")));
    expectAppMessage(QRegularExpression(QStringLiteral("Reboot vehicle for changes to take effect")));
    QVERIFY(logger.enableOnboardPpkParams());

    verifyExpectedLogMessage();
    QCOMPARE(rawDataWrites.count(), 1);
    QCOMPARE(rawData->rawValue().toInt(), 1);
    QCOMPARE(logBitmaskWrites.count(), 0);
    QVERIFY(logger.onboardPpkEnabled());
}

void PpkGpsLoggerTest::_keepsRawLoggingModeInUse()
{
    _connect();
    constexpr int everyFifthSample = 5;
    Fact* const rawData = _reported("GPS_RAW_DATA", everyFifthSample);
    QVERIFY(rawData);
    PpkGpsLogger logger;
    logger.init();
    QSignalSpy rawDataWrites(rawData, &Fact::containerRawValueChanged);

    QVERIFY(logger.enableOnboardPpkParams());

    QCOMPARE(rawDataWrites.count(), 0);
    QCOMPARE(rawData->rawValue().toInt(), everyFifthSample);
}
