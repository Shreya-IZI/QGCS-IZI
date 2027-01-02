#include "AddressBookTest.h"

#include <QtCore/QFile>
#include <QtCore/QRegularExpression>
#include <QtCore/QSettings>
#include <QtCore/QTemporaryDir>
#include <QtNetwork/QTcpServer>
#include <QtTest/QTest>

#include "AddressBook.h"
#include "CompanyNetworkSettings.h"
#include "LinkManager.h"
#include "MockLink.h"
#include "QmlObjectListModel.h"
#include "SettingsManager.h"
#include "TCPLink.h"
#include "Vehicle.h"
#include "VideoSettings.h"

UT_REGISTER_TEST(AddressBookTest, TestLabel::Integration, TestLabel::Vehicle)

namespace {
/// Stands in for the camera
class Control : public QObject
{
public:
    Control()
    {
        setProperty("vioHost", "192.168.168.240");
        setProperty("vioHostOverride", "192.168.168.7");
        setProperty("vioPort", 14566);
    }
};

TCPConfiguration* addLink(const QString& name, const QString& host, int port)
{
    LinkManager* const manager = LinkManager::instance();
    auto* const link = qobject_cast<TCPConfiguration*>(manager->createConfiguration(LinkConfiguration::TypeTcp, name));
    link->setHost(host);
    link->setPort(port);
    link->setDynamic(false);
    manager->endCreateConfiguration(link);
    return link;
}
}  // namespace

void AddressBookTest::init()
{
    VehicleTestManualConnect::init();
    // One of the addresses is only read at the start, and the app says so
    ignoreLogMessage("API.QGCApplication.AppMessage", QtDebugMsg, QRegularExpression("Restart application"));
    AddressBook book;
    QCOMPARE(book.resetAll(), QString());
}

void AddressBookTest::_refusesMistakes_data()
{
    QTest::addColumn<QString>("id");
    QTest::addColumn<QString>("text");
    QTest::addColumn<bool>("good");
    const auto row = [](const char* id, const char* text, bool good) {
        QTest::addRow("%s %s", id, text) << QString::fromLatin1(id) << QString::fromUtf8(text) << good;
    };
    row("camera", "192.168.168.240", true);
    row("camera", "192.168.168.300", false);
    row("camera", "192.168.168", false);
    row("camera", "192.168.168.240.", false);
    row("camera", "192.168.168.24O", false);
    row("camera", "192,168,168,240", false);
    row("camera", "192.168.168.010", false);
    row("camera", "0.0.0.0", false);
    row("camera", "", false);
    row("telemetry", "192.168.1.10:14445", true);
    row("telemetry", " 192.168.1.10:14445 ", true);
    row("telemetry", "192.168.1.10", false);
    row("telemetry", "192.168.1.10:", false);
    row("telemetry", "192.168.1.10:70000", false);
    row("telemetry", "192.168.1.10:-1", false);
    row("telemetry", "laptop:14445", false);
    row("logDownload", "drone.local:14550", true);
    row("logDownload", "192.168.168.300:14550", false);
    row("logDownload", "-c:14550", false);
    row("gpsBase", "", true);
    row("crewStation", "192.168.1.10:80", false);
    row("videoUdp", "0.0.0.0:5600", true);
    row("videoEo", "rtsp://192.168.168.240:554/stream=1", true);
    row("videoEo", "rtsp://user:p%40ss@192.168.168.240/a?b=c", true);
    row("videoEo", "rtsp://192.168.168.300:554/stream", false);
    row("videoEo", "rtsp://192.168.168:554/stream", false);
    row("videoEo", "rtsp://192.168.168.240:99999/stream", false);
    row("videoEo", "192.168.168.240:554/stream", false);
    row("videoEo", "file:///etc/passwd", false);
    row("videoEo", "http://192.168.168.240/a", false);
    row("fleet", "https://fleet.example.com/api", true);
    row("fleet", "http://127.0.0.1:5001/api", true);
    row("fleet", "http://192.168.1.10:5001/api", false);
    row("fleet", "http://127.0.0.1@192.168.1.10/api", false);
    row("nothing", "192.168.1.10", false);
}

void AddressBookTest::_refusesMistakes()
{
    QFETCH(QString, id);
    QFETCH(QString, text);
    QFETCH(bool, good);
    AddressBook book;
    QVERIFY2(book.check(id, text).isEmpty() == good, qPrintable(book.check(id, text)));
    if (!good) {
        const QString before = book.value(id);
        QVERIFY(!book.save(id, text).isEmpty());
        QCOMPARE(book.value(id), before);
    }
}

void AddressBookTest::_cameraMovesEverything()
{
    AddressBook book;
    Control control;
    book.setCameraControl(&control);
    QCOMPARE(book.save("videoMain", "rtsp://admin:a%40b@192.168.144.1:8554/payload?x=1"), QString());
    QCOMPARE(book.save("videoEo", "rtsp://192.168.144.2:554/stream=0"), QString());

    QCOMPARE(book.save("camera", "192.168.168.240"), QString());
    QCOMPARE(book.value("camera"), QStringLiteral("192.168.168.240"));
    QCOMPARE(book.value("videoMain"), QStringLiteral("rtsp://admin:a%40b@192.168.168.240:8554/payload?x=1"));
    QCOMPARE(book.value("videoEo"), QStringLiteral("rtsp://192.168.168.240:554/stream=0"));
    QCOMPARE(book.value("videoIr"), QStringLiteral("rtsp://192.168.168.240:554/live/ch1"));
    QVERIFY(book.strayFeeds().isEmpty());
    // The control address was set separately and follows again
    QCOMPARE(control.property("vioHost").toString(), QString());

    QCOMPARE(book.save("cameraControl", "192.168.168.9:14570"), QString());
    QCOMPARE(control.property("vioHost").toString(), QStringLiteral("192.168.168.9"));
    QCOMPARE(control.property("vioPort").toInt(), 14570);
}

void AddressBookTest::_correctsStrayFeeds()
{
    AddressBook book;
    QCOMPARE(book.save("camera", "192.168.168.240"), QString());
    QCOMPARE(book.save("videoIr", "rtsp://192.168.144.240:554/stream=1"), QString());
    QCOMPARE(book.strayFeeds().size(), 1);
    // Nothing is corrected without being asked
    QCOMPARE(CompanyNetworkSettings::instance()->irVideoUrl(), QStringLiteral("rtsp://192.168.144.240:554/stream=1"));
    QCOMPARE(book.correctFeeds(), QString());
    QCOMPARE(CompanyNetworkSettings::instance()->irVideoUrl(), QStringLiteral("rtsp://192.168.168.240:554/stream=1"));
    QVERIFY(book.strayFeeds().isEmpty());
}

void AddressBookTest::_changesDroneLink()
{
    // An open link moves to the new address by itself
    QTcpServer first;
    QTcpServer second;
    QVERIFY(first.listen(QHostAddress::LocalHost));
    QVERIFY(second.listen(QHostAddress::LocalHost));
    const QString name = QStringLiteral("TCP 127.0.0.1:%1").arg(first.serverPort());
    TCPConfiguration* const link = addLink(name, QStringLiteral("127.0.0.1"), first.serverPort());
    AddressBook book;
    // A simulator on this computer is not the drone
    QCOMPARE(book.droneHost(), QStringLiteral("192.168.168.11"));
    LinkManager::instance()->createConnectedLink(link);
    QTRY_VERIFY_WITH_TIMEOUT(first.hasPendingConnections(), TestTimeout::mediumMs());

    const QString to = QStringLiteral("127.0.0.1:%1").arg(second.serverPort());
    QCOMPARE(book.save("link:" + name, to), QString());
    QTRY_VERIFY_WITH_TIMEOUT(second.hasPendingConnections(), TestTimeout::mediumMs());
    QCOMPARE(link->name(), QStringLiteral("TCP ") + to);
    // The list follows the new name
    QTRY_COMPARE_WITH_TIMEOUT(book.value("link:TCP " + to), to, TestTimeout::mediumMs());

    LinkManager::instance()->disconnectLinkConfiguration(link);
    QTRY_VERIFY_WITH_TIMEOUT(!link->link(), TestTimeout::mediumMs());
    LinkManager::instance()->removeConfiguration(link);

    TCPConfiguration* const drone = addLink(QStringLiteral("Drone"), QStringLiteral("192.168.168.50"), 20002);
    QCOMPARE(book.droneHost(), QStringLiteral("192.168.168.50"));
    QCOMPARE(book.dronePort(), 20002);
    LinkManager::instance()->removeConfiguration(drone);
}

void AddressBookTest::_savesAndResetsEveryAddress()
{
    AddressBook book;
    const QList<std::pair<QString, QString>> addresses{
        {"videoTcp", "192.168.1.9:3001"},      {"videoUdp", "0.0.0.0:5700"},          {"gpsBase", "192.168.1.9:2102"},
        {"logDownload", "192.168.1.9:14551"},  {"logDownloadWeb", "8081"},            {"telemetry", "192.168.1.9:14446"},
        {"mavlinkCopy", "192.168.1.9:14447"},  {"dataLink", "192.168.1.9:14556"},     {"crewStation", "192.168.1.9:14701"},
        {"visionLink", "https://192.168.1.9"}, {"fleet", "https://192.168.1.9/api"},
    };
    QVERIFY(!book.restartNeeded());
    for (const auto& [id, text] : addresses) {
        QCOMPARE(book.save(id, text), QString());
        // Another list reads what was really stored
        QCOMPARE(AddressBook().value(id), text);
    }
    QVERIFY(book.restartNeeded());
    QCOMPARE(AddressBook::fleetUrl(), QStringLiteral("https://192.168.1.9/api"));

    QCOMPARE(book.resetAll(), QString());
    QCOMPARE(book.value("telemetry"), QStringLiteral("127.0.0.1:14445"));
    QCOMPARE(book.value("gpsBase"), QString());
    QCOMPARE(AddressBook::fleetUrl(), QStringLiteral("http://127.0.0.1:5001/api"));
    QVERIFY(!book.restartNeeded());
}

void AddressBookTest::_fixedWhileArmed()
{
    _connectMockLink(MAV_AUTOPILOT_ARDUPILOTMEGA);
    QVERIFY(vehicle());
    AddressBook book;
    mockLink()->setArmed(true);
    QTRY_VERIFY_WITH_TIMEOUT(book.armed(), TestTimeout::mediumMs());

    const QString before = book.value("camera");
    QVERIFY(!book.save("camera", "192.168.168.77").isEmpty());
    QVERIFY(!book.save("videoMain", "rtsp://192.168.168.77/a").isEmpty());
    QVERIFY(!book.save("crewStation", "192.168.168.77:14700").isEmpty());
    QVERIFY(!book.resetAll().isEmpty());
    QCOMPARE(book.value("camera"), before);
    QVERIFY(book.entries()["camera"].toMap()["locked"].toBool());
    // Where the live values are sent does not affect the flight
    QCOMPARE(book.save("telemetry", "192.168.1.9:14446"), QString());

    mockLink()->setArmed(false);
    QTRY_VERIFY_WITH_TIMEOUT(!book.armed(), TestTimeout::mediumMs());
    QCOMPARE(book.save("camera", "192.168.168.77"), QString());
}

void AddressBookTest::_exportsWithoutPasswords()
{
    QTemporaryDir dir;
    const QString fileName = dir.filePath(QStringLiteral("a.json"));
    AddressBook book;
    TCPConfiguration* const link = addLink(QStringLiteral("Drone"), QStringLiteral("192.168.168.50"), 20002);
    QTRY_VERIFY_WITH_TIMEOUT(book.ids().contains(QStringLiteral("link:Drone")), TestTimeout::mediumMs());
    QCOMPARE(book.save("videoMain", "rtsp://admin:geheim@192.168.168.240:8554/payload"), QString());
    QCOMPARE(book.save("videoEo", "rtsp://192.168.168.240/a?user=x&password=geheim"), QString());
    QCOMPARE(book.save("telemetry", "192.168.1.9:14446"), QString());
    QCOMPARE(book.exportFile(fileName), QString());
    QFile file(fileName);
    QVERIFY(file.open(QIODevice::ReadOnly));
    const QByteArray text = file.readAll();
    QVERIFY(!text.contains("geheim"));
    QVERIFY(text.contains("admin@192.168.168.240"));

    // Nothing to do on the computer it comes from, so its passwords stay
    QVERIFY(book.readFile(fileName)["changes"].toStringList().isEmpty());

    // Another computer
    LinkManager::instance()->removeConfiguration(link);
    QCOMPARE(book.resetAll(), QString());
    QTRY_VERIFY_WITH_TIMEOUT(!book.ids().contains(QStringLiteral("link:Drone")), TestTimeout::mediumMs());
    const QVariantMap read = book.readFile(fileName);
    QCOMPARE(read["problem"].toString(), QString());
    QVERIFY(read["changes"].toStringList().size() >= 4);
    // Reading changes nothing
    QCOMPARE(book.value("telemetry"), QStringLiteral("127.0.0.1:14445"));
    QCOMPARE(book.applyFile(), QString());
    QCOMPARE(book.value("telemetry"), QStringLiteral("192.168.1.9:14446"));
    QCOMPARE(book.value("camera"), QStringLiteral("192.168.168.240"));
    QCOMPARE(book.droneHost(), QStringLiteral("192.168.168.50"));
    QCOMPARE(book.dronePort(), 20002);
    QTRY_VERIFY_WITH_TIMEOUT(book.ids().contains(QStringLiteral("link:Drone")), TestTimeout::mediumMs());

    QmlObjectListModel* const links =
        LinkManager::instance()->property("linkConfigurations").value<QmlObjectListModel*>();
    for (int i = links->count() - 1; i >= 0; --i) {
        auto* const each = qobject_cast<LinkConfiguration*>(links->get(i));
        if (each->name() == QStringLiteral("Drone")) {
            LinkManager::instance()->removeConfiguration(each);
        }
    }
}

void AddressBookTest::_refusesBadFiles()
{
    QTemporaryDir dir;
    const QString fileName = dir.filePath(QStringLiteral("a.json"));
    AddressBook book;
    const QString before = book.value("dataLink");
    for (const char* const content :
         {"", "junk", "{}", R"({"type":"IZI GCS addresses","version":2,"addresses":{}})",
          R"({"type":"IZI GCS addresses","version":1,"addresses":{"dataLink":"192.168.1.7:1","telemetry":"1.2.3:4"}})",
          R"({"type":"IZI GCS addresses","version":1,"addresses":{"link:x":"192.168.1.300:4"}})"}) {
        QFile file(fileName);
        QVERIFY(file.open(QIODevice::WriteOnly | QIODevice::Truncate));
        (void) file.write(content);
        file.close();
        QVERIFY2(!book.readFile(fileName)["problem"].toString().isEmpty(), content);
        QCOMPARE(book.applyFile(), QString());
        QCOMPARE(book.value("dataLink"), before);
    }
    QVERIFY(!book.readFile(dir.filePath(QStringLiteral("none.json")))["problem"].toString().isEmpty());
}

void AddressBookTest::_testsDevices()
{
    AddressBook book;
    const auto state = [&book](const char* id) {
        return book.testResults()[QLatin1String(id)].toMap()["state"].toString();
    };
    QTcpServer server;
    QVERIFY(server.listen(QHostAddress::LocalHost));
    const QString url = QStringLiteral("rtsp://127.0.0.1:%1/a").arg(server.serverPort());
    const QString before = book.value("videoEo");
    book.test("videoEo", url);
    QCOMPARE(state("videoEo"), QStringLiteral("busy"));
    QTRY_COMPARE_WITH_TIMEOUT(state("videoEo"), QStringLiteral("ok"), TestTimeout::mediumMs());
    server.close();
    book.test("videoEo", url);
    QTRY_COMPARE_WITH_TIMEOUT(state("videoEo"), QStringLiteral("warn"), TestTimeout::mediumMs());
    QCOMPARE(book.value("videoEo"), before);

    // The result was about the old address
    QCOMPARE(book.save("camera", "192.168.168.41"), QString());
    QCOMPARE(state("videoEo"), QString());

    book.test("videoIr", QStringLiteral("rtsp://1.2.3/a"));
    QCOMPARE(state("videoIr"), QStringLiteral("error"));

    book.test("telemetry", QStringLiteral("127.0.0.1:14445"));
    QTRY_VERIFY_WITH_TIMEOUT(state("telemetry") != QStringLiteral("busy"), TestTimeout::longMs());
    if (state("telemetry") != QStringLiteral("ok")) {
        QSKIP("ping cannot be used on this computer");
    }
}
