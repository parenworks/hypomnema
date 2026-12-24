#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusVirtualObject>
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
        backend.command("event", {{"id", 0}, {"title", "Test alert"}, {"date", QDate::currentDate().toString(Qt::ISODate)},
                                  {"time", "00:00"}, {"colour", "mint"}, {"lead", "0"}});
        QTRY_VERIFY(!backend.busy());
        QProcess notifier;
        notifier.start(QCoreApplication::applicationDirPath() + "/../../bin/hypo", {"reminders", "notify"});
        QTRY_VERIFY_WITH_TIMEOUT(mock.notification.contains("Test alert"), 10000);
        QTRY_COMPARE(notifier.state(), QProcess::NotRunning);
        QCOMPARE(notifier.exitCode(), 0);
        backend.chooseOrg(false);
        QTRY_COMPARE(imported.size(), 1);
        QCOMPARE(imported.first().at(0).toString(), "Local draft");
        QCOMPARE(imported.first().at(1).toString(), "* Field study\n- [ ] Tea");
        QVERIFY(backend.editing());
        QCOMPARE(mock.requests, 3);
        QCOMPARE(backend.state()["library"].toList().size(), 2);
        QSignalSpy stopped(&backend, &Backend::stopped);
        backend.shutdown();
        QTRY_COMPARE(stopped.size(), 1);
    }
};

QTEST_GUILESS_MAIN(Integration)
#include "services.moc"
