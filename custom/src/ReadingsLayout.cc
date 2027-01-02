#include "ReadingsLayout.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QJsonArray>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>
#include <QtCore/QSettings>

#include <algorithm>
#include <cmath>

#include "Fact.h"
#include "SettingsManager.h"
#include "UnitsSettings.h"

Q_APPLICATION_STATIC(ReadingsLayout, _readingsLayoutInstance);

namespace {
constexpr const char* kSettingsKey = "Company_Readings/layout";
constexpr qsizetype kMaxKeys = 100;

bool sameNumber(double a, double b)
{
    return a == b || (std::isnan(a) && std::isnan(b));
}

QStringList toStrings(const QJsonValue& value)
{
    QStringList strings;
    for (const QJsonValue& item : value.toArray()) {
        if (item.isString() && !strings.contains(item.toString()) && strings.size() < kMaxKeys) {
            strings.append(item.toString());
        }
    }
    return strings;
}

/// Values this version of the app knows, in case the settings come from another one
QStringList knownOnly(QStringList strings, const QStringList& known)
{
    (void) strings.removeIf([&known](const QString& string) { return !known.contains(string); });
    return strings;
}

double toNumber(const QString& text, bool& ok)
{
    QString trimmed = text.trimmed();
    ok = true;
    if (trimmed.isEmpty()) {
        return qQNaN();
    }
    const double number = trimmed.replace(',', '.').toDouble(&ok);
    ok = ok && std::isfinite(number);
    return number;
}
}  // namespace

bool ReadingsLayout::Limits::operator==(const Limits& other) const
{
    return below == other.below && sameNumber(amber, other.amber) && sameNumber(red, other.red) && units == other.units;
}

ReadingsLayout::State::State()
    : tiles{"altitude", "speed", "battery", "homeDistance"},
      strip{"altitude", "speed", "climb", "heading", "link", "satellites", "battery"},
      sectionOrder(knownSections()),
      limits{{"battery", {.below = true, .amber = 30.0, .red = 15.0, .units = {}}}}
{
}

ReadingsLayout* ReadingsLayout::instance()
{
    return _readingsLayoutInstance();
}

const QStringList& ReadingsLayout::knownValues()
{
    static const QStringList values{
        "altitude",       "altitudeAmsl",  "speed",       "airSpeed",    "climb",       "heading",
        "homeDistance",   "homeDirection", "battery",     "batteryVoltage", "batteryCurrent", "batteryUsed",
        "batteryTime",    "gps",           "satellites",  "link",        "gimbalPan",   "gimbalTilt",
        "gimbalHeading",  "targetDistance", "laser",      "zoom"};
    return values;
}

const QStringList& ReadingsLayout::knownSections()
{
    static const QStringList sections{"tether", "drone",  "power",  "mag",   "camera",
                                      "location", "gimbal", "change", "splash"};
    return sections;
}

ReadingsLayout::ReadingsLayout(QObject* parent) : QObject(parent)
{
    // The app applies other units after a restart
    UnitsSettings* const units = SettingsManager::instance()->unitsSettings();
    _units = QStringLiteral("%1/%2/%3")
                 .arg(units->verticalDistanceUnits()->rawValue().toString(),
                      units->horizontalDistanceUnits()->rawValue().toString(), units->speedUnits()->rawValue().toString());
    _load();
}

QVariantMap ReadingsLayout::limits() const
{
    QVariantMap map;
    for (auto it = _state.limits.cbegin(); it != _state.limits.cend(); ++it) {
        QVariantMap entry{{"below", it->below}, {"outdated", it->units != _unitsOf(it.key())}};
        if (!std::isnan(it->amber)) {
            entry["amber"] = it->amber;
        }
        if (!std::isnan(it->red)) {
            entry["red"] = it->red;
        }
        map[it.key()] = entry;
    }
    return map;
}

QString ReadingsLayout::_unitsOf(const QString& value) const
{
    static const QStringList dependent{"altitude", "altitudeAmsl", "speed", "airSpeed", "climb", "homeDistance"};
    return dependent.contains(value) ? _units : QString();
}

bool ReadingsLayout::_setAt(QStringList& list, int index, const QString& value)
{
    if (index < 0 || index > list.size() || index >= kMaxTiles || !knownValues().contains(value)) {
        return false;
    }
    const qsizetype current = list.indexOf(value);
    if (current == index) {
        return true;
    }
    if (index == list.size()) {
        if (current >= 0) {
            return false;
        }
        list.append(value);
    } else if (current >= 0) {
        // Already shown elsewhere: trade places
        list.swapItemsAt(current, index);
    } else {
        list[index] = value;
    }
    return true;
}

bool ReadingsLayout::setTile(int index, const QString& value)
{
    if (!_setAt(_state.tiles, index, value)) {
        return false;
    }
    _save();
    return true;
}

bool ReadingsLayout::removeTile(int index)
{
    if (index < 0 || index >= _state.tiles.size() || _state.tiles.size() <= kMinTiles) {
        return false;
    }
    _state.tiles.removeAt(index);
    _save();
    return true;
}

bool ReadingsLayout::setStripValue(int index, const QString& value)
{
    if (!_setAt(_state.strip, index, value)) {
        return false;
    }
    _save();
    return true;
}

bool ReadingsLayout::removeStripValue(int index)
{
    if (index < 0 || index >= _state.strip.size() || _state.strip.size() <= 1) {
        return false;
    }
    _state.strip.removeAt(index);
    _save();
    return true;
}

void ReadingsLayout::setShown(const QString& key, bool shown)
{
    if (!knownSections().contains(key.section('.', 0, 0)) || _state.hidden.contains(key) != shown) {
        return;
    }
    if (shown) {
        (void) _state.hidden.removeAll(key);
    } else {
        _state.hidden.append(key);
    }
    _save();
}

void ReadingsLayout::setCollapsed(const QString& section, bool collapsed)
{
    if (!knownSections().contains(section) || _state.collapsed.contains(section) == collapsed) {
        return;
    }
    if (collapsed) {
        _state.collapsed.append(section);
    } else {
        (void) _state.collapsed.removeAll(section);
    }
    _save();
}

bool ReadingsLayout::moveSection(const QString& section, int offset)
{
    const qsizetype from = _state.sectionOrder.indexOf(section);
    const qsizetype to = from + offset;
    if (from < 0 || to < 0 || to >= _state.sectionOrder.size()) {
        return false;
    }
    _state.sectionOrder.move(from, to);
    _save();
    return true;
}

QString ReadingsLayout::setLimits(const QString& value, bool below, const QString& amber, const QString& red)
{
    if (!knownValues().contains(value) || value == QLatin1String("gps")) {
        return tr("Limits cannot be set for this value.");
    }
    bool amberOk = false;
    bool redOk = false;
    const Limits limits{below, toNumber(amber, amberOk), toNumber(red, redOk), _unitsOf(value)};
    if (!amberOk || !redOk) {
        return tr("Enter numbers only.");
    }
    if (std::isnan(limits.amber) && std::isnan(limits.red)) {
        return tr("Enter at least one number.");
    }
    if (below && limits.red > limits.amber) {
        return tr("Red must be lower than amber.");
    }
    if (!below && limits.red < limits.amber) {
        return tr("Red must be higher than amber.");
    }
    _state.limits[value] = limits;
    _save();
    return {};
}

void ReadingsLayout::clearLimits(const QString& value)
{
    if (_state.limits.remove(value)) {
        _save();
    }
}

void ReadingsLayout::reset()
{
    _state = State();
    _save();
}

void ReadingsLayout::_load()
{
    const QJsonDocument document = QJsonDocument::fromJson(QSettings().value(kSettingsKey).toString().toUtf8());
    if (!document.isObject()) {
        return;
    }
    const QJsonObject saved = document.object();

    const QStringList tiles = knownOnly(toStrings(saved["tiles"]), knownValues()).mid(0, kMaxTiles);
    if (tiles.size() >= kMinTiles) {
        _state.tiles = tiles;
    }
    const QStringList strip = knownOnly(toStrings(saved["strip"]), knownValues()).mid(0, kMaxTiles);
    if (!strip.isEmpty()) {
        _state.strip = strip;
    }
    QStringList order = knownOnly(toStrings(saved["sectionOrder"]), knownSections());
    for (const QString& section : knownSections()) {
        if (!order.contains(section)) {
            order.append(section);
        }
    }
    _state.sectionOrder = order;
    _state.hidden = toStrings(saved["hidden"]);
    (void) _state.hidden.removeIf([](const QString& key) { return !knownSections().contains(key.section('.', 0, 0)); });
    _state.collapsed = knownOnly(toStrings(saved["collapsed"]), knownSections());

    if (saved["limits"].isObject()) {
        _state.limits.clear();
        const QJsonObject limits = saved["limits"].toObject();
        for (auto it = limits.begin(); it != limits.end(); ++it) {
            const QJsonObject entry = it->toObject();
            const Limits loaded{entry["below"].toBool(true), entry["amber"].toDouble(qQNaN()),
                                entry["red"].toDouble(qQNaN()), entry["units"].toString()};
            if (knownValues().contains(it.key()) && !(std::isnan(loaded.amber) && std::isnan(loaded.red))) {
                _state.limits[it.key()] = loaded;
            }
        }
    }
}

void ReadingsLayout::_save()
{
    if (isDefault()) {
        QSettings().remove(kSettingsKey);
        emit changed();
        return;
    }
    QJsonObject limits;
    for (auto it = _state.limits.cbegin(); it != _state.limits.cend(); ++it) {
        QJsonObject entry{{"below", it->below}, {"units", it->units}};
        if (!std::isnan(it->amber)) {
            entry["amber"] = it->amber;
        }
        if (!std::isnan(it->red)) {
            entry["red"] = it->red;
        }
        limits[it.key()] = entry;
    }
    const QJsonObject layout{{"tiles", QJsonArray::fromStringList(_state.tiles)},
                             {"strip", QJsonArray::fromStringList(_state.strip)},
                             {"sectionOrder", QJsonArray::fromStringList(_state.sectionOrder)},
                             {"hidden", QJsonArray::fromStringList(_state.hidden)},
                             {"collapsed", QJsonArray::fromStringList(_state.collapsed)},
                             {"limits", limits}};
    QSettings().setValue(kSettingsKey, QString::fromUtf8(QJsonDocument(layout).toJson(QJsonDocument::Compact)));
    emit changed();
}
