#include "SplashDataset.h"

#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QStringList>

namespace {
// tools/prepare_splash_training.py reads these columns
const QStringList kColumns{"photo",
                           "is_splash",
                           "event",
                           "source",
                           "time_utc",
                           "box_x",
                           "box_y",
                           "box_width",
                           "box_height",
                           "photo_width",
                           "photo_height",
                           "size",
                           "confidence",
                           "latitude",
                           "longitude",
                           "distance_m",
                           "location_approximate",
                           "drone_altitude_m"};

bool write(const QString& path, QIODevice::OpenMode mode, const QString& text)
{
    QFile file(path);
    const QByteArray bytes = text.toUtf8();
    return file.open(mode) && file.write(bytes) == bytes.size() && file.flush();
}

QString csvField(QString value)
{
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
        value = '"' + value.replace("\"", "\"\"") + '"';
    }
    return value;
}
}  // namespace

bool SplashDataset::add(const QString& folder, const QString& name, const QImage& photo, const QRectF& box,
                        const QVariantMap& details)
{
    const QDir dir(folder);
    if (photo.isNull() || !dir.mkpath("images") || !dir.mkpath("labels") ||
        !photo.save(dir.filePath("images/" + name + ".jpg"), "JPG", 95)) {
        return false;
    }
    const auto fraction = [](double value) { return QString::number(value, 'f', 6); };
    const QStringList label{"0", fraction(box.center().x()), fraction(box.center().y()), fraction(box.width()),
                            fraction(box.height())};
    if (!write(dir.filePath("labels/" + name + ".txt"), QIODevice::WriteOnly, label.join(' ') + '\n')) {
        return false;
    }

    QVariantMap row = details;
    row["photo"] = name + ".jpg";
    row["box_x"] = qRound(box.x() * photo.width());
    row["box_y"] = qRound(box.y() * photo.height());
    row["box_width"] = qRound(box.width() * photo.width());
    row["box_height"] = qRound(box.height() * photo.height());
    row["photo_width"] = photo.width();
    row["photo_height"] = photo.height();
    QStringList fields;
    for (const QString& column : kColumns) {
        fields.append(csvField(row.value(column).toString()));
    }
    const QString datasheet = dir.filePath("datasheet.csv");
    const QString header = QFile::exists(datasheet) ? QString() : kColumns.join(',') + '\n';
    return write(datasheet, QIODevice::Append, header + fields.join(',') + '\n');
}
