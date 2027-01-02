#pragma once

#include <QtCore/QList>
#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QStringList>
#include <QtCore/QVariantMap>

#include <functional>

class LinkConfiguration;

/// Every network address of the devices and servers the app connects to, in one list.
///
/// The addresses stay where the rest of the app keeps them; this only reads, checks and writes them. An address is one
/// text, such as "192.168.1.10:14550" or a full video URL.
class AddressBook : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QStringList ids READ ids NOTIFY idsChanged)
    /// By ID: group, title, hint, value, fallback, locked, testable, resettable
    Q_PROPERTY(QVariantMap entries READ entries NOTIFY changed)
    /// By ID: state ("busy", "ok", "warn", "error") and text of the last test
    Q_PROPERTY(QVariantMap testResults READ testResults NOTIFY testResultsChanged)
    Q_PROPERTY(bool armed READ armed NOTIFY changed)
    /// Names of the video feeds that do not point to the camera's address
    Q_PROPERTY(QStringList strayFeeds READ strayFeeds NOTIFY changed)
    Q_PROPERTY(QString cameraHost READ cameraHost NOTIFY changed)
    Q_PROPERTY(QString droneHost READ droneHost NOTIFY changed)
    Q_PROPERTY(int dronePort READ dronePort NOTIFY changed)
    Q_PROPERTY(bool restartNeeded READ restartNeeded NOTIFY changed)

public:
    explicit AddressBook(QObject* parent = nullptr);
    ~AddressBook() override = default;

    static AddressBook* instance();

    /// The fleet server to use from the next start: QGC_FLEET_API_URL, then the saved one, then this computer
    [[nodiscard]] static QString fleetUrl();
    /// The object that controls the camera, with the properties vioHost, vioHostOverride and vioPort
    void setCameraControl(QObject* control);

    [[nodiscard]] QStringList ids() const;
    [[nodiscard]] QVariantMap entries() const;
    [[nodiscard]] QVariantMap testResults() const { return _testResults; }
    [[nodiscard]] bool armed() const;
    [[nodiscard]] QStringList strayFeeds() const;
    [[nodiscard]] QString cameraHost() const;
    [[nodiscard]] QString droneHost() const;
    [[nodiscard]] int dronePort() const;
    [[nodiscard]] bool restartNeeded() const;

    Q_INVOKABLE QString value(const QString& id) const;
    /// Why the address cannot be used, or an empty text
    Q_INVOKABLE QString check(const QString& id, const QString& text) const;
    /// Returns why it was not saved, or an empty text
    Q_INVOKABLE QString save(const QString& id, const QString& text);
    /// Points the stray video feeds to the camera. Their ports and paths stay.
    Q_INVOKABLE QString correctFeeds();
    Q_INVOKABLE QString reset(const QString& id);
    Q_INVOKABLE QString resetAll();
    /// Only looks whether the device answers. Nothing is changed or sent to it.
    Q_INVOKABLE void test(const QString& id, const QString& text);

    /// Writes all addresses without passwords
    Q_INVOKABLE QString exportFile(const QString& fileName) const;
    /// Reads a file without using it yet. Returns problem, or changes: one line for each address that would change.
    Q_INVOKABLE QVariantMap readFile(const QString& fileName);
    /// Uses the addresses of the last file read
    Q_INVOKABLE QString applyFile();

signals:
    void idsChanged();
    void changed();
    void testResultsChanged();

private:
    enum class Kind
    {
        Ip,        ///< IPv4 address
        IpPort,    ///< IPv4 address and port
        HostPort,  ///< IPv4 address or computer name, and port
        Port,
        Video,     ///< rtsp:// URL and similar
        Server,    ///< Web address; https unless on this computer
    };

    struct Entry
    {
        QString id;
        QString group;
        QString title;
        QString hint;
        Kind kind = Kind::HostPort;
        QString fallback;                                 ///< Value after a reset
        std::function<QString()> read;
        std::function<QString(const QString&)> write;     ///< Returns a problem or an empty text
        bool flight = false;                              ///< Fixed while a drone is armed
        bool mayBeEmpty = false;
        bool resettable = true;
        bool derived = false;                             ///< Follows from other entries
        int minPort = 1;
        std::function<bool()> inUse = {};                 ///< Already connected, so there is nothing to test
        std::function<QString()> fixedBecause = {};       ///< Why it cannot be typed, or an empty text
    };

    void _build();
    void _addLinks();
    void _watchVehicles();
    [[nodiscard]] const Entry* _find(const QString& id) const;
    [[nodiscard]] QString _check(const Entry& entry, const QString& text) const;
    [[nodiscard]] QString _lockReason(const Entry& entry) const;
    [[nodiscard]] LinkConfiguration* _droneLink() const;
    QString _setCamera(const QString& ip);
    void _createLink(const QString& name, const QString& text);
    void _setTestResult(const QString& id, const QString& state, const QString& text);
    void _ping(const QString& id, const QString& host);
    void _connectTo(const QString& id, const QString& host, int port);

    QList<Entry> _entries;
    QVariantMap _testResults;
    QVariantMap _fileValues;
    QPointer<QObject> _cameraControl;
    QString _fleetUrlAtStart;
};
