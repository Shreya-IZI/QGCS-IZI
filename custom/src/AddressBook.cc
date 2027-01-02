#include "AddressBook.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QFile>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QMetaMethod>
#include <QtCore/QMetaProperty>
#include <QtCore/QProcess>
#include <QtCore/QRegularExpression>
#include <QtCore/QSaveFile>
#include <QtCore/QSettings>
#include <QtCore/QTimer>
#include <QtCore/QUrl>
#include <QtCore/QUrlQuery>
#include <QtNetwork/QTcpSocket>

#include <algorithm>
#include <utility>

#include "CompanyNetworkSettings.h"
#include "CrewStation.h"
#include "LinkManager.h"
#include "MavlinkSettings.h"
#include "MultiVehicleManager.h"
#include "NTRIPSettings.h"
#include "QGCLoggingCategory.h"
#include "QGCNetworkHelper.h"
#include "QmlObjectListModel.h"
#include "SettingsManager.h"
#include "TCPLink.h"
#include "UDPLink.h"
#include "Vehicle.h"
#include "VideoSettings.h"
#include "VisionLinkSyncWorker.h"

QGC_LOGGING_CATEGORY(AddressBookLog, "Company.AddressBook")

Q_APPLICATION_STATIC(AddressBook, _addressBookInstance);

namespace {
constexpr const char* kFleetKey = "Company_Fleet/apiBaseUrl";
constexpr const char* kFleetDefault = "http://127.0.0.1:5001/api";
#ifdef IZI_PRODUCT_TETHERED
constexpr const char* kTetherKey = "Company_Tether/address";
#endif
constexpr const char* kFileType = "IZI GCS addresses";
constexpr const char* kTcpPrefix = "link:";
constexpr const char* kUdpPrefix = "listen:";
constexpr int kTestTimeoutMs = 4000;
constexpr qint64 kMaxFileBytes = 256 * 1024;

/// Four numbers from 0 to 255 without leading zeros, which some systems read as octal
bool isIp(const QString& text)
{
    static const QRegularExpression pattern(
        QStringLiteral("^((25[0-5]|2[0-4]\\d|1\\d\\d|[1-9]?\\d)(\\.(?!$)|$)){4}$"));
    return pattern.match(text).hasMatch();
}

/// Something made of numbers and dots is meant to be an IP address, so a mistyped one is not taken for a name
bool isHost(const QString& text)
{
    static const QRegularExpression numbers(QStringLiteral("^[0-9.]+$"));
    static const QRegularExpression name(
        QStringLiteral("^(?=.{1,253}$)[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?"
                       "(\\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$"));
    return isIp(text) || (!numbers.match(text).hasMatch() && name.match(text).hasMatch());
}

bool isThisComputer(const QString& host)
{
    return host == QStringLiteral("localhost") || host.startsWith(QStringLiteral("127."));
}

struct HostAndPort
{
    QString host;
    int port = 0;
};

HostAndPort split(const QString& text)
{
    const qsizetype colon = text.lastIndexOf(u':');
    if (colon < 0) {
        return {text, 0};
    }
    bool ok = false;
    const int port = text.mid(colon + 1).toInt(&ok);
    return {text.left(colon), ok ? port : -1};
}

QString join(const QString& host, int port)
{
    return host.isEmpty() ? QString() : QStringLiteral("%1:%2").arg(host).arg(port);
}

QString withHost(const QString& url, const QString& host)
{
    QUrl parsed(url);
    parsed.setHost(host);
    return parsed.toString(QUrl::FullyEncoded);
}

QString withoutPassword(const QString& text)
{
    if (!text.contains(QStringLiteral("://"))) {
        return text;
    }
    QUrl url(text);
    url.setPassword(QString());
    QUrlQuery query(url);
    static const QRegularExpression secret(QStringLiteral("pass|pwd|secret|token|key"),
                                           QRegularExpression::CaseInsensitiveOption);
    bool removed = false;
    const auto items = query.queryItems();
    for (const auto& item : items) {
        if (secret.match(item.first).hasMatch()) {
            query.removeQueryItem(item.first);
            removed = true;
        }
    }
    if (removed) {
        url.setQuery(query);
    }
    return url.toString(QUrl::FullyEncoded);
}

CompanyNetworkSettings* network()
{
    return CompanyNetworkSettings::instance();
}

QmlObjectListModel* linkList()
{
    return LinkManager::instance()->property("linkConfigurations").value<QmlObjectListModel*>();
}

VideoSettings* video()
{
    return SettingsManager::instance()->videoSettings();
}
}  // namespace

AddressBook* AddressBook::instance()
{
    return _addressBookInstance();
}

AddressBook::AddressBook(QObject* parent) : QObject(parent), _fleetUrlAtStart(fleetUrl())
{
    _build();

    SettingsManager* const settings = SettingsManager::instance();
    for (const Fact* const fact :
         {settings->videoSettings()->rtspUrl(), settings->videoSettings()->tcpUrl(), settings->videoSettings()->udpUrl(),
          settings->ntripSettings()->ntripServerHostAddress(), settings->ntripSettings()->ntripServerPort(),
          settings->mavlinkSettings()->forwardMavlinkHostName()}) {
        (void) connect(fact, &Fact::rawValueChanged, this, &AddressBook::changed);
    }
    const CompanyNetworkSettings* const net = network();
    (void) connect(net, &CompanyNetworkSettings::eoVideoUrlChanged, this, &AddressBook::changed);
    (void) connect(net, &CompanyNetworkSettings::irVideoUrlChanged, this, &AddressBook::changed);
    (void) connect(net, &CompanyNetworkSettings::thermalVideoUrlChanged, this, &AddressBook::changed);
    (void) connect(net, &CompanyNetworkSettings::udpTelemetryDestIPChanged, this, &AddressBook::changed);
    (void) connect(net, &CompanyNetworkSettings::udpTelemetryDestPortChanged, this, &AddressBook::changed);
    (void) connect(net, &CompanyNetworkSettings::pmddlRemoteIPChanged, this, &AddressBook::changed);
    (void) connect(net, &CompanyNetworkSettings::pmddlDataPortChanged, this, &AddressBook::changed);
    (void) connect(net, &CompanyNetworkSettings::ethernetLogDroneIPChanged, this, &AddressBook::changed);
    (void) connect(net, &CompanyNetworkSettings::ethernetLogPortChanged, this, &AddressBook::changed);
    (void) connect(net, &CompanyNetworkSettings::ethernetLogHttpPortChanged, this, &AddressBook::changed);
    (void) connect(net, &CompanyNetworkSettings::rtkBaseUsesDroneIpChanged, this, &AddressBook::changed);
    (void) connect(CrewStation::instance(), &CrewStation::changed, this, &AddressBook::changed);
    (void) connect(VisionLinkSyncWorker::instance(), &VisionLinkSyncWorker::apiBaseUrlChanged, this,
                   &AddressBook::changed);

    // Queued, as a new link gets its address right after it is added
    (void) connect(linkList(), &QmlObjectListModel::countChanged, this,
                   &AddressBook::_build, Qt::QueuedConnection);

    MultiVehicleManager* const vehicles = MultiVehicleManager::instance();
    (void) connect(vehicles->vehicles(), &QmlObjectListModel::countChanged, this, &AddressBook::_watchVehicles);
    _watchVehicles();
}

void AddressBook::_watchVehicles()
{
    const QmlObjectListModel* const vehicles = MultiVehicleManager::instance()->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        (void) connect(vehicles->value<Vehicle*>(i), &Vehicle::armedChanged, this, &AddressBook::changed,
                       Qt::UniqueConnection);
    }
    emit changed();
}

bool AddressBook::armed() const
{
    const QmlObjectListModel* const vehicles = MultiVehicleManager::instance()->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        if (vehicles->value<Vehicle*>(i)->armed()) {
            return true;
        }
    }
    return false;
}

QString AddressBook::fleetUrl()
{
    const QString fromSystem = qEnvironmentVariable("QGC_FLEET_API_URL").trimmed();
    if (!fromSystem.isEmpty()) {
        return fromSystem;
    }
    return QSettings().value(kFleetKey, QString::fromLatin1(kFleetDefault)).toString();
}

bool AddressBook::restartNeeded() const
{
    return fleetUrl() != _fleetUrlAtStart;
}

void AddressBook::setCameraControl(QObject* control)
{
    _cameraControl = control;
    _build();
}

LinkConfiguration* AddressBook::_droneLink() const
{
    // A link to this computer is a simulator, not the drone
    QmlObjectListModel* const links = linkList();
    for (int i = 0; i < links->count(); ++i) {
        TCPConfiguration* const link = qobject_cast<TCPConfiguration*>(links->get(i));
        if (link && !link->isDynamic() && !isThisComputer(link->host())) {
            return link;
        }
    }
    return nullptr;
}

QString AddressBook::droneHost() const
{
    const TCPConfiguration* const link = qobject_cast<TCPConfiguration*>(_droneLink());
    return link ? link->host() : QStringLiteral("192.168.168.11");
}

int AddressBook::dronePort() const
{
    const TCPConfiguration* const link = qobject_cast<TCPConfiguration*>(_droneLink());
    return link ? link->port() : 5760;
}

QString AddressBook::cameraHost() const
{
    return QUrl(video()->rtspUrl()->rawValue().toString().trimmed()).host();
}

QStringList AddressBook::strayFeeds() const
{
    QStringList feeds;
    const QString camera = cameraHost();
    if (!camera.isEmpty()) {
        for (const QString& id : {QStringLiteral("videoEo"), QStringLiteral("videoIr"), QStringLiteral("videoThermal")}) {
            const Entry* const entry = _find(id);
            const QString host = QUrl(entry->read()).host();
            if (!host.isEmpty() && host != camera) {
                feeds.append(entry->title);
            }
        }
    }
    return feeds;
}

void AddressBook::_addLinks()
{
    QmlObjectListModel* const links = linkList();
    for (int i = 0; i < links->count(); ++i) {
        LinkConfiguration* const link = qobject_cast<LinkConfiguration*>(links->get(i));
        if (!link || link->isDynamic()) {
            continue;
        }
        const QPointer<LinkConfiguration> guard(link);
        (void) connect(link, &LinkConfiguration::nameChanged, this, &AddressBook::_build,
                       static_cast<Qt::ConnectionType>(Qt::QueuedConnection | Qt::UniqueConnection));
        (void) connect(link, &LinkConfiguration::linkChanged, this, &AddressBook::changed, Qt::UniqueConnection);

        // The link is opened again, so that the new address is used now
        const auto finish = [guard]() {
            LinkManager* const manager = LinkManager::instance();
            manager->saveLinkConfigurationList();
            if (!guard->link()) {
                guard->resetReconnectBackoff();
                return;
            }
            auto* const once = new QObject(guard);
            (void) connect(guard, &LinkConfiguration::linkChanged, once, [guard, once]() {
                if (guard && !guard->link()) {
                    once->deleteLater();
                    QMetaObject::invokeMethod(LinkManager::instance(), [guard]() {
                        if (guard && !guard->link()) {
                            LinkManager::instance()->createConnectedLink(guard);
                        }
                    }, Qt::QueuedConnection);
                }
            });
            manager->disconnectLinkConfiguration(guard);
        };

        Entry entry;
        entry.group = tr("Drone");
        entry.flight = true;
        entry.resettable = false;
        entry.inUse = [guard]() { return guard && guard->link(); };
        if (TCPConfiguration* const tcp = qobject_cast<TCPConfiguration*>(link)) {
            const QString automaticName = tr("TCP %1:%2").arg(tcp->host()).arg(tcp->port());
            entry.id = QString::fromLatin1(kTcpPrefix) + tcp->name();
            entry.title = tcp->name() == automaticName ? tr("Drone link") : tr("Drone link: %1").arg(tcp->name());
            entry.hint = tr("The drone's radio or network box. An open connection is reopened.");
            (void) connect(tcp, &TCPConfiguration::hostChanged, this, &AddressBook::changed, Qt::UniqueConnection);
            (void) connect(tcp, &TCPConfiguration::portChanged, this, &AddressBook::changed, Qt::UniqueConnection);
            const QPointer<TCPConfiguration> tcpGuard(tcp);
            entry.read = [tcpGuard]() { return tcpGuard ? join(tcpGuard->host(), tcpGuard->port()) : QString(); };
            entry.write = [tcpGuard, automaticName, finish](const QString& text) {
                if (!tcpGuard) {
                    return tr("This link was removed.");
                }
                const HostAndPort to = split(text);
                const bool rename = tcpGuard->name() == automaticName;
                tcpGuard->setHost(to.host);
                tcpGuard->setPort(static_cast<quint16>(to.port));
                if (rename) {
                    tcpGuard->setName(tr("TCP %1:%2").arg(to.host).arg(to.port));
                }
                finish();
                return QString();
            };
        } else if (UDPConfiguration* const udp = qobject_cast<UDPConfiguration*>(link)) {
            entry.id = QString::fromLatin1(kUdpPrefix) + udp->name();
            entry.title = tr("Listening link: %1").arg(udp->name());
            entry.hint = tr("The port on this computer that the drone sends to.");
            entry.kind = Kind::Port;
            (void) connect(udp, &UDPConfiguration::localPortChanged, this, &AddressBook::changed, Qt::UniqueConnection);
            const QPointer<UDPConfiguration> udpGuard(udp);
            entry.read = [udpGuard]() { return udpGuard ? QString::number(udpGuard->localPort()) : QString(); };
            entry.write = [udpGuard, finish](const QString& text) {
                if (!udpGuard) {
                    return tr("This link was removed.");
                }
                udpGuard->setLocalPort(static_cast<quint16>(text.toInt()));
                finish();
                return QString();
            };
        } else {
            continue;
        }
        _entries.append(entry);
    }
}

void AddressBook::_build()
{
    const QStringList before = ids();
    _entries.clear();
    _addLinks();

    const auto add = [this](const QString& id, const QString& group, const QString& title, const QString& hint,
                            Kind kind, const QString& fallback, std::function<QString()> read,
                            std::function<QString(const QString&)> write) -> Entry& {
        Entry entry;
        entry.id = id;
        entry.group = group;
        entry.title = title;
        entry.hint = hint;
        entry.kind = kind;
        entry.fallback = fallback;
        entry.read = std::move(read);
        entry.write = std::move(write);
        _entries.append(std::move(entry));
        return _entries.last();
    };
    const auto rtsp = [](const QString& rest) { return QStringLiteral("rtsp://192.168.168.119:") + rest; };

    const QString camera = tr("Camera");
    Entry& cameraEntry = add(
        QStringLiteral("camera"), camera, tr("Camera"),
        tr("Changes the camera's address everywhere: control and all video feeds."), Kind::Ip,
        QStringLiteral("192.168.168.119"), [this]() { return cameraHost(); },
        [this](const QString& text) { return _setCamera(text); });
    cameraEntry.flight = true;
    cameraEntry.derived = true;

    const auto addFeed = [&](const QString& id, const QString& title, const QString& hint, const QString& fallback,
                             std::function<QString()> read, std::function<void(const QString&)> write) {
        add(id, camera, title, hint, Kind::Video, fallback, std::move(read), [write = std::move(write)](const QString& text) {
            write(text);
            return QString();
        }).flight = true;
    };
    addFeed(QStringLiteral("videoMain"), tr("Main video"), tr("The picture shown by the app."),
            rtsp(QStringLiteral("554/live/ch0")), []() { return video()->rtspUrl()->rawValue().toString(); },
            [](const QString& text) { video()->rtspUrl()->setRawValue(text); });
    addFeed(QStringLiteral("videoEo"), tr("Normal camera video"), tr("Used when switching to the normal camera."),
            rtsp(QStringLiteral("554/live/ch0")), []() { return network()->eoVideoUrl(); },
            [](const QString& text) { network()->setEoVideoUrl(text); });
    addFeed(QStringLiteral("videoIr"), tr("IR camera video"), tr("Used when switching to the IR camera."),
            rtsp(QStringLiteral("554/live/ch1")), []() { return network()->irVideoUrl(); },
            [](const QString& text) { network()->setIrVideoUrl(text); });
    addFeed(QStringLiteral("videoThermal"), tr("Thermal video"), tr("The second video feed."),
            rtsp(QStringLiteral("8554/thermal")), []() { return network()->thermalVideoUrl(); },
            [](const QString& text) { network()->setThermalVideoUrl(text); });
    if (_cameraControl) {
        const QMetaObject* const meta = _cameraControl->metaObject();
        const int index = meta->indexOfProperty("vioHost");
        if (index >= 0 && meta->property(index).hasNotifySignal()) {
            (void) connect(_cameraControl, meta->property(index).notifySignal(), this,
                           metaObject()->method(metaObject()->indexOfSignal("changed()")), Qt::UniqueConnection);
        }
        Entry& control = add(
            QStringLiteral("cameraControl"), camera, tr("Camera control"),
            tr("Aiming, zoom and recording. Follows the main video unless another address is entered."), Kind::IpPort,
            QString(),
            [this]() {
                return _cameraControl ? join(_cameraControl->property("vioHost").toString(),
                                             _cameraControl->property("vioPort").toInt())
                                      : QString();
            },
            [this](const QString& text) {
                const HostAndPort to = split(text);
                _cameraControl->setProperty("vioPort", to.port);
                _cameraControl->setProperty("vioHost", to.host == cameraHost() ? QString() : to.host);
                return QString();
            });
        control.flight = true;
        control.resettable = false;
    }
    Entry& tcpVideo = add(
        QStringLiteral("videoTcp"), camera, tr("Video over TCP"), tr("Only for the video source \"TCP-MPEG2\"."),
        Kind::HostPort, QString(), []() { return video()->tcpUrl()->rawValue().toString(); },
        [](const QString& text) {
            video()->tcpUrl()->setRawValue(text);
            return QString();
        });
    tcpVideo.flight = true;
    tcpVideo.mayBeEmpty = true;
    Entry& udpVideo = add(
        QStringLiteral("videoUdp"), camera, tr("Video over UDP"),
        tr("Only for UDP video sources. 0.0.0.0 receives on every network of this computer."), Kind::IpPort,
        QStringLiteral("0.0.0.0:5600"), []() { return video()->udpUrl()->rawValue().toString(); },
        [](const QString& text) {
            video()->udpUrl()->setRawValue(text);
            return QString();
        });
    udpVideo.flight = true;

    const QString devices = tr("Other devices");
    Entry& base = add(
        QStringLiteral("gpsBase"), devices, tr("GPS base station"), tr("Sends GPS corrections."), Kind::HostPort,
        QString(),
        []() {
            NTRIPSettings* const ntrip = SettingsManager::instance()->ntripSettings();
            return join(ntrip->ntripServerHostAddress()->rawValue().toString(),
                        ntrip->ntripServerPort()->rawValue().toInt());
        },
        [](const QString& text) {
            NTRIPSettings* const ntrip = SettingsManager::instance()->ntripSettings();
            const HostAndPort to = split(text);
            ntrip->ntripServerHostAddress()->setRawValue(to.host);
            if (to.port > 0) {
                ntrip->ntripServerPort()->setRawValue(to.port);
            }
            return QString();
        });
    base.mayBeEmpty = true;
    base.fixedBecause = []() {
        return network()->rtkBaseUsesDroneIp()
                   ? tr("Follows the drone. This can be switched off under Data Logging, RTK / PPK Base Station.")
                   : QString();
    };
    add(QStringLiteral("logDownload"), devices, tr("Log download"), tr("Where flight logs are fetched from the drone."),
        Kind::HostPort, QStringLiteral("192.168.168.2:14550"),
        []() { return join(network()->ethernetLogDroneIP(), network()->ethernetLogPort()); },
        [](const QString& text) {
            const HostAndPort to = split(text);
            network()->setEthernetLogDroneIP(to.host);
            network()->setEthernetLogPort(to.port);
            return QString();
        });
    add(QStringLiteral("logDownloadWeb"), devices, tr("Log download web port"),
        tr("Port of the drone's web page with logs."), Kind::Port, QStringLiteral("8080"),
        []() { return QString::number(network()->ethernetLogHttpPort()); },
        [](const QString& text) {
            network()->setEthernetLogHttpPort(text.toInt());
            return QString();
        });
#ifdef IZI_PRODUCT_TETHERED
    add(QStringLiteral("tether"), devices, tr("Tether station"), tr("Used the next time the tether link is connected."),
        Kind::IpPort, QStringLiteral("192.168.1.150:50000"),
        []() { return QSettings().value(kTetherKey, QStringLiteral("192.168.1.150:50000")).toString(); },
        [this](const QString& text) {
            QSettings().setValue(kTetherKey, text);
            emit changed();
            return QString();
        });
#endif

    const QString computers = tr("Other computers");
    add(QStringLiteral("telemetry"), computers, tr("Telemetry sharing (UDP)"),
        tr("Receives the live values. Switched on under Network & Links."), Kind::IpPort,
        QStringLiteral("127.0.0.1:14445"),
        []() { return join(network()->udpTelemetryDestIP(), network()->udpTelemetryDestPort()); },
        [](const QString& text) {
            const HostAndPort to = split(text);
            network()->setUdpTelemetryDestIP(to.host);
            network()->setUdpTelemetryDestPort(to.port);
            return QString();
        });
    add(QStringLiteral("mavlinkCopy"), computers, tr("Copy of the drone's data"),
        tr("Receives everything the drone sends, if switched on. Needs an app restart."), Kind::HostPort,
        QStringLiteral("localhost:14445"),
        []() { return SettingsManager::instance()->mavlinkSettings()->forwardMavlinkHostName()->rawValue().toString(); },
        [](const QString& text) {
            SettingsManager::instance()->mavlinkSettings()->forwardMavlinkHostName()->setRawValue(text);
            return QString();
        });
    add(QStringLiteral("dataLink"), computers, tr("PMDDL data link"), tr("The other end of the tactical data link."),
        Kind::IpPort, QStringLiteral("192.168.1.10:14555"),
        []() { return join(network()->pmddlRemoteIP(), network()->pmddlDataPort()); },
        [](const QString& text) {
            const HostAndPort to = split(text);
            network()->setPmddlRemoteIP(to.host);
            network()->setPmddlDataPort(to.port);
            return QString();
        });
    Entry& crew = add(
        QStringLiteral("crewStation"), computers, tr("Crew station: pilot's computer"),
        tr("Where the payload pilot's computer finds the pilot's."), Kind::IpPort, QString(),
        []() { return join(CrewStation::instance()->pilotAddress(), CrewStation::instance()->port()); },
        [](const QString& text) {
            const HostAndPort to = split(text);
            return CrewStation::instance()->setPilotStation(to.host, to.port) ? QString()
                                                                              : tr("This address was not accepted.");
        });
    crew.flight = true;
    crew.resettable = false;
    crew.minPort = 1024;

    const QString servers = tr("Servers");
    Entry& fleet = add(
        QStringLiteral("fleet"), servers, tr("Fleet server"),
        tr("Login, flight logs and fleet reports. Needs an app restart."), Kind::Server,
        QString::fromLatin1(kFleetDefault), []() { return fleetUrl(); },
        [this](const QString& text) {
            QSettings().setValue(kFleetKey, text);
            emit changed();
            return QString();
        });
    fleet.fixedBecause = []() {
        return qEnvironmentVariable("QGC_FLEET_API_URL").trimmed().isEmpty()
                   ? QString()
                   : tr("Set by this computer's QGC_FLEET_API_URL, which comes first.");
    };
    add(QStringLiteral("visionLink"), servers, tr("VisionLink server"), tr("Synchronizes flights and telemetry."),
        Kind::Server, QStringLiteral("http://127.0.0.1:8000"),
        []() { return VisionLinkSyncWorker::instance()->apiBaseUrl(); },
        [](const QString& text) {
            VisionLinkSyncWorker::instance()->setApiBaseUrl(text);
            return QString();
        });

    if (ids() != before) {
        emit idsChanged();
    }
    emit changed();
}

const AddressBook::Entry* AddressBook::_find(const QString& id) const
{
    for (const Entry& entry : _entries) {
        if (entry.id == id) {
            return &entry;
        }
    }
    return nullptr;
}

QStringList AddressBook::ids() const
{
    QStringList result;
    for (const Entry& entry : _entries) {
        result.append(entry.id);
    }
    return result;
}

QString AddressBook::_lockReason(const Entry& entry) const
{
    if (entry.flight && armed()) {
        return tr("Cannot be changed while the drone is armed.");
    }
    return entry.fixedBecause ? entry.fixedBecause() : QString();
}

QVariantMap AddressBook::entries() const
{
    QVariantMap result;
    for (const Entry& entry : _entries) {
        const QString lock = _lockReason(entry);
        result[entry.id] = QVariantMap{
            {QStringLiteral("group"), entry.group},
            {QStringLiteral("title"), entry.title},
            {QStringLiteral("hint"), lock.isEmpty() ? entry.hint : lock},
            {QStringLiteral("value"), entry.read()},
            {QStringLiteral("fallback"), entry.fallback},
            {QStringLiteral("locked"), !lock.isEmpty()},
            {QStringLiteral("testable"), entry.kind != Kind::Port && entry.id != QStringLiteral("videoUdp")},
            {QStringLiteral("resettable"), entry.resettable},
        };
    }
    return result;
}

QString AddressBook::value(const QString& id) const
{
    const Entry* const entry = _find(id);
    return entry ? entry->read() : QString();
}

QString AddressBook::check(const QString& id, const QString& text) const
{
    const Entry* const entry = _find(id);
    return entry ? _check(*entry, text.trimmed()) : tr("Unknown address.");
}

QString AddressBook::_check(const Entry& entry, const QString& text) const
{
    if (text.isEmpty()) {
        return entry.mayBeEmpty ? QString() : tr("Enter an address.");
    }
    const auto badHost = [](const QString& host) {
        return tr("\"%1\" is not a valid address. An IP address has four numbers from 0 to 255, such as 192.168.1.10.")
            .arg(host);
    };
    const auto badPort = [&entry]() { return tr("The port must be a number from %1 to 65535.").arg(entry.minPort); };

    switch (entry.kind) {
    case Kind::Ip:
        return isIp(text) && text != QStringLiteral("0.0.0.0") ? QString() : badHost(text);
    case Kind::Port: {
        bool ok = false;
        const int port = text.toInt(&ok);
        return ok && port >= entry.minPort && port <= 65535 ? QString() : badPort();
    }
    case Kind::IpPort:
    case Kind::HostPort: {
        const HostAndPort parts = split(text);
        const bool any = parts.host == QStringLiteral("0.0.0.0") && entry.id != QStringLiteral("videoUdp");
        if (any || !(entry.kind == Kind::IpPort ? isIp(parts.host) : isHost(parts.host))) {
            return badHost(parts.host);
        }
        if (parts.port == 0 && !text.contains(u':')) {
            return tr("Add the port after a colon, such as %1:14550.").arg(parts.host);
        }
        return parts.port >= entry.minPort && parts.port <= 65535 ? QString() : badPort();
    }
    case Kind::Video:
    case Kind::Server: {
        // The host as typed, since QUrl completes shortened IP addresses
        static const QRegularExpression pattern(
            QStringLiteral("^([A-Za-z]+)://(?:[^@/\\s]*@)?([^/:?#@\\s]+)(?::([0-9]+))?(?:[/?#]\\S*)?$"));
        const QRegularExpressionMatch match = pattern.match(text);
        const bool isVideo = entry.kind == Kind::Video;
        if (!match.hasMatch()) {
            return isVideo ? tr("Enter a full video address, such as rtsp://192.168.1.10:554/stream.")
                           : tr("Enter a full web address, such as https://192.168.1.10/api.");
        }
        const QString scheme = match.captured(1).toLower();
        const QStringList schemes = isVideo ? QStringList{QStringLiteral("rtsp"), QStringLiteral("rtspt"),
                                                          QStringLiteral("rtsps"), QStringLiteral("udp"),
                                                          QStringLiteral("tcp")}
                                            : QStringList{QStringLiteral("https"), QStringLiteral("http")};
        if (!schemes.contains(scheme)) {
            return tr("The address must start with %1.").arg(isVideo ? QStringLiteral("rtsp://") : QStringLiteral("https://"));
        }
        if (!isHost(match.captured(2)) || !QUrl(text, QUrl::StrictMode).isValid()) {
            return badHost(match.captured(2));
        }
        if (!match.captured(3).isEmpty() && (match.captured(3).toInt() < 1 || match.captured(3).toInt() > 65535)) {
            return badPort();
        }
        if (!isVideo && scheme == QStringLiteral("http") && !isThisComputer(match.captured(2))) {
            return tr("A server on another computer must use https://, because login details are sent to it.");
        }
        return QString();
    }
    }
    return QString();
}

QString AddressBook::save(const QString& id, const QString& text)
{
    const Entry* const entry = _find(id);
    if (!entry) {
        return tr("Unknown address.");
    }
    QString trimmed = text.trimmed();
    while (entry->kind == Kind::Server && trimmed.endsWith(u'/')) {
        trimmed.chop(1);
    }
    if (trimmed == entry->read()) {
        return QString();
    }
    const QString lock = _lockReason(*entry);
    if (!lock.isEmpty()) {
        return lock;
    }
    const QString problem = _check(*entry, trimmed);
    if (!problem.isEmpty()) {
        return problem;
    }
    qCDebug(AddressBookLog) << "Changing" << id;
    // A copy, as writing can rebuild the list
    const auto write = entry->write;
    const QString result = write(trimmed);
    if (_testResults.remove(id) > 0) {
        emit testResultsChanged();
    }
    return result;
}

QString AddressBook::_setCamera(const QString& ip)
{
    if (_cameraControl && !_cameraControl->property("vioHostOverride").toString().isEmpty()) {
        _cameraControl->setProperty("vioHost", QString());
    }
    for (const QString& id : {QStringLiteral("videoMain"), QStringLiteral("videoEo"), QStringLiteral("videoIr"),
                              QStringLiteral("videoThermal")}) {
        const Entry* const entry = _find(id);
        const QString url = entry->read().trimmed();
        // A feed without a usable address gets its usual one at this camera
        const auto write = entry->write;
        const QString next = withHost(QUrl(url).host().isEmpty() ? entry->fallback : url, ip);
        if (next != url) {
            (void) write(next);
            (void) _testResults.remove(id);
        }
    }
    (void) _testResults.remove(QStringLiteral("cameraControl"));
    emit testResultsChanged();
    return QString();
}

QString AddressBook::correctFeeds()
{
    const QString camera = cameraHost();
    for (const QString& id : {QStringLiteral("videoEo"), QStringLiteral("videoIr"), QStringLiteral("videoThermal")}) {
        const QString url = value(id);
        if (!QUrl(url).host().isEmpty() && QUrl(url).host() != camera) {
            const QString problem = save(id, withHost(url, camera));
            if (!problem.isEmpty()) {
                return problem;
            }
        }
    }
    return QString();
}

QString AddressBook::reset(const QString& id)
{
    const Entry* const entry = _find(id);
    return entry && entry->resettable ? save(id, entry->fallback) : tr("This address has no default.");
}

QString AddressBook::resetAll()
{
    if (armed()) {
        return tr("Cannot be changed while the drone is armed.");
    }
    QStringList problems;
    const QStringList all = ids();
    for (const QString& id : all) {
        const Entry* const entry = _find(id);
        if (entry && entry->resettable && !entry->derived && _lockReason(*entry).isEmpty()) {
            const QString title = entry->title;
            const QString problem = reset(id);
            if (!problem.isEmpty()) {
                problems.append(QStringLiteral("%1: %2").arg(title, problem));
            }
        }
    }
    return problems.join(u'\n');
}

void AddressBook::_setTestResult(const QString& id, const QString& state, const QString& text)
{
    _testResults[id] = QVariantMap{{QStringLiteral("state"), state}, {QStringLiteral("text"), text}};
    emit testResultsChanged();
}

void AddressBook::test(const QString& id, const QString& text)
{
    const Entry* const entry = _find(id);
    const QString trimmed = text.trimmed();
    if (!entry || _testResults.value(id).toMap().value(QStringLiteral("state")) == QStringLiteral("busy")) {
        return;
    }
    const QString problem = trimmed.isEmpty() ? tr("Enter an address.") : _check(*entry, trimmed);
    if (!problem.isEmpty()) {
        _setTestResult(id, QStringLiteral("error"), problem);
        return;
    }
    // Some radios accept one connection only, so a working one is left alone
    if (entry->inUse && entry->inUse() && trimmed == entry->read()) {
        _setTestResult(id, QStringLiteral("ok"), tr("The link is open."));
        return;
    }
    if (entry->kind == Kind::Video || entry->kind == Kind::Server) {
        const QUrl url(trimmed);
        const QString scheme = url.scheme();
        if (scheme != QStringLiteral("udp")) {
            const int usual = scheme.startsWith(QStringLiteral("rtsp")) ? 554 : scheme == QStringLiteral("https") ? 443 : 80;
            _connectTo(id, url.host(), url.port(usual));
            return;
        }
        _ping(id, url.host());
        return;
    }
    _ping(id, entry->kind == Kind::Ip ? trimmed : split(trimmed).host);
}

void AddressBook::_ping(const QString& id, const QString& host)
{
    if (QGCNetworkHelper::isBlocked(host)) {
        _setTestResult(id, QStringLiteral("warn"), tr("%1 is on the internet. The internet lock is on.").arg(host));
        return;
    }
#if QT_CONFIG(process) && !defined(Q_OS_ANDROID) && !defined(Q_OS_IOS)
    _setTestResult(id, QStringLiteral("busy"), tr("Testing %1…").arg(host));
#ifdef Q_OS_WIN
    const QStringList arguments{QStringLiteral("-n"), QStringLiteral("2"), QStringLiteral("-w"), QStringLiteral("1000"), host};
#else
    const QStringList arguments{QStringLiteral("-c"), QStringLiteral("2"), host};
#endif
    auto* const process = new QProcess(this);
    process->setStandardOutputFile(QProcess::nullDevice());
    process->setStandardErrorFile(QProcess::nullDevice());
    (void) connect(process, &QProcess::finished, this, [this, process, id, host](int code, QProcess::ExitStatus status) {
        process->deleteLater();
        if (status == QProcess::NormalExit && code == 0) {
            _setTestResult(id, QStringLiteral("ok"), tr("%1 answers.").arg(host));
        } else {
            _setTestResult(id, QStringLiteral("error"), tr("%1 does not answer.").arg(host));
        }
    });
    (void) connect(process, &QProcess::errorOccurred, this, [this, process, id](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            process->deleteLater();
            _setTestResult(id, QStringLiteral("warn"), tr("Cannot test: this computer has no \"ping\" program."));
        }
    });
    QTimer::singleShot(kTestTimeoutMs, process, &QProcess::kill);
    process->start(QStringLiteral("ping"), arguments);
#else
    _setTestResult(id, QStringLiteral("warn"), tr("%1 cannot be tested on this system.").arg(host));
#endif
}

void AddressBook::_connectTo(const QString& id, const QString& host, int port)
{
    if (QGCNetworkHelper::isBlocked(host)) {
        _setTestResult(id, QStringLiteral("warn"), tr("%1 is on the internet. The internet lock is on.").arg(host));
        return;
    }
    _setTestResult(id, QStringLiteral("busy"), tr("Testing %1…").arg(host));
    auto* const socket = new QTcpSocket(this);
    // The first outcome counts
    const auto finish = [this, socket, id](const QString& state, const QString& text) {
        (void) disconnect(socket, nullptr, this, nullptr);
        socket->abort();
        socket->deleteLater();
        _setTestResult(id, state, text);
    };
    (void) connect(socket, &QTcpSocket::connected, this, [finish, host, port]() {
        finish(QStringLiteral("ok"), tr("%1 answers on port %2.").arg(host).arg(port));
    });
    (void) connect(socket, &QTcpSocket::errorOccurred, this, [finish, host, port](QAbstractSocket::SocketError error) {
        if (error == QAbstractSocket::ConnectionRefusedError) {
            finish(QStringLiteral("warn"), tr("%1 is there, but nothing answers on port %2.").arg(host).arg(port));
        } else {
            finish(QStringLiteral("error"), tr("%1 does not answer.").arg(host));
        }
    });
    auto* const timer = new QTimer(socket);
    timer->setSingleShot(true);
    (void) connect(timer, &QTimer::timeout, this,
                   [finish, host]() { finish(QStringLiteral("error"), tr("%1 does not answer.").arg(host)); });
    timer->start(kTestTimeoutMs);
    socket->connectToHost(host, static_cast<quint16>(port));
}

QString AddressBook::exportFile(const QString& fileName) const
{
    QJsonObject addresses;
    for (const Entry& entry : _entries) {
        if (!entry.derived) {
            addresses[entry.id] = withoutPassword(entry.read());
        }
    }
    const QJsonObject content{{QStringLiteral("type"), QString::fromLatin1(kFileType)},
                              {QStringLiteral("version"), 1},
                              {QStringLiteral("addresses"), addresses}};
    QSaveFile file(fileName);
    if (!file.open(QIODevice::WriteOnly) || file.write(QJsonDocument(content).toJson()) < 0 || !file.commit()) {
        return tr("Could not write %1: %2").arg(fileName, file.errorString());
    }
    return QString();
}

QVariantMap AddressBook::readFile(const QString& fileName)
{
    _fileValues.clear();
    const auto failed = [](const QString& problem) { return QVariantMap{{QStringLiteral("problem"), problem}}; };

    QFile file(fileName);
    if (!file.open(QIODevice::ReadOnly)) {
        return failed(tr("Could not read %1: %2").arg(fileName, file.errorString()));
    }
    const QJsonObject content = QJsonDocument::fromJson(file.read(kMaxFileBytes)).object();
    if (content[QStringLiteral("type")].toString() != QString::fromLatin1(kFileType)) {
        return failed(tr("This is not a list of addresses exported by this app."));
    }
    if (content[QStringLiteral("version")].toInt() != 1) {
        return failed(tr("This file was made by a newer version of the app."));
    }

    QStringList changes;
    QStringList skipped;
    QVariantMap values;
    const QJsonObject addresses = content[QStringLiteral("addresses")].toObject();
    for (auto it = addresses.constBegin(); it != addresses.constEnd(); ++it) {
        QString text = it.value().toString().trimmed();
        const Entry* const entry = _find(it.key());
        const bool isTcp = it.key().startsWith(QLatin1String(kTcpPrefix));
        const bool isUdp = it.key().startsWith(QLatin1String(kUdpPrefix));
        if (!entry && (isTcp || isUdp)) {
            Entry link;
            link.kind = isTcp ? Kind::HostPort : Kind::Port;
            const QString problem = _check(link, text);
            if (!problem.isEmpty()) {
                return failed(QStringLiteral("%1: %2").arg(it.key(), problem));
            }
            const bool known = std::any_of(_entries.cbegin(), _entries.cend(), [&](const Entry& other) {
                return other.id.startsWith(QLatin1String(isTcp ? kTcpPrefix : kUdpPrefix)) && other.read() == text;
            });
            if (!known) {
                changes.append(tr("New drone link: %1").arg(text));
                values[it.key()] = text;
            }
            continue;
        }
        if (!entry) {
            skipped.append(it.key());
            continue;
        }
        const QString current = entry->read();
        if (text.isEmpty() || text == withoutPassword(current)) {
            continue;
        }
        const QString problem = _check(*entry, text);
        if (!problem.isEmpty()) {
            return failed(QStringLiteral("%1: %2").arg(entry->title, problem));
        }
        if (!_lockReason(*entry).isEmpty()) {
            skipped.append(QStringLiteral("%1 (%2)").arg(entry->title, _lockReason(*entry)));
            continue;
        }
        // Keep the password that this computer already has for the same user
        QUrl url(text);
        const QUrl old(current);
        if (entry->kind == Kind::Video && !url.userName().isEmpty() && url.userName() == old.userName() &&
            url.host() == old.host()) {
            url.setPassword(old.password());
            text = url.toString(QUrl::FullyEncoded);
        }
        changes.append(QStringLiteral("%1: %2 → %3").arg(entry->title, withoutPassword(current), withoutPassword(text)));
        values[it.key()] = text;
    }
    _fileValues = values;
    return QVariantMap{{QStringLiteral("problem"), QString()},
                       {QStringLiteral("changes"), changes},
                       {QStringLiteral("skipped"), skipped}};
}

void AddressBook::_createLink(const QString& name, const QString& text)
{
    LinkManager* const manager = LinkManager::instance();
    const bool isTcp = name.startsWith(QLatin1String(kTcpPrefix));
    LinkConfiguration* const link =
        manager->createConfiguration(isTcp ? LinkConfiguration::TypeTcp : LinkConfiguration::TypeUdp, name.section(u':', 1));
    if (TCPConfiguration* const tcp = qobject_cast<TCPConfiguration*>(link)) {
        const HostAndPort to = split(text);
        tcp->setHost(to.host);
        tcp->setPort(static_cast<quint16>(to.port));
    } else if (UDPConfiguration* const udp = qobject_cast<UDPConfiguration*>(link)) {
        udp->setLocalPort(static_cast<quint16>(text.toInt()));
    }
    if (link) {
        link->setDynamic(false);
        manager->endCreateConfiguration(link);
    }
}

QString AddressBook::applyFile()
{
    const QVariantMap values = std::exchange(_fileValues, {});
    QStringList problems;
    for (auto it = values.constBegin(); it != values.constEnd(); ++it) {
        const Entry* const entry = _find(it.key());
        if (!entry) {
            if (armed()) {
                problems.append(tr("Drone links cannot be added while the drone is armed."));
            } else {
                _createLink(it.key(), it.value().toString());
            }
            continue;
        }
        const QString title = entry->title;
        const QString problem = save(it.key(), it.value().toString());
        if (!problem.isEmpty()) {
            problems.append(QStringLiteral("%1: %2").arg(title, problem));
        }
    }
    return problems.join(u'\n');
}
