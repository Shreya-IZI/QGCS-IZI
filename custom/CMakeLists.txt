# ============================================================================
# Company Ground Control Station - Custom Plugin & UI Overlay
# ============================================================================

message(STATUS "QGC: Adding Company Custom Plugin & UI Overlay")

# ============================================================================
# Product Build Configuration: Chandipur (Default) vs Tethered Drone GCS
# ============================================================================
option(IZI_BUILD_TETHERED "Build IZI Tethered Drone GCS instead of Chandipur GCS" OFF)

if(IZI_BUILD_TETHERED)
    message(STATUS "QGC: Configuring IZI TETHERED DRONE Product")
    add_compile_definitions(IZI_PRODUCT_TETHERED)
else()
    message(STATUS "QGC: Configuring IZI CHANDIPUR Product (Default)")
    add_compile_definitions(IZI_PRODUCT_CHANDIPUR)
endif()

# ----------------------------------------------------------------------------
# Custom QML Module
# ----------------------------------------------------------------------------
qt_add_library(CompanyUIModule STATIC)
qgc_configure_target(CompanyUIModule)

if(MSVC)
    target_compile_options(CompanyUIModule PRIVATE /bigobj)
endif()

set(COMPANY_UI_QML_FILES
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/CompanyTheme.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/CompanyTelemetry.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/ApiConfig.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/FleetSession.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/FacilityAirspaceData.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/WeatherData.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/OpenSkyData.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/OpenSkyAircraftLayer.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/FacilityAirspaceLayer.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/AirspaceZonesControl.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/HomeScreen.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/MainWindow.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/LoginView.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/TopBar.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/Sidebar.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/DashboardView.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/PrimaryFlightDisplay.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/AttitudeHorizonHUD.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/CameraPipCard.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/MapPipCard.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/FlightModePopup.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/ReadingsPanel.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/ReadingsButton.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/GimbalFovLog.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/TacticalMapView.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/SystemDiagnosticsView.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/CameraView.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/CrewStationBar.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/CrewStationSettings.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/AddressSettings.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/MapCoverageNotice.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/OfflineMapsSettings.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/VideoTimeLabel.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/VideoTimeSettings.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/ReadingsCatalog.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/ReadingSource.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/MappingPanel.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/ReadingsEditor.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/ReadingsStripItem.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/ReadingsWarnings.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/MeasureOverlay.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/MissionPlannerView.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/FlightParametersPanel.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/FlightParametersDrawer.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/MissionHealth.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/Placeholders.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/FleetManagementView.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/FlightLogsView.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/AnalyzeWorkspaceView.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/FlightAnalysisSummaryView.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/FleetAnalyticsView.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/ImageAcquisitionView.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/SettingsView.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/ParametersView.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/OnboardingGuide.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/SafetyFailsafesModal.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/PreFlightChecklistModal.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/ConnectVehicleCard.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/ConnectAnimationOverlay.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/controls/CompanyCard.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/controls/CompanyButton.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/controls/StatusBadge.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/controls/MetricTile.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/controls/IconVector.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/controls/DroneGraphic.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/controls/IziLogo.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/controls/GcsWordmark.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/controls/WheelBlocker.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/controls/GimbalControlOverlay.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/tether/TetherMonitorCard.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/settings/SettingsStyle.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/settings/SettingsSection.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/settings/SettingsSwitch.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/settings/SettingsSegment.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/settings/SettingsButton.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/settings/SettingsField.qml
)

# Set resource aliases to filename so they are cleanly accessible in QML and C++
qgc_set_qt_resource_alias(${COMPANY_UI_QML_FILES})

# Register CompanyTheme and CompanyTelemetry as QML singletons
set_source_files_properties(
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/CompanyTheme.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/CompanyTelemetry.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/ReadingsCatalog.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/settings/SettingsStyle.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/ApiConfig.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/FleetSession.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/FacilityAirspaceData.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/WeatherData.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/ui/OpenSkyData.qml
    PROPERTIES
    QT_QML_SINGLETON_TYPE TRUE
)

qt_add_qml_module(CompanyUIModule
    URI Company.UI
    VERSION 1.0
    RESOURCE_PREFIX /qml
    SOURCES
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FleetSyncManager.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FleetSyncManager.h
    QML_FILES
        ${COMPANY_UI_QML_FILES}
    NO_PLUGIN
)
target_link_libraries(CompanyUIModule PRIVATE Qt6::Network)
target_include_directories(CompanyUIModule PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)

# ----------------------------------------------------------------------------
# Custom Application Icons & Branding Resources
# ----------------------------------------------------------------------------
set(CUSTOM_ICON_ICO "${CMAKE_CURRENT_SOURCE_DIR}/deploy/windows/WindowsIZI.ico")
set(CUSTOM_ICON_PNG "${CMAKE_CURRENT_SOURCE_DIR}/res/icons/izi_icon.png")
set(CUSTOM_ICON_SVG "${CMAKE_CURRENT_SOURCE_DIR}/res/icons/izi_icon.svg")
set(CUSTOM_HERO_WORDMARK "${CMAKE_CURRENT_SOURCE_DIR}/res/icons/izi_hero_wordmark.png")
set(CUSTOM_HEADER_LOGO "${CMAKE_CURRENT_SOURCE_DIR}/res/icons/izi_header_logo.png")
set(CUSTOM_AERIAL_BG "${CMAKE_CURRENT_SOURCE_DIR}/res/images/home_aerial_bg.jpg")
set(CUSTOM_HERO_BG "${CMAKE_CURRENT_SOURCE_DIR}/res/images/home_hero_drone.png")
set(CUSTOM_CONNECT_DRONE "${CMAKE_CURRENT_SOURCE_DIR}/res/images/connect_drone.png")
set(CUSTOM_WEATHER_ICON "${CMAKE_CURRENT_SOURCE_DIR}/res/images/weather.png")

set_source_files_properties("${CUSTOM_ICON_ICO}"
    PROPERTIES QT_RESOURCE_ALIAS "qgroundcontrol.ico"
)
set_source_files_properties("${CUSTOM_ICON_PNG}"
    PROPERTIES QT_RESOURCE_ALIAS "qgroundcontrol.png"
)
set_source_files_properties("${CUSTOM_ICON_SVG}"
    PROPERTIES QT_RESOURCE_ALIAS "izi_icon.svg"
)
set_source_files_properties("${CUSTOM_HERO_WORDMARK}"
    PROPERTIES QT_RESOURCE_ALIAS "izi_hero_wordmark.png"
)
set_source_files_properties("${CUSTOM_HEADER_LOGO}"
    PROPERTIES QT_RESOURCE_ALIAS "izi_header_logo.png"
)
set_source_files_properties("${CUSTOM_AERIAL_BG}"
    PROPERTIES QT_RESOURCE_ALIAS "home_aerial_bg.jpg"
)
set_source_files_properties("${CUSTOM_HERO_BG}"
    PROPERTIES QT_RESOURCE_ALIAS "home_hero_drone.png"
)
set_source_files_properties("${CUSTOM_CONNECT_DRONE}"
    PROPERTIES QT_RESOURCE_ALIAS "connect_drone.png"
)
set_source_files_properties("${CUSTOM_WEATHER_ICON}"
    PROPERTIES QT_RESOURCE_ALIAS "weather.png"
)

qt_add_resources(${CMAKE_PROJECT_NAME} custom_app_icons
    PREFIX "/res"
    FILES
        "${CUSTOM_ICON_ICO}"
        "${CUSTOM_ICON_PNG}"
        "${CUSTOM_ICON_SVG}"
)

qt_add_resources(${CMAKE_PROJECT_NAME} custom_brand_icons
    PREFIX "/res/icons"
    FILES
        "${CUSTOM_ICON_PNG}"
        "${CUSTOM_ICON_SVG}"
        "${CUSTOM_HERO_WORDMARK}"
        "${CUSTOM_HEADER_LOGO}"
)

# Settings page typefaces (SIL Open Font License 1.1, licence texts alongside)
qt_add_resources(${CMAKE_PROJECT_NAME} custom_settings_fonts
    PREFIX "/res/fonts"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/res/fonts"
    FILES
        "${CMAKE_CURRENT_SOURCE_DIR}/res/fonts/Inter-Regular.ttf"
        "${CMAKE_CURRENT_SOURCE_DIR}/res/fonts/Inter-Medium.ttf"
        "${CMAKE_CURRENT_SOURCE_DIR}/res/fonts/Inter-SemiBold.ttf"
        "${CMAKE_CURRENT_SOURCE_DIR}/res/fonts/Inter-Bold.ttf"
        "${CMAKE_CURRENT_SOURCE_DIR}/res/fonts/JetBrainsMono-Regular.ttf"
        "${CMAKE_CURRENT_SOURCE_DIR}/res/fonts/JetBrainsMono-Medium.ttf"
        "${CMAKE_CURRENT_SOURCE_DIR}/res/fonts/JetBrainsMono-Bold.ttf"
)

qt_add_resources(${CMAKE_PROJECT_NAME} custom_brand_images
    PREFIX "/res/images"
    FILES
        "${CUSTOM_AERIAL_BG}"
        "${CUSTOM_HERO_BG}"
        "${CUSTOM_CONNECT_DRONE}"
        "${CUSTOM_WEATHER_ICON}"
)

# ----------------------------------------------------------------------------
# Custom QML Core Overrides (Fact Controls & Vehicle Setup)
# ----------------------------------------------------------------------------
set(CUSTOM_FACT_TEXT_FIELD_SLIDER "${CMAKE_CURRENT_SOURCE_DIR}/ui/overrides/FactTextFieldSlider.qml")
set(CUSTOM_SAFETY_COMPONENT "${CMAKE_CURRENT_SOURCE_DIR}/ui/overrides/SafetyComponent.qml")
set(CUSTOM_APM_SAFETY_SUMMARY "${CMAKE_CURRENT_SOURCE_DIR}/ui/overrides/APMFlightSafetyComponentSummary.qml")
set(CUSTOM_VEHICLE_CONFIG_VIEW "${CMAKE_CURRENT_SOURCE_DIR}/ui/overrides/VehicleConfigView.qml")

set_source_files_properties("${CUSTOM_FACT_TEXT_FIELD_SLIDER}"
    PROPERTIES QT_RESOURCE_ALIAS "QGroundControl/FactControls/FactTextFieldSlider.qml"
)
set_source_files_properties("${CUSTOM_SAFETY_COMPONENT}"
    PROPERTIES QT_RESOURCE_ALIAS "QGroundControl/AutoPilotPlugins/PX4/SafetyComponent.qml"
)
set_source_files_properties("${CUSTOM_APM_SAFETY_SUMMARY}"
    PROPERTIES QT_RESOURCE_ALIAS "QGroundControl/AutoPilotPlugins/APM/APMFlightSafetyComponentSummary.qml"
)
set_source_files_properties("${CUSTOM_VEHICLE_CONFIG_VIEW}"
    PROPERTIES QT_RESOURCE_ALIAS "QGroundControl/VehicleSetup/VehicleConfigView.qml"
)

qt_add_resources(${CMAKE_PROJECT_NAME} custom_qml_core_overrides
    PREFIX "/qml"
    FILES
        "${CUSTOM_FACT_TEXT_FIELD_SLIDER}"
        "${CUSTOM_SAFETY_COMPONENT}"
        "${CUSTOM_APM_SAFETY_SUMMARY}"
        "${CUSTOM_VEHICLE_CONFIG_VIEW}"
)

# ----------------------------------------------------------------------------
# Custom Plugin Sources & Configuration (Switchable by IZI_BUILD_TETHERED)
# ----------------------------------------------------------------------------
set(CUSTOM_COMMON_SOURCES
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CustomOptions.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CustomOptions.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CompanyCsvLogger.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CompanyCsvLogger.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CompanyNetworkSettings.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CompanyNetworkSettings.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CompanyPayloadInterface.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CompanyPayloadInterface.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CompanyFlightLogManager.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CompanyFlightLogManager.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlightLogAnalyzer.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlightLogAnalyzer.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/ImageAcquisitionManager.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/ImageAcquisitionManager.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/LensCalibration.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/LensCalibration.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CameraGeometry.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CameraGeometry.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/ChangeDetector.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/ChangeDetector.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/ChangeFinder.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/ChangeFinder.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/SeaSplashDetector.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/SeaSplashDetector.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/SmallSplashFinder.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/SmallSplashFinder.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/SplashDataset.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/SplashDataset.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/PpkGpsLogger.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/PpkGpsLogger.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/SurveyFlightParameters.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/SurveyFlightParameters.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/VehicleMissionMonitor.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/VehicleMissionMonitor.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/TargetLocator.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/TargetLocator.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/VideoFrameImage.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/AddressBook.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/AddressBook.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/GeoTiff.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/GeoTiff.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/MissionReport.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/MissionReport.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/OfflineMaps.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/OfflineMaps.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/StampedVideo.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/StampedVideo.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/VideoTimestamps.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/VideoTimestamps.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CrewStation.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CrewStation.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CoordinateDisplay.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CoordinateDisplay.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/ReadingsLayout.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/ReadingsLayout.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/MappingController.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/MappingController.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/StationMessagePolicy.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/StationMessagePolicy.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/WaypointGoTo.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/WaypointGoTo.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/VisionLinkLocalDb.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/VisionLinkLocalDb.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/VisionLinkSyncWorker.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/VisionLinkSyncWorker.h
)

if(IZI_BUILD_TETHERED)
    set(CUSTOM_SOURCES
        ${CUSTOM_COMMON_SOURCES}
        ${CMAKE_CURRENT_SOURCE_DIR}/src/tether/TetherPlugin.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/tether/TetherPlugin.h
        ${CMAKE_CURRENT_SOURCE_DIR}/src/tether/TetherOptions.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/tether/TetherOptions.h
        ${CMAKE_CURRENT_SOURCE_DIR}/src/tether/SafeTManager.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/tether/SafeTManager.h
        ${CMAKE_CURRENT_SOURCE_DIR}/src/tether/SafeTTransport.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/tether/SafeTTransport.h
        ${CMAKE_CURRENT_SOURCE_DIR}/src/tether/A10trPayloadAdapter.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/tether/A10trPayloadAdapter.h
        PARENT_SCOPE
    )
    set(CUSTOM_DEFINITIONS
        QGC_CUSTOM_BUILD
        CUSTOMHEADER="tether/TetherPlugin.h"
        CUSTOMCLASS=TetherPlugin
        PARENT_SCOPE
    )
else()
    set(CUSTOM_SOURCES
        ${CUSTOM_COMMON_SOURCES}
        ${CMAKE_CURRENT_SOURCE_DIR}/src/CustomPlugin.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/CustomPlugin.h
        ${CMAKE_CURRENT_SOURCE_DIR}/src/CompanyDataOutput.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/CompanyDataOutput.h
        ${CMAKE_CURRENT_SOURCE_DIR}/src/SimulatedPayloadAdapter.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/SimulatedPayloadAdapter.h
        ${CMAKE_CURRENT_SOURCE_DIR}/src/GremsyVioLink.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/GremsyVioLink.h
        ${CMAKE_CURRENT_SOURCE_DIR}/src/GremsyVioPayloadAdapter.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/GremsyVioPayloadAdapter.h
        ${CMAKE_CURRENT_SOURCE_DIR}/src/VideoFrameMirror.h
        PARENT_SCOPE
    )
    set(CUSTOM_DEFINITIONS
        QGC_CUSTOM_BUILD
        CUSTOMHEADER="CustomPlugin.h"
        CUSTOMCLASS=CustomPlugin
        PARENT_SCOPE
    )
endif()

set(CUSTOM_LIBRARIES
    CompanyUIModule
    GeographicLib::GeographicLib
    PARENT_SCOPE
)

set(CUSTOM_INCLUDE_DIRECTORIES
    ${CMAKE_CURRENT_SOURCE_DIR}/src
    ${CMAKE_CURRENT_SOURCE_DIR}/src/tether
    PARENT_SCOPE
)

set(CUSTOM_QT_COMPONENTS
    Core
    Quick
    Qml
    Network
    Sql
    PARENT_SCOPE
)

# Bundle pre-seeded offline map cache when staged in the build tree (for air-gapped installs)
if(EXISTS "${CMAKE_BINARY_DIR}/offline_maps/qgcMapCache.db")
    install(
        FILES "${CMAKE_BINARY_DIR}/offline_maps/qgcMapCache.db"
        DESTINATION "${CMAKE_INSTALL_DATADIR}/maps"
        COMPONENT Runtime
    )
endif()
