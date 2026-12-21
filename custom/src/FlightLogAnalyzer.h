#pragma once

#include <QtCore/QDateTime>
#include <QtCore/QObject>
#include <QtCore/QString>
#include <QtCore/QStringList>
#include <QtCore/QVariantList>
#include <QtCore/QVariantMap>

class LogFileParser;

/// \brief Post-flight log analyzer, anomaly detector, battery/fleet analytics store, and report exporter.
///
/// Wraps QGroundControl's unified LogFileParser (.bin, .log, .ulg) to compute:
///  - Flight summary KPIs (duration, distance, max alt/speed, GPS quality, battery drain)
///  - Map track replay path and time-indexed telemetry lookup
///  - Automatic issue detection (EKF, GPS, vibration, failsafes, brownout, compass, motor imbalance)
///  - Persistent local history for battery pack health, fleet utilization, maintenance alerts, and pilot logbook
///  - PDF and CSV flight report exports
class FlightLogAnalyzer : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool         analyzing           READ analyzing           NOTIFY analyzingChanged)
    Q_PROPERTY(float        progress            READ progress            NOTIFY progressChanged)
    Q_PROPERTY(bool         hasAnalysis         READ hasAnalysis         NOTIFY analysisChanged)
    Q_PROPERTY(QString      errorMessage        READ errorMessage        NOTIFY errorMessageChanged)
    Q_PROPERTY(QString      currentFilePath     READ currentFilePath     NOTIFY analysisChanged)
    Q_PROPERTY(QString      currentFileName     READ currentFileName     NOTIFY analysisChanged)
    Q_PROPERTY(QVariantMap  summary             READ summary             NOTIFY analysisChanged)
    Q_PROPERTY(QVariantList anomalies           READ anomalies           NOTIFY analysisChanged)
    Q_PROPERTY(QVariantList trackPath           READ trackPath           NOTIFY analysisChanged)
    Q_PROPERTY(QVariantList modeSegments        READ modeSegments        NOTIFY analysisChanged)
    Q_PROPERTY(double       minTimestamp        READ minTimestamp        NOTIFY analysisChanged)
    Q_PROPERTY(double       maxTimestamp        READ maxTimestamp        NOTIFY analysisChanged)
    Q_PROPERTY(int          healthScore         READ healthScore         NOTIFY analysisChanged)
    Q_PROPERTY(QString      healthStatus        READ healthStatus        NOTIFY analysisChanged)

    // Persistent analytics across flights (battery health, fleet, maintenance, pilot logbook)
    Q_PROPERTY(QVariantList flightHistory       READ flightHistory       NOTIFY historyChanged)
    Q_PROPERTY(QVariantList batteryPacks        READ batteryPacks        NOTIFY historyChanged)
    Q_PROPERTY(QVariantList droneStats          READ droneStats          NOTIFY historyChanged)
    Q_PROPERTY(QVariantList pilotLogbook        READ pilotLogbook        NOTIFY historyChanged)
    Q_PROPERTY(QVariantList maintenanceAlerts   READ maintenanceAlerts   NOTIFY historyChanged)
    Q_PROPERTY(QVariantMap  fleetOverview       READ fleetOverview       NOTIFY historyChanged)

public:
    explicit FlightLogAnalyzer(QObject *parent = nullptr);
    ~FlightLogAnalyzer() override;

    static FlightLogAnalyzer *instance();

    [[nodiscard]] bool analyzing() const;
    [[nodiscard]] float progress() const;
    [[nodiscard]] bool hasAnalysis() const { return _hasAnalysis; }
    [[nodiscard]] QString errorMessage() const { return _errorMessage; }
    [[nodiscard]] QString currentFilePath() const { return _currentFilePath; }
    [[nodiscard]] QString currentFileName() const { return _currentFileName; }
    [[nodiscard]] QVariantMap summary() const { return _summary; }
    [[nodiscard]] QVariantList anomalies() const { return _anomalies; }
    [[nodiscard]] QVariantList trackPath() const { return _trackPath; }
    [[nodiscard]] QVariantList modeSegments() const { return _modeSegments; }
    [[nodiscard]] double minTimestamp() const { return _minTimestamp; }
    [[nodiscard]] double maxTimestamp() const { return _maxTimestamp; }
    [[nodiscard]] int healthScore() const { return _healthScore; }
    [[nodiscard]] QString healthStatus() const { return _healthStatus; }

    [[nodiscard]] QVariantList flightHistory() const { return _flightHistory; }
    [[nodiscard]] QVariantList batteryPacks() const { return _batteryPacks; }
    [[nodiscard]] QVariantList droneStats() const { return _droneStats; }
    [[nodiscard]] QVariantList pilotLogbook() const { return _pilotLogbook; }
    [[nodiscard]] QVariantList maintenanceAlerts() const { return _maintenanceAlerts; }
    [[nodiscard]] QVariantMap fleetOverview() const { return _fleetOverview; }

    /// Start asynchronous analysis of a .bin, .log, or .ulg file.
    Q_INVOKABLE void analyzeFile(const QString &filePath,
                                 const QString &droneId = QString(),
                                 const QString &batteryId = QString(),
                                 const QString &pilotName = QString());

    /// Clear current active analysis (keeps persistent history).
    Q_INVOKABLE void clearAnalysis();

    /// Update metadata tags (drone, battery pack, pilot) for the currently analyzed flight and persist.
    Q_INVOKABLE void updateCurrentFlightTags(const QString &droneId,
                                             const QString &batteryId,
                                             const QString &pilotName);

    /// Returns {latitude, longitude, altitude, speed, voltage, current, mode} at timestampSeconds.
    Q_INVOKABLE QVariantMap telemetryAtTime(double timestampSeconds) const;

    /// Export current flight analysis to CSV. Returns true on success.
    Q_INVOKABLE bool exportCsvReport(const QString &filePath) const;

    /// Export current flight analysis to a formatted PDF report. Returns true on success.
    Q_INVOKABLE bool exportPdfReport(const QString &filePath) const;

    /// Export the pilot logbook / flight history table to CSV. Returns true on success.
    Q_INVOKABLE bool exportLogbookCsv(const QString &filePath) const;

    /// Remove a flight entry from local analytics history by id.
    Q_INVOKABLE void removeHistoryEntry(const QString &entryId);

    /// Mark a maintenance alert as serviced (resets baseline hours/cycles for that component).
    Q_INVOKABLE void markMaintenanceServiced(const QString &assetKey, const QString &componentType);

    /// Build a compact plain-text summary for the HomeScreen AI assistant.
    Q_INVOKABLE QString aiBatteryDrainInsight() const;
    Q_INVOKABLE QString aiLatestFlightSummary() const;
    Q_INVOKABLE QString aiAnomalyInsight() const;
    Q_INVOKABLE QString aiMaintenanceInsight() const;

    /// List saved .plan mission files in dirPath (newest first) for Mission Planner quick-reuse.
    Q_INVOKABLE QVariantList listSavedMissions(const QString &dirPath) const;

    /// Ensure dirPath exists and return a timestamped .plan file path for auto-saving on upload.
    Q_INVOKABLE QString buildAutoMissionFilePath(const QString &dirPath,
                                                 const QString &prefix = QStringLiteral("Mission")) const;

    /// Copy a local log file to a user-selected destination path (Save / Download copy).
    Q_INVOKABLE bool copyLogFile(const QString &sourcePath, const QString &destinationPath) const;

signals:
    void analyzingChanged();
    void progressChanged();
    void analysisChanged();
    void errorMessageChanged();
    void historyChanged();
    void analysisFinished(bool ok, const QString &message);

private slots:
    void _onParseFinished(const QString &filePath, bool ok, const QString &errorMessage);

private:
    void _computeAnalysis();
    void _detectAnomalies();
    void _analyzeTLogFile(const QString &filePath);
    void _analyzeCsvFile(const QString &filePath);
    void _recordCurrentFlightToHistory();
    void _rebuildAggregates();
    void _loadHistory();
    void _saveHistory() const;
    [[nodiscard]] QString _historyFilePath() const;
    [[nodiscard]] QString _firstExistingField(const QStringList &candidates) const;
    static double _haversineMeters(double lat1, double lon1, double lat2, double lon2);
    static QString _formatDuration(double seconds);

    struct TLogSample {
        double timeSec = 0.0;
        double lat = 0.0;
        double lon = 0.0;
        bool hasCoord = false;
        double alt = 0.0;
        double speed = 0.0;
        double voltage = 0.0;
        double current = 0.0;
        double gimbalPitch = 0.0;
        double gimbalRoll = 0.0;
        double gimbalYaw = 0.0;
        bool hasGimbal = false;
        QString mode;
    };

    struct BinPayloadSample {
        double timeSec = 0.0;
        bool hasGimbal = false;
        double gimbalPitch = 0.0;
        double gimbalRoll = 0.0;
        double gimbalYaw = 0.0;
        double hfov = 0.0;
        double vfov = 0.0;
        double dfov = 0.0;
        double liveGsd = 0.0;
        bool hasTarget = false;
        double targetLat = 0.0;
        double targetLon = 0.0;
        double lrfM = 0.0;
    };

    LogFileParser *_parser = nullptr;
    bool _hasAnalysis = false;
    bool _isTLog = false;
    QVector<TLogSample> _tlogSamples;
    QVector<BinPayloadSample> _binPayloadSamples;
    QString _errorMessage;
    QString _currentFilePath;
    QString _currentFileName;
    QString _pendingDroneId;
    QString _pendingBatteryId;
    QString _pendingPilotName;

    // Cached resolved field names for fast scrub lookups
    QString _altField;
    QString _speedField;
    QString _voltField;
    QString _currField;
    QString _mahField;
    QString _gimbalPitchField;
    QString _gimbalRollField;
    QString _gimbalYawField;
    QString _remField;
    QString _satField;
    QString _hdopField;

    QVariantMap _summary;
    QVariantList _anomalies;
    QVariantList _trackPath;
    QVariantList _modeSegments;
    double _minTimestamp = 0.0;
    double _maxTimestamp = 0.0;
    int _healthScore = 100;
    QString _healthStatus = QStringLiteral("Healthy");

    QVariantList _flightHistory;
    QVariantMap _serviceBaselines; // key: "droneId:component" -> servicedHoursOrCycles
    QVariantList _batteryPacks;
    QVariantList _droneStats;
    QVariantList _pilotLogbook;
    QVariantList _maintenanceAlerts;
    QVariantMap _fleetOverview;
};
