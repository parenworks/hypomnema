#include "notebooks.h"

#include <QCryptographicHash>
#include <QDesktopServices>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QSettings>
#include <QStandardPaths>
#include <QUrl>

#include "backend.h"

namespace {
QString defaultPath(const QString &root) { return root + "/book.log"; }

Notebook child(const QString &root, const QString &directory) {
    return {defaultPath(directory), directory + "/notebook.key", root};
}

bool regular(const QString &path) {
    const QFileInfo info(path);
    return info.isFile() && !info.isSymLink() && info.isReadable();
}

bool available(const Notebook &book) {
    return regular(book.path) && !QFileInfo(QFileInfo(book.path).absolutePath()).isSymLink()
           && (book.key.isEmpty() || (regular(book.key) && QFileInfo(book.key).size() == 32));
}

QString sourceId(const QString &path) {
    return QString::fromLatin1(QCryptographicHash::hash(path.toUtf8(), QCryptographicHash::Sha256).toHex());
}
}

Notebook Notebook::initial() {
    const auto root = QDir::cleanPath(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
                                      + "/hypomnema");
    const auto path = qEnvironmentVariable("HYPO_DB", defaultPath(root));
    const auto key = qEnvironmentVariable("HYPO_KEY_FILE");
    if (path == defaultPath(root) && key.isEmpty()) return {path, key, root};
    const QFileInfo info(path);
    const auto candidate = child(root, info.absolutePath());
    if (QFileInfo(info.absolutePath()).absolutePath() == root
        && path == candidate.path && key == candidate.key)
        return candidate;
    return {path, key, {}};
}

QString Notebook::name() const {
    if (root.isEmpty()) return QFileInfo(path).completeBaseName();
    if (path == defaultPath(root)) return Backend::tr("Personal");
    const auto folder = QFileInfo(path).dir().dirName();
    return folder.left(1).toUpper() + folder.mid(1);
}

QProcessEnvironment Notebook::environment() const {
    auto env = QProcessEnvironment::systemEnvironment();
    env.insert("HYPO_DB", path);
    if (key.isEmpty()) env.remove("HYPO_KEY_FILE");
    else env.insert("HYPO_KEY_FILE", key);
    if (!root.isEmpty() && path != defaultPath(root)) {
        env.insert("XDG_STATE_HOME", QFileInfo(path).absolutePath() + "/state");
        for (const auto *variable : {"HYPO_EXTENSIONS", "HYPO_MNEMO", "HYPO_NAS", "HYPO_BACKUP_KEY_FILE"})
            env.remove(variable);
    }
    return env;
}

void Backend::reloadNotebooks() {
    m_notebookError.clear();
    m_books.clear();
    const auto root = m_notebook.root;
    if (managed()) {
        const auto personal = defaultPath(root);
        m_books.append(m_notebook.path == personal ? m_notebook : Notebook{personal, {}, root});
        const auto folders = QDir(root).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks,
                                                       QDir::Name | QDir::IgnoreCase);
        for (const auto &folder : folders) {
            const auto book = child(root, folder.absoluteFilePath());
            if (regular(book.path) && regular(book.key)) m_books.append(book);
        }
    } else {
        m_books.append(m_notebook);
    }
    emit notebooksChanged();
}

QVariantList Backend::notebooks() const {
    QVariantList rows;
    const auto &included = m_dashboardOpen ? m_dashboardSources : m_includedPlans;
    for (const auto &book : m_books)
        rows.append(QVariantMap{{"name", book.name()}, {"active", book.path == m_notebook.path},
                                {"included", book.path == m_notebook.path || included.contains(sourceId(book.path))},
                                {"encrypted", !book.key.isEmpty()}, {"path", book.path}});
    return rows;
}

bool Backend::notebookFailure(const QString &message) {
    m_notebookError = message;
    emit notebooksChanged();
    return false;
}

void Backend::locateNotebook() {
    if (!QDesktopServices::openUrl(QUrl::fromLocalFile(QFileInfo(m_notebook.path).absolutePath())))
        notebookFailure(tr("Could not open the notebook folder."));
}

bool Backend::selectNotebook(int index) {
    if (!managed() || busy() || editing() || splitEditing() || !m_requestPath.isEmpty()
        || index < 0 || index >= m_books.size()) return false;
    const auto &book = m_books.at(index);
    if (book.path == m_notebook.path) return false;
    if (!available(book))
        return notebookFailure(tr("Notebook or key unavailable. Refresh and check the files."));
    m_nextNotebook = book;
    return true;
}

void Backend::openPlans() {
    openProjection(false);
}

void Backend::openDashboard() {
    openProjection(true);
}

QString Backend::projectionKey() const {
    return workspaceKey() + (m_dashboardOpen ? "/dashboardSources" : "/todaySources");
}

void Backend::openProjection(bool dashboard) {
    closePlans();
    m_plansOpen = true;
    m_dashboardOpen = dashboard;
    if (!m_workspaceFile.isEmpty() && m_state.contains("path")) {
        QSettings settings(m_workspaceFile, QSettings::IniFormat);
        sources() = settings.value(projectionKey()).toStringList();
    }
    emit notebooksChanged();
    refreshPlans();
}

void Backend::closePlans() {
    m_plansOpen = false;
    m_dashboardOpen = false;
    m_dashboards.clear();
    m_bookQuery.clear();
    m_otherPlans.clear();
    m_unavailablePlans.clear();
    m_planQueue.clear();
    // Ignore the reply of a child still finishing its snapshot.
    m_readingPlan.clear();
    emit plansChanged();
}

void Backend::searchBooks(const QStringList &paths, const QString &query) {
    // Search never inherits a saved selection. Queries stay off command lines.
    closePlans();
    if (query.trimmed().isEmpty()) return;
    m_bookQuery = query.trimmed();
    for (const auto &book : std::as_const(m_books))
        if (book.path == m_notebook.path || paths.contains(book.path)) m_planQueue.append(book);
    startNextPlan();
}

void Backend::includePlan(const QString &path, bool include) {
    if (!m_plansOpen || path == m_notebook.path) return;
    for (const auto &book : std::as_const(m_books)) {
        if (book.path != path) continue;
        const auto key = sourceId(path);
        sources().removeAll(key);
        if (include) sources().append(key);
        m_otherPlans.remove(path);
        m_dashboards.remove(path);
        savePlanSelection();
        return;
    }
}

void Backend::onlyCurrentPlan() {
    if (!m_plansOpen) return;
    sources().clear();
    m_otherPlans.clear();
    m_dashboards.clear();
    savePlanSelection();
}

void Backend::savePlanSelection() {
    if (!m_workspaceFile.isEmpty() && m_state.contains("path")) {
        QSettings settings(m_workspaceFile, QSettings::IniFormat);
        settings.setValue(projectionKey(), sources());
    }
    emit notebooksChanged();
    refreshPlans();
}

void Backend::refreshPlans() {
    if (!m_plansOpen) return;
    m_planQueue.clear();
    m_unavailablePlans.clear();
    m_readingPlan.clear();
    auto missing = sources();
    // Today's local rows come from the workspace. The dashboard instead
    // requests the same narrow snapshot from every book, including this one.
    if (m_dashboardOpen) m_planQueue.append(m_notebook);
    for (const auto &book : std::as_const(m_books)) {
        if (book.path == m_notebook.path || !missing.removeAll(sourceId(book.path))) continue;
        m_planQueue.append(book);
    }
    if (!missing.isEmpty()) m_unavailablePlans.append(tr("Missing notebook"));
    startNextPlan();
}

void Backend::startNextPlan() {
    // Read one opted-in notebook at a time, without opening a workspace.
    while (m_planReader.state() == QProcess::NotRunning && !m_planQueue.isEmpty()) {
        const auto book = m_planQueue.takeFirst();
        if (!available(book)) {
            m_otherPlans.remove(book.path);
            m_dashboards.remove(book.path);
            m_unavailablePlans.append(book.name());
            continue;
        }
        m_readingPlan = book.path;
        m_planReader.setProcessEnvironment(book.environment());
        if (m_dashboardOpen) {
            m_planReader.start(m_process->program(), {"dashboard-json"});
        } else if (m_bookQuery.isEmpty()) {
            m_planReader.start(m_process->program(), {"today-json"});
        } else {
            m_planReader.start(m_process->program(), {"search-json"});
            m_planReader.write(m_bookQuery.toUtf8() + '\n');
            m_planReader.closeWriteChannel();
        }
        break;
    }
    emit plansChanged();
}

void Backend::finishPlan(bool success) {
    const auto result = QJsonDocument::fromJson(m_planReader.readAllStandardOutput());
    if (!m_readingPlan.isEmpty()) {
        if (success && m_dashboardOpen && result.object()["items"].isArray()) {
            m_dashboards.insert(m_readingPlan, result.object().toVariantMap());
        } else if (success && !m_dashboardOpen && result.isArray()) {
            m_otherPlans.insert(m_readingPlan, result.array().toVariantList());
        } else {
            m_otherPlans.remove(m_readingPlan);
            m_dashboards.remove(m_readingPlan);
            for (const auto &book : std::as_const(m_books))
                if (book.path == m_readingPlan) m_unavailablePlans.append(book.name());
        }
        m_readingPlan.clear();
    }
    startNextPlan();
}

bool Backend::visitPlan(const QString &path, qint64 id, qint64 block, const QString &target) {
    if (!m_otherPlans.contains(path) && !m_dashboards.contains(path)) return false;
    for (int i = 0; i < m_books.size(); ++i) {
        if (m_books[i].path != path || !selectNotebook(i)) continue;
        m_nextNotebook.openId = id;
        m_nextNotebook.openBlock = block;
        m_nextNotebook.openTarget = target;
        return true;
    }
    return false;
}

bool Backend::createNotebook(const QString &name) {
    if (!managed() || busy() || editing() || splitEditing() || !m_requestPath.isEmpty()) return false;
    static const QRegularExpression valid(QStringLiteral(R"(\A[\p{L}\p{N}][\p{L}\p{M}\p{N} ._-]{0,63}\z)"));
    if (!valid.match(name).hasMatch())
        return notebookFailure(tr("Start with a letter or number. Use up to 64 letters, digits, spaces, dots or hyphens."));
    for (const auto &book : std::as_const(m_books))
        if (name.compare(book.name(), Qt::CaseInsensitive) == 0)
            return notebookFailure(tr("That notebook name is already in use."));
    const QDir root(m_notebook.root);
    if (!root.mkdir(name, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner))
        return notebookFailure(tr("Choose a new notebook folder name."));
    const auto book = child(m_notebook.root, root.filePath(name));
    // Only the Lisp key generator handles the key bytes. Publish the log last.
    QProcess generator;
    auto env = book.environment();
    env.remove("HYPO_KEY_FILE");
    generator.setProcessEnvironment(env);
    generator.start(m_process->program(), {"keygen", book.key});
    QFile log(book.path);
    if (!generator.waitForFinished() || generator.exitStatus() != QProcess::NormalExit || generator.exitCode()
        || !log.open(QIODevice::WriteOnly | QIODevice::NewOnly, QFile::ReadOwner | QFile::WriteOwner))
        return notebookFailure(tr("Cannot create the private notebook. Check the folder and try another name."));
    log.close();
    reloadNotebooks();
    return true;
}
