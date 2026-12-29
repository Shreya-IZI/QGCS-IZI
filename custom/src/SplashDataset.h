#pragma once

#include <QtCore/QRectF>
#include <QtCore/QString>
#include <QtCore/QVariantMap>
#include <QtGui/QImage>

/// Collects photos of detected splashes for training an AI model: unmarked photos, their boxes in YOLO format, and a
/// datasheet with one row per photo. A person fills in the datasheet's is_splash column, as detections can be wrong.
namespace SplashDataset {
/// @param box The splash without any margin, in fractions of the photo
/// @param details Values for the datasheet columns that the photo does not tell, by column name
/// @return false if the photo, its box or its row could not be saved
bool add(const QString& folder, const QString& name, const QImage& photo, const QRectF& box,
         const QVariantMap& details);
}  // namespace SplashDataset
