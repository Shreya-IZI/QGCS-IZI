#include "CompanyNetworkSettings.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QSettings>
#include <QtNetwork/QAbstractSocket>
#include <QtNetwork/QHostAddress>
#include <QtNetwork/QNetworkInterface>

#include <cmath>

#include "MavlinkSettings.h"
#include "MultiVehicleManager.h"
#include "NTRIPManager.h"
#include "NTRIPSettings.h"
#include "QGCLoggingCategory.h"
#include "QGCMapEngineManager.h"
#include "QGCNetworkHelper.h"
#include "RTCMMavlink.h"
#include "SettingsManager.h"
#include "TCPLink.h"
#include "Vehicle.h"
#include "VehicleLinkManager.h"

QGC_LOGGING_CATEGORY(CompanyNetworkSettingsLog, "Company.NetworkSettings")

namespace {
constexpr double kHighWindMinMs = 5.0;
constexpr double kHighWindDefaultMs = 15.0;
constexpr double kHighWindMaxMs = 25.0;
}  // namespace

Q_APPLICATION_STATIC(CompanyNetworkSettings, _companyNetworkSettingsInstance);

CompanyNetworkSettings *CompanyNetworkSettings::instance()
{
    return _companyNetworkSettingsInstance();
}

CompanyNetworkSettings::CompanyNetworkSettings(QObject *parent)
    : QObject(parent)
{
    (void) connect(&_rtkTcpSocket, &QTcpSocket::connected, this, &CompanyNetworkSettings::_onRtkTcpConnected);
    (void) connect(&_rtkTcpSocket, &QTcpSocket::disconnected, this, &CompanyNetworkSettings::_onRtkTcpDisconnected);
    (void) connect(&_rtkTcpSocket, &QTcpSocket::readyRead, this, &CompanyNetworkSettings::_onRtkTcpReadyRead);
    (void) connect(&_rtkTcpSocket, &QTcpSocket::errorOccurred, this, &CompanyNetworkSettings::_onRtkTcpError);

    loadSettings();
    qCDebug(CompanyNetworkSettingsLog) << "CompanyNetworkSettings initialized";
}

void CompanyNetworkSettings::initDroneHostTracking()
{
    (void) connect(MultiVehicleManager::instance(), &MultiVehicleManager::activeVehicleChanged,
                   this, &CompanyNetworkSettings::_updateDroneTcpHost, Qt::UniqueConnection);
    _updateDroneTcpHost();
}

void CompanyNetworkSettings::_updateDroneTcpHost()
{
    QString host;
    Vehicle *const vehicle = MultiVehicleManager::instance()->activeVehicle();
    if (vehicle && vehicle->vehicleLinkManager()) {
        VehicleLinkManager *const vehicleLinks = vehicle->vehicleLinkManager();
        (void) connect(vehicleLinks, &VehicleLinkManager::primaryLinkChanged,
                       this, &CompanyNetworkSettings::_updateDroneTcpHost, Qt::UniqueConnection);
        const SharedLinkInterfacePtr link = vehicleLinks->primaryLink().lock();
        const TCPConfiguration *const config = link ? qobject_cast<const TCPConfiguration*>(link->linkConfiguration().get()) : nullptr;
        if (config) {
            host = config->host();
        }
    }
    if (_droneTcpHost != host) {
        _droneTcpHost = host;
        emit droneTcpHostChanged(_droneTcpHost);
    }
    _applyDroneHostToRtkBase();
}

void CompanyNetworkSettings::_applyDroneHostToRtkBase()
{
    // Without a TCP drone the last address stays, so the base link survives a drone reconnect
    if (_rtkBaseUsesDroneIp && !_droneTcpHost.isEmpty()) {
        SettingsManager::instance()->ntripSettings()->ntripServerHostAddress()->setRawValue(_droneTcpHost);
    }
}

void CompanyNetworkSettings::setRtkBaseUsesDroneIp(bool enabled)
{
    if (_rtkBaseUsesDroneIp != enabled) {
        _rtkBaseUsesDroneIp = enabled;
        emit rtkBaseUsesDroneIpChanged(_rtkBaseUsesDroneIp);
        saveSettings();
        _applyDroneHostToRtkBase();
    }
}

QString CompanyNetworkSettings::pmddlStatusText() const
{
    if (_pmddlLinkMode == QStringLiteral("DISABLED")) {
        return QStringLiteral("LINK DISABLED");
    }
    if (_pmddlRemoteIP.isEmpty() || !isValidIPv4(_pmddlRemoteIP)) {
        return QStringLiteral("UNCONFIGURED");
    }
    return QStringLiteral("STANDBY (READY)");
}

bool CompanyNetworkSettings::isValidIPv4(const QString &ip) const
{
    if (ip.isEmpty()) {
        return false;
    }
    QHostAddress addr;
    if (addr.setAddress(ip)) {
        return addr.protocol() == QAbstractSocket::IPv4Protocol;
    }
    return false;
}

bool CompanyNetworkSettings::isValidPort(int port) const
{
    return port >= 1 && port <= 65535;
}

bool CompanyNetworkSettings::isValidHost(const QString &host) const
{
    if (host.isEmpty()) {
        return false;
    }
    if (isValidIPv4(host)) {
        return true;
    }
    // Hostname regex (e.g. localhost, drone-relay.local)
    static const QRegularExpression hostRegex(
        QStringLiteral("^[a-zA-Z0-9]([a-zA-Z0-9\\-]{0,61}[a-zA-Z0-9])?(\\.[a-zA-Z0-9]([a-zA-Z0-9\\-]{0,61}[a-zA-Z0-9])?)*$")
    );
    return hostRegex.match(host).hasMatch();
}

void CompanyNetworkSettings::setThermalVideoUrl(const QString &url)
{
    if (_thermalVideoUrl != url) {
        _thermalVideoUrl = url;
        emit thermalVideoUrlChanged(_thermalVideoUrl);
        saveSettings();
    }
}

void CompanyNetworkSettings::setEoVideoUrl(const QString &url)
{
    if (_eoVideoUrl != url) {
        _eoVideoUrl = url;
        emit eoVideoUrlChanged(_eoVideoUrl);
        saveSettings();
    }
}

void CompanyNetworkSettings::setIrVideoUrl(const QString &url)
{
    if (_irVideoUrl != url) {
        _irVideoUrl = url;
        emit irVideoUrlChanged(_irVideoUrl);
        saveSettings();
    }
}

void CompanyNetworkSettings::setSelectedCameraFeed(const QString &feed)
{
    if (_selectedCameraFeed != feed) {
        _selectedCameraFeed = feed;
        emit selectedCameraFeedChanged(_selectedCameraFeed);
        saveSettings();
    }
}

void CompanyNetworkSettings::setThermalVideoPort(int port)
{
    if (isValidPort(port) && _thermalVideoPort != port) {
        _thermalVideoPort = port;
        emit thermalVideoPortChanged(_thermalVideoPort);
        saveSettings();
    }
}

void CompanyNetworkSettings::setThermalVideoType(const QString &type)
{
    if (_thermalVideoType != type) {
        _thermalVideoType = type;
        emit thermalVideoTypeChanged(_thermalVideoType);
        saveSettings();
    }
}

void CompanyNetworkSettings::setUdpTelemetryEnabled(bool enabled)
{
    if (_udpTelemetryEnabled != enabled) {
        _udpTelemetryEnabled = enabled;
        emit udpTelemetryEnabledChanged(_udpTelemetryEnabled);
        _syncWithQGCSettings();
        saveSettings();
    }
}

void CompanyNetworkSettings::setUdpTelemetryDestIP(const QString &ip)
{
    if (_udpTelemetryDestIP != ip) {
        _udpTelemetryDestIP = ip;
        emit udpTelemetryDestIPChanged(_udpTelemetryDestIP);
        _syncWithQGCSettings();
        saveSettings();
    }
}

void CompanyNetworkSettings::setUdpTelemetryDestPort(int port)
{
    if (isValidPort(port) && _udpTelemetryDestPort != port) {
        _udpTelemetryDestPort = port;
        emit udpTelemetryDestPortChanged(_udpTelemetryDestPort);
        _syncWithQGCSettings();
        saveSettings();
    }
}

void CompanyNetworkSettings::setUdpTelemetryRateHz(int rateHz)
{
    if (rateHz < 1) rateHz = 1;
    if (rateHz > 50) rateHz = 50;
    if (_udpTelemetryRateHz != rateHz) {
        _udpTelemetryRateHz = rateHz;
        emit udpTelemetryRateHzChanged(_udpTelemetryRateHz);
        saveSettings();
    }
}

void CompanyNetworkSettings::setPmddlLinkMode(const QString &mode)
{
    if (_pmddlLinkMode != mode) {
        _pmddlLinkMode = mode;
        emit pmddlLinkModeChanged(_pmddlLinkMode);
        emit pmddlStatusTextChanged();
        saveSettings();
    }
}

void CompanyNetworkSettings::setPmddlRemoteIP(const QString &ip)
{
    if (_pmddlRemoteIP != ip) {
        _pmddlRemoteIP = ip;
        emit pmddlRemoteIPChanged(_pmddlRemoteIP);
        emit pmddlStatusTextChanged();
        saveSettings();
    }
}

void CompanyNetworkSettings::setPmddlDataPort(int port)
{
    if (isValidPort(port) && _pmddlDataPort != port) {
        _pmddlDataPort = port;
        emit pmddlDataPortChanged(_pmddlDataPort);
        saveSettings();
    }
}

void CompanyNetworkSettings::setPmddlEncryptEnabled(bool enabled)
{
    if (_pmddlEncryptEnabled != enabled) {
        _pmddlEncryptEnabled = enabled;
        emit pmddlEncryptEnabledChanged(_pmddlEncryptEnabled);
        saveSettings();
    }
}

void CompanyNetworkSettings::setEthernetLogEnabled(bool enabled)
{
    if (_ethernetLogEnabled != enabled) {
        _ethernetLogEnabled = enabled;
        emit ethernetLogEnabledChanged(_ethernetLogEnabled);
        saveSettings();
    }
}

void CompanyNetworkSettings::setEthernetLogDroneIP(const QString &ip)
{
    const QString trimmed = ip.trimmed();
    if ((isValidIPv4(trimmed) || isValidHost(trimmed)) && _ethernetLogDroneIP != trimmed) {
        _ethernetLogDroneIP = trimmed;
        emit ethernetLogDroneIPChanged(_ethernetLogDroneIP);
        saveSettings();
    }
}

void CompanyNetworkSettings::setEthernetLogPort(int port)
{
    if (isValidPort(port) && _ethernetLogPort != port) {
        _ethernetLogPort = port;
        emit ethernetLogPortChanged(_ethernetLogPort);
        saveSettings();
    }
}

void CompanyNetworkSettings::setEthernetLogHttpPort(int port)
{
    if (isValidPort(port) && _ethernetLogHttpPort != port) {
        _ethernetLogHttpPort = port;
        emit ethernetLogHttpPortChanged(_ethernetLogHttpPort);
        saveSettings();
    }
}

void CompanyNetworkSettings::setEthernetLogProtocol(const QString &protocol)
{
    if (_ethernetLogProtocol != protocol) {
        _ethernetLogProtocol = protocol;
        emit ethernetLogProtocolChanged(_ethernetLogProtocol);
        saveSettings();
    }
}

void CompanyNetworkSettings::setEthernetLogAutoOffload(bool autoOffload)
{
    if (_ethernetLogAutoOffload != autoOffload) {
        _ethernetLogAutoOffload = autoOffload;
        emit ethernetLogAutoOffloadChanged(_ethernetLogAutoOffload);
        saveSettings();
    }
}

void CompanyNetworkSettings::_syncWithQGCSettings()
{
    // Note: Do not mutate core QGC forwardMavlink Fact here because it has
    // rebootRequired=true, which triggers a blocking modal restart dialog.
    // CompanyDataOutput operates dynamically and independently with real-time rate governance.
}

void CompanyNetworkSettings::loadSettings()
{
    QSettings settings;

    // Thermal Video (Secondary IR / Thermal Stream Default)
    settings.beginGroup(QStringLiteral("Company_ThermalVideo"));
    _thermalVideoUrl  = settings.value(QStringLiteral("url"), QStringLiteral("rtsp://192.168.144.240:554/stream=1")).toString();
    _thermalVideoPort = settings.value(QStringLiteral("port"), 554).toInt();
    _thermalVideoType = settings.value(QStringLiteral("type"), QStringLiteral("RTSP")).toString();
    settings.endGroup();

    // Multi-Camera Payload Video (Dual Stream Defaults)
    settings.beginGroup(QStringLiteral("Company_MultiCamera"));
    _eoVideoUrl         = settings.value(QStringLiteral("eoVideoUrl"), QStringLiteral("rtsp://192.168.144.240:554/stream=0")).toString();
    _irVideoUrl         = settings.value(QStringLiteral("irVideoUrl"), QStringLiteral("rtsp://192.168.144.240:554/stream=1")).toString();
    _selectedCameraFeed = settings.value(QStringLiteral("selectedFeed"), QStringLiteral("EO")).toString();
    settings.endGroup();

    // UDP Telemetry Broadcast
    settings.beginGroup(QStringLiteral("Company_UdpTelemetry"));
    _udpTelemetryEnabled  = settings.contains(QStringLiteral("enabled")) ? settings.value(QStringLiteral("enabled")).toBool() : false;
    _udpTelemetryDestIP   = settings.contains(QStringLiteral("destinationIP")) ? settings.value(QStringLiteral("destinationIP")).toString() : settings.value(QStringLiteral("destinationip"), QStringLiteral("127.0.0.1")).toString();
    _udpTelemetryDestPort = settings.contains(QStringLiteral("destinationPort")) ? settings.value(QStringLiteral("destinationPort")).toInt() : settings.value(QStringLiteral("destinationport"), 14445).toInt();
    _udpTelemetryRateHz   = settings.contains(QStringLiteral("rateHz")) ? settings.value(QStringLiteral("rateHz")).toInt() : settings.value(QStringLiteral("ratehz"), 5).toInt();
    settings.endGroup();

    // PMDDL Interface Boundaries
    settings.beginGroup(QStringLiteral("Company_PMDDL"));
    _pmddlLinkMode       = settings.contains(QStringLiteral("linkMode")) ? settings.value(QStringLiteral("linkMode")).toString() : settings.value(QStringLiteral("linkmode"), QStringLiteral("STANDBY")).toString();
    _pmddlRemoteIP       = settings.contains(QStringLiteral("remoteIP")) ? settings.value(QStringLiteral("remoteIP")).toString() : settings.value(QStringLiteral("remoteip"), QStringLiteral("192.168.1.10")).toString();
    _pmddlDataPort       = settings.contains(QStringLiteral("dataPort")) ? settings.value(QStringLiteral("dataPort")).toInt() : settings.value(QStringLiteral("dataport"), 14555).toInt();
    _pmddlEncryptEnabled = settings.contains(QStringLiteral("encryptionEnabled")) ? settings.value(QStringLiteral("encryptionEnabled")).toBool() : settings.value(QStringLiteral("encryptionenabled"), false).toBool();
    settings.endGroup();

    // High-Speed Ethernet Log & Payload Offload
    settings.beginGroup(QStringLiteral("Company_EthernetLog"));
    _ethernetLogEnabled     = settings.contains(QStringLiteral("enabled")) ? settings.value(QStringLiteral("enabled")).toBool() : true;
    _ethernetLogDroneIP     = settings.contains(QStringLiteral("droneIP")) ? settings.value(QStringLiteral("droneIP")).toString() : QStringLiteral("192.168.168.2");
    _ethernetLogPort        = settings.contains(QStringLiteral("port")) ? settings.value(QStringLiteral("port")).toInt() : 14550;
    _ethernetLogHttpPort    = settings.contains(QStringLiteral("httpPort")) ? settings.value(QStringLiteral("httpPort")).toInt() : 8080;
    _ethernetLogProtocol    = settings.contains(QStringLiteral("protocol")) ? settings.value(QStringLiteral("protocol")).toString() : QStringLiteral("MAVLink FTP (UDP)");
    _ethernetLogAutoOffload = settings.contains(QStringLiteral("autoOffload")) ? settings.value(QStringLiteral("autoOffload")).toBool() : true;
    _ethernetIpMode         = settings.contains(QStringLiteral("ipMode")) ? settings.value(QStringLiteral("ipMode")).toString() : QStringLiteral("DHCP / Hostname");
    _ethernetStaticIpApproved = settings.contains(QStringLiteral("staticIpApproved")) ? settings.value(QStringLiteral("staticIpApproved")).toBool() : false;
    settings.endGroup();

    // Air-Gapped / Strict Offline-Only Mode (default ON for no-internet GCS operation)
    settings.beginGroup(QStringLiteral("Company_OfflineMode"));
    // A key of its own: "offlineOnlyMode" of earlier versions did not block everything
    _offlineOnlyMode = settings.value(QStringLiteral("internetLock"), true).toBool();
    settings.endGroup();
    QGCNetworkHelper::setOfflineOnlyMode(_offlineOnlyMode);

    // RTK / PPK Network Base Station
    settings.beginGroup(QStringLiteral("Company_RtkBase"));
    _rtkBaseUsesDroneIp = settings.value(QStringLiteral("usesDroneIp"), false).toBool();
    settings.endGroup();

    // Safety — Automatic Mission GeoFence
    settings.beginGroup(QStringLiteral("Company_Safety"));
    _geoFenceEnabled = settings.contains(QStringLiteral("geoFenceEnabled"))
        ? settings.value(QStringLiteral("geoFenceEnabled")).toBool()
        : false;
    _geoFenceDiameterM = settings.contains(QStringLiteral("geoFenceDiameterM"))
        ? qBound(20.0, settings.value(QStringLiteral("geoFenceDiameterM")).toDouble(), 50000.0)
        : 500.0;
    _highWindRtlEnabled = settings.value(QStringLiteral("highWindRtlEnabled"), true).toBool();
    const double highWindLimitMs = settings.value(QStringLiteral("highWindLimitMs"), kHighWindDefaultMs).toDouble();
    _highWindLimitMs = std::isfinite(highWindLimitMs) ? qBound(kHighWindMinMs, highWindLimitMs, kHighWindMaxMs)
                                                      : kHighWindDefaultMs;
    settings.endGroup();

    // RTK TCP Injection
    settings.beginGroup(QStringLiteral("Company_RtkTcp"));
    _rtkTcpHost = settings.value(QStringLiteral("host"), QStringLiteral("127.0.0.1")).toString();
    _rtkTcpPort = settings.value(QStringLiteral("port"), 2101).toInt();
    settings.endGroup();
    emit rtkTcpChanged();

    emit thermalVideoUrlChanged(_thermalVideoUrl);
    emit thermalVideoPortChanged(_thermalVideoPort);
    emit thermalVideoTypeChanged(_thermalVideoType);

    emit eoVideoUrlChanged(_eoVideoUrl);
    emit irVideoUrlChanged(_irVideoUrl);
    emit selectedCameraFeedChanged(_selectedCameraFeed);

    emit udpTelemetryEnabledChanged(_udpTelemetryEnabled);
    emit udpTelemetryDestIPChanged(_udpTelemetryDestIP);
    emit udpTelemetryDestPortChanged(_udpTelemetryDestPort);
    emit udpTelemetryRateHzChanged(_udpTelemetryRateHz);

    emit pmddlLinkModeChanged(_pmddlLinkMode);
    emit pmddlRemoteIPChanged(_pmddlRemoteIP);
    emit pmddlDataPortChanged(_pmddlDataPort);
    emit pmddlEncryptEnabledChanged(_pmddlEncryptEnabled);
    emit pmddlStatusTextChanged();

    emit ethernetLogEnabledChanged(_ethernetLogEnabled);
    emit ethernetLogDroneIPChanged(_ethernetLogDroneIP);
    emit ethernetLogPortChanged(_ethernetLogPort);
    emit ethernetLogHttpPortChanged(_ethernetLogHttpPort);
    emit ethernetLogProtocolChanged(_ethernetLogProtocol);
    emit ethernetLogAutoOffloadChanged(_ethernetLogAutoOffload);
    emit ethernetIpModeChanged(_ethernetIpMode);
    emit ethernetStaticIpApprovedChanged(_ethernetStaticIpApproved);
    emit offlineOnlyModeChanged(_offlineOnlyMode);
    emit rtkBaseUsesDroneIpChanged(_rtkBaseUsesDroneIp);
    emit geoFenceEnabledChanged(_geoFenceEnabled);
    emit geoFenceDiameterMChanged(_geoFenceDiameterM);
    emit highWindChanged();

    qCDebug(CompanyNetworkSettingsLog) << "Loaded CompanyNetworkSettings from QSettings";
}

void CompanyNetworkSettings::saveSettings()
{
    QSettings settings;

    // Thermal Video
    settings.beginGroup(QStringLiteral("Company_ThermalVideo"));
    settings.setValue(QStringLiteral("url"), _thermalVideoUrl);
    settings.setValue(QStringLiteral("port"), _thermalVideoPort);
    settings.setValue(QStringLiteral("type"), _thermalVideoType);
    settings.endGroup();

    // Multi-Camera Payload Video
    settings.beginGroup(QStringLiteral("Company_MultiCamera"));
    settings.setValue(QStringLiteral("eoVideoUrl"), _eoVideoUrl);
    settings.setValue(QStringLiteral("irVideoUrl"), _irVideoUrl);
    settings.setValue(QStringLiteral("selectedFeed"), _selectedCameraFeed);
    settings.endGroup();

    // UDP Telemetry Broadcast
    settings.beginGroup(QStringLiteral("Company_UdpTelemetry"));
    settings.setValue(QStringLiteral("enabled"), _udpTelemetryEnabled);
    settings.setValue(QStringLiteral("destinationIP"), _udpTelemetryDestIP);
    settings.setValue(QStringLiteral("destinationPort"), _udpTelemetryDestPort);
    settings.setValue(QStringLiteral("rateHz"), _udpTelemetryRateHz);
    settings.endGroup();

    // PMDDL Interface Boundaries
    settings.beginGroup(QStringLiteral("Company_PMDDL"));
    settings.setValue(QStringLiteral("linkMode"), _pmddlLinkMode);
    settings.setValue(QStringLiteral("remoteIP"), _pmddlRemoteIP);
    settings.setValue(QStringLiteral("dataPort"), _pmddlDataPort);
    settings.setValue(QStringLiteral("encryptionEnabled"), _pmddlEncryptEnabled);
    settings.endGroup();

    // RTK TCP Injection
    settings.beginGroup(QStringLiteral("Company_RtkTcp"));
    settings.setValue(QStringLiteral("host"), _rtkTcpHost);
    settings.setValue(QStringLiteral("port"), _rtkTcpPort);
    settings.endGroup();

    // High-Speed Ethernet Log & Payload Offload
    settings.beginGroup(QStringLiteral("Company_EthernetLog"));
    settings.setValue(QStringLiteral("enabled"), _ethernetLogEnabled);
    settings.setValue(QStringLiteral("droneIP"), _ethernetLogDroneIP);
    settings.setValue(QStringLiteral("port"), _ethernetLogPort);
    settings.setValue(QStringLiteral("httpPort"), _ethernetLogHttpPort);
    settings.setValue(QStringLiteral("protocol"), _ethernetLogProtocol);
    settings.setValue(QStringLiteral("autoOffload"), _ethernetLogAutoOffload);
    settings.setValue(QStringLiteral("ipMode"), _ethernetIpMode);
    settings.setValue(QStringLiteral("staticIpApproved"), _ethernetStaticIpApproved);
    settings.endGroup();

    // Air-Gapped / Strict Offline-Only Mode
    settings.beginGroup(QStringLiteral("Company_OfflineMode"));
    settings.setValue(QStringLiteral("internetLock"), _offlineOnlyMode);
    settings.endGroup();

    // RTK / PPK Network Base Station
    settings.beginGroup(QStringLiteral("Company_RtkBase"));
    settings.setValue(QStringLiteral("usesDroneIp"), _rtkBaseUsesDroneIp);
    settings.endGroup();

    // Safety — Automatic Mission GeoFence
    settings.beginGroup(QStringLiteral("Company_Safety"));
    settings.setValue(QStringLiteral("geoFenceEnabled"), _geoFenceEnabled);
    settings.setValue(QStringLiteral("geoFenceDiameterM"), _geoFenceDiameterM);
    settings.setValue(QStringLiteral("highWindRtlEnabled"), _highWindRtlEnabled);
    settings.setValue(QStringLiteral("highWindLimitMs"), _highWindLimitMs);
    settings.endGroup();

    settings.sync();
    qCDebug(CompanyNetworkSettingsLog) << "Saved CompanyNetworkSettings to QSettings";
}

void CompanyNetworkSettings::setRtkTcpHost(const QString &host)
{
    const QString trimmed = host.trimmed();
    if (_rtkTcpHost != trimmed) {
        _rtkTcpHost = trimmed;
        saveSettings();
        emit rtkTcpChanged();
    }
}

void CompanyNetworkSettings::setRtkTcpPort(int port)
{
    if (isValidPort(port) && (_rtkTcpPort != port)) {
        _rtkTcpPort = port;
        saveSettings();
        emit rtkTcpChanged();
    }
}

void CompanyNetworkSettings::connectRtkTcp(const QString &host, int port)
{
    const QString targetHost = host.trimmed().isEmpty() ? _rtkTcpHost : host.trimmed();
    const int targetPort = (port > 0 && port <= 65535) ? port : _rtkTcpPort;

    if (!isValidHost(targetHost) || !isValidPort(targetPort)) {
        _rtkTcpStatus = QStringLiteral("INVALID HOST OR PORT");
        emit rtkTcpStateChanged();
        return;
    }

    if (_rtkTcpHost != targetHost || _rtkTcpPort != targetPort) {
        _rtkTcpHost = targetHost;
        _rtkTcpPort = targetPort;
        saveSettings();
        emit rtkTcpChanged();
    }

    _rtkTcpSocket.abort();
    _rtkTcpConnected = false;
    _rtkTcpBytesInjected = 0;
    _rtkTcpStatus = QStringLiteral("CONNECTING TO %1:%2...").arg(targetHost).arg(targetPort);
    emit rtkTcpStateChanged();
    emit rtkTcpStatsChanged();

    _rtkTcpSocket.connectToHost(targetHost, static_cast<quint16>(targetPort));
}

void CompanyNetworkSettings::disconnectRtkTcp()
{
    _rtkTcpSocket.disconnectFromHost();
    if (_rtkTcpSocket.state() != QAbstractSocket::UnconnectedState) {
        _rtkTcpSocket.abort();
    }
    _rtkTcpConnected = false;
    _rtkTcpStatus = QStringLiteral("DISCONNECTED");
    emit rtkTcpStateChanged();
}

void CompanyNetworkSettings::_onRtkTcpConnected()
{
    _rtkTcpConnected = true;
    _rtkTcpStatus = QStringLiteral("CONNECTED (%1:%2)").arg(_rtkTcpHost).arg(_rtkTcpPort);
    emit rtkTcpStateChanged();
}

void CompanyNetworkSettings::_onRtkTcpDisconnected()
{
    _rtkTcpConnected = false;
    _rtkTcpStatus = QStringLiteral("DISCONNECTED");
    emit rtkTcpStateChanged();
}

void CompanyNetworkSettings::_onRtkTcpReadyRead()
{
    const QByteArray data = _rtkTcpSocket.readAll();
    if (data.isEmpty()) {
        return;
    }

    NTRIPManager *ntrip = NTRIPManager::instance();
    RTCMMavlink *rtcm = ntrip ? ntrip->rtcmMavlink() : nullptr;
    if (!rtcm) {
        return;
    }

    constexpr qsizetype maxChunk = RTCMMavlink::kMaxAssembledLen;
    for (qsizetype offset = 0; offset < data.size(); offset += maxChunk) {
        rtcm->RTCMDataUpdate(data.mid(offset, maxChunk));
    }

    _rtkTcpBytesInjected += static_cast<quint64>(data.size());
    emit rtkTcpStatsChanged();
}

void CompanyNetworkSettings::_onRtkTcpError(QAbstractSocket::SocketError)
{
    _rtkTcpConnected = false;
    _rtkTcpStatus = QStringLiteral("ERROR: %1").arg(_rtkTcpSocket.errorString());
    emit rtkTcpStateChanged();
}

void CompanyNetworkSettings::setEthernetIpMode(const QString &mode)
{
    if (_ethernetIpMode != mode && !mode.isEmpty()) {
        _ethernetIpMode = mode;
        emit ethernetIpModeChanged(_ethernetIpMode);
        saveSettings();
    }
}

void CompanyNetworkSettings::setEthernetStaticIpApproved(bool approved)
{
    if (_ethernetStaticIpApproved != approved) {
        _ethernetStaticIpApproved = approved;
        emit ethernetStaticIpApprovedChanged(_ethernetStaticIpApproved);
        saveSettings();
    }
}

QString CompanyNetworkSettings::checkIpConflict(const QString &ip) const
{
    const QString trimmed = ip.trimmed();
    if (!isValidIPv4(trimmed)) {
        return QString();
    }
    const QHostAddress target(trimmed);
    const QList<QNetworkInterface> ifaces = QNetworkInterface::allInterfaces();
    for (const QNetworkInterface &iface : ifaces) {
        for (const QNetworkAddressEntry &entry : iface.addressEntries()) {
            if (entry.ip().protocol() == QAbstractSocket::IPv4Protocol && entry.ip() == target) {
                return tr("IP conflict: %1 is already assigned to local GCS interface %2.")
                    .arg(trimmed, iface.humanReadableName());
            }
        }
    }
    return QString();
}

QVariantList CompanyNetworkSettings::blockedHosts() const
{
    QVariantList list;
    for (const QGCNetworkHelper::BlockedHost& entry : QGCNetworkHelper::blockedHosts()) {
        list.append(QVariantMap{{QStringLiteral("host"), entry.host},
                                {QStringLiteral("count"), entry.count},
                                {QStringLiteral("last"), entry.last.toString(QStringLiteral("HH:mm:ss"))}});
    }
    return list;
}

void CompanyNetworkSettings::setOfflineOnlyMode(bool enabled)
{
    if (_offlineOnlyMode != enabled) {
        _offlineOnlyMode = enabled;
        QGCNetworkHelper::setOfflineOnlyMode(_offlineOnlyMode);
        emit offlineOnlyModeChanged(_offlineOnlyMode);
        emit QGCMapEngineManager::instance()->savedMapsChanged();
        saveSettings();
        qCInfo(CompanyNetworkSettingsLog) << "Air-gapped offline-only mode set to:" << _offlineOnlyMode;
    }
}

void CompanyNetworkSettings::setGeoFenceEnabled(bool enabled)
{
    if (_geoFenceEnabled != enabled) {
        _geoFenceEnabled = enabled;
        emit geoFenceEnabledChanged(_geoFenceEnabled);
        saveSettings();
        qCInfo(CompanyNetworkSettingsLog) << "Safety GeoFence enabled set to:" << _geoFenceEnabled;
    }
}

void CompanyNetworkSettings::setGeoFenceDiameterM(double diameterMeters)
{
    const double clamped = qBound(20.0, diameterMeters, 50000.0);
    if (!qFuzzyCompare(_geoFenceDiameterM, clamped)) {
        _geoFenceDiameterM = clamped;
        emit geoFenceDiameterMChanged(_geoFenceDiameterM);
        saveSettings();
        qCInfo(CompanyNetworkSettingsLog) << "Safety GeoFence diameter set to:" << _geoFenceDiameterM << "m";
    }
}

void CompanyNetworkSettings::setHighWindRtlEnabled(bool enabled)
{
    if (_highWindRtlEnabled != enabled) {
        _highWindRtlEnabled = enabled;
        emit highWindChanged();
        saveSettings();
    }
}

void CompanyNetworkSettings::setHighWindLimitMs(double limitMs)
{
    if (!std::isfinite(limitMs)) {
        return;
    }
    const double clamped = qBound(kHighWindMinMs, limitMs, kHighWindMaxMs);
    if (!qFuzzyCompare(_highWindLimitMs, clamped)) {
        _highWindLimitMs = clamped;
        emit highWindChanged();
        saveSettings();
    }
}

