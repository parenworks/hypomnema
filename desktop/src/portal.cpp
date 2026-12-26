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

QString Backend::localMessage(const QUrl &url) const {
    if (!url.isLocalFile() || !url.host().isEmpty()) return {};
    const auto path = url.toLocalFile();
    return path.endsWith(".eml", Qt::CaseInsensitive) ? path : QString();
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
    auto data = exporting ? selection() : QJsonObject{};
    data.insert("op", exporting ? "export-org" : "import-org");
    chooseFile(exporting ? tr("Export Org") : tr("Import Org"), exporting ? "note.org" : "", data);
}

void Backend::chooseAttachment(qint64 id, qint64 revision, const QString &name) {
    auto data = selection();
    data.insert("op", name.isEmpty() ? "attach" : "extract");
    data.insert("id", id);
    data.insert("revision", revision);
    data.insert("name", name);
    chooseFile(name.isEmpty() ? tr("Attach file") : tr("Save attachment"), QFileInfo(name).fileName(), data);
}

void Backend::chooseReport(const QString &format, const QVariantMap &fields) {
    if (format != "pdf" && format != "org" && format != "eml" && format != "json") return;
    auto data = QJsonObject::fromVariantMap(fields);
    data.insert("op", fields.contains("edition") ? "studio-copy" : "studio-export");
    data.insert("format", format);
    chooseFile(format == "eml" ? tr("Save unsent email") : tr("Save report"), "report." + format, data);
}

void Backend::chooseConsultPdf(qint64 record, qint64 revision) {
    chooseFile(tr("Export draft PDF"), "draft.pdf",
               {{"op", "consult-pdf"}, {"record", record}, {"basis", revision}});
}

void Backend::chooseResearch(const QString &format, qint64 record, qint64 basis) {
    if (format == "import") {
        chooseFile(tr("Import references"), "", {{"op", "refs-preview"}});
    } else if (format == "pdf") {
        chooseFile(tr("Export draft PDF"), "manuscript.pdf",
                   {{"op", "manuscript-pdf"}, {"record", record}, {"basis", basis}});
    } else if (format == "csl" || format == "bib") {
        chooseFile(tr("Export references"), format == "bib" ? "references.bib" : "references.json",
                   {{"op", "refs-export"}, {"format", format}, {"record", record}, {"basis", basis}});
    }
}

void Backend::chooseEdition(qint64 record, qint64 revision, const QString &recipient) {
    const bool mail = !recipient.isEmpty();
    chooseFile(mail ? tr("Save unsent email") : tr("Save retained PDF"), mail ? "review.eml" : "edition.pdf",
               {{"op", mail ? "consult-mail" : "consult-copy"}, {"record", record},
                {"basis", revision}, {"recipient", recipient}});
}

void Backend::chooseFile(const QString &title, const QString &suggested, const QJsonObject &operation) {
    if (!m_requestPath.isEmpty() || busy() || m_editing) return;
    m_export = operation;
    auto bus = QDBusConnection::sessionBus();
    const auto token = "hypo" + QUuid::createUuid().toString(QUuid::Id128);
    const auto sender = bus.baseService().mid(1).replace('.', '_');
    m_requestPath = "/org/freedesktop/portal/desktop/request/" + sender + "/" + token;
    if (!bus.connect(service, m_requestPath, request, "Response", this, SLOT(fileChosen(uint,QVariantMap))))
        return portalError();
    auto call = QDBusMessage::createMethodCall(service, "/org/freedesktop/portal/desktop",
        "org.freedesktop.portal.FileChooser", suggested.isEmpty() ? "OpenFile" : "SaveFile");
    QVariantMap options{{"handle_token", token}, {"modal", true}};
    if (!suggested.isEmpty()) options["current_name"] = suggested;
    call << QString() << title << options;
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
    data.insert("path", uri.toLocalFile());
    send(data);
}
