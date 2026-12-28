// Copyright 2026 Markov Dmitry Mikhailovich

#include "about.h"
#include "audiobookshelfapi.h"
#include "bookpageitem.h"
#include "cbzreader.h"
#include "idledetector.h"
#ifndef Q_OS_ANDROID
#include "mprisplayer.h"
#include "systemtray.h"
#endif
#include "pdfbookdocument.h"
#include "settings.h"
#include "theme.h"
#include "singleinstance.h"
#include "textbookdocument.h"

#include <QApplication>
#include <QIcon>
#include <QPalette>
#include <QQuickStyle>
#include <QStyleHints>
#include <QLocale>
#include <QTranslator>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QVariantList>
#include <QVariantMap>

int main(int argc, char *argv[]) {
    QApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("kabs"));
    app.setApplicationName(QStringLiteral("kabs"));
    app.setWindowIcon(QIcon(QStringLiteral(":/kabs.svg")));
    app.styleHints()->setColorScheme(Qt::ColorScheme::Dark);
    QQuickStyle::setStyle(QStringLiteral("Fusion"));
    QPalette pal;
    pal.setColor(QPalette::Window, QColor("#0b0e13"));
    pal.setColor(QPalette::WindowText, QColor("#f2f5f8"));
    pal.setColor(QPalette::Base, QColor("#131a24"));
    pal.setColor(QPalette::AlternateBase, QColor("#121821"));
    pal.setColor(QPalette::Text, QColor("#f2f5f8"));
    pal.setColor(QPalette::Button, QColor("#1a2431"));
    pal.setColor(QPalette::ButtonText, QColor("#f2f5f8"));
    pal.setColor(QPalette::BrightText, QColor("#ffffff"));
    pal.setColor(QPalette::Highlight, QColor("#1db954"));
    pal.setColor(QPalette::HighlightedText, QColor("#04140a"));
    pal.setColor(QPalette::ToolTipBase, QColor("#1a2431"));
    pal.setColor(QPalette::ToolTipText, QColor("#f2f5f8"));
    pal.setColor(QPalette::PlaceholderText, QColor("#7c8a9b"));
    pal.setColor(QPalette::Disabled, QPalette::Text, QColor("#8a97a8"));
    pal.setColor(QPalette::Disabled, QPalette::ButtonText, QColor("#8a97a8"));
    pal.setColor(QPalette::Disabled, QPalette::WindowText, QColor("#8a97a8"));
    app.setPalette(pal);

    QTranslator translator;
    const QString langEnv = qEnvironmentVariable("LANG");
    if (!langEnv.isEmpty()) {
        QString l = langEnv.left(langEnv.indexOf(QLatin1Char('.')));
        l.replace(QLatin1Char('-'), QLatin1Char('_'));
        QString path =
            QStringLiteral(":/translations/kabs_%1.qm").arg(l);
        if (!translator.load(path) && l.size() >= 2) {
            path = QStringLiteral(":/translations/kabs_%1.qm")
                       .arg(l.left(2));
            (void)translator.load(path);
        }
    }
    if (translator.isEmpty()) {
        const QStringList uiLanguages = QLocale::system().uiLanguages();
        for (const QString &locale : uiLanguages) {
            if (locale.size() >= 2) {
                const QString path =
                    QStringLiteral(":/translations/kabs_%1.qm")
                        .arg(locale.left(2));
                if (translator.load(path))
                    break;
            }
        }
    }
    if (!translator.isEmpty())
        app.installTranslator(&translator);

    const QStringList args = app.arguments();
    const QString oidcCallbackUrl = findCallbackUrl(args);

    SingleInstance instance(args);
    if (!instance.isPrimary())
        return 0;

    auto *settings = new Settings(&app);
    auto *api = new AudiobookshelfApi(settings, &app);

    if (!oidcCallbackUrl.isEmpty())
        api->handleOidcCallbackUrl(oidcCallbackUrl);
    QObject::connect(&instance, &SingleInstance::urlReceived,
        api, &AudiobookshelfApi::handleOidcCallbackUrl);

    qmlRegisterSingletonInstance<Settings>(
        "abs", 1, 0, "AppSettings", settings);
    auto *theme = new Theme(settings, &app);
    qmlRegisterSingletonInstance<Theme>(
        "abs", 1, 0, "Theme", theme);
    qmlRegisterSingletonInstance<AudiobookshelfApi>(
        "abs", 1, 0, "Api", api);
#ifndef Q_OS_ANDROID
    auto *mpris = new MprisPlayer(&app);
    QObject::connect(mpris, &MprisPlayer::quitRequested,
        &QApplication::quit);
    qmlRegisterSingletonInstance<MprisPlayer>("abs", 1, 0, "Mpris",
        mpris);
    auto *tray = new SystemTray(&app);
    qmlRegisterSingletonInstance<SystemTray>("abs", 1, 0, "Tray",
        tray);
#endif
    qmlRegisterSingletonInstance<IdleDetector>("abs", 1, 0, "IdleDetector",
        new IdleDetector(&app));

    qmlRegisterType<BookPageItem>("abs.reader", 1, 0, "BookPageItem");
    qmlRegisterType<TextBookDocument>("abs.reader", 1, 0, "TextBookDocument");
    qmlRegisterType<CbzReader>("abs.reader", 1, 0, "CbzReader");
    qmlRegisterType<PdfBookDocument>("abs.reader", 1, 0, "PdfBookDocument");

    QQmlApplicationEngine engine;
    QQmlContext *ctx = engine.rootContext();
    ctx->setContextProperty(QStringLiteral("aboutVersion"), aboutVersion());
    ctx->setContextProperty(QStringLiteral("singleInstance"), &instance);

    QVariantList deps;
    for (const auto &d : aboutDependencies()) {
        QVariantMap m;
        m[QStringLiteral("name")] = d.name;
        m[QStringLiteral("version")] = d.version;
        deps.append(m);
    }
    ctx->setContextProperty(QStringLiteral("aboutDependencies"), deps);

    QObject::connect(&app, &QApplication::aboutToQuit, [api, &engine]() {
        const QList<QObject *> roots = engine.rootObjects();
        if (!roots.isEmpty()) {
            QMetaObject::invokeMethod(roots.constFirst(),
                "savePlayerSession");
        }
        api->closeSession();
    });

    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed,
        &app, [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.loadFromModule(QStringLiteral("abs"), QStringLiteral("App"));

    return app.exec();
}
