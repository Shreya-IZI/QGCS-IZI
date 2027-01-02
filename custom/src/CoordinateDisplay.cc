#include "CoordinateDisplay.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QRegularExpression>
#include <QtCore/QSettings>

#include <optional>

#include "QGCGeo.h"

Q_APPLICATION_STATIC(CoordinateDisplay, _coordinateDisplayInstance);

namespace {
constexpr const char* kSettingsKey = "Company_Coordinates/system";

bool isKnown(int system)
{
    return system >= CoordinateDisplay::Geographic && system <= CoordinateDisplay::KalianpurIIb;
}

std::optional<double> toNumber(const QString& text)
{
    bool ok = false;
    const double number = text.trimmed().toDouble(&ok);
    return ok && qIsFinite(number) ? std::optional(number) : std::nullopt;
}

/// Also accepts groups of thousands, as in "2,431,838.7"
std::optional<double> toMetres(const QString& text)
{
    static const QRegularExpression format(QStringLiteral("^(\\d+|\\d{1,3}(,\\d{3})+|\\d{1,3}( \\d{3})+)(\\.\\d*)?$"));
    QString trimmed = text.trimmed();
    if (!format.match(trimmed).hasMatch()) {
        return std::nullopt;
    }
    return toNumber(trimmed.remove(',').remove(' '));
}

QVariantMap position(const QGeoCoordinate& coord)
{
    return {{"latitude", coord.latitude()}, {"longitude", coord.longitude()}};
}

QVariantMap error(const QString& text)
{
    return {{"error", text}};
}
}  // namespace

CoordinateDisplay::CoordinateDisplay(QObject* parent) : QObject(parent)
{
    const int saved = QSettings().value(kSettingsKey, Geographic).toInt();
    _system = isKnown(saved) ? saved : Geographic;
}

CoordinateDisplay* CoordinateDisplay::instance()
{
    return _coordinateDisplayInstance();
}

void CoordinateDisplay::setSystem(int system)
{
    if (system == _system || !isKnown(system)) {
        return;
    }
    _system = system;
    QSettings().setValue(kSettingsKey, system);
    emit systemChanged();
}

QString CoordinateDisplay::text(const QGeoCoordinate& coord) const
{
    return format(_system, coord.latitude(), coord.longitude(), 6);
}

QString CoordinateDisplay::format(int system, double latitude, double longitude, int decimals)
{
    if (!QGeoCoordinate(latitude, longitude).isValid()) {
        return QStringLiteral("--");
    }
    if (system != Utm && system != KalianpurIIb) {
        return QStringLiteral("%1, %2").arg(latitude, 0, 'f', decimals).arg(longitude, 0, 'f', decimals);
    }

    const QVariantMap grid = toGrid(system, latitude, longitude);
    if (grid.isEmpty()) {
        return system == Utm ? tr("Outside UTM") : tr("Outside Zone IIB");
    }
    return QStringLiteral("%1 %2 E, %3 N")
        .arg(grid["name"].toString())
        .arg(grid["easting"].toDouble(), 0, 'f', 0)
        .arg(grid["northing"].toDouble(), 0, 'f', 0);
}

QVariantMap CoordinateDisplay::toGrid(int system, double latitude, double longitude)
{
    const QGeoCoordinate coord(latitude, longitude);
    if (!coord.isValid()) {
        return {};
    }

    double easting = 0.0;
    double northing = 0.0;
    QString zone;
    QString name;
    if (system == Utm) {
        const int number = QGCGeo::convertGeoToUTM(coord, easting, northing);
        // Zone 0 is the polar grid
        if (number <= 0) {
            return {};
        }
        zone = QString::number(number) + (latitude >= 0.0 ? 'N' : 'S');
        name = QStringLiteral("UTM ") + zone;
    } else if (system == KalianpurIIb && QGCGeo::convertGeoToKalianpurIIb(coord, easting, northing)) {
        name = QStringLiteral("IIB");
    } else {
        return {};
    }
    return {{"easting", easting}, {"northing", northing}, {"zone", zone}, {"name", name}};
}

QVariantMap CoordinateDisplay::parse(int system, const QString& first, const QString& second, const QString& zone)
{
    if (system != Utm && system != KalianpurIIb) {
        const std::optional<double> latitude = toNumber(first);
        const std::optional<double> longitude = toNumber(second);
        const QGeoCoordinate coord(latitude.value_or(qQNaN()), longitude.value_or(qQNaN()));
        return coord.isValid() ? position(coord)
                               : error(tr("Enter valid Latitude (-90..90) and Longitude (-180..180)."));
    }

    const std::optional<double> easting = toMetres(first);
    const std::optional<double> northing = toMetres(second);
    if (!easting || !northing) {
        return error(tr("Enter easting and northing in metres."));
    }

    QGeoCoordinate coord;
    if (system == KalianpurIIb) {
        return QGCGeo::convertKalianpurIIbToGeo(*easting, *northing, coord)
                   ? position(coord)
                   : error(tr("This position is outside Zone IIB."));
    }

    static const QRegularExpression zoneFormat(QStringLiteral("^(\\d{1,2})\\s*([NS])$"),
                                               QRegularExpression::CaseInsensitiveOption);
    const QRegularExpressionMatch match = zoneFormat.match(zone.trimmed());
    const int number = match.captured(1).toInt();
    if (!match.hasMatch() || number < 1 || number > 60) {
        return error(tr("Enter the zone from 1 to 60 with N for north or S for south, for example 45N."));
    }
    const bool south = match.captured(2).compare(QLatin1String("S"), Qt::CaseInsensitive) == 0;
    return QGCGeo::convertUTMToGeo(*easting, *northing, number, south, coord) && coord.isValid()
               ? position(coord)
               : error(tr("There is no such UTM position."));
}
