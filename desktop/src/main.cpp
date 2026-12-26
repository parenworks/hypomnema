#include <QFontDatabase>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QIcon>
#include <QKeySequence>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QSettings>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>
#include <cstdio>
#include <cstring>

#include "backend.h"
#include "scroller.h"
#include "theme.h"
#include "translator.h"
#include "writing.h"

int main(int argc, char *argv[]) {
    const bool mail = argc == 3 && !std::strcmp(argv[1], "--mail");
    const bool eml = argc == 2 && QString::fromLocal8Bit(argv[1]).endsWith(".eml", Qt::CaseInsensitive);
    if (argc > 1) {
        if (!std::strcmp(argv[1], "--version")) {
            std::puts("Hypomnema Desktop 0.1.0");
            return 0;
        }
        if (!std::strcmp(argv[1], "--help")) {
            std::puts("hypomnema [--dashboard | --today | --capture | FILE.org | FILE.eml | --mail correspondence|note|task|project]");
            return 0;
        }
        if (!mail && !eml && (argc != 2 || (std::strcmp(argv[1], "--capture") && std::strcmp(argv[1], "--today")
                          && std::strcmp(argv[1], "--dashboard")
                          && !QString::fromLocal8Bit(argv[1]).endsWith(".org", Qt::CaseInsensitive))))
            return 1;
    }
    QVariantMap mailInput;
    if (mail) {
        const auto mode = QString::fromLocal8Bit(argv[2]);
        if (!QStringList{"correspondence", "note", "task", "project"}.contains(mode)) return 1;
        QFile input;
        if (!input.open(stdin, QIODevice::ReadOnly)) return 1;
        constexpr int limit = 4 * 1024 * 1024;
        QByteArray bytes;
        while (bytes.size() <= limit) {
            auto chunk = input.read(qMin(qsizetype(65536), limit + 1 - bytes.size()));
            if (chunk.isEmpty()) break;
            bytes.append(chunk);
        }
        if (input.error() != QFileDevice::NoError || bytes.isEmpty() || bytes.size() > limit || bytes.startsWith("From ")) {
            std::fputs("Choose one message up to 4 MiB.\n", stderr);
            return 1;
        }
        mailInput = {{"kind", mode}, {"message", QString::fromLatin1(bytes.toBase64())}};
    } else if (eml) {
        mailInput = {{"path", QFileInfo(QString::fromLocal8Bit(argv[1])).absoluteFilePath()}};
    }
    QGuiApplication app(argc, argv);
    app.setApplicationName("hypomnema");
    app.setApplicationVersion("0.1.0");

    // Matches the window to hypomnema.desktop, so the compositor (Wayland app_id)
    // and the launcher pick up the installed icon. The compiled-in copy covers
    // a run from build/, and needs qt6-svg's icon engine.
    app.setDesktopFileName("hypomnema");
    app.setWindowIcon(QIcon::fromTheme("hypomnema", QIcon(":/hypomnema.svg")));

    QQuickStyle::setStyle("Material");
    for (const auto &font : {"space-grotesk", "manrope-normal", "ibm-plex-mono"})
        QFontDatabase::addApplicationFont(QString(":/%1.woff2").arg(font));

    // Installed before anything is translated, and every qsTr() binding is
    // re-evaluated when the Omarchy language changes.
    Translator translator;
    app.installTranslator(&translator);

    Scroller scroller;
    Theme theme;
    Backend backend;
    auto keys = qEnvironmentVariable("OMARCHY_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
    const bool capture = argc == 2 && !std::strcmp(argv[1], "--capture");
    const bool today = argc == 2 && !std::strcmp(argv[1], "--today");
    const bool dashboard = argc == 2 && !std::strcmp(argv[1], "--dashboard");
    if (argc == 2 && !capture && !today && !dashboard && !eml) backend.setImportFile(QString::fromLocal8Bit(argv[1]));
    app.setQuitOnLastWindowClosed(false);
    QObject::connect(&app, &QGuiApplication::lastWindowClosed, &backend, &Backend::shutdown);
    // Closing was already confirmed, or the offscreen harness finished.
    QObject::connect(&backend, &Backend::stopped, &app, [] { QCoreApplication::exit(0); });

    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    const bool remember = argc == 1 && !qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT");
    QSettings prefs(QStandardPaths::writableLocation(QStandardPaths::StateLocation) + "/window.ini",
                    QSettings::IniFormat);
    const auto writing = qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT") ? QVariantMap{} : Writing::load(prefs);
    QVariantMap initial = writing;
    initial["capture"] = capture;
    initial["mailInput"] = mailInput;
    initial["startToday"] = today;
    initial["startDashboard"] = dashboard;
    if (remember || ((today || dashboard) && !qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT")))
        backend.setWorkspaceFile(prefs.fileName());
    if (remember) {
        initial["width"] = qBound(740, prefs.value("width", 1360).toInt(), 8192);
        initial["height"] = qBound(480, prefs.value("height", 850).toInt(), 8192);
        initial["appearance"] = qBound(0, prefs.value("appearance", 0).toInt(), 2);
    }
    engine.setInitialProperties(initial);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty()) {
        // The notebook child may still be starting when QML loading fails.
        QTimer::singleShot(0, &backend, &Backend::shutdown);
        app.exec();
        return 1;
    }
    if (!writing.isEmpty()) {
        auto *root = engine.rootObjects().first();
        QObject::connect(&app, &QCoreApplication::aboutToQuit, root, [root, &prefs, writing, remember] {
            Writing::save(prefs, root, writing);
            if (remember)
                for (auto key : {"width", "height", "appearance"}) prefs.setValue(key, root->property(key));
        });
    }

    // `omarchy agent look app` runs the app offscreen with these set, to see
    // the window without a display: size it to OMARCHY_LOOK_SIZE when given,
    // press the keys in OMARCHY_LOOK_KEYS through the window's Shortcuts,
    // save it once it has settled, and quit.
    if (const QString shot = qEnvironmentVariable("OMARCHY_LOOK_SCREENSHOT"); !shot.isEmpty()) {
        const QStringList size = qEnvironmentVariable("OMARCHY_LOOK_SIZE").split('x');
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()); window && size.size() == 2)
            window->resize(size[0].toInt(), size[1].toInt());
        for (int i = 0; i < keys.size(); ++i) {
            QTimer::singleShot(800 + i * 300, &engine, [&engine, &keys] {
                const QKeySequence key(keys.takeFirst());
                for (QObject *shortcut : engine.rootObjects().constFirst()->findChildren<QObject *>()) {
                    if (qstrcmp(shortcut->metaObject()->className(), "QQuickShortcut") == 0
                        && shortcut->property("enabled").toBool()
                        && QKeySequence(shortcut->property("sequence").toString()) == key) {
                        QMetaObject::invokeMethod(shortcut, "activated");
                        break;
                    }
                }
            });
        }
        const int delay = qEnvironmentVariableIsSet("OMARCHY_LOOK_DELAY_MS") ? qEnvironmentVariableIntValue("OMARCHY_LOOK_DELAY_MS") : 1500;
        QTimer::singleShot(800 + keys.size() * 300 + delay, &engine, [&engine, &backend, shot] {
            if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()))
                window->grabWindow().save(shot);
            backend.shutdown();
        });
    }

    return app.exec();
}
