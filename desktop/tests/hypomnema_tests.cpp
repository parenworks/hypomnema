#include <QClipboard>
#include <QAccessible>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QInputMethodEvent>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QTemporaryDir>
#include <QtTest>
#include <functional>

#include "backend.h"
#include "scroller.h"
#include "theme.h"
#include "translator.h"
#include "writing.h"

namespace {

bool write(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

int lines(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().count('\n') : 0;
}

// The window's item with this objectName. What a Repeater, ListView or Loader
// makes isn't a QObject child of the window, so findChild never finds it; walk
// the items instead. Popups aren't items: find those with findChild.
QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

// A hyprctl that answers with response.json beside it and counts its calls.
QString fakeHyprctl(const QString &directory) {
    const QString command = directory + "/hyprctl";
    write(command, "#!/bin/bash\necho >> '" + directory.toUtf8() + "/calls'\ncat '" + directory.toUtf8()
                       + "/response.json'\n");
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

// The placeholders in a text, sorted: %1 to %99, and the count (%n, %Ln).
QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

// Every text the sources hand to qsTr() or tr(), and whether a call passes it
// a count. It walks the code a token at a time, so a string never hides a
// comment or the other way round, C++'s adjacent literals join, and QML's
// single quotes count. A text that isn't a literal can't be in a catalog.
QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    for (const QFileInfo &info : QDir(folder).entryInfoList({"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files)) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                if ((word != "qsTr" && word != "tr") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                // The arguments after the text, to the call's closing parenthesis.
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

} // namespace

class HypomnemaTests : public QObject {
    Q_OBJECT

    QUrl opened;
    Q_INVOKABLE void receiveUrl(const QUrl &url) { opened = url; }

private slots:
    void initTestCase() { QQuickStyle::setStyle("Material"); }

    void separateWindowRecovery() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString path = dir.filePath("private.log");
        Backend first(path);
        QTRY_VERIFY(!first.busy());
        QSignalSpy written(&first, &Backend::checkpointed);
        first.edit(true, nullptr);
        first.checkpoint("Unsaved", "Draft content", true);
        QTRY_COMPARE(written.size(), 1);
        Backend second(path);
        QTRY_VERIFY(!second.busy());
        QVERIFY(!second.editing());
        QSignalSpy stopped(&first, &Backend::stopped);
        first.shutdown();
        QTRY_COMPARE(stopped.size(), 1);
        Backend resumed(path);
        QSignalSpy recovered(&resumed, &Backend::recovered);
        QTRY_COMPARE(recovered.size(), 1);
        QCOMPARE(recovered.first().at(1).toString(), "Draft content");
        QVERIFY(resumed.editing());
        QVERIFY(resumed.state()["notes"].toList().isEmpty());
        resumed.cancel();
        QTRY_VERIFY(!resumed.busy());
        QVERIFY(!QFileInfo::exists(path + ".desktop-0.draft"));
        for (auto *backend : {&second, &resumed}) {
            QSignalSpy done(backend, &Backend::stopped);
            backend->shutdown();
            QTRY_COMPARE(done.size(), 1);
        }
    }

    void liveNotebook() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const auto db = dir.filePath("book.log");
        Backend backend(db);
        QTRY_VERIFY(!backend.busy());
        QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
        QProcess cli;
        auto env = QProcessEnvironment::systemEnvironment();
        env.insert("HYPO_DB", db);
        env.remove("HYPO_KEY_FILE");
        cli.setProcessEnvironment(env);
        cli.start(QFINDTESTDATA("../../bin/hypo"), {"note", "Groceries", "- [ ] Tea"});
        QVERIFY(cli.waitForFinished());
        QCOMPARE(cli.exitCode(), 0);
        QTRY_COMPARE(backend.state()["notes"].toList().size(), 1);
        const auto note = backend.state()["note"].toMap();
        QCOMPARE(note["title"].toString(), "Groceries");
        backend.action("check", note["blocks"].toList().first().toMap()["id"].toLongLong());
        QTRY_COMPARE(backend.state()["note"].toMap()["done"].toInt(), 1);
        backend.browse("lists", "tea", 0);
        QTRY_COMPARE(backend.state()["query"].toString(), "tea");
        QCOMPARE(backend.state()["notes"].toList().size(), 1);
        backend.command("topic", {{"name", "Food"}});
        QTRY_VERIFY(backend.state()["section"].toString().startsWith("topic/"));
        const auto target = backend.state()["library"].toList().last().toMap();
        backend.command("membership", {{"target", target["id"]}, {"targetRevision", target["revision"]}});
        QTRY_COMPARE(backend.state()["note"].toMap()["members"].toList().size(), 1);
        QCOMPARE(backend.state()["notes"].toList().size(), 2);
        QSignalSpy panel(&backend, &Backend::panelReady);
        backend.command("connections", {});
        QTRY_COMPARE(panel.size(), 1);
        QCOMPARE(panel.first().first().toMap()["backlinks"].toList().size(), 1);
        QSignalSpy stopped(&backend, &Backend::stopped);
        backend.shutdown();
        QTRY_COMPARE(stopped.size(), 1);
    }

    void nativeCalendar() {
        QTemporaryDir dir;
        Backend backend(dir.filePath("calendar.log"));
        QTRY_VERIFY(!backend.busy());
        backend.command("event", {{"id", 0}, {"title", "Visit"}, {"date", "2030-04-01"}, {"time", "13:30"},
                                  {"duration", "90"}, {"lead", "15"}, {"calendar", "Personal"}, {"colour", "rose"}});
        QTRY_VERIFY(!backend.busy());
        QSignalSpy results(&backend, &Backend::calendarReady);
        const QVariantMap week{{"date", "2030-04-01"}, {"period", "week"}};
        backend.command("calendar", week);
        QTRY_COMPARE(results.size(), 1);
        const auto days = results.takeFirst().first().toList();
        QCOMPARE(days.size(), 7);
        const auto entries = days[0].toMap()["events"].toList();
        QCOMPARE(entries.size(), 1);
        const auto event = entries.first().toMap();
        QCOMPARE(event["range"].toString(), "13:30-15:00");
        const QVariantMap move{{"id", event["id"]}, {"revision", event["revision"]}, {"date", "2030-04-04"}};
        backend.command("move", move);
        QTRY_VERIFY(!backend.busy());
        QVERIFY(backend.error().isEmpty());
        backend.command("move", move);
        QTRY_VERIFY(!backend.error().isEmpty());
        backend.command("calendar", week);
        QTRY_COMPARE(results.size(), 1);
        const auto moved = results.first().first().toList()[3].toMap()["events"].toList();
        QCOMPARE(moved.size(), 1);
        for (auto key : {"lead", "duration", "colour", "calendar", "range"})
            QCOMPARE(moved.first().toMap()[key], event[key]);
        QSignalSpy stopped(&backend, &Backend::stopped);
        backend.shutdown();
        QTRY_COMPARE(stopped.size(), 1);
    }

    void weeklyOccurrences() {
        QTemporaryDir dir;
        Backend backend(dir.filePath("week.log"));
        QTRY_VERIFY(!backend.busy());
        const QString monday = "2030-04-01";
        auto create = [&](QString title, QString time, QString duration, QString repeat = "") {
            backend.command("event", {{"id", 0}, {"title", title}, {"date", monday}, {"time", time},
                                      {"duration", duration}, {"repeat", repeat}, {"colour", "mint"}});
            QTRY_VERIFY(!backend.busy());
            QVERIFY(backend.error().isEmpty());
        };
        create("Supplies", "", "");
        create("Survey", "09:00", "90", "weekly");
        create("Coffee", "09:30", "30");
        create("Check", "10:00", "60");
        create("Travel", "11:00", "");
        create("Night", "23:45", "60");
        QSignalSpy results(&backend, &Backend::calendarReady);
        auto week = [&](QString day) {
            backend.command("calendar", {{"date", day}, {"period", "week"}});
            if (results.isEmpty() && !results.wait(3000)) return QVariantList{};
            return results.takeFirst().value(0).toList().value(0).toMap()["events"].toList();
        };
        const auto rows = week(monday);
        QCOMPARE(rows.size(), 6);
        QVERIFY(!rows.first().toMap().contains("start"));
        const auto series = rows[1].toMap();
        QCOMPARE(series["start"].toInt(), 540);
        QCOMPARE(series["end"].toInt(), 630);
        QCOMPARE(series["lanes"].toInt(), 2);
        QCOMPARE(rows[2].toMap()["lane"].toInt(), 1);
        QCOMPARE(rows[3].toMap()["lane"].toInt(), 1);
        QCOMPARE(rows[4].toMap()["lanes"].toInt(), 1);
        QCOMPARE(rows.last().toMap()["end"].toInt(), 1440);
        QCOMPARE(rows.last().toMap()["range"].toString(), "23:45-00:45 +1d");
        const QString next = "2030-04-08";
        const auto second = week(next).value(0).toMap();
        QCOMPARE(second["date"].toString(), monday);
        QCOMPARE(second["occurrence"].toString(), next);
        const QVariantMap toggle{{"id", second["id"]}, {"revision", second["revision"]}, {"occurrence", next}};
        backend.command("occurrence", toggle);
        QTRY_VERIFY(!backend.busy());
        QVERIFY(backend.error().isEmpty());
        backend.command("occurrence", toggle);
        QTRY_VERIFY(!backend.error().isEmpty());
        QCOMPARE(week(next).value(0).toMap()["done"].toInt(), 1);
        QCOMPARE(week(monday).value(1).toMap()["done"], QVariant(0));
        QSignalSpy stopped(&backend, &Backend::stopped);
        backend.shutdown();
        QTRY_COMPARE(stopped.size(), 1);
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        // The fake Hyprland lives outside the theme directory, whose changes
        // the Theme also follows.
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        // Once on start, and once more when the event socket connects.
        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        // Events arrive in pieces; only a whole configreloaded line counts.
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 3);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        // Before the first pick there is no ~/.config/omarchy to watch.
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/omarchy/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(write(dir.path() + "/omarchy/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        // An untranslated counted string falls back to English, with English rules.
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void englishCatalogListsEveryString() {
        // en.json is what translators work from: every text the sources
        // translate is in it, as itself or, when counted, as its English
        // plural forms, and nothing else is.
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        // A catalog may lack a string (it shows in English meanwhile), but what
        // it has translates something in en.json, with the same placeholders,
        // and a counted string has every form its language uses.
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            // Some languages reach a form only at a million ("many" in French).
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    // A form other than "other" may say its number in words.
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

private:
    template<typename Exercise>
    void withWindow(Exercise exercise, const QVariantMap &initial = {}, const QString &database = {},
                    const QString &preferences = {}, const QString &root = {}) {
        // A temp language and theme, so the test never depends on the desktop's.
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        QVERIFY(dir.isValid());
        const auto db = database.isEmpty() ? dir.filePath("book.log") : database;
        Backend backend(Notebook{db, {}, root});
        backend.setWorkspaceFile(preferences);
        Scroller scroller;

        QStringList warnings;
        QQmlApplicationEngine engine;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.setInitialProperties(initial);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        QTRY_VERIFY(!backend.busy());
        QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
        exercise(window, backend, db);
        QSignalSpy stopped(&backend, &Backend::stopped);
        backend.shutdown();
        QTRY_COMPARE(stopped.size(), 1);
        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

private slots:
    void notebookShelf() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const Notebook personal{dir.filePath("book.log"), {}, dir.path()};
        Notebook other;
        {
            Backend backend(personal);
            QTRY_VERIFY(!backend.busy());
            backend.command("create", {{"title", "First notebook"}});
            QTRY_VERIFY(!backend.busy());
            QCOMPARE(backend.notebooks().size(), 1);
            QVERIFY(!backend.createNotebook("../outside"));
            QVERIFY(backend.createNotebook("Field notes"));
            QVERIFY(!backend.createNotebook("field notes"));
            QCOMPARE(backend.notebooks().size(), 2);
            const auto info = backend.notebooks().last().toMap();
            QVERIFY(info["encrypted"].toBool());
            QVERIFY(!info.contains("key"));
            backend.edit(true, nullptr);
            QVERIFY(!backend.selectNotebook(1));
            backend.cancel();
            QTRY_VERIFY(!backend.busy());
            QVERIFY(backend.selectNotebook(1));
            other = backend.nextNotebook();
            QVERIFY(!other.environment().contains("HYPO_EXTENSIONS"));
            QVERIFY(other.environment().value("HYPO_KEY_FILE") == other.key);
            QCOMPARE(QFileInfo(other.key).size(), 32);
            QVERIFY(!(QFileInfo(other.key).permissions() & (QFile::ReadOther | QFile::ReadGroup)));
        }
        {
            Backend backend(other);
            QTRY_VERIFY(!backend.busy());
            QVERIFY(backend.error().isEmpty());
            QVERIFY(backend.state()["notes"].toList().isEmpty());
            backend.command("create", {{"title", "Different first document"}});
            QTRY_VERIFY(!backend.busy());
            QCOMPARE(backend.state()["note"].toMap()["id"].toInt(), 1);
            QVERIFY(backend.selectNotebook(0));
            QCOMPARE(backend.nextNotebook().path, personal.path);
            QVERIFY(!backend.nextNotebook().environment().contains("HYPO_KEY_FILE"));
        }
        QFile encrypted(other.path);
        QVERIFY(encrypted.open(QIODevice::ReadOnly));
        QVERIFY(!encrypted.readAll().contains("Different first document"));
        Backend back(personal);
        QTRY_VERIFY(!back.busy());
        QCOMPARE(back.state()["note"].toMap()["title"].toString(), "First notebook");
        QVERIFY(QFile::rename(other.key, other.key + ".moved"));
        QVERIFY(!back.selectNotebook(1));
        back.reloadNotebooks();
        QCOMPARE(back.notebooks().size(), 1);
    }

    void switchInPlace() {
        QTemporaryDir dir;
        const auto db = dir.filePath("book.log");
        const auto prefs = dir.filePath("window.ini");
        const auto key = dir.filePath("Field/notebook.key");
        {
            Backend personal(Notebook{db, {}, dir.path()});
            QTRY_VERIFY(!personal.busy());
            personal.command("create", {{"title", "Private"}, {"source", "Personal text"}});
            QTRY_VERIFY(!personal.busy());
            QVERIFY(personal.createNotebook("Field"));
            QVERIFY(personal.selectNotebook(1));
            Backend field(personal.nextNotebook());
            QTRY_VERIFY(!field.busy());
            field.command("create", {{"title", "Survey"}, {"source", "Field text"}});
            QTRY_VERIFY(!field.busy());
        }
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            window->resize(1170, 760);
            const auto surface = window->winId();
            QSignalSpy visibility(window, &QWindow::visibleChanged);
            QSignalSpy stopped(&backend, &Backend::stopped);
            auto current = [&] { return backend.state()["note"].toMap()["title"].toString(); };
            auto click = [&](const QString &name) {
                QTRY_VERIFY(item(window->contentItem(), name) && item(window->contentItem(), name)->isVisible());
                auto *button = item(window->contentItem(), name);
                QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(button->boundingRect().center()).toPoint());
            };
            QTest::keyClick(window, Qt::Key_O, Qt::ControlModifier | Qt::ShiftModifier);
            QTest::keyClick(window, Qt::Key_F6);
            const auto appearance = window->property("appearance");
            QPointer<QObject> old = window->findChild<QObject *>("search");
            QVERIFY(old);
            old->setProperty("text", "Personal text");
            click("notebook:1");
            QTRY_COMPARE(current(), "Survey");
            QTRY_VERIFY(old.isNull());
            QCOMPARE(backend.notebookName(), "Field");
            QVERIFY(backend.encrypted());
            QVERIFY(window->title().startsWith("Field"));
            QVERIFY(window->findChild<QObject *>("search")->property("text").toString().isEmpty());
            QCOMPARE(window->property("appearance"), appearance);
            QVERIFY(backend.workspace()["tabs"].toList().isEmpty());
            QTest::keyClick(window, Qt::Key_PageUp, Qt::ControlModifier | Qt::AltModifier);
            QTRY_COMPARE(current(), "Private");
            QCOMPARE(backend.workspace()["tabs"].toList().size(), 1);
            QVERIFY(!backend.encrypted());
            // A well-formed but wrong key must leave the current workspace usable.
            QVERIFY(QFile::rename(key, key + ".original"));
            write(key, QByteArray(32, 'x'));
            QVERIFY(QFile::setPermissions(key, QFile::ReadOwner | QFile::WriteOwner));
            click("notebook:1");
            QTRY_VERIFY(!backend.busy() && !backend.error().isEmpty());
            QCOMPARE(current(), "Private");
            QVERIFY(QFile::rename(key, key + ".wrong"));
            QVERIFY(QFile::rename(key + ".original", key));
            QTest::keyClick(window, Qt::Key_B, Qt::ControlModifier | Qt::ShiftModifier);
            QTRY_VERIFY(window->findChild<QObject *>("navigator")->property("opened").toBool());
            click("openBook:1");
            QTRY_COMPARE(current(), "Survey");
            QVERIFY(backend.error().isEmpty());
            QCOMPARE(window->winId(), surface);
            QCOMPARE(window->size(), QSize(1170, 760));
            QVERIFY(window->isVisible());
            QCOMPARE(visibility.size(), 0);
            QCOMPARE(stopped.size(), 0);
        }, {}, db, prefs, dir.path());
    }

    void dashboardSources() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            auto open = [&] {
                QTRY_VERIFY(!backend.busy());
                QTest::keyClick(window, Qt::Key_D, Qt::ControlModifier | Qt::ShiftModifier);
                QTRY_VERIFY(!backend.loadingPlans() && backend.dashboards().size() == 1);
            };
            auto enter = [&] {
                auto *queue = item(window->contentItem(), "dashboardQueue");
                QVERIFY(queue);
                QTRY_COMPARE(queue->property("count").toInt(), 1);
                queue->forceActiveFocus();
                QTest::keyClick(window, Qt::Key_Return);
                QTRY_VERIFY(backend.dashboards().isEmpty());
            };
            backend.command("create", {{"title", "Harbour"}, {"source", "- [ ] Check the tide"}});
            QTRY_VERIFY(!backend.busy());
            open();
            enter();
            // The file watcher may be refreshing as the block scrolls into view.
            QTRY_VERIFY(!backend.busy() && window->property("highlightedBlock").toInt() > 0);
            backend.action("check", window->property("highlightedBlock").toInt());
            QTRY_COMPARE(backend.state()["note"].toMap()["done"].toInt(), 1);
            QTRY_VERIFY(!backend.busy());
            backend.command("record-new", {{"kind", "project"}, {"title", "Chart update"}});
            QTRY_VERIFY(!backend.busy());
            backend.command("request-new", {{"project", backend.state()["updatedRecord"]}, {"subject", "Permit"},
                                           {"from", "Sam"}, {"message", "Confidential"}, {"route", "Review"},
                                           {"category", "task"}, {"due", ""}, {"contact", 0}});
            QTRY_VERIFY(!backend.busy());
            QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            open();
            enter();
            auto *inbox = window->findChild<QObject *>("requestInbox");
            QVERIFY(inbox);
            QTRY_VERIFY(inbox->property("opened").toBool());
            QCOMPARE(inbox->property("selected").toMap()["subject"].toString(), "Permit");
        });
    }

    void managementDashboard() {
        QTemporaryDir dir;
        const auto db = dir.filePath("book.log");
        const auto prefs = dir.filePath("window.ini");
        const auto path = dir.filePath("Field/book.log");
        const auto key = dir.filePath("Field/notebook.key");
        {
            Backend local(Notebook{db, {}, dir.path()});
            QTRY_VERIFY(!local.busy());
            local.command("create", {{"title", "Local only"}, {"source", "- [ ] Sign off"}});
            QTRY_VERIFY(!local.busy());
            QVERIFY(local.createNotebook("Field"));
            QVERIFY(local.selectNotebook(1));
            Backend other(local.nextNotebook());
            QTRY_VERIFY(!other.busy());
            other.command("create", {{"title", "Private field notes"}, {"source", "Not a dashboard field"}});
            QTRY_VERIFY(!other.busy());
            other.command("record-new", {{"kind", "project"}, {"title", "Tide gauge"}});
            QTRY_VERIFY(!other.busy());
            const auto project = other.state()["updatedRecord"];
            other.command("record-work", {{"project", project}, {"title", "Check sensor"}, {"category", "task"},
                                          {"due", "2000-01-01"}});
            QTRY_VERIFY(!other.busy());
            QVERIFY2(other.error().isEmpty(), qPrintable(other.error()));
        }
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            const auto surface = window->winId();
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto click = [&](const QString &name) {
                QTRY_VERIFY(find(name) && find(name)->isVisible() && find(name)->isEnabled() && !backend.busy());
                auto *button = find(name);
                QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(button->boundingRect().center()).toPoint());
            };
            auto count = [&] {
                auto *queue = find("dashboardQueue");
                return queue ? queue->property("count").toInt() : -1;
            };
            auto open = [&] { QTest::keyClick(window, Qt::Key_D, Qt::ControlModifier | Qt::ShiftModifier); };
            QTRY_COMPARE(count(), 1);
            QVERIFY(backend.dashboards().contains(db));
            QVERIFY(!backend.dashboards().contains(path));
            click("dashboardSource:1");
            QTRY_COMPARE(count(), 2);
            QVERIFY(!QJsonDocument::fromVariant(backend.dashboards()).toJson().contains("Not a dashboard field"));
            click("metric:overdue");
            QTRY_COMPARE(count(), 1);
            click("dashboardArea:agenda");
            QTRY_COMPARE(count(), 0);
            click("dashboardArea:projects");
            QTRY_COMPARE(count(), 1);
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(backend.dashboards().isEmpty());
            QTest::keyClick(window, Qt::Key_T, Qt::ControlModifier | Qt::AltModifier);
            QTRY_VERIFY(window->findChild<QObject *>("dayPlan")->property("opened").toBool());
            QVERIFY(!backend.notebooks().at(1).toMap()["included"].toBool());
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!backend.busy());
            open();
            QTRY_COMPARE(count(), 2);
            QVERIFY(QFile::rename(key, key + ".away"));
            click("refreshDashboard");
            QTRY_VERIFY(!backend.loadingPlans() && !backend.unavailablePlans().isEmpty());
            QCOMPARE(count(), 1);
            QVERIFY(!backend.dashboards().contains(path));
            QVERIFY(QFile::rename(key + ".away", key));
            click("refreshDashboard");
            QTRY_COMPARE(count(), 2);
            QTest::keyClick(window, Qt::Key_F, Qt::ControlModifier);
            QTRY_VERIFY(find("dashboardFilter")->hasActiveFocus());
            for (char c : QByteArray("sensor")) QTest::keyClick(window, c);
            QTRY_COMPARE(count(), 1);
            QTest::keyClick(window, Qt::Key_Return);
            QTRY_COMPARE(backend.notebookName(), "Field");
            auto *record = window->findChild<QObject *>("recordBook");
            QVERIFY(record);
            QTRY_VERIFY(record->property("opened").toBool());
            QCOMPARE(find("recordName")->property("text").toString(), "Check sensor");
            QCOMPARE(window->winId(), surface);
            QVERIFY(backend.dashboards().isEmpty());
            QFile settings(prefs);
            QVERIFY(settings.open(QIODevice::ReadOnly));
            const auto contents = settings.readAll();
            QVERIFY(!contents.contains("sensor") && !contents.contains("Tide gauge") && !contents.contains(path.toUtf8()));
        }, {{"startDashboard", true}}, db, prefs, dir.path());
    }

    void consolidatedToday() {
        QTemporaryDir dir;
        const auto db = dir.filePath("book.log");
        const auto prefs = dir.filePath("window.ini");
        const auto path = dir.filePath("Field/book.log");
        Notebook selected;
        {
            Backend local(Notebook{db, {}, dir.path()});
            QTRY_VERIFY(!local.busy());
            local.command("create", {{"title", "Local"}, {"source", "- [ ] Check plans"}});
            QTRY_VERIFY(!local.busy());
            QVERIFY(local.createNotebook("Field"));
            QVERIFY(local.selectNotebook(1));
            Backend foreign(local.nextNotebook());
            QTRY_VERIFY(!foreign.busy());
            foreign.command("create", {{"title", "Private entry"}, {"source", "- [ ] Collect readings"}});
            QTRY_VERIFY(!foreign.busy());
            foreign.command("create", {{"title", "Unrelated entry"}});
            QTRY_VERIFY(!foreign.busy());
            QVERIFY(foreign.error().isEmpty());
        }
        const auto size = QFileInfo(path).size();
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            auto *plan = window->findChild<QObject *>("dayPlan");
            auto click = [&](const QString &name) {
                auto *button = item(window->contentItem(), name);
                QVERIFY2(button && button->isVisible() && button->isEnabled(), qPrintable(name));
                QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(button->boundingRect().center()).toPoint());
            };
            QTest::keyClick(window, Qt::Key_T, Qt::ControlModifier | Qt::AltModifier);
            QTRY_VERIFY(plan->property("opened").toBool() && !backend.busy());
            QVERIFY(!backend.loadingPlans() && backend.otherPlans().isEmpty());
            click("planSource:1");
            QTRY_VERIFY(item(window->contentItem(), "visitPlan:1"));
            const auto rows = backend.otherPlans().value(path).toList();
            QCOMPARE(rows.size(), 1);
            QCOMPARE(rows.first().toMap()["title"].toString(), "Collect readings");
            QVERIFY(!rows.first().toMap().contains("source"));
            QCOMPARE(backend.state()["note"].toMap()["title"].toString(), "Local");
            click("planSource:1");
            QTRY_VERIFY(!item(window->contentItem(), "visitPlan:1"));
            QVERIFY(backend.otherPlans().isEmpty());
            click("planSource:1");
            QTRY_VERIFY(item(window->contentItem(), "visitPlan:1"));
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!plan->property("visible").toBool() && backend.otherPlans().isEmpty());
        }, {}, db, prefs, dir.path());
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            QTest::keyClick(window, Qt::Key_T, Qt::ControlModifier | Qt::AltModifier);
            QTRY_VERIFY(!backend.busy() && item(window->contentItem(), "visitPlan:1"));
            auto *button = item(window->contentItem(), "visitPlan:1");
            QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(button->boundingRect().center()).toPoint());
            selected = backend.nextNotebook();
            QCOMPARE(selected.path, path);
            QCOMPARE(selected.openId, 1);
            QCOMPARE(selected.openBlock, 2);
            QTRY_COMPARE(backend.notebookName(), "Field");
            QTRY_COMPARE(window->property("highlightedBlock").toInt(), 2);
            QVERIFY(window->isVisible());
            QVERIFY(backend.otherPlans().isEmpty());
        }, {}, db, prefs, dir.path());
        QCOMPARE(QFileInfo(path).size(), size);
        QFile settings(prefs);
        QVERIFY(settings.open(QIODevice::ReadOnly));
        const auto saved = settings.readAll();
        QVERIFY(!saved.contains("Collect readings") && !saved.contains("Private entry") && !saved.contains("Field/book.log"));
        Backend local(Notebook{db, {}, dir.path()});
        local.setWorkspaceFile(prefs);
        QTRY_VERIFY(!local.busy());
        local.openPlans();
        local.onlyCurrentPlan();
        QTest::qWait(250);
        QVERIFY(local.otherPlans().isEmpty());
        QVERIFY(QFile::rename(selected.key, selected.key + ".moved"));
        local.includePlan(path, true);
        QCOMPARE(local.unavailablePlans(), QStringList{"Field"});
        QVERIFY(local.otherPlans().isEmpty());
        QVERIFY(!local.visitPlan(path, 1, 2));
    }

    void everydayNotes() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto note = [&] { return backend.state()["note"].toMap(); };
            auto point = [](QQuickItem *i) { return i->mapToScene(i->boundingRect().center()).toPoint(); };
            auto click = [&](const QString &key, Qt::MouseButton button = Qt::LeftButton) {
                QTRY_VERIFY2(find(key) && find(key)->isVisible() && find(key)->isEnabled(), qPrintable(key));
                // Hover and selection reveal controls and reposition the list.
                QSignalSpy frame(window, &QQuickWindow::frameSwapped);
                window->update();
                QTRY_VERIFY(!frame.isEmpty());
                QVERIFY(find(key));
                QTest::mouseClick(window, button, {}, point(find(key)));
            };
            backend.command("create", {{"title", "Alpha"}, {"source", "Original"}});
            QTRY_VERIFY(!backend.busy());
            backend.command("create", {{"title", "Beta"}, {"source", "Other"}});
            QTRY_VERIFY(!backend.busy());
            auto *menu = window->findChild<QObject *>("noteActions");
            auto *details = window->findChild<QObject *>("noteDetails");
            QVERIFY(menu && details);
            QTRY_VERIFY(find("noteRow:1") && find("noteRow:1")->y() > 0);
            click("noteRow:1", Qt::RightButton);
            QTRY_VERIFY(menu->property("opened").toBool());
            QCOMPARE(note()["id"].toInt(), 1);
            click("noteAction:organize");
            QTRY_VERIFY(details->property("opened").toBool());
            find("detailsTitle")->setProperty("text", "Fieldwork");
            find("detailsTags")->setProperty("text", "test survey");
            find("detailsCollection")->setProperty("text", "Research/Sea");
            click("saveDetails");
            QTRY_COMPARE(note()["title"].toString(), "Fieldwork");
            QCOMPARE(note()["tags"].toString(), "test survey");
            QCOMPARE(note()["collection"].toString(), "Research/Sea");
            QCOMPARE(note()["source"].toString(), "Original");
            QTest::keyClick(window, Qt::Key_D, Qt::ControlModifier);
            QTRY_VERIFY(details->property("opened").toBool());
            QCOMPARE(find("detailsTitle")->property("text").toString(), "Copy of Fieldwork");
            click("saveDetails");
            QTRY_COMPARE(backend.state()["library"].toList().size(), 3);
            QVERIFY(note()["id"].toInt() != 1);
            QCOMPARE(note()["source"].toString(), "Original");
            QTest::keyClick(window, Qt::Key_F10, Qt::ShiftModifier);
            QTRY_VERIFY(menu->property("opened").toBool());
            click("noteAction:favorite");
            QTRY_COMPARE(note()["favorite"].toInt(), 1);
            QTRY_VERIFY(find("noteRow:1") && find("noteRow:1")->y() > 0);
            QTest::mouseMove(window, point(find("noteRow:1")));
            click("markNote:1");
            QTRY_VERIFY(find("noteRow:1")->property("marked").toBool());
            click("noteRow:3");
            QTRY_VERIFY(find("noteRow:3")->property("marked").toBool());
            click("moveMarked");
            QTRY_VERIFY(details->property("opened").toBool());
            find("detailsCollection")->setProperty("text", "Archive/2026");
            click("saveDetails");
            QTRY_VERIFY(!backend.busy() && !details->property("visible").toBool());
            backend.browse("all", "@Archive");
            QTRY_COMPARE(backend.state()["notes"].toList().size(), 2);
            QCOMPARE(note()["collection"].toString(), "Archive/2026");
            QTest::keyClick(window, Qt::Key_F2);
            QTRY_VERIFY(details->property("opened").toBool());
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!details->property("visible").toBool());
            QTest::keyClick(window, Qt::Key_U, Qt::ControlModifier | Qt::ShiftModifier);
            QTRY_VERIFY(find("pickerField") && find("pickerField")->hasActiveFocus());
            find("pickerField")->setProperty("text", "Copy of Fieldwork");
            QTest::keyClick(window, Qt::Key_Return);
            QTRY_COMPARE(note()["title"].toString(), "Copy of Fieldwork");
        });
    }

    void calendarTrash() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto click = [&](const QString &key) {
                QTRY_VERIFY(find(key) && find(key)->isVisible() && find(key)->isEnabled());
                auto *button = find(key);
                QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(button->boundingRect().center()).toPoint());
            };
            backend.command("event", {{"id", 0}, {"title", "Review"}, {"date", QDate::currentDate().toString(Qt::ISODate)},
                                      {"time", "09:30"}, {"repeat", "weekly"}, {"colour", "mint"}});
            QTRY_VERIFY(!backend.busy());
            auto *form = window->findChild<QObject *>("appointment");
            auto *trash = window->findChild<QObject *>("trash");
            QTest::keyClick(window, Qt::Key_S, Qt::AltModifier | Qt::ControlModifier);
            QTRY_VERIFY(form->property("opened").toBool());
            click("trashEvent");
            QTRY_VERIFY(trash->property("opened").toBool());
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!trash->property("visible").toBool());
            QVERIFY(form->property("opened").toBool());
            QCOMPARE(backend.state()["library"].toList().size(), 1);
            click("trashEvent");
            QTRY_VERIFY(trash->property("opened").toBool());
            click("confirmTrash");
            QTRY_VERIFY(!form->property("visible").toBool() && !trash->property("visible").toBool());
            QVERIFY(backend.state()["library"].toList().isEmpty());
        });
    }

    void searchNotebooks() {
        QTemporaryDir dir;
        const auto db = dir.filePath("book.log");
        const auto prefs = dir.filePath("window.ini");
        {
            Backend local(Notebook{db, {}, dir.path()});
            QTRY_VERIFY(!local.busy());
            local.command("create", {{"title", "Local"}, {"source", "tidal range"}});
            QTRY_VERIFY(!local.busy());
            QVERIFY(local.createNotebook("Field"));
            QVERIFY(local.selectNotebook(1));
            Backend other(local.nextNotebook());
            QTRY_VERIFY(!other.busy());
            other.command("create", {{"title", "Estuary"}, {"source", "private tidal readings"}});
            QTRY_VERIFY(!other.busy());
            QSignalSpy panel(&other, &Backend::panelReady);
            other.command("backup-local", {});
            QTRY_COMPARE(panel.size(), 1);
            QVERIFY(QFileInfo::exists(panel.takeFirst().first().toMap()["backup"].toString()));
        }
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            const auto path = dir.filePath("Field/book.log");
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto click = [&](const QString &key) {
                QTRY_VERIFY(find(key) && find(key)->isVisible());
                auto *button = find(key);
                QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(button->boundingRect().center()).toPoint());
            };
            backend.openPlans();
            backend.includePlan(path, true);
            backend.closePlans();
            auto search = [&] {
                QTest::keyClick(window, Qt::Key_R, Qt::ControlModifier | Qt::ShiftModifier);
                QTRY_VERIFY(find("bookQuery") && find("bookQuery")->hasActiveFocus());
                find("bookQuery")->setProperty("text", "tidal");
                QTest::keyClick(window, Qt::Key_Return);
                QTRY_VERIFY(!backend.loadingPlans() && find("bookResult:Personal:1"));
                QVERIFY(!backend.otherPlans().contains(path));
            };
            search();
            click("searchSource:1");
            QTRY_VERIFY(find("bookResult:Field:1"));
            const auto row = backend.otherPlans().value(path).toList().first().toMap();
            QCOMPARE(row["title"].toString(), "Estuary");
            QCOMPARE(row.size(), 3);
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(backend.otherPlans().isEmpty());
            search();
            click("searchSource:1");
            click("bookResult:Field:1");
            QTRY_COMPARE(backend.state()["note"].toMap()["title"].toString(), "Estuary");
            QTRY_VERIFY(!backend.busy());
            QVERIFY(window->isVisible());
            QVERIFY(backend.otherPlans().isEmpty());
        }, {}, db, prefs, dir.path());
        QFile settings(prefs);
        QVERIFY(settings.open(QIODevice::ReadOnly));
        const auto saved = settings.readAll();
        QVERIFY(!saved.contains("tidal") && !saved.contains("Estuary"));
    }

    void noteTrash() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            backend.command("create", {{"title", "Supplies"}, {"source", "- [ ] Tea"}});
            QTRY_VERIFY(!backend.busy());
            auto click = [&](const QString &name) {
                auto *button = item(window->contentItem(), name);
                QVERIFY2(button && button->isVisible() && button->isEnabled(), qPrintable(name));
                QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(button->boundingRect().center()).toPoint());
            };
            auto *dialog = window->findChild<QObject *>("trash");
            QVERIFY(dialog);
            click("deleteNote");
            QTRY_VERIFY(dialog->property("opened").toBool());
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!dialog->property("visible").toBool());
            QCOMPARE(backend.state()["notes"].toList().size(), 1);
            QTest::keyClick(window, Qt::Key_Delete, Qt::ControlModifier);
            QTRY_VERIFY(dialog->property("opened").toBool());
            click("confirmTrash");
            QTRY_VERIFY(!backend.busy() && backend.state()["library"].toList().isEmpty());
            QVERIFY(backend.state()["plan"].toList().isEmpty());
            QTRY_VERIFY(!dialog->property("visible").toBool());
            click("showTrash");
            QTRY_VERIFY(dialog->property("opened").toBool() && !backend.busy() && item(window->contentItem(), "restoreNote:1"));
            click("restoreNote:1");
            QTRY_COMPARE(backend.state()["note"].toMap()["source"].toString(), "- [ ] Tea");
            QCOMPARE(backend.state()["plan"].toList().size(), 1);
            QCOMPARE(backend.state()["note"].toMap()["id"].toInt(), 1);
        });
    }

    void applicationNavigator() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            backend.command("organisation", {{"id", 0}, {"title", "Harbour"}, {"email", ""}, {"phone", ""}});
            QTRY_VERIFY(!backend.busy());
            QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            backend.browse("all", "");
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_A, Qt::ControlModifier | Qt::ShiftModifier);
            auto *panel = window->findChild<QObject *>("navigator");
            QTRY_VERIFY(panel && panel->property("opened").toBool());
            auto *search = item(window->contentItem(), "appSearch");
            QVERIFY(search);
            search->setProperty("text", "contacts");
            search->forceActiveFocus();
            QTest::keyClick(window, Qt::Key_Return);
            QTRY_COMPARE(backend.state()["section"].toString(), "contacts");
            QCOMPARE(backend.state()["notes"].toList().size(), 1);
            QTest::keyClick(window, Qt::Key_B, Qt::ControlModifier | Qt::ShiftModifier);
            QTRY_VERIFY(panel->property("managing").toBool() && panel->property("opened").toBool());
            QVERIFY(!backend.managed());
            QCOMPARE(backend.notebooks().size(), 1);
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!panel->property("visible").toBool());
        });
    }

    void contactDirectory() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &db) {
            auto *form = window->findChild<QObject *>("pipelineForm");
            QVERIFY(form);
            auto note = [&] { return backend.state()["note"].toMap(); };
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            const auto ctrlAlt = Qt::AltModifier | Qt::ControlModifier;
            auto save = [&] {
                QTRY_VERIFY(!backend.busy());
                QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
                QTRY_VERIFY(!form->property("visible").toBool());
                QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            };
            auto chooseFirst = [&](const QString &name) {
                auto *choice = find(name);
                QVERIFY(choice && choice->isVisible());
                choice->forceActiveFocus();
                QTest::keyClick(window, Qt::Key_Down);
            };
            QTest::keyClick(window, Qt::Key_O, ctrlAlt);
            QTRY_VERIFY(form->property("opened").toBool());
            find("pipelineTitle")->setProperty("text", "Workshop");
            save();
            QCOMPARE(backend.state()["section"].toString(), "contacts");
            const auto org = note()["id"];
            QTest::keyClick(window, Qt::Key_I, ctrlAlt);
            QTRY_VERIFY(form->property("opened").toBool());
            find("pipelineTitle")->setProperty("text", "Sam");
            find("contactEmail")->setProperty("text", "sam@example.org");
            chooseFirst("linkedOrganisation");
            save();
            QCOMPARE(note()["organisation"].toMap()["id"], org);
            const auto person = note()["id"];
            QTest::keyClick(window, Qt::Key_N, Qt::ControlModifier | Qt::ShiftModifier);
            QTRY_VERIFY(form->property("opened").toBool());
            find("pipelineTitle")->setProperty("text", "Proposal");
            find("contact")->setProperty("text", "Original text");
            chooseFirst("linkedPerson");
            chooseFirst("linkedOrganisation");
            QVERIFY(!find("contact")->isEnabled());

            // Insert an earlier entry while the form is open. The old index now denotes a different person.
            QProcess cli;
            auto env = QProcessEnvironment::systemEnvironment();
            env.insert("HYPO_DB", db);
            env.remove("HYPO_KEY_FILE");
            cli.setProcessEnvironment(env);
            cli.start(QFINDTESTDATA("../../bin/hypo"), {"contact", "Alex"});
            QVERIFY(cli.waitForFinished());
            QCOMPARE(cli.exitCode(), 0);
            QTRY_COMPARE(backend.state()["contacts"].toList().size(), 3);
            save();
            QCOMPARE(note()["person"].toMap()["id"], person);
            QCOMPARE(note()["organisation"].toMap()["id"], org);
            const auto opportunity = note()["id"];
            auto click = [&](const QString &name) {
                QSignalSpy frame(window, &QQuickWindow::frameSwapped);
                window->update();
                QVERIFY(frame.wait());
                auto *button = find(name);
                QVERIFY(button && button->isVisible() && button->isEnabled());
                QTest::mouseClick(window, Qt::LeftButton, {},
                                  button->mapToScene(button->boundingRect().center()).toPoint());
            };
            click("record:" + person.toString());
            QTRY_COMPARE(note()["id"], person);
            QCOMPARE(note()["card"].toMap()["email"].toString(), "sam@example.org");
            click("editCard");
            QTRY_VERIFY(form->property("opened").toBool());
            find("pipelineTitle")->setProperty("text", "Sam Reed");
            save();
            click("record:" + opportunity.toString());
            QTRY_COMPARE(note()["id"], opportunity);
            QCOMPARE(note()["person"].toMap()["title"].toString(), "Sam Reed");
            click("editOpportunity");
            QTRY_VERIFY(form->property("opened").toBool());
            QCOMPARE(find("linkedPerson")->property("currentIndex").toInt(), 2);
            find("linkedPerson")->setProperty("currentIndex", 0);
            save();
            QVERIFY(!note().contains("person"));
            QCOMPARE(note()["opportunity"].toMap()["contact"].toString(), "Original text");
            QCOMPARE(note()["organisation"].toMap()["id"], org);
        });
    }

    void developmentReview() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const auto db = dir.filePath("lab.log");
        QProcess cli;
        auto env = QProcessEnvironment::systemEnvironment();
        env.insert("HYPO_DB", db);
        env.remove("HYPO_KEY_FILE");
        env.remove("HYPO_EXTENSIONS");
        env.insert("GIT_CONFIG_GLOBAL", "/dev/null");
        env.insert("GIT_CONFIG_NOSYSTEM", "1");
        cli.setProcessEnvironment(env);
        const auto checkout = dir.filePath("local checkout");
        cli.start("git", {"init", "-b", "main", checkout});
        QVERIFY(cli.waitForFinished());
        QCOMPARE(cli.exitCode(), 0);
        cli.start(QFINDTESTDATA("../../bin/hypo"), {"module-enable", "development"});
        QVERIFY(cli.waitForFinished());
        QCOMPARE(cli.exitCode(), 0);
        cli.readAllStandardOutput();
        cli.start(QFINDTESTDATA("../../bin/hypo"), {"record-new", "repository", "Estuary"});
        QVERIFY(cli.waitForFinished());
        QCOMPARE(cli.exitCode(), 0);
        const auto key = QString::fromUtf8(cli.readAllStandardOutput()).section(' ', 0, 0).mid(1);
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            auto *panel = window->findChild<QObject *>("applications");
            QVERIFY(panel);
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto press = [&](const QString &name) {
                QTRY_VERIFY(find(name) && find(name)->isVisible() && find(name)->isEnabled());
                find(name)->forceActiveFocus();
                QTest::keyClick(window, Qt::Key_Space);
                QTRY_VERIFY(!backend.busy());
                QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            };
            QTest::keyClick(window, Qt::Key_M, Qt::ControlModifier | Qt::AltModifier);
            QTRY_VERIFY(panel->property("opened").toBool() && !backend.busy());
            QTest::keyClick(window, Qt::Key_1, Qt::AltModifier);
            QTRY_VERIFY(panel->property("inReview").toBool());
            press("observe:" + key);
            QVERIFY(find("checkout:" + key));
            find("checkout:" + key)->setProperty("text", checkout);
            press("recordGit:" + key);
            const auto review = panel->property("grid").toMap()["review"].toMap();
            const auto card = review["cards"].toList().value(0).toMap();
            QVERIFY(card["summary"].toString().startsWith("main /"));
            QCOMPARE(card["status"].toString(), "Check upstream");
            QVERIFY(!QJsonDocument::fromVariant(backend.state()).toJson().contains(checkout.toUtf8()));
            QVERIFY(write(checkout + "/estuary.asd", "(asdf:defsystem \"estuary\" :depends-on (\"survey\"))\n"));
            cli.start("git", {"-C", checkout, "add", "estuary.asd"});
            QVERIFY(cli.waitForFinished());
            QCOMPARE(cli.exitCode(), 0);
            cli.start("git", {"-C", checkout, "-c", "user.name=Test", "-c", "user.email=test@example.org",
                              "commit", "-m", "Declare system"});
            QVERIFY(cli.waitForFinished());
            QCOMPARE(cli.exitCode(), 0);
            QTRY_VERIFY(find("observe:" + key));
            if (!find("checkout:" + key) || !find("checkout:" + key)->isVisible())
                press("observe:" + key);
            QTRY_VERIFY(find("checkout:" + key));
            find("checkout:" + key)->setProperty("text", checkout);
            press("recordSystems:" + key);
            const auto updated = panel->property("grid").toMap()["review"].toMap();
            const auto details = updated["cards"].toList().value(0).toMap()["details"].toStringList();
            QVERIFY(details.contains("ASDF: estuary"));
            QVERIFY(details.contains("Outside map: survey"));
            press("queue:resume");
            QTRY_COMPARE(find("reviewList")->property("count").toInt(), 0);
            press("queue:rebuild");
            QTRY_COMPARE(find("reviewList")->property("count").toInt(), 1);
            QVERIFY(!QJsonDocument::fromVariant(backend.state()).toJson().contains(checkout.toUtf8()));
            QTest::keyClick(window, Qt::Key_2, Qt::AltModifier);
            QTRY_VERIFY(!panel->property("inReview").toBool());
            press("reviewToggle");
            press("reviewEdit:" + key);
            QTRY_VERIFY(find("recordName") && find("recordName")->isVisible());
            QCOMPARE(find("recordName")->property("text").toString(), "Estuary");
        }, {}, db);
    }

    void commandCentre() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const auto db = dir.filePath("centre.log");
        auto env = QProcessEnvironment::systemEnvironment();
        env.insert("HYPO_DB", db);
        env.remove("HYPO_KEY_FILE");
        env.remove("HYPO_EXTENSIONS");
        auto run = [&](const QStringList &args) {
            QProcess cli;
            cli.setProcessEnvironment(env);
            cli.start(QFINDTESTDATA("../../bin/hypo"), args);
            if (!cli.waitForFinished() || cli.exitCode()) return QString();
            return QString::fromUtf8(cli.readAllStandardOutput()).section(' ', 0, 0).mid(1);
        };
        run({"module-enable", "development"});
        const auto app = run({"record-new", "repository", "Charts"});
        const auto lib = run({"record-new", "repository", "Data"});
        const auto session = run({"record-new", "session", "Labels"});
        QCOMPARE(run({"record-link", app, "depends", lib}), app);
        QCOMPARE(run({"record-link", session, "repository", app}), session);
        QVERIFY(!session.isEmpty());
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto press = [&](const QString &name) {
                QTRY_VERIFY(find(name) && find(name)->isVisible() && find(name)->isEnabled());
                find(name)->forceActiveFocus();
                QTest::keyClick(window, Qt::Key_Space);
                QTRY_VERIFY(!backend.busy());
                QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            };
            QTest::keyClick(window, Qt::Key_K, Qt::ControlModifier | Qt::AltModifier);
            QTRY_VERIFY(find("devRows") && find("devRows")->property("count").toInt() == 2);
            press("devRow:" + app);
            press("devTab:1");
            press("devLink:" + lib);
            QTRY_COMPARE(find("devCentre")->property("selected").toInt(), lib.toInt());
            press("devTab:2");
            QTRY_VERIFY(find("devCentre")->property("history").toMap().contains("runs"));
            press("devSort:title");
            press("devRow:" + app);
            QTRY_VERIFY(find("devNext:" + session));
            find("devNext:" + session)->setProperty("text", "Check the tide");
            press("devPause:" + session);
            press("devFilter:resume");
            QTRY_COMPARE(find("devRows")->property("count").toInt(), 1);
            press("devPause:" + session);
            QTRY_COMPARE(find("devRows")->property("count").toInt(), 0);
        }, {}, db);
    }

    void researchCentre() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const auto db = dir.filePath("study.log");
        auto env = QProcessEnvironment::systemEnvironment();
        env.insert("HYPO_DB", db);
        env.remove("HYPO_KEY_FILE");
        env.remove("HYPO_EXTENSIONS");
        QProcess cli;
        cli.setProcessEnvironment(env);
        auto run = [&](const QStringList &args) {
            cli.start(QFINDTESTDATA("../../bin/hypo"), args);
            if (!cli.waitForFinished() || cli.exitCode()) return QString();
            return QString::fromUtf8(cli.readAllStandardOutput()).section(' ', 0, 0).mid(1);
        };
        run({"module-enable", "research"});
        run({"module-enable", "writing"});
        const auto paper = run({"record-new", "publication", "Water levels", "year=2026"});
        const auto claim = run({"record-new", "claim", "Flooding"});
        QCOMPARE(run({"record-link", claim, "supports", paper}), claim);
        const auto work = run({"record-new", "manuscript", "Estuary"});
        const auto chapter = run({"record-new", "chapter", "Methods", "position=1"});
        const auto note = run({"note", "Body", "First [cite:@ref" + paper + "]."});
        QVERIFY(!note.isEmpty());
        QCOMPARE(run({"record-link", chapter, "manuscript", work}), chapter);
        QCOMPARE(run({"record-link", chapter, "document", note}), chapter);
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto press = [&](const QString &name) {
                QTRY_VERIFY(find(name) && find(name)->isVisible() && find(name)->isEnabled() && !backend.busy());
                find(name)->forceActiveFocus();
                QTest::keyClick(window, Qt::Key_Space);
                QTRY_VERIFY(!backend.busy());
                QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            };
            QTest::keyClick(window, Qt::Key_Q, Qt::ControlModifier | Qt::AltModifier);
            press("studyCopy");
            QCOMPARE(QGuiApplication::clipboard()->text(), "[cite:@ref" + paper + "]");
            press("studyTab:1");
            QTRY_COMPARE(find("studyTitle")->property("text").toString(), QString("Flooding"));
            press("studyLink:" + paper);
            QTRY_COMPARE(find("studyTitle")->property("text").toString(), QString("Water levels"));
            press("studyNext");
            QTRY_VERIFY(find("studyNext")->property("text").toString().contains("annotated"));
            find("studyBasis")->setProperty("text", "b3");
            press("studyPreview");
            QTRY_VERIFY(!find("studyNext")->isVisible());
            find("studyBasis")->setProperty("text", "");
            press("studyPreview");
            press("studyTab:3");
            press("studyDraft");
            QTRY_COMPARE(backend.state()["note"].toMap()["title"].toString().section(" / ", 0, 0), QString("Estuary"));
            QVERIFY(backend.state()["note"].toMap()["source"].toString().contains("First [1]."));
        }, {}, db);
    }

    void keyboardScrolling() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const auto db = dir.filePath("scroll.log");
        auto env = QProcessEnvironment::systemEnvironment();
        env.insert("HYPO_DB", db);
        env.remove("HYPO_KEY_FILE");
        env.remove("HYPO_EXTENSIONS");
        QProcess cli;
        cli.setProcessEnvironment(env);
        auto run = [&](const QStringList &args) {
            cli.start(QFINDTESTDATA("../../bin/hypo"), args);
            if (!cli.waitForFinished() || cli.exitCode()) return QString();
            return QString::fromUtf8(cli.readAllStandardOutput()).section(' ', 0, 0).mid(1);
        };
        for (const auto &name : {"library", "research", "development", "consultancy", "finance"})
            run({"module-enable", name});
        const auto project = run({"record-new", "project", "Survey", "active=true"});
        QVERIFY(!project.isEmpty());
        const auto today = QDate::currentDate();
        for (int i = 0; i < 14; ++i) {
            const auto n = QString::number(i);
            QVERIFY(!run({"work-add", project, "task", "Task " + n, today.toString(Qt::ISODate)}).isEmpty());
            QVERIFY(!run({"record-new", "claim", "Claim " + n}).isEmpty());
            for (const auto &kind : {"publication", "repository"})
                QVERIFY2(!run({"record-new", kind, QString(kind) + " " + n}).isEmpty(), kind);
            QVERIFY(!run({"record-new", "proposal", "Offer " + n, "client=Harbour"}).isEmpty());
            const auto page = run({"note", "Page " + n, "Short."});
            QVERIFY(!page.isEmpty());
            QVERIFY(!run({"schedule", page, today.toString(Qt::ISODate)}).isEmpty());
        }
        const auto longNote = run({"note", "Long page", QStringList(90, "A line to read.").join("\n\n")});
        QVERIFY(!longNote.isEmpty());

        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            window->resize(900, 480);
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto y = [](QQuickItem *page) { return page->property("contentY").toReal(); };
            const auto both = Qt::ControlModifier | Qt::AltModifier;
            backend.browse("all", "", longNote.toLongLong());
            auto *reader = find("noteReader");
            QVERIFY(reader);
            QTRY_VERIFY(!backend.busy() && backend.state()["note"].toMap()["title"].toString() == "Long page");
            QTRY_VERIFY(reader->property("contentHeight").toReal() > 2 * reader->height());

            // Reading: every key scrolls the note and leaves the open note alone.
            const auto open = find("directory")->property("currentIndex").toInt();
            const auto top = y(reader);
            QTest::keyClick(window, Qt::Key_Down);
            QCOMPARE(y(reader), top + 64);
            QTest::keyClick(window, Qt::Key_Up);
            QCOMPARE(y(reader), top);
            QTest::keyClick(window, Qt::Key_Space);
            QVERIFY(y(reader) > top + reader->height() / 2);
            QTest::keyClick(window, Qt::Key_Space, Qt::ShiftModifier);
            QCOMPARE(y(reader), top);
            QTest::keyClick(window, Qt::Key_End);
            QTRY_VERIFY(reader->property("atYEnd").toBool());
            QTest::keyClick(window, Qt::Key_Down);
            QVERIFY(reader->property("atYEnd").toBool());
            QTest::keyClick(window, Qt::Key_Home);
            QTRY_VERIFY(reader->property("atYBeginning").toBool());
            QCOMPARE(find("directory")->property("currentIndex").toInt(), open);

            // Clicking a note in the list leaves the keys with the page it opens.
            find("directory")->forceActiveFocus();
            auto *row = find("noteRow:" + longNote);
            QVERIFY(row);
            QTest::mouseClick(window, Qt::LeftButton, {}, row->mapToScene({row->width() / 2, 12}).toPoint());
            QTRY_VERIFY(!backend.busy() && reader->hasActiveFocus());

            // Every view: the keys move a page of its own, never the note behind it.
            std::function<void(QQuickItem *, QList<QQuickItem *> &)> pages = [&](QQuickItem *from, QList<QQuickItem *> &found) {
                if (!from->isVisible()) return;
                if (from->inherits("QQuickFlickable") && from->isEnabled() && from->height() >= 1
                    && from->property("contentHeight").toReal() > from->height() + 2)
                    found << from;
                for (auto *child : from->childItems()) pages(child, found);
            };
            std::function<bool(QQuickItem *)> showing = [&](QQuickItem *from) {
                if (!from->isVisible()) return false;
                const auto children = from->childItems();
                return from->inherits("QQuickPopupItem") || std::any_of(children.begin(), children.end(), showing);
            };
            QStringList scrolled;
            const QList<QPair<QString, QKeySequence>> views{
                {"research", {"Ctrl+Alt+Q"}}, {"development", {"Ctrl+Alt+K"}}, {"consultancy", {"Ctrl+Alt+U"}},
                {"finance", {"Ctrl+Alt+H"}}, {"applications", {"Ctrl+Alt+M"}}, {"records", {"Ctrl+Alt+E"}},
                {"projects", {"Ctrl+Alt+B"}}, {"capacity", {"Ctrl+Alt+Y"}}, {"portfolio", {"Ctrl+Alt+J"}},
                {"requests", {"Ctrl+Alt+R"}}, {"reports", {"Ctrl+Alt+L"}}, {"studio", {"Ctrl+Alt+Z"}},
                {"guests", {"Ctrl+Alt+G"}}, {"calendar", {"Ctrl+Alt+C"}}, {"day", {"Ctrl+Alt+T"}},
                {"dashboard", {"Ctrl+Shift+D"}}, {"navigator", {"Ctrl+Shift+A"}}, {"shortcuts", {"F1"}}};
            for (const auto &[name, keys] : views) {
                const auto still = y(reader);
                QTest::keySequence(window, keys);
                auto popup = [&]() -> QQuickItem * {
                    for (auto *at = window->activeFocusItem(); at; at = at->parentItem())
                        if (at->inherits("QQuickPopupItem")) return at;
                    return nullptr;
                };
                QTRY_VERIFY2(popup(), qPrintable(name));
                QTRY_VERIFY(!backend.busy() && !backend.loadingPlans());
                QTest::qWait(250);
                QList<QQuickItem *> list;
                pages(popup(), list);
                QHash<QQuickItem *, qreal> before;
                for (auto *page : list) before[page] = y(page);
                auto moved = [&] { return std::any_of(list.begin(), list.end(), [&](auto *page) { return y(page) > before[page]; }); };
                QTest::keyClick(window, Qt::Key_PageDown);
                if (!list.isEmpty()) {
                    QVERIFY2(moved(), qPrintable(name));
                    scrolled << name;
                }
                QTest::keyClick(window, Qt::Key_PageUp);
                QTest::keyClick(window, Qt::Key_Down);
                QCOMPARE(y(reader), still);
                QTest::keyClick(window, Qt::Key_Escape);
                QTRY_VERIFY2(!showing(window->contentItem()) && !backend.busy(), qPrintable(name));
            }
            // The others fit this window: a page that fits has nothing to scroll.
            for (const auto &name : {"research", "development", "consultancy", "applications", "records", "projects", "capacity",
                                     "reports", "studio", "day", "dashboard", "navigator", "shortcuts"})
                QVERIFY2(scrolled.contains(name), name);

            // The week keeps its arrows for the time cursor; paging still scrolls it.
            QTest::keySequence(window, QKeySequence("Ctrl+Alt+C"));
            QTRY_VERIFY(showing(window->contentItem()) && !backend.busy());
            QTest::keyClick(window, Qt::Key_W, Qt::ControlModifier);
            QTRY_VERIFY(find("weekGrid") && find("weekGrid")->hasActiveFocus() && !backend.busy());
            auto *week = find("weekScroll");
            QTest::keyClick(window, Qt::Key_Home);
            const auto morning = y(week);
            QTest::keyClick(window, Qt::Key_PageDown);
            QVERIFY(y(week) > morning);
            const auto minute = find("weekGrid")->property("cursorMinute").toInt();
            QTest::keyClick(window, Qt::Key_Down);
            QCOMPARE(find("weekGrid")->property("cursorMinute").toInt(), minute + 15);
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!showing(window->contentItem()) && !backend.busy());

            // Lists of buttons step a visible selection. Research follows its record.
            QTest::keySequence(window, QKeySequence("Ctrl+Alt+M"));
            QTRY_VERIFY(find("app:development"));
            auto *app = find("app:development");
            app->forceActiveFocus();
            QTest::keyClick(window, Qt::Key_Down);
            QVERIFY(!app->hasActiveFocus());
            QVERIFY(window->activeFocusItem()->objectName().startsWith("app:"));
            QVERIFY(window->activeFocusItem()->property("visualFocus").toBool());
            QTest::keyClick(window, Qt::Key_Up);
            QVERIFY(app->hasActiveFocus());
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!showing(window->contentItem()) && !backend.busy());
            QTest::keyClick(window, Qt::Key_Q, both);
            QTRY_VERIFY(find("studyTitle") && find("studyTitle")->property("text").toString() == "publication 0" && !backend.busy());
            find("studyTab:1")->forceActiveFocus();
            QTest::keyClick(window, Qt::Key_Space);
            QTRY_COMPARE(find("studyTitle")->property("text").toString(), QString("Claim 0"));
            find("studyList")->forceActiveFocus();
            QTest::keyClick(window, Qt::Key_Down);
            QCOMPARE(find("studyTitle")->property("text").toString(), QString("Claim 1"));
            QTest::keyClick(window, Qt::Key_Escape);

            // An editor keeps its own keys.
            QTRY_VERIFY(!showing(window->contentItem()) && !backend.busy());
            QTest::keyClick(window, Qt::Key_E, Qt::ControlModifier);
            QTRY_VERIFY(backend.editing() && window->activeFocusItem()->inherits("QQuickTextEdit"));
            auto *body = window->activeFocusItem();
            body->setProperty("cursorPosition", 0);
            QTest::keyClick(window, Qt::Key_Down);
            QVERIFY(body->property("cursorPosition").toInt() > 0);
            QVERIFY(body->hasActiveFocus());
        }, {}, db);
    }

    void financialPlanning() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const auto db = dir.filePath("finance.log");
        auto env = QProcessEnvironment::systemEnvironment();
        env.insert("HYPO_DB", db);
        env.remove("HYPO_KEY_FILE");
        env.remove("HYPO_EXTENSIONS");
        QProcess cli;
        cli.setProcessEnvironment(env);
        auto run = [&](const QStringList &args) {
            cli.start(QFINDTESTDATA("../../bin/hypo"), args);
            if (!cli.waitForFinished() || cli.exitCode()) return QString();
            return QString::fromUtf8(cli.readAllStandardOutput()).section(' ', 0, 0).mid(1);
        };
        run({"module-enable", "finance"});
        const auto plan = run({"record-new", "cash-scenario", "Hybrid", "start=2027-01-01", "months=2",
                               "days=10", "rate=200 GBP", "reserves=3000 GBP", "monthly=1500 GBP"});
        const auto other = run({"record-new", "cash-scenario", "Break", "start=2027-01-01", "months=2",
                                "reserves=3000 GBP", "monthly=1500 GBP"});
        QVERIFY(!plan.isEmpty() && !other.isEmpty());
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto press = [&](const QString &name) {
                QTRY_VERIFY(find(name) && find(name)->isVisible() && find(name)->isEnabled() && !backend.busy());
                find(name)->forceActiveFocus();
                QTest::keyClick(window, Qt::Key_Space);
                QTRY_VERIFY(!backend.busy());
                QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            };
            QTest::keyClick(window, Qt::Key_H, Qt::ControlModifier | Qt::AltModifier);
            QTRY_VERIFY(find("financeCase:" + plan));
            auto closing = [&]() { return find("financeClosing")->property("value").toString(); };
            QTRY_COMPARE(closing(), QString("4000.00 GBP"));
            press("financeCase:" + other);
            QTRY_COMPARE(closing(), QString("0.00 GBP"));
            press("financeCase:" + plan);
            find("financeDelay")->setProperty("text", "30");
            press("financePreview");
            QTRY_COMPARE(closing(), QString("2500.00 GBP"));
            find("financeTerm")->setProperty("text", "0");
            press("months:3");
            QTRY_COMPARE(closing(), QString("-1500.00 GBP"));
            press("financeTab:1");
            press("financeTab:2");
            press("financeTab:3");
            press("financeTab:0");
            find("financeBasis")->setProperty("text", "b2");
            press("financePreview");
            QTRY_VERIFY(find("financeCase:" + plan) && !find("financeCase:" + other));
            QTRY_COMPARE(find("financeDesk")->property("historical").toBool(), true);
        }, {}, db);
    }

    void consultancy() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const auto db = dir.filePath("consultancy.log");
        auto env = QProcessEnvironment::systemEnvironment();
        env.insert("HYPO_DB", db);
        env.remove("HYPO_KEY_FILE");
        env.remove("HYPO_EXTENSIONS");
        QProcess cli;
        cli.setProcessEnvironment(env);
        auto run = [&](const QStringList &args) {
            cli.start(QFINDTESTDATA("../../bin/hypo"), args);
            if (!cli.waitForFinished() || cli.exitCode()) return QString();
            return QString::fromUtf8(cli.readAllStandardOutput()).section(' ', 0, 0);
        };
        run({"module-enable", "consultancy"});
        auto rate = run({"record-new", "rate-card", "Fieldwork", "rate=500 GBP", "billing=daily"});
        QVERIFY(!rate.isEmpty());
        QCOMPARE(run({"record-set", rate, "state", "active"}), rate);
        auto offer = run({"record-new", "proposal", "Pier survey", "client=Harbour", "fee=800 GBP", "scope=Deck survey"});
        for (const auto &state : {"drafted", "sent", "accepted"})
            QCOMPARE(run({"record-set", offer, "state", state}), offer);
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto press = [&](const QString &name) {
                QTRY_VERIFY(find(name) && find(name)->isVisible() && find(name)->isEnabled());
                find(name)->forceActiveFocus();
                QTest::keyClick(window, Qt::Key_Space);
                QTRY_VERIFY(!backend.busy());
                QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            };
            QTest::keyClick(window, Qt::Key_U, Qt::ControlModifier | Qt::AltModifier);
            QTRY_VERIFY(find("practiceRows") && find("practiceRows")->property("count").toInt() == 1);
            press("reserveNumber");
            QTRY_VERIFY(find("editionReview") && find("editionReview")->isVisible());
            press("practice:rate-card");
            QTRY_VERIFY(find("quoteTitle") && find("quoteTitle")->isVisible());
            find("quoteTitle")->setProperty("text", "Tide tables");
            find("quoteClient")->setProperty("text", "Harbour");
            find("quoteUnits")->setProperty("text", "4");
            press("quoteCreate");
            QTRY_COMPARE(find("practiceRows")->property("count").toInt(), 2);
            QVERIFY(QJsonDocument::fromVariant(backend.state()).toJson().contains("2000.00 GBP"));
            find("practiceFilter")->setProperty("text", "Pier survey");
            press("practiceStart");
            press("practice:invoice");
            auto invoice = run({"record-new", "invoice", "Consultation", "reference=TEST-245"});
            QVERIFY(!invoice.isEmpty());
            backend.command("module-list", {});
            QTRY_VERIFY(!backend.busy());
            press("editCharges");
            auto type = [&](const QString &name, const QString &text) {
                QTRY_VERIFY(find(name) && find(name)->isVisible());
                find(name)->forceActiveFocus();
                for (auto ch : text) QTest::keyClick(window, ch.toLatin1());
            };
            type("chargeName0", "review");
            type("chargePrice0", "250 GBP");
            press("saveCharges");
            QTRY_VERIFY(QJsonDocument::fromVariant(backend.state()).toJson().contains("250.00 GBP"));
            press("practice:engagement");
            press("practiceDraft");
            QTRY_VERIFY(!window->findChild<QObject *>("applications")->property("opened").toBool());
            QVERIFY(QJsonDocument::fromVariant(backend.state()).toJson().contains("DRAFT: Statement of work"));
        }, {}, db);
    }

    void applicationDesigner() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            auto *panel = window->findChild<QObject *>("applications");
            QVERIFY(panel);
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto press = [&](const QString &name) {
                QTRY_VERIFY(find(name) && find(name)->isVisible() && find(name)->isEnabled());
                find(name)->forceActiveFocus();
                QTest::keyClick(window, Qt::Key_Space);
                QTRY_VERIFY(!backend.busy());
                QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            };
            QTest::keyClick(window, Qt::Key_M, Qt::ControlModifier | Qt::AltModifier);
            QTRY_VERIFY(panel->property("opened").toBool());
            QTRY_VERIFY(!backend.busy());
            press("appDesigner");
            for (auto name : {"appLabel", "appId", "appEntity", "appFields"}) QVERIFY(find(name));
            find("appLabel")->setProperty("text", "Survey desk");
            find("appId")->setProperty("text", "survey");
            find("appEntity")->setProperty("text", "station");
            find("appFields")->setProperty("text", "due:date depth:quantity");
            press("appAddType");
            press("appInstall");
            QTRY_COMPARE(panel->property("key").toString(), "survey");
            press("appNew");
            QTRY_VERIFY(find("recordName"));
            find("recordName")->setProperty("text", "South bay");
            press("saveRecord");
            const auto record = backend.state()["records"].toList().value(0).toMap();
            QCOMPARE(record["kind"].toString(), "station");
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!backend.busy());
            press("advance:" + record["id"].toString());
            QTRY_COMPARE(panel->property("grid").toMap()["items"].toList().value(0).toMap()["state"].toString(), "review");
            QVERIFY(find("appView"));
            find("appView")->setProperty("currentIndex", 4);
            QTRY_COMPARE(panel->property("columns").toStringList(), QStringList({"due", "depth"}));
            find("appView")->setProperty("currentIndex", 0);
            press("appToggle");
            QTRY_COMPARE(panel->property("selected").toMap()["status"].toString(), "disabled");
            QCOMPARE(backend.state()["records"].toList().size(), 1);
            press("appToggle");
            QTRY_COMPARE(panel->property("selected").toMap()["status"].toString(), "enabled");
            press("appReport");
            QTRY_VERIFY(backend.state()["note"].toMap()["source"].toString().contains("South bay / review"));
        });
    }

    void guestAccess() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            auto *panel = window->findChild<QObject *>("guestAccess");
            QVERIFY(panel);
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto press = [&](const QString &name) {
                QTRY_VERIFY(find(name) && find(name)->isVisible() && find(name)->isEnabled());
                find(name)->forceActiveFocus();
                QTest::keyClick(window, Qt::Key_Space);
                QTRY_VERIFY(!backend.busy());
                QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            };
            auto guest = [&] { return panel->property("guest").toMap(); };
            backend.command("organisation", {{"id", 0}, {"title", "Estuary Works"}, {"email", ""}, {"phone", ""}});
            QTRY_VERIFY(!backend.busy());
            auto org = backend.state()["note"].toMap()["id"];
            backend.command("person", {{"id", 0}, {"title", "Sam Lee"}, {"email", ""}, {"phone", ""},
                                       {"organisation", org}});
            QTRY_VERIFY(!backend.busy());
            backend.command("create", {{"title", "Survey"}, {"source", "Only this version"}});
            QTRY_VERIFY(!backend.busy());
            const auto original = backend.state()["note"].toMap();
            QTest::keyClick(window, Qt::Key_G, Qt::ControlModifier | Qt::AltModifier);
            QTRY_VERIFY(panel->property("opened").toBool());
            press("addGuest");
            auto *role = find("guestRole");
            QVERIFY(role);
            QCOMPARE(role->property("currentIndex").toInt(), 0);
            role->setProperty("currentIndex", 1);
            press("confirmGuest");
            QTRY_COMPARE(guest()["role"].toString(), "reviewer");
            QCOMPARE(guest()["organisation"], org);
            QVERIFY(guest()["releases"].toList().isEmpty());
            press("shareNote");
            QCOMPARE(panel->property("mode").toString(), "share");
            QCOMPARE(panel->property("original").toMap()["source"], original["source"]);
            press("confirmGuest");
            QTRY_COMPARE(guest()["releases"].toList().size(), 1);
            const auto release = guest()["releases"].toList().front().toMap();
            QCOMPARE(release["revision"], original["revision"]);
            QVERIFY(!find("shareNote")->isEnabled());
            press("withdraw:" + release["id"].toString());
            press("confirmGuest");
            QTRY_COMPARE(guest()["releases"].toList().front().toMap()["status"].toString(), "withdrawn");
            press("revokeGuest");
            press("confirmGuest");
            QTRY_COMPARE(guest()["status"].toString(), "revoked");
            QCOMPARE(backend.state()["note"].toMap()["revision"], original["revision"]);
        });
    }

    void reportStudio() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto press = [&](const QString &name) {
                QTRY_VERIFY(find(name) && find(name)->isVisible() && find(name)->isEnabled() && !backend.busy());
                auto *button = find(name);
                QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(button->boundingRect().center()).toPoint());
            };
            backend.command("create", {{"title", "Survey"}, {"source", "- [ ] Inspect pier"}});
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier | Qt::AltModifier);
            auto *studio = window->findChild<QObject *>("reportStudio");
            QVERIFY(studio);
            QTRY_VERIFY(studio->property("opened").toBool());
            auto count = [&] { return find("studioResults")->property("count").toInt(); };
            QTRY_VERIFY(find("studioResults"));
            QTRY_COMPARE(count(), 10);
            press("reportArea:agenda");
            QTRY_COMPARE(count(), 0);
            QVERIFY(!find("studioRetain")->isEnabled());
            press("studioPreview");
            QTRY_COMPARE(count(), 8);
            press("reportArea:agenda");
            press("studioSave");
            QTRY_COMPARE(find("studioPreset")->property("count").toInt(), 11);
            press("studioPreview");
            QTRY_COMPARE(count(), 10);
            if (!QStandardPaths::findExecutable("typst").isEmpty()) {
                press("studioRetain");
                QTRY_VERIFY_WITH_TIMEOUT(studio->property("frozen").toString().contains("Inspect pier"), 10000);
                press("edition:approve");
                QCOMPARE(studio->property("confirm").toString(), "approve");
                press("edition:approve");
                QTRY_VERIFY(find("edition:issue") && find("edition:issue")->isVisible());
                press("edition:issue");
                press("edition:issue");
                QTRY_VERIFY(find("reportRecipient")->isVisible());
                find("reportRecipient")->forceActiveFocus();
                for (char c : QByteArray("office")) QTest::keyClick(window, c);
                press("edition:distribute");
                press("edition:distribute");
                QTRY_VERIFY(find("retainedReport")->property("text").toString().contains("office"));
            }
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!studio->property("visible").toBool());
            QVERIFY(studio->property("frozen").toString().isEmpty());
        });
    }

    void requestsAndReports() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto activate = [&](const QString &name) {
                QTRY_VERIFY(find(name) && find(name)->isVisible() && find(name)->isEnabled());
                find(name)->forceActiveFocus();
                QTest::keyClick(window, Qt::Key_Space);
                QTRY_VERIFY(!backend.busy());
                QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            };
            auto *inbox = window->findChild<QObject *>("requestInbox");
            auto *panel = window->findChild<QObject *>("reportBook");
            QVERIFY(inbox && panel);
            backend.command("record-new", {{"kind", "project"}, {"title", "Fieldwork"}});
            QTRY_VERIFY(!backend.busy());
            const auto mods = Qt::ControlModifier | Qt::AltModifier;
            QTest::keyClick(window, Qt::Key_R, mods);
            QTRY_VERIFY(inbox->property("opened").toBool());
            activate("newRequest");
            find("requestSubject")->setProperty("text", "Map survey");
            find("requestSender")->setProperty("text", "Sam");
            find("requestSteps")->setProperty("text", "Review,Cost");
            find("requestBody")->setProperty("text", "Check <b>quay</b>");
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!inbox->property("visible").toBool());
            QTest::keyClick(window, Qt::Key_R, mods);
            QTRY_VERIFY(inbox->property("opened").toBool());
            QCOMPARE(find("requestBody")->property("text").toString(), "Check <b>quay</b>");
            activate("saveRequest");
            activate("approveRequest");
            QCOMPARE(backend.state()["work"].toList().size(), 0);
            const auto pending = backend.state()["requests"].toList().value(0).toMap();
            QCOMPARE(pending["stage"].toString(), "Cost");
            QCOMPARE(pending["message"].toString(), "Check <b>quay</b>");
            activate("approveRequest");
            QCOMPARE(backend.state()["work"].toList().size(), 1);
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!inbox->property("visible").toBool());
            QTest::keyClick(window, Qt::Key_L, mods);
            auto result = [&] { return panel->property("result").toMap(); };
            QTRY_COMPARE(result()["total"].toInt(), 1);
            auto *at = find("reportAt");
            QVERIFY(at);
            at->setProperty("text", "b" + pending["revision"].toString());
            at->forceActiveFocus();
            QTest::keyClick(window, Qt::Key_Return);
            QTRY_COMPARE(result()["pending"].toInt(), 1);
            QCOMPARE(result()["total"].toInt(), 0);
            QCOMPARE(backend.state()["work"].toList().size(), 1);
        });
    }

    void reviewAndProjectDirectory() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto note = [&] { return backend.state()["note"].toMap(); };
            auto *form = window->findChild<QObject *>("pipelineForm");
            auto *plan = window->findChild<QObject *>("projectPlan");
            QVERIFY(form && plan);
            auto save = [&] {
                QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
                QTRY_VERIFY(!form->property("visible").toBool() && !backend.busy());
                QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            };
            backend.command("facility", {{"id", 0}, {"title", "North quay"}, {"email", ""}, {"phone", ""}});
            QTRY_COMPARE(note()["card"].toMap()["kind"].toString(), "facility");
            QTest::keyClick(window, Qt::Key_N, Qt::ControlModifier | Qt::ShiftModifier);
            QTRY_VERIFY(form->property("opened").toBool());
            find("pipelineTitle")->setProperty("text", "Survey post");
            find("linkedFacility")->setProperty("currentIndex", 1);
            save();
            QCOMPARE(note()["facility"].toMap()["title"].toString(), "North quay");
            const auto id = note()["id"];
            QTRY_VERIFY(find("reviewEntry") && find("reviewEntry")->isVisible());
            find("reviewEntry")->forceActiveFocus();
            QTest::keyClick(window, Qt::Key_Space);
            QTRY_VERIFY(form->property("opened").toBool());
            find("crmEvidence")->setProperty("currentIndex", 3);
            QVERIFY(!form->property("valid").toBool());
            find("crmSource")->setProperty("text", "Noticeboard");
            find("crmEvidence")->setProperty("currentIndex", 2);
            find("crmNext")->setProperty("text", "Check deadline");
            save();
            QCOMPARE(note()["review"].toMap()["evidence"].toString(), "listing");
            backend.command("record-new", {{"kind", "project"}, {"title", "Fieldwork"}});
            QTRY_VERIFY(!backend.busy());
            const auto row = backend.state()["records"].toList().value(0).toMap();
            backend.command("record-link", {{"record", row["id"]}, {"basis", row["revision"]},
                                             {"role", "document"}, {"target", id}});
            QTRY_COMPARE(note()["projects"].toList().size(), 1);
            QTest::keyClick(window, Qt::Key_B, Qt::ControlModifier | Qt::AltModifier);
            QTRY_VERIFY(plan->property("opened").toBool());
            QTest::keyClick(window, Qt::Key_4, Qt::AltModifier);
            QTRY_COMPARE(plan->property("mode").toInt(), 3);
            QTRY_VERIFY(find("directory:" + id.toString()));
            QCOMPARE(plan->property("directory").toList().value(0).toMap()["next"].toString(), "Check deadline");
        });
    }

    void opportunityPipeline() {
        QTemporaryDir dir;
        const auto db = dir.filePath("pipeline.log");
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            auto *form = window->findChild<QObject *>("pipelineForm");
            QVERIFY(form);
            auto note = [&] { return backend.state()["note"].toMap(); };
            auto find = [&](const QString &key) { return item(window->contentItem(), key); };
            auto click = [&](const QString &key) {
                QTRY_VERIFY(find(key) && find(key)->isVisible() && find(key)->isEnabled() && find(key)->width() > 0);
                QSignalSpy frame(window, &QQuickWindow::frameSwapped);
                window->update();
                QVERIFY(frame.wait());
                auto *button = find(key);
                QVERIFY(button && button->isEnabled());
                QTest::mouseClick(window, Qt::LeftButton, {},
                                  button->mapToScene(button->boundingRect().center()).toPoint());
            };
            const auto ctrlShift = Qt::ControlModifier | Qt::ShiftModifier;
            QTest::keyClick(window, Qt::Key_N, ctrlShift);
            QTRY_VERIFY(form->property("opened").toBool());
            find("pipelineTitle")->setProperty("text", "Harbour");
            find("contact")->setProperty("text", "Sam Lee");
            find("stage")->setProperty("text", "Proposed");
            find("opportunityType")->setProperty("text", "Research");
            find("potentialValue")->setProperty("text", "EUR 1,200");
            QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
            QTRY_COMPARE(backend.state()["section"].toString(), "pipeline");
            QCOMPARE(note()["opportunity"].toMap()["value"].toString(), "EUR 1,200");
            const auto parent = note()["id"];
            click("logContact");
            QTRY_VERIFY(form->property("opened").toBool());
            find("pipelineTitle")->setProperty("text", "Scope agreed");
            click("savePipeline");
            QTRY_COMPARE(note()["source"].toString(), QDate::currentDate().toString(Qt::ISODate) + "  Scope agreed");
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_F, Qt::AltModifier | Qt::ControlModifier);
            QTRY_VERIFY(form->property("opened").toBool());
            find("pipelineTitle")->setProperty("text", "Confirm date");
            find("followDate")->setProperty("text", "2001-02-29");
            find("followTime")->setProperty("text", "09:15");
            find("followLead")->setProperty("text", "15");
            click("savePipeline");
            QTRY_VERIFY(!backend.busy() && !backend.error().isEmpty());
            QVERIFY(form->property("opened").toBool());
            find("followDate")->setProperty("text", "2001-02-28");
            click("savePipeline");
            QTRY_VERIFY(!form->property("visible").toBool());
            QCOMPARE(note()["id"], parent);
            const auto action = note()["nextAction"].toMap();
            QCOMPARE(action["title"].toString(), "Confirm date");
            QCOMPARE(action["time"].toString(), "09:15");
            const auto complete = "complete:" + action["id"].toString();
            click(complete);
            QTRY_VERIFY(!note().contains("nextAction"));
            QCOMPARE(note()["id"], parent);
            click(complete);
            QTRY_VERIFY(note().contains("nextAction"));
            QTest::keyClick(window, Qt::Key_F, ctrlShift);
            QTRY_COMPARE(backend.state()["section"].toString(), "follow-ups");
            QCOMPARE(note()["parentNote"].toMap()["id"], parent);
            QCOMPARE(note()["appointment"].toMap()["lead"].toString(), "15");
            click("scheduleFollowUp");
            auto *event = window->findChild<QObject *>("appointment");
            QTRY_VERIFY(event && event->property("opened").toBool());
            QCOMPARE(find("eventTitle")->property("text").toString(), "Confirm date");
            find("eventDate")->setProperty("text", "2030-04-02");
            click("saveEvent");
            QTRY_COMPARE(note()["date"].toString(), "2030-04-02");
            QTRY_VERIFY(!event->property("visible").toBool());
            QCOMPARE(backend.state()["section"].toString(), "follow-ups");
            click("finishFollowUp");
            QTRY_VERIFY(backend.state()["notes"].toList().isEmpty());
        }, {}, db);
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            QTest::keyClick(window, Qt::Key_P, Qt::AltModifier | Qt::ControlModifier);
            QTRY_COMPARE(backend.state()["section"].toString(), "pipeline");
            const auto note = backend.state()["note"].toMap();
            QCOMPARE(note["opportunity"].toMap()["contact"].toString(), "Sam Lee");
            QVERIFY(note["source"].toString().endsWith("Scope agreed"));
            QCOMPARE(note["actions"].toList().size(), 1);
            QVERIFY(!note.contains("nextAction"));
            backend.browse("pipeline", "sam", 0);
            QTRY_COMPARE(backend.state()["query"].toString(), "sam");
            QCOMPARE(backend.state()["notes"].toList().size(), 1);
        }, {}, db);
    }

    void recordsAndDevelopment() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            auto find = [&](const QString &key) { return item(window->contentItem(), key); };
            auto click = [&](const QString &name) {
                QTRY_VERIFY(find(name) && find(name)->isVisible() && find(name)->isEnabled() && !backend.busy());
                QSignalSpy frame(window, &QQuickWindow::frameSwapped);
                window->update();
                QTRY_VERIFY(!frame.isEmpty());
                auto *button = find(name);
                QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(button->boundingRect().center()).toPoint());
                QTRY_VERIFY(!backend.busy());
                QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            };
            auto note = [&] { return backend.state()["note"].toMap(); };
            auto record = [&] { return backend.state()["records"].toList().value(0).toMap(); };
            const auto keys = Qt::ControlModifier | Qt::AltModifier;
            backend.command("create", {{"title", "Winter"}, {"source", "Unchanged"}});
            QTRY_COMPARE(note()["title"].toString(), "Winter");
            QTest::keyClick(window, Qt::Key_D, keys);
            QTRY_VERIFY(find("sourcePath") && find("sourceColumn") && find("sourceLine"));
            find("sourcePath")->setProperty("text", "/example/plot.lisp");
            find("sourceLine")->setProperty("text", "7");
            find("sourceColumn")->setProperty("text", "15");
            click("addLocation");
            QTRY_COMPARE(note()["development"].toList().value(0).toMap()["text"].toString(),
                         "Sextant /example/plot.lisp:7:15");
            QVERIFY(find("calineExcerpt"));
            find("calineExcerpt")->setProperty("text", "IRC Demo #test | 2026-12-20T18:30:00.000Z | <alex> Try it");
            QCOMPARE(note()["development"].toList().size(), 1);
            click("saveExcerpt");
            QTRY_COMPARE(note()["development"].toList().size(), 2);
            QCOMPARE(note()["source"].toString(), "Unchanged");
            const auto basis = note()["revision"];
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!window->findChild<QObject *>("developmentLinks")->property("visible").toBool());
            QTest::keyClick(window, Qt::Key_E, keys);
            QTRY_VERIFY(window->findChild<QObject *>("recordBook")->property("opened").toBool());
            QTRY_VERIFY(find("recordType") && find("recordName"));
            find("recordType")->setProperty("currentIndex", 2);
            find("recordName")->setProperty("text", "Survey");
            click("saveRecord");
            QTRY_COMPARE(record()["kind"].toString(), "project");
            QTRY_VERIFY(find("property:priority") && find("property:status"));
            find("property:status")->forceActiveFocus();
            QTest::keyClick(window, Qt::Key_A);
            find("property:priority")->forceActiveFocus();
            QTest::keyClick(window, Qt::Key_2);
            QTest::keyClick(window, Qt::Key_Return);
            QTRY_COMPARE(record()["fields"].toList().size(), 1);
            QTRY_VERIFY(find("property:status"));
            QCOMPARE(find("property:status")->property("text").toString(), "a");
            click("linkRecord");
            QTRY_COMPARE(record()["links"].toList().size(), 1);
            QCOMPARE(note()["revision"], basis);
            QCOMPARE(backend.state()["notes"].toList().size(), 1);
            const auto key = record()["id"];
            backend.command("record-set", {{"record", key}, {"basis", 1}, {"field", "status"}, {"value", "stale"}});
            QTRY_VERIFY(!backend.busy());
            QVERIFY(!backend.error().isEmpty());
            QCOMPARE(record()["fields"].toList().size(), 1);
        });
    }

    void portfolioCapacity() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const auto db = dir.filePath("portfolio.log");
        auto env = QProcessEnvironment::systemEnvironment();
        env.insert("HYPO_DB", db);
        env.remove("HYPO_KEY_FILE");
        env.remove("HYPO_EXTENSIONS");
        QProcess cli;
        cli.setProcessEnvironment(env);
        auto run = [&](const QStringList &args) {
            cli.start(QFINDTESTDATA("../../bin/hypo"), args);
            if (!cli.waitForFinished() || cli.exitCode()) return QString();
            return QString::fromUtf8(cli.readAllStandardOutput()).section(' ', 0, 0);
        };
        const auto group = run({"record-new", "portfolio", "Advisory"});
        const auto job = run({"record-new", "project", "Marine survey"});
        const auto person = run({"record-new", "person", "Ellis", "capacity=120", "weekdays=1234567"});
        const auto task = run({"record-new", "work-item", "Review plans", "effort=120", "weekdays=1234567"});
        QVERIFY(!group.isEmpty() && !job.isEmpty() && !person.isEmpty() && !task.isEmpty());
        QCOMPARE(run({"record-link", group, "project", job}), group);
        QCOMPARE(run({"record-link", task, "project", job}), task);
        QCOMPARE(run({"record-link", task, "assignee", person}), task);
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto press = [&](const QString &name) {
                QTRY_VERIFY(find(name) && find(name)->isVisible() && find(name)->isEnabled() && !backend.busy());
                find(name)->forceActiveFocus();
                QTest::keyClick(window, Qt::Key_Space);
                QTRY_VERIFY(!backend.busy());
                QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            };
            QTest::keyClick(window, Qt::Key_Y, Qt::ControlModifier | Qt::AltModifier);
            const auto booking = "booking:" + task.mid(1);
            QTRY_VERIFY(find(booking) && find(booking)->isVisible());
            QVERIFY(find("planScope")->property("displayText").toString().contains("Advisory"));
            const auto day = "load:" + person.mid(1) + ":";
            QVERIFY(qAbs(find(day + "7")->width() - find(day + "6")->width()) <= 1);
            press(day + "1");
            QTRY_VERIFY(!find(booking) || !find(booking)->isVisible());
            press(day + "0");
            QTRY_VERIFY(find(booking) && find(booking)->isVisible());
            auto range = find("capacityRange")->property("text").toString();
            press("capacityNext");
            QTRY_VERIFY(range != find("capacityRange")->property("text").toString());
            QTRY_VERIFY(!find(booking) || !find(booking)->isVisible());
            press("workReview");
            QTRY_VERIFY(find("reviewAction:0") && find("reviewAction:0")->isVisible());
            auto *selector = find("offerPerson");
            QVERIFY(selector);
            QVERIFY(QMetaObject::invokeMethod(selector, "activated", Q_ARG(int, 1)));
            QTRY_VERIFY(find("offerRate")->isVisible());
            find("offerWeek")->setProperty("text", "1234567");
            press("offerPreview");
            QTRY_VERIFY(find("offerSummary")->property("text").toString().contains("16800"));
            press("reviewTab:1");
            QTRY_VERIFY(find("reviewTab:1")->property("text").toString().endsWith("28"));
            find("offerWeek")->setProperty("text", QString::number(QDate::currentDate().dayOfWeek()));
            press("offerPreview");
            press("reviewTab:2");
            press("reviewAction:0");
            QTRY_COMPARE(find("reviewAction:0")->property("text").toString(), QString("Approve move"));
            press("reviewAction:0");
            QTRY_VERIFY(!backend.busy() && backend.state()["updatedRecord"].toInt() == task.mid(1).toInt());
            const auto next = QDate::currentDate().addDays(1).toString(Qt::ISODate);
            QTRY_VERIFY([&]() {
                for (const auto &entry : backend.state()["records"].toList()) {
                    if (entry.toMap()["id"].toInt() != task.mid(1).toInt()) continue;
                    for (const auto &field : entry.toMap()["fields"].toList())
                        if (field.toList().value(0) == "start" && field.toList().value(2) == next) return true;
                }
                return false;
            }());
            press("workCapacity");
            press("newPortfolio");
            QTRY_VERIFY(find("recordName") && find("recordName")->isVisible());
            find("recordName")->setProperty("text", "Research");
            press("saveRecord");
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(find("planScope")->property("displayText").toString().contains("Research"));
        }, {}, db);
    }

    void projectWork() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &db) {
            auto find = [&](const QString &key) { return item(window->contentItem(), key); };
            auto click = [&](const QString &name) {
                QTRY_VERIFY(find(name) && find(name)->isVisible() && find(name)->isEnabled() && !backend.busy());
                QSignalSpy frame(window, &QQuickWindow::frameSwapped);
                window->update();
                QTRY_VERIFY(!frame.isEmpty());
                auto *button = find(name);
                QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(button->boundingRect().center()).toPoint());
                QTRY_VERIFY(!backend.busy());
                QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            };
            auto work = [&] { return backend.state()["work"].toList().value(0).toMap(); };
            auto *editor = window->findChild<QObject *>("recordBook");
            auto *plan = window->findChild<QObject *>("projectPlan");
            QVERIFY(editor && plan);
            QTest::keyClick(window, Qt::Key_B, Qt::ControlModifier | Qt::AltModifier);
            QTRY_VERIFY(plan->property("opened").toBool());
            click("newProject");
            QTRY_VERIFY(editor->property("opened").toBool());
            QVERIFY(find("recordName"));
            find("recordName")->setProperty("text", "River atlas");
            click("saveRecord");
            QTRY_COMPARE(backend.state()["records"].toList().value(0).toMap()["kind"].toString(), "project");
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!editor->property("visible").toBool());
            QTRY_VERIFY(find("workName") && find("workName")->isVisible() && find("workDue"));
            find("workName")->setProperty("text", "Check levels");
            find("workDue")->setProperty("text", "2027-01-15");
            click("addWork");
            QTRY_COMPARE(work()["due"].toString(), "2027-01-15");
            QCOMPARE(work()["lane"].toString(), "ready");
            const auto key = work()["id"].toString();
            click("advance:" + key);
            QTRY_COMPARE(work()["lane"].toString(), "doing");
            QTest::keyClick(window, Qt::Key_3, Qt::AltModifier);
            QTRY_COMPARE(plan->property("mode").toInt(), 2);
            click("advance:" + key);
            QTRY_COMPARE(plan->property("completed").toInt(), 1);
            QTest::keyClick(window, Qt::Key_5, Qt::AltModifier);
            QTRY_COMPARE(plan->property("mode").toInt(), 4);
            QTRY_VERIFY(find("forecast:" + key) && find("forecast:" + key)->isVisible());
            click("saveBaseline");
            QTRY_VERIFY(find("forecastCompare")->property("text").toString().startsWith("b"));
            QTRY_VERIFY(!backend.busy());
            click("forecastCosts");
            QTRY_VERIFY(!find("forecast:" + key) || !find("forecast:" + key)->isVisible());
            QTest::keyClick(window, Qt::Key_1, Qt::AltModifier);
            QTRY_COMPARE(plan->property("mode").toInt(), 0);
            click("workTitle:" + key);
            QTRY_VERIFY(editor->property("opened").toBool());
            QTRY_VERIFY(find("property:detail"));
            find("property:detail")->forceActiveFocus();
            QTest::keyClick(window, Qt::Key_X);
            QProcess cli;
            auto env = QProcessEnvironment::systemEnvironment();
            env.insert("HYPO_DB", db);
            env.remove("HYPO_KEY_FILE");
            env.remove("HYPO_EXTENSIONS");
            cli.setProcessEnvironment(env);
            cli.start(QFINDTESTDATA("../../bin/hypo"), {"record-set", key, "state", "ready"});
            QVERIFY(cli.waitForFinished());
            QCOMPARE(cli.exitCode(), 0);
            QTRY_COMPARE(work()["lane"].toString(), "ready");
            QTest::keyClick(window, Qt::Key_Return);
            QTRY_VERIFY(backend.error().contains("Changed elsewhere"));
            QCOMPARE(find("property:detail")->property("text").toString(), "x");
            QCOMPARE(work()["lane"].toString(), "ready");
        });
    }

    void trustedExtensions() {
        QTemporaryDir dir;
        const auto file = dir.filePath("tools.lisp");
        const auto prior = qgetenv("HYPO_EXTENSIONS");
        auto restore = qScopeGuard([prior] {
            if (prior.isNull()) qunsetenv("HYPO_EXTENSIONS");
            else qputenv("HYPO_EXTENSIONS", prior);
        });
        const QByteArray tools = R"((in-package #:hypomnema.extensions)
(define-command collect "Collect sample" (book note)
  (declare (ignore note))
  (create-note book "First")
  (create-note book "Second"))
(define-sidebar-view second-only "Selected" (notes)
  (remove-if-not (lambda (n) (equal "Second" (title n))) notes))
)";
        QVERIFY(write(file, tools));
        qputenv("HYPO_EXTENSIONS", file.toUtf8());
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            auto invoke = [&](const QString &text) {
                QTRY_VERIFY(!backend.busy());
                QTest::keyClick(window, Qt::Key_P, Qt::ControlModifier | Qt::ShiftModifier);
                auto *picker = window->findChild<QObject *>("picker");
                QTRY_VERIFY(picker->property("opened").toBool());
                for (const auto ch : text) QTest::keyClick(window, ch.toLatin1());
                QTest::keyClick(window, Qt::Key_Return);
                QTRY_VERIFY(!picker->property("visible").toBool() && !backend.busy());
            };
            invoke("collect sample");
            QTRY_COMPARE(backend.state()["library"].toList().size(), 2);
            QCOMPARE(backend.state()["note"].toMap()["title"].toString(), "Second");
            backend.browse("view/second-only", "");
            QTRY_COMPARE(backend.state()["notes"].toList().size(), 1);
            QCOMPARE(backend.state()["note"].toMap()["title"].toString(), "Second");
            QVERIFY(write(file, tools + tools));
            invoke("reload lisp");
            QVERIFY(!backend.error().isEmpty());
            QCOMPARE(backend.state()["commands"].toList().size(), 1);
            QVERIFY(write(file, QByteArray(tools).replace("Collect sample", "Collect again")));
            invoke("reload lisp");
            QCOMPARE(backend.state()["commands"].toList().value(0).toMap()["title"].toString(), "Collect again");
        });
    }

    void personalPlanner() {
        QTemporaryDir dir;
        const auto db = dir.filePath("planning.log");
        const auto today = QDate::currentDate();
        const auto stamp = today.toString(Qt::ISODate);
        const auto next = today.addDays(1).toString(Qt::ISODate);
        const auto ctrlAlt = Qt::ControlModifier | Qt::AltModifier;
        QString doc, block;
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            backend.command("create", {{"title", "Supplies"}, {"source", "- [ ] Coffee"}});
            QTRY_VERIFY(!backend.busy());
            auto note = [&] { return backend.state()["note"].toMap(); };
            doc = note()["id"].toString();
            block = note()["blocks"].toList().value(0).toMap()["id"].toString();
            QVERIFY(!block.isEmpty());
            auto find = [&](const QString &name) { return item(window->contentItem(), name); };
            auto click = [&](const QString &name) {
                for (const auto *key : {"appointment", "taskForm", "occurrenceForm", "dayPlan"}) {
                    auto *popup = window->findChild<QObject *>(key);
                    QTRY_VERIFY(!popup->property("visible").toBool() || popup->property("opened").toBool());
                }
                QTRY_VERIFY2(!backend.busy() && find(name) && find(name)->isEnabled() && find(name)->isVisible(), qPrintable(name));
                auto *button = find(name);
                QSignalSpy pressed(button, SIGNAL(clicked()));
                QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(button->boundingRect().center()).toPoint());
                QVERIFY2(!pressed.isEmpty(), qPrintable(name));
            };
            auto set = [&](const QString &name, const QString &text) {
                QTRY_VERIFY(find(name));
                find(name)->setProperty("text", text);
            };
            QTRY_VERIFY(find("checkbox:" + block));
            auto *checkbox = find("checkbox:" + block);
            auto *accessible = QAccessible::queryAccessibleInterface(checkbox);
            QVERIFY(accessible);
            QCOMPARE(accessible->role(), QAccessible::CheckBox);
            QCOMPARE(accessible->text(QAccessible::Name), "Coffee");
            QTest::mouseClick(window, Qt::RightButton, {}, checkbox->mapToScene(checkbox->boundingRect().center()).toPoint());
            QTRY_VERIFY(window->findChild<QObject *>("passageMenu")->property("opened").toBool());
            click("planItem");
            set("taskDate", next);
            click("taskSave");
            QTRY_COMPARE(note()["blocks"].toList().value(0).toMap()["date"].toString(), next);
            QTRY_VERIFY(!window->findChild<QObject *>("taskForm")->property("visible").toBool());
            QTest::keyClick(window, Qt::Key_T, ctrlAlt);
            QTRY_VERIFY(find("dateTask:" + block));
            click("task:" + doc);
            QTRY_COMPARE(note()["done"].toInt(), 1);
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!window->findChild<QObject *>("dayPlan")->property("visible").toBool());
            QTest::keyClick(window, Qt::Key_S, ctrlAlt);
            set("eventTime", "00:00");
            set("eventLead", "0");
            find("eventRepeat")->setProperty("currentIndex", 2);
            set("eventUntil", today.addDays(14).toString(Qt::ISODate));
            click("saveEvent");
            QTRY_COMPARE(note()["appointment"].toMap()["repeat"].toString(), "weekly");
            QTRY_VERIFY(!window->findChild<QObject *>("appointment")->property("visible").toBool());
            QCOMPARE(note()["source"].toString(), "- [X] Coffee");
            QTest::keyClick(window, Qt::Key_T, ctrlAlt);
            click("snooze:" + doc);
            QTRY_VERIFY(!backend.busy() && !find("alert:" + doc));
            QVERIFY(find("today:" + doc));
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!window->findChild<QObject *>("dayPlan")->property("visible").toBool());
            QTest::keyClick(window, Qt::Key_S, ctrlAlt);
            click("editOccurrence");
            set("moveDate", next);
            set("moveTime", "13:45");
            click("moveDateSave");
            QTRY_COMPARE(note()["appointment"].toMap()["occurrence"].toString(), next);
            QTRY_VERIFY(!window->findChild<QObject *>("appointment")->property("visible").toBool());
            QCOMPARE(note()["appointment"].toMap()["time"].toString(), "13:45");
            QTest::keyClick(window, Qt::Key_S, ctrlAlt);
            click("editOccurrence");
            click("restore:" + stamp);
            QTRY_COMPARE(note()["appointment"].toMap()["occurrence"].toString(), stamp);
            QTRY_VERIFY(!window->findChild<QObject *>("appointment")->property("visible").toBool());
            QTest::keyClick(window, Qt::Key_S, ctrlAlt);
            click("editOccurrence");
            click("skipDate");
            QTRY_COMPARE(note()["appointment"].toMap()["occurrence"].toString(), today.addDays(7).toString(Qt::ISODate));
        }, {}, db);
        if (QTest::currentTestFailed()) return;
        withWindow([&](QQuickWindow *, Backend &backend, const QString &) {
            const auto note = backend.state()["note"].toMap();
            QCOMPARE(note["id"].toString(), doc);
            QCOMPARE(note["appointment"].toMap()["date"].toString(), stamp);
            QCOMPARE(note["appointment"].toMap()["exceptions"].toList().size(), 1);
            QCOMPARE(note["blocks"].toList().value(0).toMap()["date"].toString(), next);
        }, {}, db);
    }

    void calendarFiltersAndPreview() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            const auto today = QDate::currentDate().toString(Qt::ISODate);
            auto create = [&](const QString &calendar, const QString &colour) {
                backend.command("event", {{"id", 0}, {"title", "Walk"}, {"date", today}, {"time", "09:00"},
                                          {"calendar", calendar}, {"colour", colour}, {"duration", "60"}});
                QTRY_VERIFY(!backend.busy());
                QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
            };
            create("Home", "rose");
            const auto home = backend.state()["note"].toMap()["id"].toString();
            create("Study", "blue");
            const auto study = backend.state()["note"].toMap()["id"].toString();
            create("", "mint");
            const auto loose = backend.state()["note"].toMap()["id"].toString();
            const auto ctrlAlt = Qt::ControlModifier | Qt::AltModifier;
            auto find = [&](const QString &key) { return item(window->contentItem(), key); };
            auto *board = window->findChild<QObject *>("calendarBoard");
            auto *form = window->findChild<QObject *>("appointment");
            QVERIFY(board && form);
            QTest::keyClick(window, Qt::Key_C, ctrlAlt);
            QTRY_VERIFY(board->property("opened").toBool() && find("event:" + loose) && !backend.busy());
            QTest::keyClick(window, Qt::Key_W, Qt::ControlModifier);
            QTRY_VERIFY(find("hours:" + today) && find("event:" + home) && !backend.busy());
            QTRY_VERIFY(find("event:" + home)->width() > 0);
            const auto narrow = find("event:" + home)->width();
            QTest::keyClick(window, Qt::Key_V, ctrlAlt);
            QTRY_VERIFY(!find("event:" + loose) && !find("event:" + study) && find("event:" + home));
            QTRY_VERIFY(find("event:" + home)->width() > narrow * 2);
            QTest::keyClick(window, Qt::Key_N, ctrlAlt);
            QTRY_VERIFY(form->property("opened").toBool());
            QCOMPARE(find("eventCalendar")->property("text").toString(), "Home");
            QCOMPARE(form->property("effectiveColour").toString(), "rose");
            auto field = [&](const QString &key, const QString &value) {
                auto *control = find("event" + key);
                QVERIFY(control);
                control->setProperty("text", value);
            };
            auto preview = [&] { return find("eventPreview")->property("text").toString(); };
            auto valid = [&] { return find("saveEvent")->isEnabled(); };
            field("Title", "Night walk");
            field("Date", "2028-02-29");
            field("Time", "23:45");
            field("Duration", "60");
            field("Lead", "1440");
            QVERIFY(preview().contains("2028-03-01 00:45"));
            QVERIFY(preview().contains("2028-02-28 23:45"));
            QVERIFY(valid());
            field("Date", "2029-02-29");
            QVERIFY(!valid());
            field("Date", "2028-02-29");
            field("Time", "");
            QVERIFY(!valid());
            field("Duration", "");
            field("Lead", "0");
            QVERIFY(valid());
            QVERIFY(preview().contains("2028-02-29 09:00"));
            field("Lead", "10081");
            QVERIFY(!valid());
            field("Lead", "");
            field("Deadline", "2028-02-28");
            QVERIFY(!valid());
            field("Deadline", "");
            field("Time", "24:00");
            QVERIFY(!valid());
            field("Time", "09:15");
            QVERIFY(valid());
            QVERIFY(preview().contains("No end time"));
            QVERIFY(preview().contains("No reminder"));
            field("Calendar", "study");
            QCOMPARE(form->property("effectiveColour").toString(), "blue");
            field("Date", today);
            auto *save = find("saveEvent");
            QTest::mouseClick(window, Qt::LeftButton, {}, save->mapToScene(save->boundingRect().center()).toPoint());
            QTRY_VERIFY(!form->property("visible").toBool() && find("event:" + study) && !backend.busy());
            QCOMPARE(board->property("filterName").toString(), "Study");
            QVERIFY(!find("event:" + home));
            const auto saved = backend.state()["note"].toMap()["id"].toString();
            QVERIFY(find("event:" + saved));
            QTest::keyClick(window, Qt::Key_W, Qt::ControlModifier);
            QTRY_VERIFY(!find("hours:" + today) && find("event:" + study) && !backend.busy());
            QVERIFY(!find("event:" + loose));
            QTest::keyClick(window, Qt::Key_V, ctrlAlt);
            QTRY_VERIFY(find("event:" + loose) && !find("event:" + study) && !backend.busy());
            auto *all = find("allCalendars");
            QVERIFY(all);
            QTest::mouseClick(window, Qt::LeftButton, {}, all->mapToScene(all->boundingRect().center()).toPoint());
            QTRY_VERIFY(find("event:" + home) && find("event:" + loose) && find("event:" + study));
        });
    }

    void weeklyGrid() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            const auto today = QDate::currentDate();
            const auto monday = today.addDays(1 - today.dayOfWeek()).toString(Qt::ISODate);
            const auto tuesday = today.addDays(2 - today.dayOfWeek()).toString(Qt::ISODate);
            auto find = [&](const QString &key) { return item(window->contentItem(), key); };
            auto point = [](QQuickItem *i) { return i->mapToScene(i->boundingRect().center()).toPoint(); };
            auto click = [&](const QString &key) {
                auto *button = find(key);
                QVERIFY(button && button->isVisible());
                QTest::mouseClick(window, Qt::LeftButton, {}, point(button));
            };
            QTest::keyClick(window, Qt::Key_C, Qt::AltModifier | Qt::ControlModifier);
            auto *board = window->findChild<QObject *>("calendarBoard");
            auto *form = window->findChild<QObject *>("appointment");
            QTRY_VERIFY(board && board->property("opened").toBool() && !backend.busy());
            QTest::keyClick(window, Qt::Key_W, Qt::ControlModifier);
            QTRY_VERIFY(find("hours:" + monday) && find("hours:" + monday)->width() > 30);
            auto *grid = find("weekGrid");
            QVERIFY(grid && form);
            QTRY_VERIFY(grid->hasActiveFocus());
            // A fresh Row has sized its delegates before positioning them.
            // A click at x=0 then hits the last day drawn over the others.
            auto waitForColumns = [&] {
                QTRY_VERIFY(find("hours:" + monday) && find("hours:" + tuesday)
                            && find("hours:" + monday)->x() > 0
                            && find("hours:" + tuesday)->x() > find("hours:" + monday)->x());
            };
            waitForColumns();
            const int hour = grid->property("rowHeight").toInt();
            auto slot = [&](const QString &day, int minute) {
                auto *column = find("hours:" + day);
                return column->mapToScene(QPointF(column->width()/2, (minute - 480 + 5) * hour / 60.)).toPoint();
            };
            QTest::mouseClick(window, Qt::LeftButton, {}, slot(monday, 555));
            QTRY_VERIFY(form->property("opened").toBool());
            QCOMPARE(find("eventDate")->property("text").toString(), monday);
            QCOMPARE(find("eventTime")->property("text").toString(), "09:15");
            find("eventTitle")->setProperty("text", "Research");
            find("eventDuration")->setProperty("text", "90");
            click("saveEvent");
            QTRY_VERIFY(!form->property("visible").toBool());
            const auto key = "event:" + backend.state()["note"].toMap()["id"].toString();
            QTRY_VERIFY(find(key) && find(key)->height() >= hour);
            waitForColumns();
            const auto from = point(find(key)), to = slot(tuesday, 645);
            QTest::mousePress(window, Qt::LeftButton, {}, from);
            for (int i = 1; i <= 5; ++i)
                QTest::mouseMove(window, from + (to - from) * i / 10, 10);
            QSignalSpy duringDrag(&backend, &Backend::calendarReady);
            backend.refresh();
            QTRY_VERIFY(!duringDrag.isEmpty());
            for (int i = 6; i <= 10; ++i)
                QTest::mouseMove(window, from + (to - from) * i / 10, 10);
            backend.refresh();
            QTest::mouseRelease(window, Qt::LeftButton, {}, to);
            QTRY_COMPARE(backend.state()["note"].toMap()["date"].toString(), tuesday);
            QTRY_COMPARE(backend.state()["note"].toMap()["time"].toString(), "10:45-12:15");
            QTRY_VERIFY(find(key) && find(key)->parentItem() == find("hours:" + tuesday));
            waitForColumns();
            click(key);
            QTRY_VERIFY(form->property("opened").toBool());
            QCOMPARE(find("eventDuration")->property("text").toString(), "90");
            click("toggleOccurrence");
            QTRY_VERIFY(!form->property("visible").toBool());
            QTRY_VERIFY(find(key) && find(key)->opacity() < 1);
            waitForColumns();
            click("allDay:" + monday);
            QTRY_VERIFY(form->property("opened").toBool());
            QCOMPARE(find("eventDate")->property("text").toString(), monday);
            QVERIFY(find("eventTime")->property("text").toString().isEmpty());
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!form->property("visible").toBool());
            click("fullDay");
            QTRY_COMPARE(grid->property("hours").toInt(), 24);
            QTRY_VERIFY(grid->hasActiveFocus());
            QTest::keyClick(window, Qt::Key_Down);
            const auto selected = grid->property("cursorMinute").toInt();
            QCOMPARE(selected, 570);
            QSignalSpy refreshed(&backend, &Backend::calendarReady);
            backend.refresh();
            QTRY_VERIFY(!refreshed.isEmpty());
            QCOMPARE(grid->property("cursorMinute").toInt(), selected);
            QTest::keyClick(window, Qt::Key_Return);
            QTRY_VERIFY(form->property("opened").toBool());
            QCOMPARE(find("eventTime")->property("text").toString(), "09:30");
        });
    }

    void resumeWorkspace() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const auto db = dir.filePath("work.log");
        const auto settings = dir.filePath("layout.ini");
        qreal paneWidth = 0;
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            const auto both = Qt::ControlModifier | Qt::ShiftModifier;
            backend.command("create", {{"title", "Notebook alpha"}, {"source", "Private journal text"}});
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_O, both);
            backend.command("create", {{"title", "Notebook beta"}, {"source", "Other"}});
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_S, both);
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_Down, Qt::ControlModifier);
            QTRY_COMPARE(backend.state()["note"].toMap()["title"].toString(), "Notebook alpha");
            QTest::keyClick(window, Qt::Key_F5);
            auto *pane = item(window->contentItem(), "referencePane");
            QTRY_VERIFY(pane && pane->width() > 0);
            const auto at = pane->mapToScene(QPointF(-1, pane->height() / 2)).toPoint();
            QTest::mousePress(window, Qt::LeftButton, {}, at);
            QTest::mouseMove(window, at - QPoint(42, 0), 30);
            QTest::mouseRelease(window, Qt::LeftButton, {}, at - QPoint(42, 0));
            QTRY_VERIFY(pane->width() > 390);
            paneWidth = pane->width();
            QVERIFY(window->close());
        }, {}, db, settings);
        QFile snapshot(settings);
        QVERIFY(snapshot.open(QIODevice::ReadOnly));
        const auto bytes = snapshot.readAll();
        QVERIFY(!bytes.contains("Notebook alpha") && !bytes.contains("Private journal text") && !bytes.contains("work.log"));
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            QTRY_COMPARE(backend.state()["note"].toMap()["title"].toString(), "Notebook alpha");
            QCOMPARE(backend.workspace()["tabs"].toList().size(), 1);
            QVERIFY(!backend.workspace()["layout"].toByteArray().isEmpty());
            QTRY_VERIFY(item(window->contentItem(), "editSplit")->isVisible());
            QTRY_COMPARE(item(window->contentItem(), "referencePane")->width(), paneWidth);
            QVERIFY(window->property("focused").toBool());
            QTest::keyClick(window, Qt::Key_E, Qt::ControlModifier | Qt::ShiftModifier);
            QTRY_VERIFY(backend.splitEditing());
            QCOMPARE(item(window->contentItem(), "splitBody")->property("rawText").toString(), "Other");
        }, {}, db, settings);
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            QVERIFY(backend.workspace()["tabs"].toList().isEmpty());
            QVERIFY(!window->property("focused").toBool());
            QVERIFY(!item(window->contentItem(), "editSplit")->isVisible());
        }, {}, dir.filePath("other.log"), settings);
    }

    void namedWorkspaces() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const auto settings = dir.filePath("state.ini");
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            const auto ctrl = Qt::ControlModifier;
            const auto shortcut = ctrl | Qt::AltModifier;
            backend.command("create", {{"title", "Report"}, {"source", "Notes"}});
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_S, ctrl | Qt::ShiftModifier);
            QTRY_VERIFY(!backend.busy());
            backend.command("create", {{"title", "Journal"}, {"source", "Other"}});
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_W, shortcut);
            auto *panel = window->findChild<QObject *>("workspaces");
            QTRY_VERIFY(panel && panel->property("opened").toBool());
            QTest::keyClick(window, Qt::Key_A);
            QTest::keyClick(window, Qt::Key_Slash);
            QTest::keyClick(window, Qt::Key_B);
            QTest::keyClick(window, Qt::Key_Return);
            QTRY_COMPARE(backend.layoutNames(), QStringList{"a/b"});
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!panel->property("visible").toBool());
            QTest::keyClick(window, Qt::Key_S, ctrl | Qt::ShiftModifier);
            QTest::keyClick(window, Qt::Key_Down, ctrl);
            QTRY_COMPARE(backend.state()["note"].toMap()["title"].toString(), "Report");
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_W, shortcut);
            QTRY_VERIFY(panel->property("opened").toBool());
            auto *open = item(window->contentItem(), "openLayout:a/b");
            QTRY_VERIFY(open && open->width() > 20);
            QTest::mouseClick(window, Qt::LeftButton, {}, open->mapToScene(open->boundingRect().center()).toPoint());
            QTRY_COMPARE(backend.state()["note"].toMap()["title"].toString(), "Journal");
            QTRY_VERIFY(item(window->contentItem(), "editSplit")->isVisible());
            QVERIFY(backend.forgetLayout("a/b"));
            QVERIFY(backend.layoutNames().isEmpty());
            QCOMPARE(backend.state()["library"].toList().size(), 2);
        }, {}, dir.filePath("book.log"), settings);
    }

    void passageNotes() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            auto create = [&](const QString &name, const QString &source) {
                backend.command("create", {{"title", name}, {"source", source}});
                QTRY_VERIFY(!backend.busy());
            };
            create("River atlas", "* Crossing\nLook for the *red* gauge.");
            const auto atlas = backend.state()["note"].toMap();
            const auto key = atlas["blocks"].toList()[1].toMap()["id"].toInt();
            create("Not prose", "River atlases\n=River atlas=\n#+begin_src\nRiver atlas\n#+end_src");
            create("Log", "Consult the RIVER ATLAS today.");
            create("Explicit", "See [[River atlas]] and River atlas.");
            backend.browse("all", "", atlas["id"].toInt());
            QTRY_VERIFY(!backend.busy());
            QSignalSpy replies(&backend, &Backend::panelReady);
            backend.command("connections", {});
            QTRY_COMPARE(replies.size(), 1);
            const auto panel = replies.first().first().toMap();
            QCOMPARE(panel["backlinks"].toList().size(), 1);
            QCOMPARE(panel["mentions"].toList().size(), 1);
            QCOMPARE(panel["mentions"].toList()[0].toMap()["title"].toString(), "Log");
            QTRY_VERIFY(item(window->contentItem(), "formattedBlock"));
            auto *menu = window->findChild<QObject *>("passageMenu");
            QVERIFY(menu);
            auto select = [&](const QString &action) {
                auto *line = item(window->contentItem(), "formattedBlock");
                QTest::mouseClick(window, Qt::RightButton, {}, line->mapToScene(line->boundingRect().center()).toPoint());
                QTRY_VERIFY(menu->property("opened").toBool());
                auto *cmd = item(window->contentItem(), action);
                QVERIFY(cmd);
                QTest::mouseClick(window, Qt::LeftButton, {}, cmd->mapToScene(cmd->boundingRect().center()).toPoint());
                QTRY_VERIFY(!menu->property("visible").toBool());
            };
            const auto link = QString("[[hypo:%1#%2][River atlas]]").arg(atlas["id"].toInt()).arg(key);
            select("copyBlock");
            QCOMPARE(QGuiApplication::clipboard()->text(), link);
            select("annotate");
            QVERIFY(backend.editing());
            QCOMPARE(item(window->contentItem(), "bodyField")->property("rawText").toString(), link + "\n\n");
            QTest::keyClick(window, Qt::Key_K);
            QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
            QTRY_VERIFY(!backend.editing());
            QCOMPARE(backend.state()["note"].toMap()["source"].toString(), link + "\n\nk");
            QTRY_VERIFY(item(window->contentItem(), "formattedBlock"));
            auto *label = item(window->contentItem(), "formattedBlock");
            QTest::mouseClick(window, Qt::LeftButton, {}, label->mapToScene(QPointF(20, label->height()/2)).toPoint());
            QTRY_COMPARE(window->property("highlightedBlock").toInt(), key);
            QCOMPARE(backend.state()["note"].toMap()["revision"], atlas["revision"]);
        });
    }

    void researchPaths() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            const auto both = Qt::ControlModifier | Qt::ShiftModifier;
            auto create = [&](const QString &title, const QString &text) {
                backend.command("create", {{"title", title}, {"source", text}});
                QTRY_VERIFY(!backend.busy());
            };
            create("Root", "[[Middle]]");
            create("Middle", "See [[hypo:1][the journal]] before next week.");
            create("Further", "[[Middle]]");
            create("Distant", "[[Further]]");
            create("Unrelated", "#+begin_example\n[[Root]]\n#+end_example");
            backend.command("topic", {{"name", "Study"}});
            QTRY_VERIFY(!backend.busy());
            const auto further = backend.state()["library"].toList()[3].toMap();
            QCOMPARE(further["title"].toString(), "Further");
            backend.command("membership", {{"target", further["id"]}, {"targetRevision", further["revision"]}});
            QTRY_VERIFY(!backend.busy());
            backend.browse("all", "", 1);
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_L, both);
            QTRY_VERIFY(item(window->contentItem(), "backlinkContext"));
            auto *context = item(window->contentItem(), "backlinkContext");
            QCOMPARE(context->property("text").toString(), "See the journal before next week.");
            QSignalSpy panel(&backend, &Backend::panelReady);
            QTest::keyClick(window, Qt::Key_G, both);
            auto *graph = window->findChild<QObject *>("researchGraph");
            QTRY_VERIFY(graph && graph->property("opened").toBool());
            const auto data = panel.first().first().toMap();
            QCOMPARE(data["backlinks"].toList().size(), 1);
            QCOMPARE(data["paths"].toList().size(), 4);
            auto *paths = item(window->contentItem(), "graphPaths");
            QVERIFY(paths);
            QTest::keyClick(window, Qt::Key_2, Qt::AltModifier);
            QTRY_COMPARE(paths->property("count").toInt(), 2);
            QTest::keyClick(window, Qt::Key_3, Qt::AltModifier);
            QTRY_COMPARE(paths->property("count").toInt(), 4);
            QTest::keyClick(window, Qt::Key_N, Qt::AltModifier);
            auto *map = item(window->contentItem(), "networkView");
            QTRY_VERIFY(map && map->isVisible() && map->width() > 500 && map->height() > 100);
            auto *root = item(map, "node1");
            QVERIFY(root);
            auto center = [](QQuickItem *i) { return i->mapToScene(i->boundingRect().center()).toPoint(); };
            const auto before = center(root);
            QTest::mousePress(window, Qt::LeftButton, {}, before);
            QTest::mouseMove(window, before + QPoint(24, 32), 25);
            QTest::mouseRelease(window, Qt::LeftButton, {}, before + QPoint(24, 32));
            QTRY_VERIFY(center(root) != before);
            QTest::mouseClick(window, Qt::LeftButton, {}, center(item(map, "zoomNetwork")));
            QTRY_VERIFY(map->property("zoom").toReal() > 1);
            QTest::mouseClick(window, Qt::LeftButton, {}, center(item(map, "resetNetwork")));
            QTRY_COMPARE(center(root), before);
            item(window->contentItem(), "graphTopic")->setProperty("currentIndex", 1);
            QTRY_COMPARE(paths->property("count").toInt(), 2);
            item(window->contentItem(), "graphFilter")->setProperty("text", "furt");
            QTRY_COMPARE(paths->property("count").toInt(), 1);
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!graph->property("visible").toBool());
            QTest::mouseClick(window, Qt::LeftButton, {}, context->mapToScene(context->boundingRect().center()).toPoint());
            QTRY_COMPARE(backend.state()["note"].toMap()["title"].toString(), "Middle");
        });
    }

    void splitResearch() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            const auto ctrl = Qt::ControlModifier;
            const auto both = ctrl | Qt::ShiftModifier;
            auto selected = [&] { return backend.state()["note"].toMap()["title"].toString(); };
            backend.command("create", {{"title", "Journal"}, {"source", "First"}});
            QTRY_VERIFY(!backend.busy());
            backend.command("create", {{"title", "Paper"}, {"source", "Second\r\nLine"}});
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_S, both);
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_Down, ctrl);
            QTRY_COMPARE(selected(), "Journal");
            QTest::keyClick(window, Qt::Key_Left, Qt::AltModifier);
            QTRY_COMPARE(selected(), "Paper");
            QTRY_VERIFY(!backend.busy());
            backend.refresh();
            QVERIFY(backend.refreshing());
            QTest::keyClick(window, Qt::Key_Right, Qt::AltModifier);
            QTRY_COMPARE(selected(), "Journal");
            auto *body = item(window->contentItem(), "bodyField");
            auto *other = item(window->contentItem(), "splitBody");
            QVERIFY(body && other);
            QTest::keyClick(window, Qt::Key_E, ctrl);
            QTest::keyClick(window, Qt::Key_End, ctrl);
            QTest::keyClick(window, Qt::Key_A);
            QTest::keyClick(window, Qt::Key_E, both);
            QTRY_VERIFY(other->hasActiveFocus());
            QCOMPARE(other->property("rawText").toString(), "Second\nLine");
            QTest::keyClick(window, Qt::Key_End, ctrl);
            QTest::keyClick(window, Qt::Key_B);
            QSignalSpy primary(&backend, &Backend::checkpointed);
            QSignalSpy secondary(&backend, &Backend::splitCheckpointed);
            QTRY_VERIFY(primary.size() && secondary.size());
            QTest::keyClick(window, Qt::Key_Escape);
            auto *confirm = window->findChild<QObject *>("discardSplit");
            QVERIFY(confirm);
            QTRY_VERIFY(confirm->property("opened").toBool());
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!confirm->property("visible").toBool());
            QVERIFY(backend.splitEditing() && backend.editing());
            QTRY_VERIFY(other->hasActiveFocus());
            QTest::keyClick(window, Qt::Key_S, ctrl);
            QTRY_VERIFY(!backend.splitEditing());
            QVERIFY(backend.editing());
            QCOMPARE(body->property("rawText").toString(), "Firsta");
            QCOMPARE(backend.state()["note"].toMap()["source"].toString(), "First");
            QTest::keyClick(window, Qt::Key_S, ctrl);
            QTRY_VERIFY(!backend.editing());
            QCOMPARE(backend.state()["note"].toMap()["source"].toString(), "Firsta");
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_Down, ctrl);
            QTRY_COMPARE(selected(), "Paper");
            QCOMPARE(backend.state()["note"].toMap()["source"].toString(), "Second\r\nLineb");
            // Both editors now share the same base. The second save must not overwrite the first.
            QTest::keyClick(window, Qt::Key_E, ctrl);
            QTest::keyClick(window, Qt::Key_End, ctrl);
            QTest::keyClick(window, Qt::Key_X);
            QTest::keyClick(window, Qt::Key_E, both);
            QTest::keyClick(window, Qt::Key_End, ctrl);
            QTest::keyClick(window, Qt::Key_Y);
            QTest::keyClick(window, Qt::Key_F9);
            QTRY_VERIFY(body->hasActiveFocus());
            QTest::keyClick(window, Qt::Key_S, ctrl);
            QTRY_VERIFY(!backend.editing());
            QVERIFY(backend.splitEditing());
            QTRY_VERIFY(!backend.busy());
            other->forceActiveFocus();
            QTest::keyClick(window, Qt::Key_S, ctrl);
            QTRY_VERIFY(backend.splitConflict());
            QCOMPARE(other->property("rawText").toString(), "Second\nLineby");
            QCOMPARE(backend.state()["note"].toMap()["source"].toString(), "Second\r\nLinebx");
            QTest::keyClick(window, Qt::Key_S, ctrl);
            QTRY_VERIFY(!backend.splitEditing());
            QTRY_COMPARE(backend.state()["library"].toList().size(), 3);
        });
    }

    void richSplitDraft() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            const auto ctrl = Qt::ControlModifier;
            const auto both = ctrl | Qt::ShiftModifier;
            const QString original = "* Atlas\nRed gauge\n- [ ] Chart\n[[https://example.org][Reading]]";
            backend.command("create", {{"title", "River"}, {"source", original}});
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_S, both);
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_E, both);
            auto *source = item(window->contentItem(), "splitBody");
            auto *rich = item(window->contentItem(), "splitRich");
            QTRY_VERIFY(source->hasActiveFocus());
            source->setProperty("cursorPosition", original.indexOf("Red"));
            for (int i = 0; i < 3; i++) QTest::keyClick(window, Qt::Key_Right, Qt::ShiftModifier);
            QTest::keyClick(window, Qt::Key_2, ctrl);
            QTRY_VERIFY(rich->hasActiveFocus());
            QTRY_COMPARE(rich->property("selectedText").toString(), "Red");
            QTest::keyClick(window, Qt::Key_B, ctrl);
            QTRY_COMPARE(source->property("rawText").toString(), QString(original).replace("Red", "*Red*"));
            auto *check = item(window->contentItem(), "splitCheck0");
            QVERIFY(check);
            QTest::mouseClick(window, Qt::LeftButton, {}, check->mapToScene(check->boundingRect().center()).toPoint());
            const auto expected = QString(original).replace("Red", "*Red*").replace("[ ]", "[X]");
            QTRY_COMPARE(source->property("rawText").toString(), expected);
            QTest::keyClick(window, Qt::Key_1, ctrl);
            QTRY_VERIFY(source->hasActiveFocus());
            QTest::keyClick(window, Qt::Key_S, ctrl);
            QTRY_COMPARE(backend.state()["note"].toMap()["source"].toString(), expected);
        });
    }

    void splitFromDraft() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            const auto ctrl = Qt::ControlModifier;
            const auto both = ctrl | Qt::ShiftModifier;
            backend.command("create", {{"title", "Survey"}, {"source", "Reference"}});
            QTRY_VERIFY(!backend.busy());
            backend.command("create", {{"title", "Report"}, {"source", "Main draft"}});
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_E, ctrl);
            QTest::keyClick(window, Qt::Key_End, ctrl);
            QTest::keyClick(window, Qt::Key_X);
            QTest::keyClick(window, Qt::Key_S, both);
            auto *picker = window->findChild<QObject *>("picker");
            QTRY_VERIFY(picker->property("opened").toBool());
            QTest::keyClick(window, Qt::Key_S);
            QTest::keyClick(window, Qt::Key_Return);
            QTRY_VERIFY(!picker->property("visible").toBool() && !backend.busy());
            QTest::keyClick(window, Qt::Key_E, both);
            QTRY_VERIFY(backend.splitEditing());
            auto *field = item(window->contentItem(), "splitBody");
            QCOMPARE(field->property("rawText").toString(), "Reference");
            QTest::keyClick(window, Qt::Key_End, ctrl);
            QTest::keyClick(window, Qt::Key_Y);
            QVERIFY(!window->close());
            auto *confirm = window->findChild<QObject *>("discardSplit");
            QTRY_VERIFY(confirm->property("opened").toBool());
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!confirm->property("visible").toBool());
            QVERIFY(window->isVisible() && backend.editing() && backend.splitEditing());
            QCOMPARE(field->property("rawText").toString(), "Referencey");
            QCOMPARE(item(window->contentItem(), "bodyField")->property("rawText").toString(), "Main draftx");
        });
    }

    void writingPreferences() {
        QTemporaryDir state;
        QVERIFY(state.isValid());
        QSettings settings(state.filePath("window.ini"), QSettings::IniFormat);
        const auto initial = Writing::load(settings);
        const QString original = "* Journal\n" + QString("A paragraph for testing.\n").repeated(60) + "End";
        withWindow([&](QQuickWindow *window, Backend &backend, const QString &) {
            const auto ctrl = Qt::ControlModifier;
            backend.command("create", {{"title", "Journal"}, {"source", original}});
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_E, ctrl);
            auto *body = item(window->contentItem(), "bodyField");
            auto *scroll = item(window->contentItem(), "sourceScroll");
            auto *panel = window->findChild<QObject *>("writingPreferences");
            QVERIFY(body && scroll && panel);
            const auto height = body->property("contentHeight").toReal();
            QTest::keyClick(window, Qt::Key_Comma, ctrl);
            QTRY_VERIFY(panel->property("opened").toBool());
            for (const auto &key : {"writingFont", "writingSizeMore", "leadingMore", "writingWidthMore",
                                    "startMode1", "typewriterToggle", "emphasisToggle"}) {
                auto *button = item(window->contentItem(), key);
                QVERIFY2(button && button->isVisible(), key);
                QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(button->boundingRect().center()).toPoint());
            }
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!panel->property("visible").toBool());
            QTRY_VERIFY(body->hasActiveFocus());
            QCOMPARE(body->property("rawText").toString(), original);
            QVERIFY(!window->property("dirty").toBool());
            QVERIFY(body->property("contentHeight").toReal() > height);
            QVERIFY(item(window->contentItem(), "bodyFieldHighlight")->isVisible());
            auto nearCentre = [](QQuickItem *field, QQuickItem *view) {
                const auto rect = field->property("cursorRectangle").toRectF();
                return qAbs(field->mapToItem(view, rect.center()).y() - view->height() / 2) < 3;
            };
            QTRY_VERIFY(nearCentre(body, scroll));
            QTest::keyClick(window, Qt::Key_End, ctrl);
            QTRY_VERIFY(nearCentre(body, scroll));
            QTest::keyClick(window, Qt::Key_2, ctrl);
            auto *rich = item(window->contentItem(), "richField");
            QTRY_VERIFY(rich->hasActiveFocus());
            QTRY_VERIFY(nearCentre(rich, item(window->contentItem(), "richScroll")));
            QTest::keyClick(window, Qt::Key_Home, ctrl);
            QTRY_VERIFY(nearCentre(rich, item(window->contentItem(), "richScroll")));
            QCOMPARE(body->property("rawText").toString(), original);
            Writing::save(settings, window, initial);
        }, initial);
        settings.sync();
        QSettings reopened(settings.fileName(), QSettings::IniFormat);
        const auto saved = Writing::load(reopened);
        QCOMPARE(saved["writingFace"].toInt(), 1);
        QCOMPARE(saved["writingSize"].toInt(), 19);
        QCOMPARE(saved["writingWidth"].toInt(), 880);
        QCOMPARE(saved["leading"].toInt(), 130);
        QVERIFY(saved["typewriter"].toBool() && saved["emphasis"].toBool());
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            QTest::keyClick(window, Qt::Key_N, Qt::ControlModifier);
            QTRY_VERIFY(!backend.busy());
            QCOMPARE(window->property("writingMode").toString(), "rich");
            QTRY_VERIFY(item(window->contentItem(), "titleField")->hasActiveFocus());
            QTest::keyClick(window, Qt::Key_F7);
            QTest::keyClick(window, Qt::Key_F8);
            QVERIFY(!window->property("typewriter").toBool() && !window->property("emphasis").toBool());
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!backend.editing() && !backend.busy());
            window->setProperty("startingMode", 2);
            QTest::keyClick(window, Qt::Key_N, Qt::ControlModifier);
            QTRY_COMPARE(window->property("writingMode").toString(), "outline");
            QVERIFY(item(window->contentItem(), "titleField")->hasActiveFocus());
            QTest::keyClick(window, Qt::Key_Return);
            QTRY_VERIFY(item(window->contentItem(), "newHeading")->hasActiveFocus());
        }, saved);
    }

    void listWriting() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            const auto ctrl = Qt::ControlModifier;
            const QString original = "  009) First\n- Second\n+ [x]  Third\n#+begin_src lisp\n1. Example\n#+end_src";
            backend.command("create", {{"title", "Lists"}, {"source", original}});
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_E, ctrl);
            auto *body = item(window->contentItem(), "bodyField");
            auto draft = [body] { return body->property("rawText").toString(); };
            for (const auto &mode : {"bodyField", "richField"}) {
                auto *field = item(window->contentItem(), mode);
                if (field != body) QTest::keyClick(window, Qt::Key_2, ctrl);
                QTRY_VERIFY(field->hasActiveFocus());
                auto atEnd = [field](const QString &word) {
                    field->setProperty("cursorPosition", field->property("text").toString().indexOf(word) + word.size());
                };
                atEnd("First");
                QTest::keyClick(window, Qt::Key_Return);
                QCOMPARE(draft(), QString(original).replace("First", "First\n  010) "));
                QTest::keyClick(window, Qt::Key_Return);
                QCOMPARE(draft(), QString(original).replace("First", "First\n"));
                QTest::keyClick(window, Qt::Key_Z, ctrl);
                QTest::keyClick(window, Qt::Key_Z, ctrl);
                QCOMPARE(draft(), original);
                atEnd("Second");
                QTest::keyClick(window, Qt::Key_Tab);
                QCOMPARE(draft(), QString(original).replace("- Second", "  - Second"));
                QTest::keyClick(window, Qt::Key_Tab, Qt::ShiftModifier);
                QCOMPARE(draft(), original);
                QTest::keyClick(window, Qt::Key_Return);
                QCOMPARE(draft(), QString(original).replace("Second", "Second\n- "));
                QTest::keyClick(window, Qt::Key_Z, ctrl);
                atEnd("Third");
                QTest::keyClick(window, Qt::Key_Tab);
                QTest::keyClick(window, Qt::Key_Return);
                QCOMPARE(draft(), QString(original).replace("+ [x]  Third", "  + [x]  Third\n  + [ ]  "));
                QTest::keyClick(window, Qt::Key_Z, ctrl);
                QTest::keyClick(window, Qt::Key_Z, ctrl);
                QCOMPARE(draft(), original);
                atEnd("Example");
                QTest::keyClick(window, Qt::Key_Return);
                QCOMPARE(draft(), QString(original).replace("Example", "Example\n"));
                QTest::keyClick(window, Qt::Key_Z, ctrl);
                QCOMPARE(draft(), original);
            }
        });
    }

    void orgPresentation() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            const QString original = "-----\n#+BEGIN_QUOTE\n* Words\n#+END_QUOTE\n#+begin_src lisp\n"
                                     "-----\n#+begin_quote\n- [ ] [[https://example.org]]\n#+end_src\n#+begin_quote\nUnfinished";
            backend.command("create", {{"title", "Reading"}, {"source", original}});
            QTRY_VERIFY(!backend.busy());
            const auto blocks = backend.state()["note"].toMap()["blocks"].toList();
            QCOMPARE(blocks.size(), 11);
            QVERIFY(blocks[0].toMap()["rule"].toBool());
            QCOMPARE(blocks[2].toMap()["region"].toString(), "quote");
            QVERIFY(!blocks[2].toMap().contains("depth"));
            QCOMPARE(blocks[4].toMap()["language"].toString(), "lisp");
            QVERIFY(!blocks[5].toMap().contains("rule"));
            QCOMPARE(blocks[6].toMap()["region"].toString(), "src");
            QVERIFY(!blocks[7].toMap().contains("runs"));
            QVERIFY(!blocks.last().toMap().contains("region"));
            QTRY_VERIFY(item(window->contentItem(), "sectionRule"));
            QTRY_VERIFY(item(window->contentItem(), "codeLanguage"));
            QCOMPARE(item(window->contentItem(), "codeLanguage")->property("text").toString(), "LISP");
            QTest::keyClick(window, Qt::Key_E, Qt::ControlModifier);
            QTest::keyClick(window, Qt::Key_2, Qt::ControlModifier);
            QTRY_VERIFY(item(window->contentItem(), "richField")->hasActiveFocus());
            QCOMPARE(item(window->contentItem(), "bodyField")->property("rawText").toString(), original);
            QVERIFY(!window->property("dirty").toBool());
        });
    }

    void orgFileAndTable() {
        withWindow([this](QQuickWindow *window, Backend &backend, const QString &db) {
            const auto path = QFileInfo(db).dir().filePath("VPS providers #1.org");
            QVERIFY(write(path, "Local document"));
            const QString source = "Working file: [[file:" + path + "][Providers.org]]. Snapshot.\n"
                                   "| Host | Notes | Price |\n|---+---+---|\n"
                                   "| A | [[https://example.org][A & B]] | 15 |\n"
                                   "| B | | -3 |\n| C | =code= |\n"
                                   "#+begin_src\n| [[file:/tmp/literal]] |\n#+end_src";
            backend.command("create", {{"title", "Lab"}, {"source", source}});
            QTRY_VERIFY(!backend.busy());
            const auto note = backend.state()["note"].toMap();
            const auto rows = note["blocks"].toList();
            QCOMPARE(rows.size(), 9);
            QCOMPARE(note["preview"].toString(), "Working file: Providers.org. Snapshot.");
            QVERIFY(rows[1].toMap()["tableHeader"].toBool());
            QVERIFY(rows[2].toMap()["tableRule"].toBool());
            QVERIFY(!rows[2].toMap().contains("runs"));
            QVERIFY(!rows[7].toMap().contains("cells"));
            QVERIFY(!rows[7].toMap().contains("runs"));
            auto cell = [&](int row, int index) {
                return item(window->contentItem(), QString("tableCell:%1:%2")
                            .arg(rows[row].toMap()["id"].toInt()).arg(index));
            };
            QTRY_VERIFY(cell(1, 1) && cell(3, 1) && cell(4, 1) && cell(5, 2));
            QCOMPARE(cell(1, 1)->width(), cell(3, 1)->width());
            QCOMPARE(cell(4, 1)->property("text").toString(), "");
            QCOMPARE(cell(4, 2)->property("text").toString(), "-3");
            QCOMPARE(cell(5, 2)->property("text").toString(), "");
            QVERIFY(cell(3, 1)->property("text").toString().contains("A &amp; B"));
            auto *label = item(window->contentItem(), "formattedBlock");
            QVERIFY(label);
            QCOMPARE(label->property("text").toString(), "Working file: <a href=\"u1\">Providers.org</a>. Snapshot.");
            opened.clear();
            QDesktopServices::setUrlHandler("file", this, "receiveUrl");
            QMetaObject::invokeMethod(label, "linkActivated", Q_ARG(QString, "u1"));
            auto *dialog = window->findChild<QObject *>("localFile");
            QTRY_VERIFY(dialog && dialog->property("opened").toBool());
            QCOMPARE(dialog->property("path").toString(), path);
            QVERIFY(opened.isEmpty());
            auto *open = item(window->contentItem(), "openLocalFile");
            QVERIFY(open);
            QTest::mouseClick(window, Qt::LeftButton, {}, open->mapToScene(open->boundingRect().center()).toPoint());
            QDesktopServices::unsetUrlHandler("file");
            QCOMPARE(opened, QUrl::fromLocalFile(path));
            QTRY_VERIFY(!dialog->property("visible").toBool());
            QTest::keyClick(window, Qt::Key_E, Qt::ControlModifier);
            QTest::keyClick(window, Qt::Key_2, Qt::ControlModifier);
            QTRY_VERIFY(item(window->contentItem(), "richField")->hasActiveFocus());
            QVERIFY(item(window->contentItem(), "richField")->property("text").toString().contains("Providers.org"));
            QCOMPARE(item(window->contentItem(), "bodyField")->property("rawText").toString(), source);
            QVERIFY(!window->property("dirty").toBool());
            QTest::keyClick(window, Qt::Key_P, Qt::ControlModifier);
            QTRY_VERIFY(item(window->contentItem(), "tableCell:-4:1"));
            QCOMPARE(backend.state()["note"].toMap()["revision"], note["revision"]);
        });
    }

    void longDraftNavigation() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            const auto ctrl = Qt::ControlModifier;
            const auto source = QString("* Start\n") + QString("A paragraph\n").repeated(120) +
                                "- [ ] *Last* paragraph";
            backend.command("create", {{"title", "Long note"}, {"source", source}});
            QTRY_VERIFY(!backend.busy());
            const auto stats = backend.state()["note"].toMap()["stats"].toMap();
            QCOMPARE(stats["words"].toInt(), 243);
            QCOMPARE(stats["minutes"].toInt(), 2);
            QCOMPARE(stats["characters"].toInt(), source.size());
            auto *body = item(window->contentItem(), "bodyField");
            auto *rich = item(window->contentItem(), "richField");
            auto *sourceScroll = item(window->contentItem(), "sourceScroll");
            auto *richScroll = item(window->contentItem(), "richScroll");
            QVERIFY(body && rich && sourceScroll && richScroll);
            auto inView = [](QQuickItem *editor, QQuickItem *scroll) {
                const auto rect = editor->property("cursorRectangle").toRectF();
                const auto y = editor->mapToItem(scroll, rect.center()).y();
                return y >= 0 && y < scroll->height();
            };
            QTest::keyClick(window, Qt::Key_E, ctrl);
            QTest::keyClick(window, Qt::Key_F, ctrl);
            for (auto key : {Qt::Key_L, Qt::Key_A, Qt::Key_S, Qt::Key_T}) QTest::keyClick(window, key);
            QCOMPARE(body->property("selectedText").toString(), "Last");
            QTRY_VERIFY(inView(body, sourceScroll));
            QTest::keyClick(window, Qt::Key_Escape);
            QTest::keyClick(window, Qt::Key_2, ctrl);
            QTRY_VERIFY(rich->hasActiveFocus());
            QCOMPARE(rich->property("selectedText").toString(), "Last");
            QTRY_VERIFY(inView(rich, richScroll));
            QTest::keyClick(window, Qt::Key_P, ctrl);
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_P, ctrl);
            QTRY_VERIFY(rich->hasActiveFocus());
            QCOMPARE(rich->property("selectedText").toString(), "Last");
            QTest::keyClick(window, Qt::Key_1, ctrl);
            QCOMPARE(body->property("selectedText").toString(), "Last");
            QTRY_VERIFY(inView(body, sourceScroll));
            QVERIFY(!window->property("dirty").toBool());
        });
    }

    void documentSearch() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            const auto ctrl = Qt::ControlModifier;
            const QString original = "* Study\n- [ ] *Leaf* and [[https://leaf.example/][leaf]]\nleaf and twig";
            backend.command("create", {{"title", "Paper"}, {"source", original}});
            QTRY_VERIFY(!backend.busy());
            auto find = [window](const QString &name) { return item(window->contentItem(), name); };
            auto click = [window, find](const QString &name) {
                auto *button = find(name);
                QVERIFY(button && button->isVisible());
                // Wait for the layout to account for the current match count.
                QSignalSpy frame(window, &QQuickWindow::frameSwapped);
                window->update();
                QTRY_VERIFY(!frame.isEmpty());
                QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(button->boundingRect().center()).toPoint());
            };
            auto type = [window](const QString &text) {
                QInputMethodEvent event;
                event.setCommitString(text);
                QCoreApplication::sendEvent(window->activeFocusItem(), &event);
            };
            auto *source = find("bodyField");
            auto *rich = find("richField");
            auto *query = find("documentQuery");
            auto *bar = find("findBar");
            auto *count = find("wordCount");
            QVERIFY(source && rich && query && bar && count);
            QCOMPARE(count->property("text").toString(), "7 words");
            QTest::keyClick(window, Qt::Key_E, ctrl);
            QTest::keyClick(window, Qt::Key_2, ctrl);
            QTRY_VERIFY(rich->hasActiveFocus());
            QTest::keyClick(window, Qt::Key_H, ctrl);
            QTRY_VERIFY(query->hasActiveFocus());
            type("leaf");
            QCOMPARE(find("matchCount")->property("text").toString(), "1/3");
            QCOMPARE(rich->property("selectedText").toString(), "Leaf");
            QTest::keyClick(window, Qt::Key_F3, Qt::ShiftModifier);
            QCOMPARE(find("matchCount")->property("text").toString(), "3/3");
            QTest::keyClick(window, Qt::Key_Return);
            QCOMPARE(rich->property("selectedText").toString(), "Leaf");
            click("matchCase");
            QVERIFY(find("matchCase")->property("checked").toBool());
            QCOMPARE(find("matchCount")->property("text").toString(), "1/2");
            click("matchCase");
            query->forceActiveFocus();
            QTest::keyClick(window, Qt::Key_Tab);
            QVERIFY(find("replacement")->hasActiveFocus());
            type("new bud");
            click("replaceAll");
            QTRY_VERIFY(rich->hasActiveFocus());
            QCOMPARE(source->property("rawText").toString(),
                     "* Study\n- [ ] *new bud* and [[https://leaf.example/][new bud]]\nnew bud and twig");
            QTRY_COMPARE(count->property("text").toString(), "10 words");
            QCOMPARE(backend.state()["note"].toMap()["source"].toString(), original);
            QTest::keyClick(window, Qt::Key_Z, ctrl);
            QCOMPARE(source->property("rawText").toString(), original);
            QCOMPARE(count->property("text").toString(), "7 words");

            QTest::keyClick(window, Qt::Key_H, ctrl);
            QTest::keyClick(window, Qt::Key_A, ctrl);
            type("leaf and");
            click("replaceAll");
            QVERIFY(bar->property("blocked").toBool());
            QCOMPARE(source->property("rawText").toString(), original);
            QTest::keyClick(window, Qt::Key_Escape);
            QVERIFY(!bar->isVisible());
            QVERIFY(backend.editing());
            QTest::keyClick(window, Qt::Key_1, ctrl);
            source->setProperty("cursorPosition", 0);
            QTest::keyClick(window, Qt::Key_H, ctrl);
            QTest::keyClick(window, Qt::Key_A, ctrl);
            type("leaf.example");
            QCOMPARE(find("matchCount")->property("text").toString(), "1/1");
            QTest::keyClick(window, Qt::Key_Tab);
            QTest::keyClick(window, Qt::Key_A, ctrl);
            type("bud.example");
            QTest::keyClick(window, Qt::Key_Return);
            QCOMPARE(source->property("rawText").toString(), QString(original).replace("leaf.example", "bud.example"));
            QTest::keyClick(window, Qt::Key_Escape);
            QVERIFY(source->hasActiveFocus());
            QTest::keyClick(window, Qt::Key_Z, ctrl);
            QCOMPARE(source->property("rawText").toString(), original);
        });
    }

    void richHeadingsAndSelection() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            const auto ctrl = Qt::ControlModifier;
            const auto heading = ctrl | Qt::AltModifier;
            const QString source = QStringLiteral("* Intro\n\n\U0001f4da *Read /this/* [[https://example.org/][paper]]\n"
                                                  "- [ ] Checklist\n#+begin_example\nliteral\n#+end_example");
            backend.command("create", {{"title", "Plan"}, {"source", source}});
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_E, ctrl);
            auto *body = item(window->contentItem(), "bodyField");
            auto *rich = item(window->contentItem(), "richField");
            QVERIFY(body && rich);
            auto draft = [body] { return body->property("rawText").toString(); };
            body->setProperty("cursorPosition", source.indexOf("paper") + 5);
            for (int i = 0; i < 5; ++i) QTest::keyClick(window, Qt::Key_Left, Qt::ShiftModifier);
            QCOMPARE(body->property("selectedText").toString(), "paper");
            QTest::keyClick(window, Qt::Key_2, ctrl);
            QTRY_VERIFY(rich->hasActiveFocus());
            QCOMPARE(rich->property("selectedText").toString(), "paper");
            QCOMPARE(rich->property("cursorPosition"), rich->property("selectionStart"));
            QTest::keyClick(window, Qt::Key_2, heading);
            QCOMPARE(draft(), QString(source).replace("\n\n", "\n\n** "));
            QCOMPARE(item(window->contentItem(), "headingButton")->property("level").toInt(), 2);
            QTest::keyClick(window, Qt::Key_1, ctrl);
            QCOMPARE(body->property("selectedText").toString(), "paper");
            QCOMPARE(body->property("cursorPosition").toInt(), draft().indexOf("paper"));
            body->setProperty("cursorPosition", draft().indexOf("this") + 2);
            QTest::keyClick(window, Qt::Key_2, ctrl);
            QTRY_VERIFY(rich->hasActiveFocus());
            const auto visible = rich->property("text").toString();
            QCOMPARE(rich->property("cursorPosition").toInt(), visible.indexOf("this") + 2);
            QTest::keyClick(window, Qt::Key_0, heading);
            QCOMPARE(draft(), source);
            QTest::keyClick(window, Qt::Key_Z, ctrl);
            QVERIFY(draft().contains("\n** "));
            QTest::keyClick(window, Qt::Key_Z, ctrl | Qt::ShiftModifier);
            QCOMPARE(draft(), source);
            auto *headingButton = item(window->contentItem(), "headingButton");
            // Undo changes the toolbar width. Wait for the new geometry before hit testing.
            auto clickAfterLayout = [window](QQuickItem *button) {
                QTRY_VERIFY(button && button->isVisible() && button->isEnabled());
                QSignalSpy frame(window, &QQuickWindow::frameSwapped);
                window->update();
                QTRY_VERIFY(!frame.isEmpty());
                QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(button->boundingRect().center()).toPoint());
            };
            clickAfterLayout(headingButton);
            QTRY_VERIFY(item(window->contentItem(), "level1"));
            clickAfterLayout(item(window->contentItem(), "level1"));
            QTRY_VERIFY(!window->findChild<QObject *>("headingMenu")->property("visible").toBool());
            QTRY_COMPARE(draft(), QString(source).replace("\n\n", "\n\n* "));
            QTRY_VERIFY(rich->hasActiveFocus());
            QTest::keyClick(window, Qt::Key_Z, ctrl);
            QCOMPARE(draft(), source);
            for (const auto &line : {"literal", "Checklist"}) {
                rich->setProperty("cursorPosition", visible.indexOf(line));
                QTest::keyClick(window, Qt::Key_1, heading);
                QCOMPARE(draft(), source);
            }
            rich->setProperty("cursorPosition", visible.indexOf("\n\n") + 1);
            QTest::keyClick(window, Qt::Key_3, heading);
            QTest::keyClick(window, Qt::Key_A);
            QCOMPARE(draft(), QString(source).replace("\n\n", "\n*** a\n"));
        });
    }

    void richWriting() {
        withWindow([](QQuickWindow *window, Backend &backend, const QString &) {
            const auto ctrl = Qt::ControlModifier;
            const QString source = "* Plan\n  + [x]  *Read paper* [[https://example.org/][site]]\n"
                                   "#+begin_example\n- [ ] literal\n#+end_example\nReview";
            backend.command("create", {{"title", "Study"}, {"source", "Background"}});
            QTRY_VERIFY(!backend.busy());
            backend.command("create", {{"title", "Plan"}, {"source", source}});
            QTRY_VERIFY(!backend.busy());
            QTest::keyClick(window, Qt::Key_E, ctrl);
            QTest::keyClick(window, Qt::Key_2, ctrl);
            auto *rich = item(window->contentItem(), "richField");
            auto *body = item(window->contentItem(), "bodyField");
            QVERIFY(rich && body);
            QTRY_VERIFY(rich->hasActiveFocus());
            auto draft = [body] { return body->property("rawText").toString(); };
            auto visible = [rich] { return rich->property("text").toString(); };
            auto select = [&](const QString &word) {
                rich->setProperty("cursorPosition", visible().indexOf(word));
                for (int i = 0; i < word.size(); ++i) QTest::keyClick(window, Qt::Key_Right, Qt::ShiftModifier);
            };
            QCOMPARE(draft(), source);
            QVERIFY(visible().startsWith("Plan\nRead paper site\n"));
            QVERIFY(!item(window->contentItem(), "draftCheck1"));
            auto *box = item(window->contentItem(), "draftCheck0");
            QVERIFY(box);
            QTest::mouseClick(window, Qt::LeftButton, {}, box->mapToScene(box->boundingRect().center()).toPoint());
            QCOMPARE(draft(), QString(source).replace("[x]", "[ ]"));
            QCOMPARE(backend.state()["note"].toMap()["source"].toString(), source);
            rich->setProperty("cursorPosition", visible().indexOf("Read"));
            QTest::keyClick(window, Qt::Key_Return, ctrl);
            QCOMPARE(draft(), source);
            QVERIFY(!window->property("dirty").toBool());
            QTest::keyClick(window, Qt::Key_Z, ctrl);
            QCOMPARE(draft(), QString(source).replace("[x]", "[ ]"));
            QTest::keyClick(window, Qt::Key_Z, ctrl);
            QCOMPARE(draft(), source);
            rich->setProperty("cursorPosition", 4);
            QTest::keyClick(window, Qt::Key_Return);
            QTest::keyClick(window, Qt::Key_A);
            QCOMPARE(draft(), QString(source).replace("Plan", "Plan\na"));
            QTest::keyClick(window, Qt::Key_Z, ctrl);
            QTest::keyClick(window, Qt::Key_Z, ctrl);
            QCOMPARE(draft(), source);
            select("site");
            QTest::keyClick(window, Qt::Key_B, ctrl);
            QCOMPARE(draft(), source);
            select("paper");
            QTest::keyClick(window, Qt::Key_I, ctrl);
            const auto styled = QString(source).replace("paper", "/paper/");
            QCOMPARE(draft(), styled);
            select("Read paper");
            QTest::keyClick(window, Qt::Key_B, ctrl);
            QCOMPARE(draft(), QString(source).replace("*Read paper*", "Read /paper/"));
            select("Read paper");
            QTest::keyClick(window, Qt::Key_B, ctrl);
            QCOMPARE(draft(), styled);
            rich->setProperty("cursorPosition", visible().indexOf("\n#+begin"));
            QTest::keyClick(window, Qt::Key_Return);
            QCOMPARE(draft(), QString(styled).replace("\n#+begin", "\n  + [ ]  \n#+begin"));
            QTest::keyClick(window, Qt::Key_Return);
            QCOMPARE(draft(), QString(styled).replace("\n#+begin", "\n\n#+begin"));
            rich->setProperty("cursorPosition", visible().indexOf("literal"));
            const auto beforeToggle = draft();
            QTest::keyClick(window, Qt::Key_Return, ctrl);
            QCOMPARE(draft(), beforeToggle);
            QTest::keyClick(window, Qt::Key_End, ctrl);
            QTest::keyClick(window, Qt::Key_Return, ctrl);
            QVERIFY(draft().endsWith("\n- [ ] Review"));
            QTest::keyClick(window, Qt::Key_Return, ctrl);
            QVERIFY(draft().endsWith("\n- [X] Review"));
            QTest::keyClick(window, Qt::Key_Return);
            QTest::keyClick(window, Qt::Key_K, ctrl | Qt::ShiftModifier);
            auto *picker = window->findChild<QObject *>("picker");
            QTRY_VERIFY(picker->property("opened").toBool());
            QTest::keyClick(window, Qt::Key_Return);
            QTRY_VERIFY(!picker->property("visible").toBool());
            QVERIFY(draft().endsWith("\n- [ ] [[hypo:1][Study]]"));
            QTRY_VERIFY(rich->hasActiveFocus());
            QTest::keyClick(window, Qt::Key_Space);
            QTest::keyClick(window, Qt::Key_B);
            QVERIFY(draft().endsWith("[[hypo:1][Study]] b"));
            QTest::keyClick(window, Qt::Key_Home);
            QTest::keyClick(window, Qt::Key_Backspace);
            QVERIFY(draft().endsWith("\n[[hypo:1][Study]] b"));
            QTest::keyClick(window, Qt::Key_Z, ctrl);
            QVERIFY(draft().endsWith("\n- [ ] [[hypo:1][Study]] b"));
            const auto expected = draft();
            QTest::keyClick(window, Qt::Key_S, ctrl);
            QTRY_VERIFY(!backend.editing());
            QCOMPARE(backend.state()["note"].toMap()["source"].toString(), expected);
            QTest::keyClick(window, Qt::Key_E, ctrl);
            QTest::keyClick(window, Qt::Key_2, ctrl);
            QTRY_VERIFY(rich->hasActiveFocus());
            QCOMPARE(draft(), expected);
            QVERIFY(visible().contains("Read paper site") && visible().endsWith("\nStudy b"));
            QVERIFY(!window->property("dirty").toBool());
            rich->setProperty("cursorPosition", visible().indexOf("Study") + 2);
            QTest::keyClick(window, Qt::Key_X);
            QVERIFY(draft().endsWith("[[hypo:1][Stxudy]] b"));
            QTest::keyClick(window, Qt::Key_Z, ctrl);
            QCOMPARE(draft(), expected);
            rich->setProperty("cursorPosition", visible().indexOf("paper") + 2);
            QInputMethodEvent composing("ka", {});
            QCoreApplication::sendEvent(rich, &composing);
            QVERIFY(rich->property("inputMethodComposing").toBool());
            QCOMPARE(draft(), expected);
            QInputMethodEvent commit;
            commit.setCommitString(QStringLiteral("\u304b"));
            QCoreApplication::sendEvent(rich, &commit);
            QCOMPARE(draft(), QString(expected).replace("paper", QStringLiteral("pa\u304bper")));
        });
    }

    void windowLoadsAndAnswersTheKeyboard() {
        withWindow([this](QQuickWindow *window, Backend &backend, const QString &db) {
            exerciseWindow(window, backend, db);
        });
    }

private:
    void exerciseWindow(QQuickWindow *window, Backend &backend, const QString &db) {
        auto *title = item(window->contentItem(), "titleField");
        auto *body = item(window->contentItem(), "bodyField");
        QVERIFY(title && body);
        QTest::keyClick(window, Qt::Key_N, Qt::ControlModifier);
        QTRY_VERIFY(title->hasActiveFocus());
        QTest::keyClick(window, Qt::Key_A);
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_VERIFY(body->hasActiveFocus());
        body->setProperty("text", "paper");
        QTest::keyClick(window, Qt::Key_A, Qt::ControlModifier);
        QTest::keyClick(window, Qt::Key_K, Qt::ControlModifier);
        auto *link = window->findChild<QObject *>("linkDialog");
        QVERIFY(link);
        QTRY_VERIFY(link->property("opened").toBool());
        auto *address = item(window->contentItem(), "address");
        QVERIFY(address);
        address->setProperty("text", "https://example.org/doc?a=1&b=2");
        QTRY_VERIFY(address->hasActiveFocus());
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_VERIFY(!link->property("visible").toBool());
        QCOMPARE(body->property("text").toString(), "[[https://example.org/doc?a=1&b=2][paper]]");
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
        QCOMPARE(body->property("text").toString(), "paper");
        QTest::keyClick(window, Qt::Key_A, Qt::ControlModifier);
        QTest::keyClick(window, Qt::Key_B, Qt::ControlModifier);
        QCOMPARE(body->property("text").toString(), "*paper*");
        const QString firstSection = "* Heading\n*paper* [[https://example.org][label]]\n** Part\n#+begin_src\n* literal\n#+end_src";
        body->setProperty("text", firstSection + "\n* Second\nbody");
        QTest::keyClick(window, Qt::Key_2, Qt::ControlModifier);
        auto *rich = item(window->contentItem(), "richField");
        QVERIFY(rich);
        QTRY_VERIFY(rich->hasActiveFocus());
        QCOMPARE(rich->property("text").toString(), "Heading\npaper label\nPart\n#+begin_src\n* literal\n#+end_src\nSecond\nbody");
        rich->setProperty("cursorPosition", 10);
        QTest::keyClick(window, Qt::Key_X);
        QString edited = firstSection;
        edited.replace("paper", "paxper");
        QTRY_COMPARE(body->property("text").toString(), edited + "\n* Second\nbody");
        rich->setProperty("cursorPosition", 0);
        QTest::keyClick(window, Qt::Key_End, Qt::ControlModifier);
        for (int i = 0; i < 4; ++i)
            QTest::keyClick(window, Qt::Key_Left, Qt::ShiftModifier);
        QTest::keyClick(window, Qt::Key_B, Qt::ControlModifier);
        QTRY_COMPARE(body->property("text").toString(), edited + "\n* Second\n*body*");
        QTest::keyClick(window, Qt::Key_3, Qt::ControlModifier);
        QTRY_VERIFY(item(window->contentItem(), "move0:1") && item(window->contentItem(), "move0:1")->width() > 0
                    && item(window->contentItem(), "move0:1")->isEnabled());
        QSignalSpy layoutFrame(window, &QQuickWindow::frameSwapped);
        window->update();
        QVERIFY(layoutFrame.wait());
        auto *down = item(window->contentItem(), "move0:1");
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier, down->mapToScene(down->boundingRect().center()).toPoint());
        QTRY_COMPARE(body->property("text").toString(), "* Second\n*body*\n" + edited);
        QTRY_VERIFY(!backend.busy());
        QTest::keyClick(window, Qt::Key_1, Qt::ControlModifier);
        QTRY_VERIFY(body->hasActiveFocus());
        body->setProperty("text", "* Heading\n- [ ] [[https://example.org/doc?a=1&b=2][Read paper]]");
        QSignalSpy draft(&backend, &Backend::checkpointed);
        QTRY_VERIFY(!draft.isEmpty());
        QTest::keyClick(window, Qt::Key_P, Qt::ControlModifier);
        QTRY_VERIFY(item(window->contentItem(), "formattedBlock"));
        QVERIFY(backend.state()["notes"].toList().isEmpty());
        auto *anchor = item(window->contentItem(), "formattedBlock");
        QDesktopServices::setUrlHandler("https", this, "receiveUrl");
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                          anchor->mapToScene({15, anchor->height() / 2}).toPoint());
        QDesktopServices::unsetUrlHandler("https");
        QCOMPARE(opened, QUrl("https://example.org/doc?a=1&b=2"));
        auto *fold = item(window->contentItem(), "foldHeading");
        QVERIFY(fold);
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                          fold->mapToScene(fold->boundingRect().center()).toPoint());
        QTRY_VERIFY(!item(window->contentItem(), "formattedBlock"));
        QTest::keyClick(window, Qt::Key_P, Qt::ControlModifier);
        QTRY_VERIFY(body->hasActiveFocus());
        const QString text = QStringLiteral("* Notes\ncaf\u00e9\u00a0and\u2028more\n- [ ] [[https://example.org/tea][Tea]]\n");
        body->setProperty("text", text);
        QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
        QTRY_VERIFY(!backend.editing());
        auto current = [&] { return backend.state()["note"].toMap(); };
        QCOMPARE(current()["source"].toString(), text);
        QTRY_VERIFY(!backend.busy());
        QTRY_VERIFY(item(window->contentItem(), "formattedBlock"));
        auto *tea = item(window->contentItem(), "formattedBlock");
        QDesktopServices::setUrlHandler("https", this, "receiveUrl");
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                          tea->mapToScene({10, tea->height() / 2}).toPoint());
        QDesktopServices::unsetUrlHandler("https");
        QCOMPARE(opened, QUrl("https://example.org/tea"));
        QTRY_VERIFY(!backend.busy());
        QCOMPARE(current()["source"].toString(), text);
        QTest::keyClick(window, Qt::Key_E, Qt::ControlModifier);
        QTRY_VERIFY(body->hasActiveFocus());
        body->setProperty("text", "local");
        QTest::keyClick(window, Qt::Key_Escape);
        auto *discard = window->findChild<QObject *>("discard");
        QTRY_VERIFY(discard->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!discard->property("visible").toBool());
        QCOMPARE(body->property("text").toString(), "local");
        QProcess cli;
        auto env = QProcessEnvironment::systemEnvironment();
        env.insert("HYPO_DB", db);
        env.remove("HYPO_KEY_FILE");
        cli.setProcessEnvironment(env);
        cli.start(QFINDTESTDATA("../../bin/hypo"), {"append", current()["id"].toString(), "external"});
        QVERIFY(cli.waitForFinished());
        QCOMPARE(cli.exitCode(), 0);
        QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
        QTRY_VERIFY(backend.conflict());
        QCOMPARE(body->property("text").toString(), "local");
        QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
        QTRY_VERIFY(!backend.editing());
        QCOMPARE(current()["source"].toString(), "local");
        QCOMPARE(backend.state()["notes"].toList().size(), 2);
        QTest::keyClick(window, Qt::Key_K, Qt::ControlModifier);
        QTest::keyClick(window, Qt::Key_X);
        QTRY_COMPARE(backend.state()["query"].toString(), "x");
        QTRY_VERIFY(current()["source"].toString().endsWith("external"));

        auto *help = window->findChild<QObject *>("help");
        QTest::keyClick(window, Qt::Key_F1);
        QTRY_VERIFY(help->property("opened").toBool());
        // A Material popup animates out: `opened` drops at once, `visible` after.
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        backend.browse("all", "", 0);
        QTRY_VERIFY(!backend.busy());
        const auto today = QDate::currentDate();
        backend.command("event", {{"id", 0}, {"title", "Walk"}, {"date", today.toString(Qt::ISODate)},
                                  {"time", "09:00"}, {"duration", "30"}, {"colour", "mint"}});
        QTRY_COMPARE(current()["title"].toString(), "Walk");
        const auto key = "event:" + current()["id"].toString();
        const auto target = today.addDays(today.day() > 1 ? -1 : 1).toString(Qt::ISODate);
        QTest::keyClick(window, Qt::Key_C, Qt::AltModifier | Qt::ControlModifier);
        // A delegate exists before the month grid has placed it for hit testing.
        QTRY_VERIFY(!backend.busy() && item(window->contentItem(), key)
                    && item(window->contentItem(), key)->isVisible());
        QSignalSpy rendered(window, &QQuickWindow::frameSwapped);
        window->update();
        QTRY_VERIFY(!rendered.isEmpty());
        auto *chip = item(window->contentItem(), key);
        auto *day = item(window->contentItem(), "day:" + target);
        QVERIFY(chip && day && day->isVisible());
        const auto from = chip->mapToScene(chip->boundingRect().center()).toPoint();
        const auto to = day->mapToScene(day->boundingRect().center()).toPoint();
        QTest::mousePress(window, Qt::LeftButton, {}, from);
        for (int i = 1; i <= 10; ++i)
            QTest::mouseMove(window, from + (to - from) * i / 10, 10);
        QTest::mouseRelease(window, Qt::LeftButton, {}, to);
        QTRY_COMPARE(current()["date"].toString(), target);
        QTest::keyClick(window, Qt::Key_W, Qt::ControlModifier);
        auto *calendar = window->findChild<QObject *>("calendarBoard");
        QTRY_VERIFY(calendar->property("weekly").toBool());
        QTRY_VERIFY(!backend.busy());
    }
};

QTEST_MAIN(HypomnemaTests)
#include "hypomnema_tests.moc"
