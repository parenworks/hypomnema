#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusVirtualObject>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QtTest>

#include "backend.h"

class Services : public QDBusVirtualObject {
public:
    QString uri, notification;
    int requests = 0;
    QString introspect(const QString &) const override { return {}; }
    bool handleMessage(const QDBusMessage &msg, const QDBusConnection &bus) override {
        if (msg.member() == "GetServerInformation")
            return bus.send(msg.createReply(QVariantList{"Test", "Test", "1", "1.2"}));
        if (msg.member() == "GetCapabilities")
            return bus.send(msg.createReply(QVariant::fromValue(QStringList{"body"})));
        if (msg.member() == "Notify") {
            notification = msg.arguments().value(4).toString();
            return bus.send(msg.createReply(QVariant::fromValue(1u)));
        }
        if (msg.member() != "SaveFile" && msg.member() != "OpenFile") return false;
        ++requests;
        const auto options = qdbus_cast<QVariantMap>(msg.arguments().last());
        const auto path = "/org/freedesktop/portal/desktop/request/" + msg.service().mid(1).replace('.', '_')
            + "/" + options["handle_token"].toString();
        bus.send(msg.createReply(QVariant::fromValue(QDBusObjectPath(path))));
        auto response = QDBusMessage::createSignal(path, "org.freedesktop.portal.Request", "Response");
        response << uint(uri.isEmpty()) << QVariantMap{{"uris", QStringList{uri}}};
        return bus.send(response);
    }
};

class Integration : public QObject {
    Q_OBJECT
private slots:
    void privateSession() {
        QVERIFY(qEnvironmentVariableIntValue("HYPO_PRIVATE_TEST_BUS") == 1);
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const auto db = dir.filePath("test.log");
        const auto file = dir.filePath("Local draft.org");
        Services mock;
        auto bus = QDBusConnection::connectToBus(QDBusConnection::SessionBus, "providers");
        QVERIFY(bus.registerService("org.freedesktop.portal.Desktop"));
        QVERIFY(bus.registerService("org.freedesktop.Notifications"));
        QVERIFY(bus.registerVirtualObject("/org/freedesktop/portal/desktop", &mock));
        QVERIFY(bus.registerVirtualObject("/org/freedesktop/Notifications", &mock));
        qunsetenv("HYPO_EXTENSIONS");
        qunsetenv("HYPO_KEY_FILE");
        qputenv("HYPO_DB", db.toUtf8());
        qputenv("XDG_DATA_HOME", dir.path().toUtf8());
        int requests = 3;
        Backend backend(db);
        QTRY_VERIFY(!backend.busy());
        backend.command("create", {{"title", "Local draft"}, {"source", "* Field study\n- [ ] Tea"}});
        QTRY_VERIFY(!backend.busy());
        QSignalSpy exported(&backend, &Backend::exported);
        QSignalSpy imported(&backend, &Backend::imported);
        mock.uri = QUrl::fromLocalFile(file).toString();
        backend.chooseOrg(true);
        QTRY_COMPARE(exported.size(), 1);
        backend.chooseOrg(true);
        QTRY_VERIFY(!backend.error().isEmpty());
        QCOMPARE(exported.size(), 1);
        QFile saved(file);
        QVERIFY(saved.open(QIODevice::ReadOnly));
        QCOMPARE(saved.readAll(), "* Field study\n- [ ] Tea");
        auto current = [&] { return backend.state()["note"].toMap(); };
        auto attachment = [&](const QString &name) {
            backend.chooseAttachment(current()["id"].toLongLong(), current()["revision"].toLongLong(), name);
        };
        attachment({});
        QTRY_COMPARE(current()["attachments"].toList().size(), 1);
        const auto name = QFileInfo(file).fileName();
        QCOMPARE(current()["attachments"].toList().first().toString(), name);
        const auto attached = current()["revision"];
        attachment({});
        QTRY_VERIFY(!backend.error().isEmpty());
        QCOMPARE(current()["revision"], attached);
        QSignalSpy extracted(&backend, &Backend::attachmentSaved);
        QFile copy(dir.filePath("Extracted copy.org"));
        mock.uri = QUrl::fromLocalFile(copy.fileName()).toString();
        attachment(name);
        QTRY_COMPARE(extracted.size(), 1);
        QVERIFY(copy.open(QIODevice::ReadOnly));
        QCOMPARE(copy.readAll(), "* Field study\n- [ ] Tea");
        backend.command("detach", {{"name", name}});
        QTRY_VERIFY(!backend.busy() && current()["attachments"].toList().isEmpty());
        requests += 3;
        backend.command("event", {{"id", 0}, {"title", "Test alert"}, {"date", QDate::currentDate().toString(Qt::ISODate)},
                                  {"time", "00:00"}, {"colour", "mint"}, {"lead", "0"}});
        QTRY_VERIFY(!backend.busy());
        QProcess notifier;
        notifier.start(QCoreApplication::applicationDirPath() + "/../../bin/hypo", {"reminders", "notify"});
        QTRY_VERIFY_WITH_TIMEOUT(mock.notification.contains("Test alert"), 10000);
        QTRY_COMPARE(notifier.state(), QProcess::NotRunning);
        QCOMPARE(notifier.exitCode(), 0);
        if (!QStandardPaths::findExecutable("typst").isEmpty()) {
            const auto pdf = dir.filePath("Client draft.pdf");
            const auto cli = QCoreApplication::applicationDirPath() + "/../../bin/hypo";
            QCOMPARE(QProcess::execute(cli, {"module-enable", "consultancy"}), 0);
            QProcess proposal;
            proposal.start(cli, {"record-new", "proposal", "Survey", "client=Trust", "scope=Site", "fee=100 GBP"});
            QVERIFY(proposal.waitForFinished());
            QCOMPARE(proposal.exitCode(), 0);
            const auto result = QString::fromUtf8(proposal.readAllStandardOutput()).simplified().split(' ');
            QVERIFY(result.size() >= 2);
            const auto key = result.at(0).mid(1).toLongLong();
            const auto revision = result.at(1).mid(1).toLongLong();
            QSignalSpy pdfSaved(&backend, &Backend::pdfExported);
            mock.uri = QUrl::fromLocalFile(pdf).toString();
            QTRY_VERIFY(!backend.busy());
            backend.chooseConsultPdf(key, revision - 1);
            QTRY_VERIFY(!backend.error().isEmpty());
            QVERIFY(!QFile::exists(pdf));
            backend.chooseConsultPdf(key, revision);
            QTRY_COMPARE(pdfSaved.size(), 1);
            QFile document(pdf);
            QVERIFY(document.open(QIODevice::ReadOnly));
            QVERIFY(document.read(5) == "%PDF-");
            QCOMPARE(exported.size(), 1);
            auto version = revision;
            auto edit = [&](const QString &op, const QString &action) {
                backend.command(op, {{"record", key}, {"basis", version}, {"action", action}, {"number", "Q-0001"}});
                QTRY_VERIFY(!backend.busy());
                QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
                QProcess lookup;
                lookup.start(cli, {"record", QString::number(key)});
                QVERIFY(lookup.waitForFinished());
                const auto latest = QString::fromUtf8(lookup.readAllStandardOutput()).simplified().section(' ', 1, 1);
                QVERIFY(latest.mid(1).toLongLong() > version);
                version = latest.mid(1).toLongLong();
            };
            edit("consult-number", {});
            edit("consult-edition", "review");
            QSignalSpy savedEdition(&backend, &Backend::editionExported);
            mock.uri = QUrl::fromLocalFile(dir.filePath("edition.pdf")).toString();
            backend.chooseEdition(key, version, {});
            QTRY_COMPARE(savedEdition.size(), 1);
            QCOMPARE(savedEdition.first().first().toBool(), false);
            edit("consult-edition", "approve");
            edit("consult-edition", "issue");
            QVERIFY(QDir(dir.path()).mkpath("hypomnema"));
            QFile profile(dir.filePath("hypomnema/business.json"));
            QVERIFY(profile.open(QIODevice::WriteOnly));
            profile.write(R"({"from":"office@example.org"})");
            profile.close();
            mock.uri = QUrl::fromLocalFile(dir.filePath("review.eml")).toString();
            backend.chooseEdition(key, version, "client@example.org");
            QTRY_COMPARE(savedEdition.size(), 2);
            QCOMPARE(savedEdition.last().first().toBool(), true);
            QFile email(dir.filePath("review.eml"));
            QVERIFY(email.open(QIODevice::ReadOnly));
            QVERIFY(email.readAll().contains("Q-0001.pdf"));
            requests += 4;
            mock.uri = QUrl::fromLocalFile(file).toString();
        }
        const auto command = QCoreApplication::applicationDirPath() + "/../../bin/hypo";
        QCOMPARE(QProcess::execute(command, {"module-enable", "research"}), 0);
        QFile bib(dir.filePath("reading.bib"));
        QVERIFY(bib.open(QIODevice::WriteOnly));
        bib.write("@book{abc,title={Atlas},year=2026}");
        bib.close();
        mock.uri = QUrl::fromLocalFile(bib.fileName()).toString();
        QSignalSpy panel(&backend, &Backend::panelReady);
        QTRY_VERIFY(!backend.busy());
        backend.chooseResearch("import", 0, 0);
        QTRY_COMPARE(panel.size(), 1);
        const auto review = panel.takeFirst().first().toMap()["referenceImport"].toMap();
        QCOMPARE(review["count"].toInt(), 1);
        backend.command("refs-import", {{"path", bib.fileName()}, {"token", review["token"]}});
        QTRY_VERIFY(!backend.busy());
        QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
        backend.command("research", {});
        QTRY_COMPARE(panel.size(), 1);
        const auto data = panel.takeFirst().first().toMap()["research"].toMap();
        QCOMPARE(data["cards"].toList().size(), 1);
        QFile refs(dir.filePath("sources.json"));
        mock.uri = QUrl::fromLocalFile(refs.fileName()).toString();
        QSignalSpy refsSaved(&backend, &Backend::referencesExported);
        backend.chooseResearch("csl", 0, data["basis"].toLongLong());
        QTRY_COMPARE(refsSaved.size(), 1);
        QVERIFY(refs.open(QIODevice::ReadOnly));
        QVERIFY(refs.readAll().contains("Atlas"));
        requests += 2;
        const QVariantMap spec{{"title", "Review"}, {"sections", QStringList{"agenda"}}};
        QTRY_VERIFY(!backend.busy());
        backend.command("studio-preview", {{"definition", spec}});
        QTRY_COMPARE(panel.size(), 1);
        const auto studio = panel.takeFirst().first().toMap()["studio"].toMap();
        const auto token = studio["preview"].toMap()["token"];
        QVERIFY(!token.toString().isEmpty());
        QFile report(dir.filePath("Review.org"));
        mock.uri = QUrl::fromLocalFile(report.fileName()).toString();
        QTRY_VERIFY(!backend.busy());
        backend.chooseReport("org", {{"definition", spec}, {"token", token}});
        QTRY_VERIFY(!panel.isEmpty() || !backend.error().isEmpty());
        QVERIFY2(backend.error().isEmpty(), qPrintable(backend.error()));
        QTRY_COMPARE(panel.size(), 1);
        QVERIFY(panel.takeFirst().first().toMap()["studio"].toMap()["savedFile"].toBool());
        QVERIFY(report.open(QIODevice::ReadOnly));
        QCOMPARE(report.readAll(), studio["org"].toString().toUtf8());
        ++requests;
        mock.uri = QUrl::fromLocalFile(file).toString();
        QTRY_VERIFY(!backend.busy());
        backend.chooseOrg(false);
        QTRY_COMPARE(imported.size(), 1);
        QCOMPARE(imported.first().at(0).toString(), "Local draft");
        QCOMPARE(imported.first().at(1).toString(), "* Field study\n- [ ] Tea");
        QVERIFY(backend.editing());
        QCOMPARE(mock.requests, requests);
        QCOMPARE(backend.state()["library"].toList().size(), 2);
        QSignalSpy stopped(&backend, &Backend::stopped);
        backend.shutdown();
        QTRY_COMPARE(stopped.size(), 1);
    }
};

QTEST_GUILESS_MAIN(Integration)
#include "services.moc"
