#include <QFontDatabase>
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
#include "theme.h"
#include "translator.h"
#include "writing.h"

static int runWindow(QGuiApplication &, Theme &, Translator &, Notebook &, int, char **, QStringList &);

int main(int argc, char *argv[]) {
    if (argc > 1) {
        if (!std::strcmp(argv[1], "--version")) {
            std::puts("Hypomnema Desktop 0.1.0");
            return 0;
        }
        if (!std::strcmp(argv[1], "--help")) {
            std::puts("hypomnema [--today | --capture | FILE.org]   Plan today, capture a note or review a file.");
            return 0;
        }
        if (argc != 2 || (std::strcmp(argv[1], "--capture") && std::strcmp(argv[1], "--today")
                          && !QString::fromLocal8Bit(argv[1]).endsWith(".org", Qt::CaseInsensitive)))
            return 1;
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

    Theme theme;
    Notebook book = Notebook::initial();
    auto keys = qEnvironmentVariable("OMARCHY_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
    do {
        const int result = runWindow(app, theme, translator, book, argc, argv, keys);
        if (result || book.path.isEmpty()) return result;
        argc = 1;
    } while (true);
}

// Rebuild the entire view on a switch. IDs, selections, draft locks and
// queued replies are local to one notebook, even when two books have #1.
int runWindow(QGuiApplication &app, Theme &theme, Translator &translator, Notebook &book, int argc, char **argv,
              QStringList &keys) {
    Backend backend(book);
    const bool capture = argc == 2 && !std::strcmp(argv[1], "--capture");
    const bool today = argc == 2 && !std::strcmp(argv[1], "--today");
    if (argc == 2 && !capture && !today) backend.setImportFile(QString::fromLocal8Bit(argv[1]));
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
    initial["startToday"] = today;
    initial["planNote"] = book.openId;
    initial["planBlock"] = book.openBlock;
    if (remember || (today && !qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT")))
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

    const int result = app.exec();
    book = backend.nextNotebook();
    return result;
}
