#include "CompanyFlightLogManagerTest.h"

#include <QtCore/QDir>
#include <QtCore/QFileInfo>
#include <QtCore/QTimer>
#include <QtTest/QSignalSpy>

#include "AppSettings.h"
#include "CompanyCsvLogger.h"
#include "CompanyFlightLogManager.h"
#include "MockLink.h"
#include "SettingsManager.h"
#include "Vehicle.h"

UT_REGISTER_TEST(CompanyFlightLogManagerTest, TestLabel::Integration, TestLabel::AnalyzeView, TestLabel::Vehicle)

namespace {
constexpr int kDelayMs = 200;

QTimer* postFlightTimer()
{
    return CompanyFlightLogManager::instance()->findChild<QTimer*>(QStringLiteral("postFlightDelayTimer"));
}
}  // namespace

void CompanyFlightLogManagerTest::init()
{
    _saveDir = std::make_unique<QTemporaryDir>();
    Fact* const savePath = SettingsManager::instance()->appSettings()->savePath();
    _previousSavePath = savePath->rawValue();
    savePath->setRawValue(_saveDir->path());

    // The manager has to exist before the vehicle connects
    _previousDelayMs = postFlightTimer()->interval();
    postFlightTimer()->setInterval(kDelayMs);
    VehicleTest::init();
}

void CompanyFlightLogManagerTest::cleanup()
{
    CompanyCsvLogger::instance()->stopLogging();
    CompanyFlightLogManager::instance()->cancel();
    postFlightTimer()->stop();
    postFlightTimer()->setInterval(_previousDelayMs);
    VehicleTest::cleanup();
    SettingsManager::instance()->appSettings()->savePath()->setRawValue(_previousSavePath);
}

QFileInfoList CompanyFlightLogManagerTest::_savedLogs() const
{
    return QDir(CompanyFlightLogManager::instance()->onboardLogSavePath()).entryInfoList(QDir::Files);
}

void CompanyFlightLogManagerTest::_downloadsLogAfterLanding()
{
    CompanyFlightLogManager* const manager = CompanyFlightLogManager::instance();
    QVERIFY(manager->onboardLogSavePath().startsWith(_saveDir->path()));

    _vehicle->setArmed(true, false);
    QTRY_VERIFY_WITH_TIMEOUT(_vehicle->armed(), TestTimeout::mediumMs());
    manager->downloadLogAfterLanding();
    QVERIFY(!postFlightTimer()->isActive());
    QVERIFY(_savedLogs().isEmpty());

    QSignalSpy downloadingSpy(manager, &CompanyFlightLogManager::isDownloadingChanged);
    _vehicle->setArmed(false, false);
    QTRY_VERIFY_WITH_TIMEOUT(downloadingSpy.count() >= 2 && !manager->isDownloading(), TestTimeout::longMs());
    QCOMPARE(_savedLogs().size(), 1);
    QVERIFY(UnitTest::fileCompare(_savedLogs().constFirst().absoluteFilePath(), _mockLink->logDownloadFile()));

    // Once is enough
    QVERIFY(!downloadingSpy.wait(5 * kDelayMs));
    QCOMPARE(_savedLogs().size(), 1);
}

void CompanyFlightLogManagerTest::_downloadsNothingUnlessAsked()
{
    CompanyFlightLogManager* const manager = CompanyFlightLogManager::instance();
    _vehicle->setArmed(true, false);
    QTRY_VERIFY_WITH_TIMEOUT(_vehicle->armed(), TestTimeout::mediumMs());

    QSignalSpy downloadingSpy(manager, &CompanyFlightLogManager::isDownloadingChanged);
    _vehicle->setArmed(false, false);
    QTRY_VERIFY_WITH_TIMEOUT(!_vehicle->armed(), TestTimeout::mediumMs());
    QVERIFY(!downloadingSpy.wait(5 * kDelayMs));
    QVERIFY(_savedLogs().isEmpty());
}

void CompanyFlightLogManagerTest::_startsNewCsvFile()
{
    CompanyCsvLogger* const logger = CompanyCsvLogger::instance();
    logger->stopLogging();
    logger->startLogging();
    const QString first = logger->currentLogFileName();
    QTRY_VERIFY_WITH_TIMEOUT(logger->samplesLogged() > 0, TestTimeout::mediumMs());

    // Files are named after the second they start in
    QTRY_VERIFY_WITH_TIMEOUT(!first.startsWith(QDateTime::currentDateTimeUtc().toString("yyyy-MM-dd_HH-mm-ss")),
                             TestTimeout::mediumMs());
    logger->startNewFile();
    QVERIFY(logger->loggingActive());
    QVERIFY(logger->currentLogFileName() != first);

    const QDir folder(logger->logSavePath());
    const qint64 finishedSize = QFileInfo(folder.filePath(first)).size();
    QVERIFY(finishedSize > 0);
    QTRY_VERIFY_WITH_TIMEOUT(logger->samplesLogged() > 0, TestTimeout::mediumMs());
    QCOMPARE(QFileInfo(folder.filePath(first)).size(), finishedSize);
}
