#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QString>
#include <QtCore/QTimer>
#include <QtPositioning/QGeoCoordinate>

#include <functional>
#include <optional>

class QModelIndex;
class Vehicle;

/// Takes still photos for mapping: by distance, by time, or at the photo points of the survey the drone is flying.
/// Points the camera straight down first, and pauses while photos would be of no use. Never flies the drone.
class MappingController : public QObject
{
    Q_OBJECT

    Q_PROPERTY(State state READ state NOTIFY changed)
    Q_PROPERTY(bool active READ active NOTIFY changed)
    /// Start by itself when the mission is flown, and stop after landing. Off at every program start.
    Q_PROPERTY(bool withMission READ withMission WRITE setWithMission NOTIFY changed)
    /// Why no photos are being taken, or what is wrong with them
    Q_PROPERTY(QString message READ message NOTIFY changed)
    Q_PROPERTY(bool cameraMoved READ cameraMoved NOTIFY changed)
    Q_PROPERTY(Mode mode READ mode WRITE setMode NOTIFY changed)
    Q_PROPERTY(int overlapPct READ overlapPct WRITE setOverlapPct NOTIFY changed)
    Q_PROPERTY(double intervalSec READ intervalSec WRITE setIntervalSec NOTIFY changed)
    /// Shortest time the camera needs between two photos
    Q_PROPERTY(double cameraPauseSec READ cameraPauseSec WRITE setCameraPauseSec NOTIFY changed)
    /// NaN if height or field of view are not known
    Q_PROPERTY(double spacingM READ spacingM NOTIFY changed)
    Q_PROPERTY(double maxSpeedMps READ maxSpeedMps NOTIFY changed)
    Q_PROPERTY(double nextPhotoM READ nextPhotoM NOTIFY changed)
    Q_PROPERTY(bool tooFast READ tooFast NOTIFY changed)
    Q_PROPERTY(int photoCount READ photoCount NOTIFY changed)
    Q_PROPERTY(int missedCount READ missedCount NOTIFY changed)
    Q_PROPERTY(QString cameraName READ cameraName NOTIFY changed)

public:
    enum class State
    {
        Idle,
        Aiming,
        Running,
        Paused,
    };
    Q_ENUM(State)

    enum class Mode
    {
        Distance,
        Time,
        Survey,
    };
    Q_ENUM(Mode)

    /// What the drone and camera report now
    struct Status
    {
        bool drone = false;
        bool droneLinkLost = false;
        bool armed = false;
        bool missionFlying = false;
        QGeoCoordinate position;  ///< Invalid without a GPS position
        double heightM = qQNaN();
        double speedMps = 0.0;
        bool payloadCamera = false;  ///< The camera on its own network, otherwise photos are left to the drone
        bool gimbal = false;
        double tiltDeg = qQNaN();
        double hfovDeg = qQNaN();
        bool cameraAllowed = true;
    };

    explicit MappingController(QObject* parent = nullptr);
    ~MappingController() override;

    static MappingController* instance();

    [[nodiscard]] State state() const { return _state; }
    [[nodiscard]] bool active() const { return _state != State::Idle; }
    [[nodiscard]] bool withMission() const { return _withMission; }
    [[nodiscard]] QString message() const;
    [[nodiscard]] bool cameraMoved() const { return _state == State::Paused && _cameraMoved; }
    [[nodiscard]] Mode mode() const { return _mode; }
    [[nodiscard]] int overlapPct() const { return _overlapPct; }
    [[nodiscard]] double intervalSec() const { return _intervalSec; }
    [[nodiscard]] double cameraPauseSec() const { return _cameraPauseSec; }
    [[nodiscard]] double spacingM() const;
    [[nodiscard]] double maxSpeedMps() const;
    [[nodiscard]] double nextPhotoM() const;
    [[nodiscard]] bool tooFast() const;
    [[nodiscard]] int photoCount() const { return _photoCount; }
    [[nodiscard]] int missedCount() const { return _missedCount; }
    [[nodiscard]] QString cameraName() const;

    void setWithMission(bool enabled);
    void setMode(Mode mode);
    void setOverlapPct(int percent);
    void setIntervalSec(double seconds);
    void setCameraPauseSec(double seconds);

    /// Returns why mapping cannot start, or an empty text
    Q_INVOKABLE QString start();
    Q_INVOKABLE void stop();
    /// One photo now, whether mapping or not
    Q_INVOKABLE void takePhoto();
    /// Points the camera down again after it was moved
    Q_INVOKABLE void aimDown();
    /// Reads height, speed and camera again, for the panel while idle
    Q_INVOKABLE void refresh();

signals:
    void changed();
    void notice(const QString& text, bool warning);

private slots:
    void _onActiveVehicleChanged(Vehicle* vehicle);
    void _onDronePhotoPoint(const QModelIndex& parent, int first, int last);
    void _onPhotoResult(bool taken);

private:
    friend class MappingControllerTest;

    struct PhotoRow
    {
        int number = 0;
        qint64 utcMs = 0;
        QGeoCoordinate position;
        double heightM = qQNaN();
        double tiltDeg = qQNaN();
        QString pcFile;
    };

    static constexpr double kDownDeg = -90.0;

    void _tick();
    void _followMission();
    void _aim();
    void _finish();
    void _setState(State state, const QString& reason = QString());
    [[nodiscard]] QString _pauseReason();
    void _followDistance();
    void _photoPoint(const QGeoCoordinate& position);
    void _capture(const QGeoCoordinate& position);
    void _writeRow(const QString& result);
    void _saveSettings() const;
    [[nodiscard]] bool _cameraReady() const;

    // Replaced in tests
    std::function<Status()> _readStatus;
    std::function<void()> _pointDown;
    /// Second argument: also have the drone record the photo in its log. Returns the name of the copy on this PC.
    std::function<QString(const QGeoCoordinate&, bool)> _takePhoto;
    std::function<void()> _stopDroneTrigger;

    Status _status;
    State _state = State::Idle;
    QString _reason;
    bool _cameraMoved = false;
    bool _withMission = false;
    bool _startedByMission = false;
    bool _doneThisFlight = false;  ///< Stopped by hand, so not started again before the next flight
    bool _toldWhyNot = false;
    QElapsedTimer _missionWithoutPhotos;
    bool _usesPayloadCamera = false;
    Mode _mode = Mode::Distance;
    int _overlapPct = 75;
    double _intervalSec = 3.0;
    double _cameraPauseSec = 2.0;
    int _photoCount = 0;
    int _missedCount = 0;
    int _photoNumber = 0;
    QGeoCoordinate _lastPhotoPosition;
    std::optional<PhotoRow> _unconfirmed;
    QString _listPath;
    QElapsedTimer _sincePhoto;
    QElapsedTimer _sinceAim;
    QElapsedTimer _flyingWithoutPoint;
    QTimer _timer;
    QPointer<Vehicle> _vehicle;
};
