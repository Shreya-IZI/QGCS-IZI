#include "CustomPlugin.h"
#include "APMMavlinkStreamRateSettings.h"
#include "ChangeDetector.h"
#include "CompanyCsvLogger.h"
#include "CompanyDataOutput.h"
#include "CompanyFlightLogManager.h"
#include "CompanyNetworkSettings.h"
#include "CompanyPayloadInterface.h"
#include "AddressBook.h"
#include "CrewStation.h"
#include "MappingController.h"
#include "CoordinateDisplay.h"
#include "ReadingsLayout.h"
#include "CustomOptions.h"
#include "FactMetaData.h"
#include "FleetSyncManager.h"
#include "FlightLogAnalyzer.h"
#include "ImageAcquisitionManager.h"
#include "LensCalibration.h"
#include "PpkGpsLogger.h"
#include "SeaSplashDetector.h"
#include "SurveyFlightParameters.h"
#include "TargetLocator.h"
#include "VehicleMissionMonitor.h"
#include "VisionLinkLocalDb.h"
#include "VisionLinkSyncWorker.h"
#include "WaypointGoTo.h"
#include "GremsyVioPayloadAdapter.h"
#include "MissionReport.h"
#include "OfflineMaps.h"
#include "QGCLoggingCategory.h"
#include "QGCMapEngineManager.h"
#include "QGCPalette.h"
#include "SettingsManager.h"
#include "SimulatedPayloadAdapter.h"
#include "UnitsSettings.h"
#include "VideoFrameMirror.h"
#include "VideoManager.h"
#include "VideoSettings.h"
#include "VideoTimestamps.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QCoreApplication>
#include <QtGui/QGuiApplication>
#include <QtGui/QIcon>
#include <QtQml/QQmlApplicationEngine>
#include <QtQml/QQmlContext>
#include <QtQuick/QQuickWindow>

QGC_LOGGING_CATEGORY(CustomPluginLog, "Company.CustomPlugin")

Q_APPLICATION_STATIC(CustomPlugin, _customPluginInstance);

QGCCorePlugin *CustomPlugin::instance()
{
    return _customPluginInstance();
}

CustomPlugin::CustomPlugin(QObject *parent)
    : QGCCorePlugin(parent)
    , _options(new CustomOptions(this, this))
    , _pipVideoMirror(new VideoFrameMirror(this))
{
    if (GremsyVioPayloadAdapter::enabledInSettings()) {
        _vioAdapter = new GremsyVioPayloadAdapter(this);
        _payloadAdapter = _vioAdapter;
    } else {
        _payloadAdapter = new SimulatedPayloadAdapter(this);
    }
    CompanyPayloadInterface::setInstance(_payloadAdapter);
    qCDebug(CustomPluginLog) << "Company CustomPlugin instantiated with" << _payloadAdapter->payloadModel();
}

CustomPlugin::~CustomPlugin()
{
    qCDebug(CustomPluginLog) << "Company CustomPlugin destroyed";
}

QGCOptions *CustomPlugin::options()
{
    return _options;
}

void CustomPlugin::adjustSettingMetaData(const QString &settingsGroup, FactMetaData &metaData, bool &userVisible)
{
    QGCCorePlugin::adjustSettingMetaData(settingsGroup, metaData, userVisible);

    // The 10 Hz telemetry CSV must carry a fresh position in every row; the stock default is 3 Hz
    if ((settingsGroup == APMMavlinkStreamRateSettings::settingsGroup) &&
        (metaData.name() == APMMavlinkStreamRateSettings::streamRatePositionName)) {
        metaData.setRawDefaultValue(10);
    }

    // The flight display, the laser and the wind are always in meters. Units taken from the computer's language would
    // show the same height in feet next to it, and there is nowhere in this app to choose them.
    if (settingsGroup == UnitsSettings::settingsGroup) {
        const QString name = metaData.name();
        if (name == UnitsSettings::horizontalDistanceUnitsName) {
            metaData.setRawDefaultValue(UnitsSettings::HorizontalDistanceUnitsMeters);
            userVisible = false;
        } else if (name == UnitsSettings::verticalDistanceUnitsName) {
            metaData.setRawDefaultValue(UnitsSettings::VerticalDistanceUnitsMeters);
            userVisible = false;
        } else if (name == UnitsSettings::speedUnitsName) {
            metaData.setRawDefaultValue(UnitsSettings::SpeedUnitsMetersPerSecond);
            userVisible = false;
        }
    }
}

void CustomPlugin::paletteOverride(const QString &colorName, QGCPalette::PaletteColorInfo_t &colorInfo)
{
    // Professional Dark Ground Control Station Palette Overrides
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

QString CustomPlugin::videoTimeText(qint64 arrivalMs) const
{
    return VideoTimestamps::instance()->fullText(arrivalMs);
}

void CustomPlugin::createRootWindow(QQmlApplicationEngine *qmlEngine)
{
    qCDebug(CustomPluginLog) << "Loading Company GCS Main Window QML";
    (void) qmlRegisterUncreatableType<QGCMapEngineManager>("QGroundControl.QGCMapEngineManager", 1, 0, "QGCMapEngineManager", "Reference only");
    (void) QGCMapEngineManager::instance();
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "AddressBook", AddressBook::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "OfflineMaps", OfflineMaps::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "MissionReport", MissionReport::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "VideoTimestamps", VideoTimestamps::instance());
    qmlRegisterType<VideoFrameTime>("Company.UI", 1, 0, "VideoFrameTime");
    VideoTimestamps::instance()->init();
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "ChangeDetector", ChangeDetector::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "CompanyCsvLogger", CompanyCsvLogger::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "CompanyFlightLogManager", CompanyFlightLogManager::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "CompanyNetworkSettings", CompanyNetworkSettings::instance());
    CompanyNetworkSettings::instance()->initDroneHostTracking();
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "CompanyDataOutput", CompanyDataOutput::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "CompanyPayloadInterface", CompanyPayloadInterface::instance());
    auto* fleetSync = new FleetSyncManager(qGuiApp);
    (void) connect(SeaSplashDetector::instance(), &SeaSplashDetector::splashRecorded, fleetSync,
                   &FleetSyncManager::reportSplash);
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "CoordinateDisplay", CoordinateDisplay::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "CrewStation", CrewStation::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "FleetSyncManager", fleetSync);
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "FlightLogAnalyzer", FlightLogAnalyzer::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "ImageAcquisitionManager", ImageAcquisitionManager::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "LensCalibration", LensCalibration::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "PpkGpsLogger", PpkGpsLogger::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "ReadingsLayout", ReadingsLayout::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "MappingController", MappingController::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "SeaSplashDetector", SeaSplashDetector::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "TargetLocator", TargetLocator::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "VehicleMissionMonitor",
                                 VehicleMissionMonitor::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "VisionLinkLocalDb", VisionLinkLocalDb::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "VisionLinkSyncWorker", VisionLinkSyncWorker::instance());
    qmlRegisterSingletonInstance("Company.UI", 1, 0, "WaypointGoTo", WaypointGoTo::instance());
    qmlRegisterType<SurveyFlightParameters>("Company.UI", 1, 0, "SurveyFlightParameters");
    PpkGpsLogger::instance()->init();
    VisionLinkLocalDb::instance()->init();
    VisionLinkSyncWorker::instance()->start();
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("companyCsvLogger"), CompanyCsvLogger::instance());
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("companyFlightLogManager"), CompanyFlightLogManager::instance());
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("flightLogAnalyzer"), FlightLogAnalyzer::instance());
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("imageAcquisitionManager"), ImageAcquisitionManager::instance());
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("ppkGpsLogger"), PpkGpsLogger::instance());
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("seaSplashDetector"), SeaSplashDetector::instance());
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("companyNetworkSettings"), CompanyNetworkSettings::instance());
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("companyDataOutput"), CompanyDataOutput::instance());
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("companyPayload"), CompanyPayloadInterface::instance());
    // Chandipur-only context properties; the shared QML falls back to the legacy UI when they are undefined (Tethered)
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("iziVioCameraUi"), _vioAdapter != nullptr);
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("gremsyVio"), _vioAdapter);
    qmlEngine->rootContext()->setContextProperty(QStringLiteral("iziPipVideoMirror"), _pipVideoMirror);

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
        Fact *lowLatencyFact = videoSettings->lowLatencyMode();
        if (lowLatencyFact && !lowLatencyFact->rawValue().toBool()) {
            lowLatencyFact->setRawValue(true);
        }
        Fact *jitterLatencyFact = videoSettings->rtpJitterLatencyMs();
        if (jitterLatencyFact && jitterLatencyFact->rawValue().toUInt() > 20) {
            jitterLatencyFact->setRawValue(0);
        }
    }

    // Wire configured secondary thermal/IR stream URL to VideoManager's thermal receiver
    if (VideoManager::instance() && CompanyNetworkSettings::instance()) {
        VideoManager::instance()->setThermalVideoUrl(CompanyNetworkSettings::instance()->thermalVideoUrl());
        (void) QObject::connect(CompanyNetworkSettings::instance(), &CompanyNetworkSettings::thermalVideoUrlChanged,
                                VideoManager::instance(), &VideoManager::setThermalVideoUrl);
    }

    // Before any drone or camera connects, so the role applies from the first message
    CrewStation::instance()->start();

    if (_vioAdapter) {
        AddressBook::instance()->setCameraControl(_vioAdapter);
        // Opens the payload MAVLink link; the camera IP follows the operator-entered RTSP URL
        _vioAdapter->start();
    }

    QGuiApplication::setApplicationDisplayName(QStringLiteral("IZI GCS"));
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
            // Register root window as context property so all nested loaders and views can access mainWindow
            qmlEngine->rootContext()->setContextProperty(QStringLiteral("mainWindow"), window);

            // Connect QML engine quit and main window closing signals to guarantee the application event
            // loop terminates properly when user exits (preventing background zombie instances on Windows).
            // NOTE: We do NOT connect to QGuiApplication::lastWindowClosed because on Windows 11, display sleep/lock
            // or transient child modal closures trigger lastWindowClosed, causing premature termination at 12-15 minutes.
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
