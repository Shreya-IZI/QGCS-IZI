#include "MissionReport.h"

#include <algorithm>
#include <cmath>

#include <QtCore/QApplicationStatic>
#include <QtCore/QDir>
#include <QtCore/QDirIterator>
#include <QtCore/QFile>
#include <QtCore/QFileInfo>
#include <QtCore/QHash>
#include <QtCore/QLocale>
#include <QtCore/QRegularExpression>
#include <QtCore/QUrl>
#include <QtCore/QtEndian>
#include <QtCore/QtMath>
#include <QtGui/QDesktopServices>
#include <QtGui/QImageReader>
#include <QtGui/QPageSize>
#include <QtGui/QPainter>
#include <QtGui/QPainterPath>
#include <QtGui/QPdfWriter>
#include <QtGui/QTextDocument>

#include "AppSettings.h"
#include "CoordinateDisplay.h"
#include "Fact.h"
#include "SettingsManager.h"

Q_APPLICATION_STATIC(MissionReport, _missionReportInstance);

namespace {

/// Reads the files this app writes: names in the first line, no line breaks inside of values
class Table
{
public:
    explicit Table(const QString& path) : _file(path)
    {
        if (_file.open(QIODevice::ReadOnly)) {
            const QList<QByteArray> names = _file.readLine().trimmed().split(',');
            for (qsizetype i = 0; i < names.size(); ++i) {
                _columns.insert(names.at(i), i);
            }
        }
    }

    bool next()
    {
        if (_file.atEnd()) {
            return false;
        }
        _row = _file.readLine().trimmed().split(',');
        return true;
    }

    [[nodiscard]] QByteArray text(const char* column) const
    {
        const qsizetype at = _columns.value(column, -1);
        return at >= 0 && at < _row.size() ? _row.at(at) : QByteArray();
    }

    [[nodiscard]] double number(const char* column) const
    {
        bool ok = false;
        const double value = text(column).toDouble(&ok);
        return ok ? value : qQNaN();
    }

    [[nodiscard]] QDateTime time(const char* column) const
    {
        return QDateTime::fromString(QString::fromLatin1(text(column)), Qt::ISODateWithMs);
    }

    [[nodiscard]] QGeoCoordinate place() const
    {
        const double latitude = number("Latitude_deg");
        const double longitude = number("Longitude_deg");
        // Zeros are written when the drone had no position
        return latitude == 0. && longitude == 0. ? QGeoCoordinate() : QGeoCoordinate(latitude, longitude);
    }

private:
    QFile _file;
    QHash<QByteArray, qsizetype> _columns;
    QList<QByteArray> _row;
};

constexpr qint64 kLongestPauseMs = 60'000;
constexpr qint64 kShortestFlightMs = 10'000;
constexpr qint64 kMarginS = 60;

const QString kNewPage = QStringLiteral(" style='page-break-before:always'");

std::optional<MissionReport::Flight> lastFlightOf(const QString& file)
{
    Table table(file);
    std::optional<MissionReport::Flight> found;
    MissionReport::Flight flight;
    double firstUsed = qQNaN();
    const auto finish = [&found, &flight]() {
        if (flight.start.isValid() && flight.start.msecsTo(flight.end) >= kShortestFlightMs) {
            found = flight;
        }
    };
    const auto keep = [](double& kept, double value, bool larger) {
        if (std::isfinite(value) && (!std::isfinite(kept) || (larger ? value > kept : value < kept))) {
            kept = value;
        }
    };
    while (table.next()) {
        if (table.text("Event") != "TELEMETRY" || table.text("Armed") != "1") {
            continue;
        }
        const QDateTime time = table.time("Timestamp");
        if (!time.isValid()) {
            continue;
        }
        if (!flight.start.isValid() || std::abs(flight.end.msecsTo(time)) > kLongestPauseMs) {
            finish();
            flight = MissionReport::Flight();
            flight.file = file;
            flight.start = time;
            firstUsed = qQNaN();
        }
        flight.end = time;

        const QGeoCoordinate place = table.place();
        if (place.isValid() && !flight.path.isEmpty() && flight.path.constLast().place.isValid()) {
            const double step = flight.path.constLast().place.distanceTo(place);
            // Less is the noise of a GPS that stands still
            constexpr double kSmallestStepM = 1.;
            if (step >= kSmallestStepM) {
                flight.distanceM += step;
                flight.path.append({time, place});
            }
        } else if (place.isValid()) {
            flight.path.append({time, place});
        }
        const QString mode = QString::fromUtf8(table.text("FlightMode"));
        if (!mode.isEmpty() && !flight.modes.contains(mode)) {
            flight.modes.append(mode);
        }
        keep(flight.highestM, table.number("AltRel_m"), true);
        keep(flight.fastestMps, table.number("GroundSpeed_mps"), true);
        const double volts = table.number("BatteryVoltage_V");
        if (volts > 0.) {
            keep(flight.lowestV, volts, false);
        }
        const double percent = table.number("BatteryPercent");
        if (percent >= 0.) {
            flight.startPercent = std::isfinite(flight.startPercent) ? flight.startPercent : percent;
            flight.endPercent = percent;
        }
        const double used = table.number("BatteryConsumed_mAh");
        if (used >= 0.) {
            firstUsed = std::isfinite(firstUsed) ? firstUsed : used;
            flight.usedMah = used - firstUsed;
        }
    }
    finish();
    return found;
}

QString localTime(const QDateTime& time, const QString& format)
{
    return time.toLocalTime().toString(format);
}

/// A round length that fits
double scaleLength(double longestM)
{
    const double power = std::pow(10., std::floor(std::log10(longestM)));
    for (const double step : {5., 2.}) {
        if (step * power <= longestM) {
            return step * power;
        }
    }
    return power;
}

}  // namespace

MissionReport::MissionReport(QObject* parent) : QObject(parent)
{
    _pool.setMaxThreadCount(1);
}

MissionReport::~MissionReport()
{
    (void) _pool.waitForDone();
}

MissionReport* MissionReport::instance()
{
    return _missionReportInstance();
}

std::optional<MissionReport::Flight> MissionReport::lastFlight(const QString& telemetryFolder)
{
    // The names start with the time
    const QStringList files = QDir(telemetryFolder).entryList({QStringLiteral("*_telemetry.csv")}, QDir::Files,
                                                              QDir::Name | QDir::Reversed);
    for (const QString& file : files) {
        const std::optional<Flight> flight = lastFlightOf(QDir(telemetryFolder).filePath(file));
        if (flight) {
            return flight;
        }
    }
    return std::nullopt;
}

QList<MissionReport::Photo> MissionReport::photosOf(const Flight& flight, const QString& photoFolder)
{
    QStringList tables{QDir(photoFolder).filePath(QStringLiteral("snapshots_metadata.csv"))};
    QDirIterator missions(QDir(photoFolder).filePath(QStringLiteral("Missions")), {QStringLiteral("geotags.csv")},
                          QDir::Files, QDirIterator::Subdirectories);
    while (missions.hasNext()) {
        tables.append(missions.next());
    }

    QList<Photo> photos;
    for (const QString& path : std::as_const(tables)) {
        const QDir folder = QFileInfo(path).dir();
        Table table(path);
        while (table.next()) {
            Photo photo;
            photo.time = table.time("Timestamp");
            if (!photo.time.isValid()) {
                photo.time = table.time("TimestampUTC");
            }
            if (!photo.time.isValid() || photo.time < flight.start.addSecs(-kMarginS) ||
                photo.time > flight.end.addSecs(kMarginS)) {
                continue;
            }
            photo.name = QFileInfo(QString::fromUtf8(table.text("Filename"))).fileName();
            photo.place = table.place();
            for (const QString& place : {photo.name, QStringLiteral("Splashes/") + photo.name}) {
                if (!photo.name.isEmpty() && QFileInfo(folder.filePath(place)).isFile()) {
                    photo.file = folder.filePath(place);
                }
            }
            if (!photo.place.isValid()) {
                constexpr qint64 kNearMs = 2000;
                for (const Point& point : flight.path) {
                    if (std::abs(point.time.msecsTo(photo.time)) <= kNearMs) {
                        photo.place = point.place;
                        break;
                    }
                }
            }
            photos.append(photo);
        }
    }
    std::ranges::stable_sort(photos, {}, &Photo::time);
    return photos;
}

QStringList MissionReport::filesOf(const Flight& flight, const Folders& folders)
{
    QStringList files{flight.file};
    const QDateTime from = flight.start.addSecs(-kMarginS);
    const QDateTime to = flight.end.addSecs(kMarginS);
    const auto add = [&](const QString& folder, const QStringList& types, const auto& startOf, bool endIsKnown) {
        for (const QFileInfo& info : QDir(folder).entryInfoList(types, QDir::Files, QDir::Name)) {
            const QDateTime started = startOf(info);
            // Logs of the drone are downloaded later, so only their start tells
            const QDateTime ended = endIsKnown ? info.lastModified() : started;
            if (started.isValid() && started <= to && ended >= from) {
                files.append(info.absoluteFilePath());
            }
        }
    };
    // Their names have the time when they were closed, but the first message in them has its own time
    const auto firstMessage = [](const QFileInfo& info) {
        QFile file(info.filePath());
        const QByteArray time = file.open(QIODevice::ReadOnly) ? file.read(sizeof(quint64)) : QByteArray();
        return time.size() == sizeof(quint64)
                   ? QDateTime::fromMSecsSinceEpoch(qFromBigEndian<quint64>(time.constData()) / 1000)
                   : QDateTime();
    };
    // Such as "log_0_2026-12-29-15-22-58.bin" or "2026-12-29_18.14.15.mp4", in local time
    const auto nameOf = [](const QFileInfo& info) {
        static const QRegularExpression stamp(
            QStringLiteral("(\\d{4})-(\\d\\d)-(\\d\\d)[ _-](\\d\\d)[-.](\\d\\d)[-.](\\d\\d)"));
        const QRegularExpressionMatch match = stamp.match(info.fileName());
        const auto part = [&match](int index) { return match.captured(index).toInt(); };
        return match.hasMatch() ? QDateTime(QDate(part(1), part(2), part(3)), QTime(part(4), part(5), part(6)))
                                : QDateTime();
    };
    add(folders.telemetry, {QStringLiteral("*.tlog")}, firstMessage, true);
    add(folders.logs, {QStringLiteral("*.bin"), QStringLiteral("*.ulg"), QStringLiteral("*.log")}, nameOf, false);
    add(folders.videos, {QStringLiteral("*.mp4"), QStringLiteral("*.mkv"), QStringLiteral("*.mov")}, nameOf, true);
    return files;
}

QImage MissionReport::drawPath(const Flight& flight, const QList<Photo>& photos)
{
    if (flight.path.isEmpty()) {
        return QImage();
    }
    const QGeoCoordinate origin = flight.path.constFirst().place;
    const QGeoCoordinate nearby(origin.latitude() + .001, origin.longitude());
    const double metresPerLatitude = origin.distanceTo(nearby) * 1000.;
    const double metresPerLongitude = metresPerLatitude * std::cos(qDegreesToRadians(origin.latitude()));
    const auto metres = [&](const QGeoCoordinate& place) {
        return QPointF((place.longitude() - origin.longitude()) * metresPerLongitude,
                       (origin.latitude() - place.latitude()) * metresPerLatitude);
    };
    QPolygonF line;
    for (const Point& point : flight.path) {
        line.append(metres(point.place));
    }
    QRectF area = line.boundingRect();
    // A drone that stood still is still a picture
    constexpr double kSmallestM = 20.;
    const double wider = std::max(0., kSmallestM - area.width()) / 2.;
    const double higher = std::max(0., kSmallestM - area.height()) / 2.;
    area.adjust(-wider, -higher, wider, higher);

    constexpr int kWidth = 1800;
    constexpr int kHeight = 1200;
    constexpr int kMargin = 130;
    const double scale = std::min((kWidth - 2. * kMargin) / area.width(), (kHeight - 2. * kMargin) / area.height());
    const auto at = [&](const QPointF& point) {
        return QPointF(kWidth / 2., kHeight / 2.) + (point - area.center()) * scale;
    };

    QImage image(kWidth, kHeight, QImage::Format_RGB32);
    image.fill(QColor(0xf8, 0xfa, 0xfc));
    QPainter painter(&image);
    painter.setRenderHint(QPainter::Antialiasing);
    QFont font = painter.font();
    font.setPixelSize(32);
    painter.setFont(font);

    QPainterPath path(at(line.constFirst()));
    for (const QPointF& point : std::as_const(line)) {
        path.lineTo(at(point));
    }
    painter.setPen(QPen(QColor(0x25, 0x63, 0xeb), 6, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
    painter.drawPath(path);

    const auto mark = [&](const QPointF& point, const QColor& color, const QString& text, bool below) {
        painter.setPen(QPen(Qt::white, 4));
        painter.setBrush(color);
        painter.drawEllipse(point, 16, 16);
        painter.setPen(color.darker(130));
        painter.drawText(point + QPointF(24, below ? 40 : -16), text);
    };
    for (qsizetype i = 0; i < photos.size(); ++i) {
        if (photos.at(i).place.isValid()) {
            painter.setPen(QPen(Qt::white, 3));
            painter.setBrush(QColor(0xd9, 0x77, 0x06));
            const QPointF point = at(metres(photos.at(i).place));
            painter.drawEllipse(point, 20, 20);
            painter.setPen(Qt::white);
            font.setPixelSize(22);
            painter.setFont(font);
            painter.drawText(QRectF(point - QPointF(20, 20), QSizeF(40, 40)), Qt::AlignCenter, QString::number(i + 1));
        }
    }
    font.setPixelSize(32);
    painter.setFont(font);
    mark(at(line.constFirst()), QColor(0x16, 0xa3, 0x4a), tr("Start"), false);
    mark(at(line.constLast()), QColor(0xdc, 0x26, 0x26), tr("End"), true);

    painter.setPen(QPen(QColor(0x1f, 0x29, 0x37), 5));
    const double length = scaleLength(kWidth / 4. / scale);
    const QPointF left(60, kHeight - 50);
    painter.drawLine(left, left + QPointF(length * scale, 0));
    painter.drawLine(left - QPointF(0, 12), left + QPointF(0, 12));
    painter.drawLine(left + QPointF(length * scale, -12), left + QPointF(length * scale, 12));
    painter.drawText(left + QPointF(0, -24), tr("%1 m").arg(length));
    const QPointF north(kWidth - 70, 60);
    painter.drawLine(north, north + QPointF(0, 80));
    painter.drawLine(north, north + QPointF(-16, 24));
    painter.drawLine(north, north + QPointF(16, 24));
    painter.drawText(QRectF(north + QPointF(-40, 84), QSizeF(80, 44)), Qt::AlignCenter, tr("N"));
    return image;
}

bool MissionReport::write(const QString& file, const Flight& flight, const Folders& folders, int system)
{
    const QList<Photo> photos = photosOf(flight, folders.photos);
    const auto number = [](double value, int decimals, const QString& unit) {
        return std::isfinite(value) ? QString::number(value, 'f', decimals) + QLatin1Char(' ') + unit
                                    : tr("not recorded");
    };
    const auto place = [system](const QGeoCoordinate& coord) {
        constexpr int kDecimals = 6;
        return coord.isValid() ? CoordinateDisplay::format(system, coord.latitude(), coord.longitude(), kDecimals)
                               : tr("no position");
    };
    QString rows;
    const auto row = [&rows](const QString& name, const QString& value) {
        rows += QStringLiteral("<tr><td width='35%' bgcolor='#f3f4f6'><b>%1</b></td><td width='65%'>%2</td></tr>")
                    .arg(name.toHtmlEscaped(), value.toHtmlEscaped());
    };
    const qint64 seconds = flight.start.secsTo(flight.end);
    const QString clock = QStringLiteral("HH:mm:ss");
    row(tr("Date"), localTime(flight.start, QStringLiteral("d MMMM yyyy")));
    row(tr("Motors on"), tr("%1 to %2, computer's local time")
                             .arg(localTime(flight.start, clock), localTime(flight.end, clock)));
    row(tr("Duration"), tr("%1 min %2 s").arg(seconds / 60).arg(seconds % 60));
    row(tr("Distance flown"), flight.path.isEmpty() ? tr("not recorded") : number(flight.distanceM, 0, tr("m")));
    row(tr("Greatest height above home"), number(flight.highestM, 1, tr("m")));
    row(tr("Greatest speed over ground"), number(flight.fastestMps, 1, tr("m/s")));
    row(tr("Battery"), std::isfinite(flight.startPercent)
                           ? tr("%1 % to %2 %").arg(flight.startPercent, 0, 'f', 0).arg(flight.endPercent, 0, 'f', 0)
                           : tr("not recorded"));
    row(tr("Lowest battery voltage"), number(flight.lowestV, 1, tr("V")));
    row(tr("Battery used"), number(flight.usedMah, 0, tr("mAh")));
    row(tr("Flight modes"), flight.modes.join(QStringLiteral(", ")));
    if (!flight.path.isEmpty()) {
        row(tr("Start position"), place(flight.path.constFirst().place));
        row(tr("End position"), place(flight.path.constLast().place));
    }

    QTextDocument document;
    QFont font = document.defaultFont();
    font.setPointSize(10);
    document.setDefaultFont(font);
    const QString table = QStringLiteral("<table width='100%' cellspacing='0' cellpadding='4' border='1' "
                                         "style='border-collapse:collapse; border-color:#d1d5db'>%1</table>");
    QString html = QStringLiteral("<h1>%1</h1><p style='color:#6b7280'>%2</p>")
                       .arg(tr("Mission Report").toHtmlEscaped(),
                            tr("Made by IZI GCS on %1").arg(QDateTime::currentDateTime().toString(
                                QStringLiteral("d MMMM yyyy, HH:mm"))).toHtmlEscaped()) + table.arg(rows);

    html += QStringLiteral("<h2>%1</h2>").arg(tr("Flight path").toHtmlEscaped());
    constexpr int kPathWidth = 620;
    if (const QImage path = drawPath(flight, photos); !path.isNull()) {
        document.addResource(QTextDocument::ImageResource, QUrl(QStringLiteral("path")), path);
        html += QStringLiteral("<p><img src='path' width='%1'></p>").arg(kPathWidth);
    } else {
        html += QStringLiteral("<p>%1</p>")
                    .arg(tr("The drone had no GPS position, so there is no path.").toHtmlEscaped());
    }

    const bool hasPictures = std::ranges::any_of(photos, [](const Photo& photo) { return !photo.file.isEmpty(); });
    html += QStringLiteral("<h2%1>%2</h2>").arg(hasPictures ? kNewPage : QString(),
                                                tr("Photos: %1").arg(photos.size()).toHtmlEscaped());
    constexpr qsizetype kMostPictures = 24;
    constexpr int kPictureWidth = 300;
    qsizetype shown = 0;
    qsizetype elsewhere = 0;
    QString cells;
    for (qsizetype i = 0; i < photos.size(); ++i) {
        const Photo& photo = photos.at(i);
        elsewhere += photo.file.isEmpty() ? 1 : 0;
        if (photo.file.isEmpty() || shown == kMostPictures) {
            continue;
        }
        QImageReader reader(photo.file);
        reader.setAutoTransform(true);
        const QSize size = reader.size();
        if (size.isValid()) {
            reader.setScaledSize(size.scaled(3 * kPictureWidth, 3 * kPictureWidth, Qt::KeepAspectRatio));
        }
        const QImage picture = reader.read();
        const QString caption = QStringLiteral("%1. %2<br>%3, %4").arg(i + 1).arg(
            photo.name.toHtmlEscaped(), localTime(photo.time, clock), place(photo.place).toHtmlEscaped());
        QString content = tr("The photo cannot be read.").toHtmlEscaped();
        if (!picture.isNull()) {
            const QString name = QStringLiteral("photo%1").arg(i);
            document.addResource(QTextDocument::ImageResource, QUrl(name), picture);
            content = QStringLiteral("<img src='%1' width='%2'>").arg(name).arg(kPictureWidth);
        }
        cells += (shown % 2 ? QString() : QStringLiteral("<tr>")) +
                 QStringLiteral("<td width='50%'>%1<br>%2</td>").arg(content, caption) +
                 (shown % 2 ? QStringLiteral("</tr>") : QString());
        ++shown;
    }
    if (shown > 0) {
        html += QStringLiteral("<table width='100%' cellpadding='4'>%1%2</table>")
                    .arg(cells, shown % 2 ? QStringLiteral("<td></td></tr>") : QString());
    }
    const qsizetype left = photos.size() - elsewhere - shown;
    if (left > 0) {
        html += QStringLiteral("<p>%1</p>").arg(tr("%1 more photos are in %2").arg(left).arg(
            QDir::toNativeSeparators(folders.photos)).toHtmlEscaped());
    }
    if (elsewhere > 0) {
        html += QStringLiteral("<p>%1</p>").arg(
            tr("Not on this computer, maybe on the camera's memory card: %1").arg(elsewhere).toHtmlEscaped());
    }

    QString files;
    for (const QString& path : filesOf(flight, folders)) {
        const QFileInfo info(path);
        files += QStringLiteral("<tr><td>%1</td><td>%2</td></tr>").arg(
            QDir::toNativeSeparators(info.absoluteFilePath()).toHtmlEscaped(),
            QLocale().formattedDataSize(info.size()).toHtmlEscaped());
    }
    html += QStringLiteral("<h2%1>%2</h2>").arg(kNewPage, tr("Logs and videos on this computer").toHtmlEscaped()) +
            table.arg(files);
    document.setHtml(html);

    QFile output(file);
    if (!output.open(QIODevice::WriteOnly)) {
        return false;
    }
    QPdfWriter writer(&output);
    writer.setPageSize(QPageSize(QPageSize::A4));
    writer.setPageMargins(QMarginsF());     // The document adds its own
    writer.setTitle(tr("Mission Report"));
    document.print(&writer);
    return output.flush() && output.size() > 0;
}

void MissionReport::make()
{
    if (_busy) {
        return;
    }
    _busy = true;
    emit busyChanged();

    AppSettings* const settings = SettingsManager::instance()->appSettings();
    const Folders folders{settings->telemetrySavePath(), settings->photoSavePath(), settings->videoSavePath(),
                          settings->logSavePath()};
    const QDir reports(QDir(settings->savePath()->rawValue().toString()).filePath(QStringLiteral("Reports")));
    const int system = CoordinateDisplay::instance()->system();

    _pool.start([this, folders, reports, system]() {
        QString file;
        QString error;
        const std::optional<Flight> flight = lastFlight(folders.telemetry);
        if (!flight) {
            error = tr("No flight found. A report needs a recording with the motors on.");
        } else {
            file = reports.filePath(QStringLiteral("Mission_Report_%1.pdf")
                                        .arg(localTime(flight->start, QStringLiteral("yyyy-MM-dd_HH-mm-ss"))));
            if (!reports.mkpath(QStringLiteral(".")) || !write(file, *flight, folders, system)) {
                error = tr("The report cannot be saved: %1").arg(QDir::toNativeSeparators(file));
                file.clear();
            }
        }
        (void) QMetaObject::invokeMethod(this, [this, file, error]() {
            _busy = false;
            emit busyChanged();
            emit finished(file, error);
        }, Qt::QueuedConnection);
    });
}

void MissionReport::open(const QString& file)
{
    (void) QDesktopServices::openUrl(QUrl::fromLocalFile(file));
}
