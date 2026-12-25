#include "notebooks.h"

#include <QDir>
#include <QFileInfo>
#include <QRegularExpression>
#include <QStandardPaths>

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
    for (const auto &book : m_books)
        rows.append(QVariantMap{{"name", book.name()}, {"active", book.path == m_notebook.path},
                                {"encrypted", !book.key.isEmpty()}, {"path", book.path}});
    return rows;
}

bool Backend::notebookFailure(const QString &message) {
    m_notebookError = message;
    emit notebooksChanged();
    return false;
}

bool Backend::selectNotebook(int index) {
    if (!managed() || busy() || editing() || splitEditing() || !m_requestPath.isEmpty()
        || index < 0 || index >= m_books.size()) return false;
    const auto &book = m_books.at(index);
    if (book.path == m_notebook.path) return false;
    if (!regular(book.path) || QFileInfo(QFileInfo(book.path).absolutePath()).isSymLink()
        || (!book.key.isEmpty() && (!regular(book.key) || QFileInfo(book.key).size() != 32)))
        return notebookFailure(tr("Notebook or key unavailable. Refresh and check the files."));
    m_nextNotebook = book;
    return true;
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
    generator.start(m_process.program(), {"keygen", book.key});
    QFile log(book.path);
    if (!generator.waitForFinished() || generator.exitStatus() != QProcess::NormalExit || generator.exitCode()
        || !log.open(QIODevice::WriteOnly | QIODevice::NewOnly, QFile::ReadOwner | QFile::WriteOwner))
        return notebookFailure(tr("Cannot create the private notebook. Check the folder and try another name."));
    log.close();
    reloadNotebooks();
    return true;
}
