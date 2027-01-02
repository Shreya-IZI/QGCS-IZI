#pragma once

#include <QtCore/QLoggingCategory>
#include "QGCCorePlugin.h"

class CustomOptions;
class CompanyPayloadInterface;
class GremsyVioPayloadAdapter;
class QQmlApplicationEngine;
class VideoFrameMirror;

Q_DECLARE_LOGGING_CATEGORY(CustomPluginLog)

class CustomPlugin : public QGCCorePlugin
{
    Q_OBJECT

public:
    explicit CustomPlugin(QObject *parent = nullptr);
    ~CustomPlugin() override;

    static QGCCorePlugin *instance();

    // Overrides from QGCCorePlugin
    QGCOptions *options() override;
    void adjustSettingMetaData(const QString &settingsGroup, FactMetaData &metaData, bool &userVisible) override;
    void paletteOverride(const QString &colorName, QGCPalette::PaletteColorInfo_t &colorInfo) override;
    void createRootWindow(QQmlApplicationEngine *qmlEngine) override;
    QString videoTimeText(qint64 arrivalMs) const override;

private:
    CustomOptions *_options = nullptr;
    CompanyPayloadInterface *_payloadAdapter = nullptr;
    GremsyVioPayloadAdapter *_vioAdapter = nullptr;
    VideoFrameMirror *_pipVideoMirror = nullptr;
};
