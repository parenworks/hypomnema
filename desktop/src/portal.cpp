#include "backend.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QFileInfo>
#include <QUrl>
#include <QUuid>

namespace {
const QString service = "org.freedesktop.portal.Desktop";
const QString request = "org.freedesktop.portal.Request";
}

void Backend::setImportFile(const QString &path) {
    m_importFile = QFileInfo(path).absoluteFilePath();
}

void Backend::portalError() {
    if (!m_requestPath.isEmpty())
        QDBusConnection::sessionBus().disconnect(service, m_requestPath, request, "Response",
                                                this, SLOT(fileChosen(uint,QVariantMap)));
    m_requestPath.clear();
    m_export = {};
    m_error = tr("File selection failed. Check the desktop portal and try again.");
    emit changed();
}

void Backend::chooseOrg(bool exporting) {
    if (!m_requestPath.isEmpty() || busy() || m_editing) return;
    auto bus = QDBusConnection::sessionBus();
    const auto token = "hypo" + QUuid::createUuid().toString(QUuid::Id128);
    const auto sender = bus.baseService().mid(1).replace('.', '_');
    m_requestPath = "/org/freedesktop/portal/desktop/request/" + sender + "/" + token;
    if (!bus.connect(service, m_requestPath, request, "Response", this, SLOT(fileChosen(uint,QVariantMap))))
        return portalError();
    auto call = QDBusMessage::createMethodCall(service, "/org/freedesktop/portal/desktop",
        "org.freedesktop.portal.FileChooser", exporting ? "SaveFile" : "OpenFile");
    QVariantMap options{{"handle_token", token}, {"modal", true}};
    if (exporting) {
        options["current_name"] = "note.org";
        m_export = selection();
    }
    call << QString() << (exporting ? tr("Export Org") : tr("Import Org")) << options;
    auto *watch = new QDBusPendingCallWatcher(bus.asyncCall(call), this);
    connect(watch, &QDBusPendingCallWatcher::finished, this, [this, path = m_requestPath, watch] {
        QDBusPendingReply<QDBusObjectPath> reply = *watch;
        watch->deleteLater();
        if (path == m_requestPath && (reply.isError() || reply.value().path() != path)) portalError();
    });
}

void Backend::fileChosen(uint response, const QVariantMap &results) {
    QDBusConnection::sessionBus().disconnect(service, m_requestPath, request, "Response",
                                            this, SLOT(fileChosen(uint,QVariantMap)));
    m_requestPath.clear();
    const auto selected = m_export;
    m_export = {};
    if (response == 1) return;
    const auto uri = QUrl(results.value("uris").toStringList().value(0));
    if (response || !uri.isLocalFile() || !uri.host().isEmpty() || m_editing || busy()) return portalError();
    auto data = selected;
    data.insert("op", selected.isEmpty() ? "import-org" : "export-org");
    data.insert("path", uri.toLocalFile());
    send(data);
}
