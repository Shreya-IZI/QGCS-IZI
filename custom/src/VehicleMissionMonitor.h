#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QLoggingCategory>
#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QTimer>
#include <QtCore/QVariantList>

#include "MAVLinkLib.h"

class Vehicle;

Q_DECLARE_LOGGING_CATEGORY(VehicleMissionMonitorLog)

/// Keeps track of the mission stored on the active vehicle, including one that another program uploads while this app
/// is connected. The vehicle does not send such a mission here, so it is read back when it appears to have changed.
class VehicleMissionMonitor : public QObject
{
    Q_OBJECT

public:
    explicit VehicleMissionMonitor(QObject* parent = nullptr);

    static VehicleMissionMonitor* instance();

    /// Positions of the mission on the active vehicle, as last read from or written to it
    Q_INVOKABLE QVariantList waypoints() const { return _known; }

    /// Reads the mission from the vehicle again; reloaded() follows unless the read fails.
    /// Needed when a mission starts: ArduPilot does not reveal a replacement that has the same number of items.
    Q_INVOKABLE void reload();

    /// Time without further changes before a new mission is read, because items arrive one at a time
    static constexpr int CHANGE_SETTLE_MS = 3000;

signals:
    /// The vehicle holds a mission that this app did not upload
    void externalMissionFound(const QVariantList& waypoints);
    void reloaded(const QVariantList& waypoints);

private slots:
    void _onActiveVehicleChanged(Vehicle* vehicle);
    void _onMavlinkMessage(const mavlink_message_t& message);
    void _onTextMessage(int sysid, int componentid, int severity, const QString& text, const QString& description);
    void _onMissionRead();
    void _onMissionWritten(bool error);
    void _onMissionRemoved(bool error);
    void _readChangedMission();

private:
    [[nodiscard]] bool _wroteRecently() const;
    [[nodiscard]] QVariantList _readWaypoints() const;
    void _finishReload();

    QPointer<Vehicle> _vehicle;
    QTimer _changeTimer;
    QElapsedTimer _ownWriteAge;
    QVariantList _known;
    quint32 _missionKey = 0;
    bool _hasMissionKey = false;
    bool _hasKnown = false;
    bool _transferFailed = false;
    bool _reloadRequested = false;
};
