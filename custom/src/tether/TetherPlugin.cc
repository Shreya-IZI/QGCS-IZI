#include "TetherPlugin.h"
#include "A10trPayloadAdapter.h"
#include "AddressBook.h"
#include "CompanyCsvLogger.h"
#include "CompanyFlightLogManager.h"
#include "CompanyNetworkSettings.h"
#include "CompanyPayloadInterface.h"
#include "FleetSyncManager.h"
#include "FlightLogAnalyzer.h"
#include "LensCalibration.h"
#include "SurveyFlightParameters.h"
#include "SafeTManager.h"
#include "TetherOptions.h"
#include "OfflineMaps.h"
#include "QGCLoggingCategory.h"
#include "QGCMapEngineManager.h"
#include "QGCPalette.h"
#include "SettingsManager.h"
#include "VehicleMissionMonitor.h"
#include "VideoSettings.h"
#include "VideoTimestamps.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QCoreApplication>
#include <QtGui/QGuiApplication>
#include <QtGui/QIcon>
#include <QtQml/QQmlApplicationEngine>
#include <QtQml/QQmlContext>
#include <QtQuick/QQuickWindow>

QGC_LOGGING_CATEGORY(TetherPluginLog, "Company.Tether.Plugin")

Q_APPLICATION_STATIC(TetherPlugin, _tetherPluginInstance);

QGCCorePlugin *TetherPlugin::instance()
{
    return _tetherPluginInstance();
}

TetherPlugin::TetherPlugin(QObject *parent)
    : QGCCorePlugin(parent)
    , _options(new TetherOptions(this, this))
    , _safeTManager(SafeTManager::instance())
{
    qCDebug(TetherPluginLog) << "IZI TetherPlugin instantiated (Tethered GCS Mode Active)";
}

TetherPlugin::~TetherPlugin()
{
    qCDebug(TetherPluginLog) << "IZI TetherPlugin destroyed";
}

QGCOptions *TetherPlugin::options()
{
    return _options;
}

void TetherPlugin::paletteOverride(const QString &colorName, QGCPalette::PaletteColorInfo_t &colorInfo)
{
    // Professional Dark Ground Control Station Palette Overrides (Identical to CompanyTheme)
    if (colorName == QStringLiteral("window")) {
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupEnabled]   = QColor("#0B0E14");
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupDisabled]  = QColor("#0B0E14");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupEnabled]  = QColor("#F4F6F9");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupDisabled] = QColor("#F4F6F9");
    } else if (colorName == QStringLiteral("windowShade")) {
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupEnabled]   = QColor("#151922");
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupDisabled]  = QColor("#151922");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupEnabled]  = QColor("#E9ECEF");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupDisabled] = QColor("#E9ECEF");
    } else if (colorName == QStringLiteral("windowShadeDark")) {
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupEnabled]   = QColor("#07090D");
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupDisabled]  = QColor("#07090D");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupEnabled]  = QColor("#DEE2E6");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupDisabled] = QColor("#DEE2E6");
    } else if (colorName == QStringLiteral("text")) {
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupEnabled]   = QColor("#F0F6FC");
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupDisabled]  = QColor("#6E7681");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupEnabled]  = QColor("#1F2328");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupDisabled] = QColor("#8C959F");
    } else if (colorName == QStringLiteral("button")) {
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupEnabled]   = QColor("#1F2430");
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupDisabled]  = QColor("#151922");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupEnabled]  = QColor("#E1E4E8");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupDisabled] = QColor("#F1F3F5");
    } else if (colorName == QStringLiteral("buttonBorder")) {
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupEnabled]   = QColor("#30363D");
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupDisabled]  = QColor("#21262D");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupEnabled]  = QColor("#D0D7DE");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupDisabled] = QColor("#E1E4E8");
    } else if (colorName == QStringLiteral("buttonHighlight")) {
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupEnabled]   = QColor("#1F6FEB");
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupDisabled]  = QColor("#388BFD33");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupEnabled]  = QColor("#0969DA");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupDisabled] = QColor("#0969DA33");
    } else if (colorName == QStringLiteral("primaryButton")) {
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupEnabled]   = QColor("#238636");
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupDisabled]  = QColor("#23863633");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupEnabled]  = QColor("#1A7F37");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupDisabled] = QColor("#1A7F3733");
    } else if (colorName == QStringLiteral("primaryButtonText")) {
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupEnabled]   = QColor("#FFFFFF");
        colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupDisabled]  = QColor("#8B949E");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupEnabled]  = QColor("#FFFFFF");
        colorInfo[QGCPalette::Light][QGCPalette::ColorGroupDisabled] = QColor("#8C959F");
    }
}

QString TetherPlugin::videoTimeText(qint64 arrivalMs) const
{
    return VideoTimestamps::instance()->fullText(arrivalMs);
}

void TetherPlugin::createRootWindow(QQmlApplicationEngine *qmlEngine)
{
    qCDebug(TetherPluginLog) << "Loading IZI Tethered Drone GCS Root Window QML";
    (void) qmlRegisterUncreatableType<QGCMapEngineManager>("QGroundControl.QGCMapEngineManager", 1, 0, "QGCMapEngineManager", "Reference only");
    (void) QGCMapEngineManager::instance();

    // Register Common Singletons
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "CompanyCsvLogger", CompanyCsvLogger::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "CompanyFlightLogManager", CompanyFlightLogManager::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "LensCalibration", LensCalibration::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "VehicleMissionMonitor",
                                 VehicleMissionMonitor::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "CompanyNetworkSettings", CompanyNetworkSettings::instance());
    CompanyNetworkSettings::instance()->initDroneHostTracking();
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "FleetSyncManager", new FleetSyncManager(qGuiApp));
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "FlightLogAnalyzer", FlightLogAnalyzer::instance());
    qmlRegisterType<SurveyFlightParameters>("Company.UI", 1, 0, "SurveyFlightParameters");
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "AddressBook", AddressBook::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "OfflineMaps", OfflineMaps::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "VideoTimestamps", VideoTimestamps::instance());
    qmlRegisterType<VideoFrameTime>("Company.UI", 1, 0, "VideoFrameTime");
    VideoTimestamps::instance()->init();
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("companyCsvLogger"), CompanyCsvLogger::instance());
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("companyFlightLogManager"), CompanyFlightLogManager::instance());
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("flightLogAnalyzer"), FlightLogAnalyzer::instance());
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("companyNetworkSettings"), CompanyNetworkSettings::instance());

    // Register Tether Singleton (Completely replaces CompanyDataOutput)
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "SafeTManager", SafeTManager::instance());
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("safeTManager"), SafeTManager::instance());

    // Register A10TR Pro Payload Adapter (ViewLink SDK-ready HAL)
    auto *a10trPayload = new A10trPayloadAdapter(qGuiApp);
    CompanyPayloadInterface::setInstance(a10trPayload);
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "A10trPayload", a10trPayload);
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "CompanyPayloadInterface", CompanyPayloadInterface::instance());
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("companyPayload"), CompanyPayloadInterface::instance());

    // Ensure video stream source is initialized and configured if currently disabled
    VideoSettings *videoSettings = SettingsManager::instance()->videoSettings();
    if (videoSettings) {
        Fact *videoSourceFact = videoSettings->videoSource();
        if (videoSourceFact) {
            const QString currentSource = videoSourceFact->rawValue().toString();
            if (currentSource.isEmpty() || currentSource == QStringLiteral("videoDisabled") || currentSource == VideoSettings::videoDisabled) {
                videoSourceFact->setRawValue(QStringLiteral("RTSP Video Stream"));
            }
        }
        Fact *streamEnabledFact = videoSettings->streamEnabled();
        if (streamEnabledFact && !streamEnabledFact->rawValue().toBool()) {
            streamEnabledFact->setRawValue(true);
        }
    }

    QGuiApplication::setApplicationDisplayName(QStringLiteral("IZI GCS - Tethered v0.1.0-alpha"));
    qmlEngine->load(QUrl(QStringLiteral("qrc:/qml/Company/UI/MainWindow.qml")));

    QIcon appIcon;
    appIcon.addFile(QStringLiteral(":/res/icons/izi_icon.png"));
    appIcon.addFile(QStringLiteral(":/res/icons/izi_icon.svg"));
    appIcon.addFile(QStringLiteral(":/res/qgroundcontrol.png"));
    appIcon.addFile(QStringLiteral(":/res/qgroundcontrol.ico"));
    appIcon.addFile(QStringLiteral(":/res/izi_icon.svg"));
    if (!appIcon.isNull()) {
        QGuiApplication::setWindowIcon(appIcon);
    }

    const auto rootObjects = qmlEngine->rootObjects();
    for (QObject *obj : rootObjects) {
        auto *window = qobject_cast<QQuickWindow*>(obj);
        if (window) {
            if (!appIcon.isNull()) {
                window->setIcon(appIcon);
            }
            qmlEngine->rootContext()->setContextProperty(QStringLiteral("mainWindow"), window);

            (void) QObject::connect(qmlEngine, &QQmlEngine::quit, qGuiApp, [window]() {
                if (window) {
                    window->setProperty("_forceClose", true);
                }
                QCoreApplication::quit();
            });

            (void) QObject::connect(window, &QQuickWindow::closing, qGuiApp, [window]() {
                if (window->property("_forceClose").toBool()) {
                    QCoreApplication::quit();
                }
            });
        }
    }
}
