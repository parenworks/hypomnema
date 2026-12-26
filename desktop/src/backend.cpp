#include "backend.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDesktopServices>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QSettings>
#include <QTextCursor>
#include <QTextDocument>
#include <QTimeZone>
#include <QUrl>

QVariantMap Backend::schedulePreview(const QString &date, const QString &time, const QString &duration,
                                     const QString &lead, const QString &deadline) const {
    const auto day = QDate::fromString(date, Qt::ISODate);
    const auto clock = time.isEmpty() ? QTime(9, 0) : QTime::fromString(time, "HH:mm");
    if (day.year() < 1900 || day.toString(Qt::ISODate) != date)
        return {{"invalid", "date"}};
    if (!time.isEmpty() && (!clock.isValid() || clock.toString("HH:mm") != time))
        return {{"invalid", "time"}};
    if (!deadline.isEmpty()) {
        const auto due = QDate::fromString(deadline, Qt::ISODate);
        if (!due.isValid() || due.toString(Qt::ISODate) != deadline || due < day)
            return {{"invalid", "deadline"}};
    }
    QVariantMap result;
    const auto format = QStringLiteral("yyyy-MM-dd HH:mm");
    if (!duration.isEmpty()) {
        static const QRegularExpression minutes(R"(\A[1-9][0-9]{0,9}\z)");
        if (time.isEmpty() || !minutes.match(duration).hasMatch())
            return {{"invalid", "duration"}};
        // Floating event ends use wall time. Reminders count real minutes before local start.
        const auto end = QDateTime(day, clock, QTimeZone::UTC).addSecs(duration.toLongLong() * 60);
        if (!end.isValid() || end.date().year() > 9999)
            return {{"invalid", "duration"}};
        result["end"] = end.toString(format);
    }
    if (!lead.isEmpty()) {
        static const QRegularExpression minutes(R"(\A[0-9]{1,5}\z)");
        if (!minutes.match(lead).hasMatch() || lead.toInt() > 10080)
            return {{"invalid", "lead"}};
        result["alarm"] = QDateTime(day, clock).addSecs(-60 * lead.toInt()).toString(format);
    }
    return result;
}

bool Backend::webAddress(const QString &address) const {
    const QUrl url(address, QUrl::StrictMode);
    return url.isValid() && !url.host().isEmpty() && url.userInfo().isEmpty() && url.port(-1) != 0
        && !address.contains('[') && !address.contains(']')
        && (url.scheme() == "https" || url.scheme() == "http");
}

void Backend::copyReference(const QString &reference) {
    QGuiApplication::clipboard()->setText(reference);
}

void Backend::openLink(const QString &address) {
    if (!webAddress(address) || !QDesktopServices::openUrl(QUrl(address, QUrl::StrictMode))) {
        m_error = tr("Could not open this web address.");
        emit changed();
    }
}

void Backend::openLocalDocument(const QString &path) {
    // Notes have no filesystem base. Never resolve a relative link against
    // the launch directory or send an arbitrary URI to the desktop.
    const QFileInfo file(path);
    if (!path.startsWith('/') || path.startsWith("//") || path.contains(QChar::Null)
        || !file.isFile() || !file.isReadable() || file.isExecutable() || file.isSymLink()
        || file.suffix().compare("desktop", Qt::CaseInsensitive) == 0
        || !QDesktopServices::openUrl(QUrl::fromLocalFile(path))) {
        m_error = tr("Could not open this local file.");
        emit changed();
    }
}

void Backend::replaceSelection(QQuickTextDocument *document, int start, int end, const QString &text) {
    if (!document || !m_editing || busy())
        return;
    QTextCursor cursor(document->textDocument());
    cursor.setPosition(start);
    cursor.setPosition(end, QTextCursor::KeepAnchor);
    cursor.insertText(text);
}

Backend::Backend() : Backend(Notebook::initial()) {}

Backend::Backend(const QString &database) : Backend(Notebook{database, {}, {}}) {}

Backend::Backend(const Notebook &notebook) : m_notebook(notebook), m_process(new QProcess(this)) {
    const QString dir = QCoreApplication::applicationDirPath();
    QString launcher = dir + "/hypo";
    if (!QFileInfo::exists(launcher))
        launcher = dir + "/../../bin/hypo";
    m_process->setProcessEnvironment(notebook.environment());
    reloadNotebooks();
    connect(&m_planReader, &QProcess::finished, this, [this](int exitCode, QProcess::ExitStatus status) {
        finishPlan(status == QProcess::NormalExit && exitCode == 0);
    });
    connect(&m_planReader, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) finishPlan(false);
    });
    m_reload.setSingleShot(true);
    m_reload.setInterval(180);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] { m_reload.start(); });
    connect(&m_reload, &QTimer::timeout, this, &Backend::refresh);
    connectWorker();
    m_process->start(launcher, {"desktop-stdio"});
    refresh();
}

void Backend::connectWorker() {
    connect(m_process, &QProcess::readyReadStandardOutput, this, &Backend::receive);
    connect(m_process, &QProcess::readyReadStandardError, this, [this] { m_process->readAllStandardError(); });
    connect(m_process, &QProcess::finished, this, &Backend::disconnected);
    connect(m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart)
            disconnected();
    });
}

void Backend::retire(QProcess *worker) {
    worker->disconnect(this);
    if (worker->state() == QProcess::NotRunning) {
        worker->deleteLater();
        return;
    }
    connect(worker, &QProcess::finished, worker, &QObject::deleteLater);
    worker->closeWriteChannel();
}

void Backend::activateNotebook() {
    if (busy() || editing() || splitEditing() || m_stopping || !m_requestPath.isEmpty()
        || m_nextNotebook.path.isEmpty() || m_nextNotebook.path == m_notebook.path) return;
    // Keep the current notebook intact until the other worker has opened
    // its log, acquired its draft slots and returned a complete snapshot.
    auto *worker = m_candidate = new QProcess(this);
    worker->setProcessEnvironment(m_nextNotebook.environment());
    connect(worker, &QProcess::readyReadStandardError, worker, [worker] { worker->readAllStandardError(); });
    connect(worker, &QProcess::readyReadStandardOutput, this, [this, worker] {
        if (worker->canReadLine()) finishSwitch();
    });
    connect(worker, &QProcess::finished, this, &Backend::finishSwitch);
    connect(worker, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) finishSwitch();
    });
    worker->start(m_process->program(), {"desktop-stdio"});
    worker->write("{\"op\":\"refresh\"}\n");
    emit changed();
}

void Backend::finishSwitch() {
    auto *worker = m_candidate;
    if (!worker) return;
    const auto data = QJsonDocument::fromJson(worker->readLine()).object();
    if (worker->state() != QProcess::Running || !data.contains("notes")) {
        m_candidate = nullptr;
        retire(worker);
        m_error = tr("Could not open the notebook. Check its files and key.");
        notebookFailure(m_error);
        emit changed();
        return;
    }
    emit leavingNotebook();
    m_reload.stop();
    if (!m_watcher.files().isEmpty()) m_watcher.removePaths(m_watcher.files());
    closePlans();
    m_includedPlans.clear();
    m_dashboardSources.clear();
    retire(m_process);
    worker->disconnect(this);
    m_process = worker;
    m_candidate = nullptr;
    connectWorker();
    m_notebook = m_nextNotebook;
    m_nextNotebook = {};
    m_nextBrowse = {};
    m_error.clear();
    m_state.clear();
    m_pending = "refresh";
    reloadNotebooks();
    emit notebookChanged();
    emit notebookOpened(m_notebook.openId, m_notebook.openBlock, m_notebook.openTarget);
    receiveReply(data);
}

Backend::~Backend() {
    // A failed window startup can bypass shutdown. Do not let process signals
    // access members that have already been destroyed during unwinding.
    m_planReader.disconnect(this);
    if (m_planReader.state() != QProcess::NotRunning) m_planReader.waitForFinished(3000);
    for (auto *worker : findChildren<QProcess *>(Qt::FindDirectChildrenOnly)) {
        worker->disconnect(this);
        if (worker->state() != QProcess::NotRunning) {
            worker->closeWriteChannel();
            worker->waitForFinished(3000);
        }
    }
}

void Backend::shutdown() {
    m_stopping = true;
    if (m_candidate) {
        retire(m_candidate);
        m_candidate = nullptr;
    }
    closePlans();
    m_reload.stop();
    if (m_process->state() == QProcess::NotRunning)
        emit stopped();
    else
        m_process->closeWriteChannel();
}

void Backend::disconnected() {
    if (m_stopping) {
        emit stopped();
        return;
    }
    m_error = tr("Notebook process stopped. Check the installation and notebook key, then reopen Hypomnema.");
    m_pending.clear();
    emit changed();
}

QJsonObject Backend::selection() const {
    const auto note = m_state.value("note").toMap();
    return {{"section", m_state.value("section", "all").toString()},
            {"query", m_state.value("query").toString()},
            {"id", note.value("id").toLongLong()}, {"revision", note.value("revision").toLongLong()}};
}

QString Backend::workspaceKey(const QString &name) const {
    const auto path = m_state.value("path").toString();
    const auto key = "workspace/" + QCryptographicHash::hash(path.toUtf8(), QCryptographicHash::Sha256).toHex();
    return name.isEmpty() ? key : key + "/layouts/" + name.toUtf8().toHex();
}

QStringList Backend::layoutNames() const {
    if (m_workspaceFile.isEmpty() || !m_state.contains("path")) return {};
    QSettings settings(m_workspaceFile, QSettings::IniFormat);
    settings.beginGroup(workspaceKey() + "/layouts");
    QStringList names;
    for (const auto &group : settings.childGroups())
        names.append(QString::fromUtf8(QByteArray::fromHex(group.toLatin1())));
    names.sort(Qt::CaseInsensitive);
    return names;
}

bool Backend::forgetLayout(const QString &name) {
    if (name.trimmed().isEmpty() || !layoutNames().contains(name)) return false;
    QSettings settings(m_workspaceFile, QSettings::IniFormat);
    settings.remove(workspaceKey(name));
    settings.sync();
    return settings.status() == QSettings::NoError;
}

QVariantMap Backend::workspace(const QString &name) const {
    if (m_workspaceFile.isEmpty() || !m_state.contains("path")) return {};
    QSettings settings(m_workspaceFile, QSettings::IniFormat);
    settings.beginGroup(workspaceKey(name));
    if (!settings.contains("layout")) return {};
    QVariantList tabs;
    for (const auto &id : settings.value("tabs").toList()) tabs.append(id.toLongLong());
    return {{"tabs", tabs}, {"selected", settings.value("selected").toLongLong()},
            {"split", settings.value("split").toLongLong()}, {"focused", settings.value("focused").toBool()},
            {"layout", settings.value("layout").toByteArray()}};
}

bool Backend::rememberWorkspace(const QVariantList &tabs, qint64 split, const QByteArray &layout, bool focused,
                                const QString &name) {
    if (m_workspaceFile.isEmpty() || !m_state.contains("path")) return false;
    QSettings settings(m_workspaceFile, QSettings::IniFormat);
    settings.beginGroup(workspaceKey(name));
    QVariantList ids;
    for (const auto &tab : tabs) ids.append(tab.toLongLong());
    settings.setValue("tabs", ids);
    settings.setValue("selected", selection()["id"].toInteger());
    settings.setValue("split", split);
    settings.setValue("layout", layout);
    settings.setValue("focused", focused);
    settings.sync();
    return settings.status() == QSettings::NoError;
}

void Backend::send(QJsonObject message) {
    if (m_stopping || busy() || m_process->state() == QProcess::NotRunning)
        return;
    m_pending = message.value("op").toString();
    m_error.clear();
    m_process->write(QJsonDocument(message).toJson(QJsonDocument::Compact) + '\n');
    emit changed();
}

void Backend::receive() {
    while (m_process->canReadLine())
        receiveReply(QJsonDocument::fromJson(m_process->readLine()).object());
}

void Backend::receiveReply(const QJsonObject &data) {
    // Draft acknowledgements are ordered with saves but do not lock
    // the editor or consume the reply to an interactive command.
    if (data.contains("checkpoint")) {
        if (data.value("checkpoint") == "ok") {
            if (data.contains("split")) emit splitCheckpointed();
            else emit checkpointed(data["stats"].toObject().toVariantMap());
        } else {
            m_error = tr("Cannot update the recovery file. Save your work before closing.");
            emit changed();
        }
        return;
    }
    const auto op = m_pending;
    m_pending.clear();
    if (data.contains("splitSaved")) {
        checkpointSplit({}, {}, false);
        m_splitBase = {};
        m_splitConflict = false;
        emit splitSaved(data["splitSaved"].toObject().toVariantMap());
        // Never refresh the primary revision underneath an open draft.
        if (!m_editing) m_reload.start();
    } else if (data.contains("import")) {
        const auto source = data["import"].toString();
        m_crlf = source.contains("\r\n");
        QString text = source;
        if (m_crlf) text.replace("\r\n", "\n");
        if (text.contains('\r') || text.contains(QChar::ParagraphSeparator) ||
            (m_crlf && QString(text).replace("\n", "\r\n") != source)) {
            m_error = tr("Open this document in Source to preserve its exact text.");
        } else {
            m_editing = m_new = true;
            m_nextBrowse = {};
            emit changed();
            emit imported(data["name"].toString(), text);
            return;
        }
    } else if (data.contains("exported")) {
        if (op == "consult-pdf" || op == "manuscript-pdf") emit pdfExported();
        else if (op == "refs-export") emit referencesExported();
        else if (op == "extract") emit attachmentSaved();
        else if (op == "consult-copy" || op == "consult-mail") emit editionExported(op == "consult-mail");
        else emit exported();
    } else if (data.contains("calendar")) {
        emit calendarReady(data["calendar"].toObject()["days"].toArray().toVariantList());
    } else if (data.contains("panel")) {
        emit panelReady(data.value("panel").toObject().toVariantMap());
    } else if (data.contains("preview")) {
        const auto document = data.value("preview").toObject().toVariantMap();
        if (op == "split-preview") emit splitPreviewReady(document);
        else emit previewReady(document);
    } else if (op.startsWith("mail-") && data.contains("error")) {
        m_error = data.value("error") == "stale" ? tr("Changed elsewhere. Refresh before trying again.")
            : tr("Check the message, date and selections. Choose one .eml up to 4 MiB.");
    } else if (op == "reload-extensions" && data.contains("error")) {
        m_error = tr("Could not reload extensions. Check your Lisp file.");
    } else if (op.startsWith("studio-")) {
        m_error = data.value("error") == "stale" ? tr("Report changed. Refresh and review again.")
                : op == "studio-preview" ? tr("Check report scope, dates, notebooks and letterhead.")
                : op == "studio-review" ? tr("Check Typst and the layout. Combined editions require an encrypted notebook.")
                : tr("Check the edition, recipient or output filename.");
    } else if (data.value("error") == "stale") {
        if (op == "split-save") m_splitConflict = true;
        else if (op == "save") m_conflict = true;
        m_error = (op == "save" || op == "split-save")
            ? tr("Changed elsewhere. Your draft is intact. Save a copy or cancel to reload.")
            : tr("Changed elsewhere. Refresh before trying again.");
    } else if (op == "trash" && data.contains("error")) {
        m_error = tr("Choose a regular note. Remove linked records, follow-ups or guest access first.");
    } else if (op == "backup-local") {
        m_error = tr("Check the notebook has content, a backup key and a writable folder.");
    } else if (op == "extract") {
        m_error = tr("Choose a new filename in a writable folder.");
    } else if (op == "attach" && data.contains("error")) {
        m_error = tr("Choose a file up to 4 MiB with a different name from existing attachments.");
    } else if (op == "refs-preview" || (op == "refs-import" && !data.contains("notes"))) {
        m_error = tr("Check the reference file, upgrade Library and Research, then preview again.");
    } else if (op == "manuscript-pdf" || op == "refs-export") {
        m_error = tr("Check citations and the export format. Choose a new file.");
    } else if (op == "consult-pdf") {
        m_error = tr("Cannot save PDF. Check the record, Typst and letterhead, and choose a new PDF filename.");
    } else if (!data.contains("notes")) {
        m_error = tr("Could not complete the request. Check the notebook and refresh before retrying.");
    } else {
        m_state = data.toVariantMap();
        const QString path = data.value("path").toString();
        if (!m_watcher.files().contains(path))
            m_watcher.addPath(path);
        if (op == "save" || op == "create") {
            clearDraft();
            m_editing = m_conflict = false;
        }
        if (data.contains("recovery")) {
            m_importFile.clear();
            const auto draft = m_state.take("recovery").toMap();
            m_editing = m_new = true;
            m_crlf = draft.value("crlf").toBool();
            m_nextBrowse = {};
            emit changed();
            emit recovered(draft.value("title").toString(), draft.value("source").toString());
            return;
        }
        if (!m_importFile.isEmpty()) {
            const QString path = m_importFile;
            m_importFile.clear();
            command("import-org", {{"path", path}});
            return;
        }
    }
    if (!m_nextBrowse.isEmpty()) {
        const auto next = m_nextBrowse;
        m_nextBrowse = {};
        send(next);
    } else {
        emit changed();
        if (data.contains("notes")) emit workspaceUpdated(op);
    }
}

void Backend::browse(const QString &section, const QString &query, qint64 id) {
    if (m_editing || switching())
        return;
    QJsonObject message{{"op", "browse"}, {"section", section}, {"query", query}, {"id", id}};
    if (busy())
        m_nextBrowse = message;
    else
        send(message);
}

void Backend::refresh() {
    if (m_editing || m_stopping)
        return;
    // A watcher reload must not occupy the worker when a file chooser replies.
    if (busy() || !m_requestPath.isEmpty()) {
        m_reload.start();
        return;
    }
    auto message = selection();
    message.insert("op", "refresh");
    send(message);
}

void Backend::action(const QString &op, qint64 block) {
    command(op, {{"block", block}});
}

void Backend::command(const QString &op, const QVariantMap &fields) {
    if ((m_editing && op != "split") || (op == "split" && splitEditing()))
        return;
    auto message = selection();
    for (auto it = fields.cbegin(); it != fields.cend(); ++it)
        message.insert(it.key(), QJsonValue::fromVariant(it.value()));
    message.insert("op", op);
    send(message);
}

void Backend::edit(bool create, QQuickTextDocument *document) {
    if (m_editing || busy() || m_state.isEmpty())
        return;
    // Qt normalises paragraph boundaries on load. Never silently rewrite a
    // document with mixed line endings or unsupported separators.
    const QString saved = create ? QString() : m_state.value("note").toMap().value("source").toString();
    auto loaded = raw(document);
    m_crlf = saved.contains("\r\n");
    if (m_crlf)
        loaded.replace("\n", "\r\n");
    if (loaded != saved) {
        m_error = tr("These line endings cannot be edited losslessly. Use the terminal editor.");
        emit changed();
        return;
    }
    m_new = create;
    m_editing = true;
    m_error.clear();
    emit changed();
}

void Backend::beginSplit(const QVariantMap &note, QQuickTextDocument *document) {
    if (busy() || splitEditing() || !document || note.contains("past") || !note.contains("source")
        || !note.value("id").toLongLong() || !note.value("revision").toLongLong()) return;
    const auto saved = note.value("source").toString();
    auto text = raw(document);
    m_splitCrlf = saved.contains("\r\n");
    if (m_splitCrlf) text.replace("\n", "\r\n");
    if (text != saved) {
        m_error = tr("These line endings cannot be edited losslessly. Use the terminal editor.");
    } else {
        m_error.clear();
        m_splitBase = {{"id", note["id"].toLongLong()}, {"revision", note["revision"].toLongLong()}};
    }
    emit changed();
}

void Backend::checkpointSplit(const QString &title, const QString &text, bool dirty) {
    if (!splitEditing() || m_stopping || m_process->state() != QProcess::Running) return;
    QJsonObject data{{"op", "split-checkpoint"}};
    if (dirty) {
        data.insert("title", title);
        data.insert("source", text);
        data.insert("crlf", int(m_splitCrlf));
    }
    m_process->write(QJsonDocument(data).toJson(QJsonDocument::Compact) + '\n');
}

void Backend::saveSplit(const QString &title, QQuickTextDocument *document) {
    if (busy() || !splitEditing() || !document || title.trimmed().isEmpty()) return;
    auto message = m_splitBase;
    message.insert("op", m_splitConflict ? "split-copy" : "split-save");
    message.insert("title", title);
    auto source = raw(document);
    if (m_splitCrlf) source.replace("\n", "\r\n");
    message.insert("source", source);
    send(message);
}

void Backend::cancelSplit() {
    if (busy() || !splitEditing()) return;
    checkpointSplit({}, {}, false);
    m_splitBase = {};
    if (m_splitConflict) m_error.clear();
    m_splitConflict = false;
    emit changed();
}

void Backend::cancel() {
    if (busy() || !m_editing)
        return;
    clearDraft();
    m_editing = m_conflict = false;
    emit changed();
    refresh();
}

void Backend::clearDraft() {
    if (m_process->state() == QProcess::Running)
        m_process->write("{\"op\":\"checkpoint\"}\n");
}

void Backend::checkpoint(const QString &title, const QString &text, bool dirty) {
    if (!m_editing || m_stopping || m_process->state() != QProcess::Running)
        return;
    if (!dirty) {
        clearDraft();
        return;
    }
    const QJsonObject data{{"op", "checkpoint"}, {"title", title}, {"source", text}, {"crlf", int(m_crlf)}};
    m_process->write(QJsonDocument(data).toJson(QJsonDocument::Compact) + '\n');
}

void Backend::preview(const QString &title, const QString &text) {
    if (m_editing)
        send({{"op", "preview"}, {"title", title}, {"source", text}});
}

void Backend::previewSplit(const QString &title, const QString &text) {
    if (splitEditing()) send({{"op", "split-preview"}, {"title", title}, {"source", text}});
}

QString Backend::raw(QQuickTextDocument *document) const {
    if (!document || !document->textDocument())
        return {};
    return document->textDocument()->toRawText().replace(QChar::ParagraphSeparator, '\n');
}

void Backend::save(const QString &title, QQuickTextDocument *document, const QVariantList &rowIds) {
    if (!m_editing || busy() || !document || title.trimmed().isEmpty())
        return;
    auto message = selection();
    message.insert("op", m_new || m_conflict ? "create" : "save");
    message.insert("title", title);
    auto source = raw(document);
    if (m_crlf)
        source.replace("\n", "\r\n");
    if (!rowIds.isEmpty() && !source.isEmpty() && source.count('\n') + 1 == rowIds.size())
        message.insert("rowIds", QJsonArray::fromVariantList(rowIds));
    message.insert("source", source);
    send(message);
}
