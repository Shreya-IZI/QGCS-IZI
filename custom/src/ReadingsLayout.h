#pragma once

#include <QtCore/QHash>
#include <QtCore/QObject>
#include <QtCore/QStringList>
#include <QtCore/QVariantMap>

/// Which flight values the operator wants to see, and where. Only affects the screen of this computer.
class ReadingsLayout : public QObject
{
    Q_OBJECT

    /// Large tiles at the top of the readings panel
    Q_PROPERTY(QStringList tiles READ tiles NOTIFY changed)
    /// Strip at the bottom, shown while the panel is hidden
    Q_PROPERTY(QStringList strip READ strip NOTIFY changed)
    /// Panel sections from top to bottom, including hidden ones
    Q_PROPERTY(QStringList sectionOrder READ sectionOrder NOTIFY changed)
    /// Sections ("drone") and single values ("drone.climb") that are not shown
    Q_PROPERTY(QStringList hidden READ hidden NOTIFY changed)
    Q_PROPERTY(QStringList collapsed READ collapsed NOTIFY changed)
    /// By value: {below: bool, amber: number, red: number, outdated: bool}. Either number can be missing. Outdated
    /// limits were entered in other units and must not be used.
    Q_PROPERTY(QVariantMap limits READ limits NOTIFY changed)
    Q_PROPERTY(bool isDefault READ isDefault NOTIFY changed)
    Q_PROPERTY(int minTiles MEMBER kMinTiles CONSTANT)
    Q_PROPERTY(int maxTiles MEMBER kMaxTiles CONSTANT)

public:
    explicit ReadingsLayout(QObject* parent = nullptr);

    static ReadingsLayout* instance();

    /// Values that tiles, strip and limits can use
    [[nodiscard]] static const QStringList& knownValues();
    [[nodiscard]] static const QStringList& knownSections();

    [[nodiscard]] const QStringList& tiles() const { return _state.tiles; }
    [[nodiscard]] const QStringList& strip() const { return _state.strip; }
    [[nodiscard]] const QStringList& sectionOrder() const { return _state.sectionOrder; }
    [[nodiscard]] const QStringList& hidden() const { return _state.hidden; }
    [[nodiscard]] const QStringList& collapsed() const { return _state.collapsed; }
    [[nodiscard]] QVariantMap limits() const;
    [[nodiscard]] bool isDefault() const { return _state == State(); }

    /// Index equal to the number of tiles adds one
    Q_INVOKABLE bool setTile(int index, const QString& value);
    Q_INVOKABLE bool removeTile(int index);
    Q_INVOKABLE bool setStripValue(int index, const QString& value);
    Q_INVOKABLE bool removeStripValue(int index);
    Q_INVOKABLE void setShown(const QString& key, bool shown);
    Q_INVOKABLE void setCollapsed(const QString& section, bool collapsed);
    /// Offset -1 is one up, 1 is one down
    Q_INVOKABLE bool moveSection(const QString& section, int offset);
    /// An empty text leaves that level out. Returns what is wrong, or an empty text if the limits were saved.
    Q_INVOKABLE QString setLimits(const QString& value, bool below, const QString& amber, const QString& red);
    Q_INVOKABLE void clearLimits(const QString& value);
    Q_INVOKABLE void reset();

signals:
    void changed();

private:
    friend class ReadingsLayoutTest;

    static constexpr int kMinTiles = 2;
    static constexpr int kMaxTiles = 8;

    struct Limits
    {
        bool below = true;
        double amber = qQNaN();
        double red = qQNaN();
        QString units;  ///< Unit settings when they were entered, empty if the value does not depend on them

        bool operator==(const Limits& other) const;
    };

    struct State
    {
        State();
        bool operator==(const State& other) const = default;

        QStringList tiles;
        QStringList strip;
        QStringList sectionOrder;
        QStringList hidden;
        QStringList collapsed;
        QHash<QString, Limits> limits;
    };

    void _load();
    void _save();
    [[nodiscard]] QString _unitsOf(const QString& value) const;
    static bool _setAt(QStringList& list, int index, const QString& value);

    State _state;
    QString _units;
};
