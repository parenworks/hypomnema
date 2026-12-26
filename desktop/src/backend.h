#pragma once

#include <QFileSystemWatcher>
#include <QJsonObject>
#include <QProcess>
#include <QQuickTextDocument>
#include <QTimer>
#include <QUrl>
#include <QVariantMap>

#include "notebooks.h"

class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantMap state READ state NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(bool refreshing READ refreshing NOTIFY changed)
    Q_PROPERTY(bool editing READ editing NOTIFY changed)
    Q_PROPERTY(bool conflict READ conflict NOTIFY changed)
    Q_PROPERTY(bool splitEditing READ splitEditing NOTIFY changed)
    Q_PROPERTY(bool splitConflict READ splitConflict NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QString notebookName READ notebookName NOTIFY notebookChanged)
    Q_PROPERTY(bool encrypted READ encrypted NOTIFY notebookChanged)
    Q_PROPERTY(bool switching READ switching NOTIFY changed)
    Q_PROPERTY(bool managed READ managed CONSTANT)
    Q_PROPERTY(QVariantList notebooks READ notebooks NOTIFY notebooksChanged)
    Q_PROPERTY(QString notebookError READ notebookError NOTIFY notebooksChanged)
    Q_PROPERTY(QVariantMap otherPlans READ otherPlans NOTIFY plansChanged)
    Q_PROPERTY(QVariantMap dashboards READ dashboards NOTIFY plansChanged)
    Q_PROPERTY(QStringList unavailablePlans READ unavailablePlans NOTIFY plansChanged)
    Q_PROPERTY(bool loadingPlans READ loadingPlans NOTIFY plansChanged)

public:
    Backend();
    explicit Backend(const QString &database);
    explicit Backend(const Notebook &notebook);
    ~Backend() override;
    QVariantMap state() const { return m_state; }
    bool switching() const { return m_candidate != nullptr; }
    bool busy() const { return switching() || !m_pending.isEmpty(); }
    bool refreshing() const { return m_pending == "refresh"; }
    bool editing() const { return m_editing; }
    bool conflict() const { return m_conflict; }
    bool splitEditing() const { return !m_splitBase.isEmpty(); }
    bool splitConflict() const { return m_splitConflict; }
    QString error() const { return m_error; }
    QString notebookName() const { return m_notebook.name(); }
    bool encrypted() const { return !m_notebook.key.isEmpty(); }
    bool managed() const { return !m_notebook.root.isEmpty(); }
    QVariantList notebooks() const;
    QString notebookError() const { return m_notebookError; }
    Notebook nextNotebook() const { return m_nextNotebook; }
    Q_INVOKABLE void reloadNotebooks();
    Q_INVOKABLE bool selectNotebook(int index);
    Q_INVOKABLE void activateNotebook();
    Q_INVOKABLE bool createNotebook(const QString &name);
    QVariantMap otherPlans() const { return m_otherPlans; }
    QVariantMap dashboards() const { return m_dashboards; }
    QStringList unavailablePlans() const { return m_unavailablePlans; }
    bool loadingPlans() const { return !m_readingPlan.isEmpty() || !m_planQueue.isEmpty(); }
    Q_INVOKABLE void openPlans();
    Q_INVOKABLE void openDashboard();
    Q_INVOKABLE void closePlans();
    Q_INVOKABLE void refreshPlans();
    Q_INVOKABLE void includePlan(const QString &path, bool include);
    Q_INVOKABLE void onlyCurrentPlan();
    Q_INVOKABLE bool visitPlan(const QString &path, qint64 id, qint64 block, const QString &target = "note");
    Q_INVOKABLE void searchBooks(const QStringList &paths, const QString &query);
    Q_INVOKABLE void locateNotebook();
    Q_INVOKABLE void browse(const QString &section, const QString &query, qint64 id = 0);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void action(const QString &op, qint64 block = 0);
    Q_INVOKABLE void command(const QString &op, const QVariantMap &fields);
    Q_INVOKABLE QVariantMap schedulePreview(const QString &date, const QString &time, const QString &duration,
                                            const QString &lead, const QString &deadline) const;
    Q_INVOKABLE void chooseOrg(bool exporting);
    Q_INVOKABLE QString localMessage(const QUrl &url) const;
    Q_INVOKABLE void chooseAttachment(qint64 id, qint64 revision, const QString &name);
    Q_INVOKABLE void chooseConsultPdf(qint64 record, qint64 revision);
    Q_INVOKABLE void chooseReport(const QString &format, const QVariantMap &fields);
    Q_INVOKABLE void chooseResearch(const QString &format, qint64 record, qint64 basis);
    Q_INVOKABLE void chooseEdition(qint64 record, qint64 revision, const QString &recipient);
    void setImportFile(const QString &path);
    void setWorkspaceFile(const QString &path) { m_workspaceFile = path; }
    Q_INVOKABLE QStringList layoutNames() const;
    Q_INVOKABLE QVariantMap workspace(const QString &name = {}) const;
    Q_INVOKABLE bool rememberWorkspace(const QVariantList &tabs, qint64 split, const QByteArray &layout, bool focused,
                                       const QString &name = {});
    Q_INVOKABLE bool forgetLayout(const QString &name);
    Q_INVOKABLE void edit(bool create, QQuickTextDocument *document);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void checkpoint(const QString &title, const QString &text, bool dirty);
    Q_INVOKABLE void beginSplit(const QVariantMap &note, QQuickTextDocument *document);
    Q_INVOKABLE void checkpointSplit(const QString &title, const QString &text, bool dirty);
    Q_INVOKABLE void saveSplit(const QString &title, QQuickTextDocument *document);
    Q_INVOKABLE void cancelSplit();
    Q_INVOKABLE void preview(const QString &title, const QString &text);
    Q_INVOKABLE void previewSplit(const QString &title, const QString &text);
    Q_INVOKABLE void save(const QString &title, QQuickTextDocument *document, const QVariantList &rowIds = {});
    Q_INVOKABLE QString raw(QQuickTextDocument *document) const;
    Q_INVOKABLE bool webAddress(const QString &address) const;
    Q_INVOKABLE void openLink(const QString &address);
    Q_INVOKABLE void openLocalDocument(const QString &path);
    Q_INVOKABLE void copyReference(const QString &reference);
    Q_INVOKABLE void replaceSelection(QQuickTextDocument *document, int start, int end, const QString &text);
    Q_INVOKABLE bool project(QQuickTextDocument *document, const QVariantList &blocks,
                             const QString &source, const QColor &accent);
    Q_INVOKABLE QString orgText(QQuickTextDocument *document) const;
    Q_INVOKABLE QVariantList mapSelection(QQuickTextDocument *rich, int start, int end, bool toSource) const;
    Q_INVOKABLE int headingLevel(QQuickTextDocument *document, int position) const;
    Q_INVOKABLE void setHeading(QQuickTextDocument *document, int position, int level);
    Q_INVOKABLE QVariantList paragraphRange(QQuickTextDocument *document, int position) const;
    Q_INVOKABLE void setSpacing(QQuickTextDocument *document, int percent);
    Q_INVOKABLE QList<int> matches(QQuickTextDocument *document, const QString &query, bool matchCase) const;
    Q_INVOKABLE bool replaceMatches(QQuickTextDocument *document, const QString &query, const QString &replacement,
                                    bool matchCase, int position, bool rich);
    Q_INVOKABLE QVariantList draftChecks(QQuickTextDocument *document) const;
    Q_INVOKABLE bool editList(QQuickTextDocument *document, int position, const QString &action);
    Q_INVOKABLE bool editParagraph(QQuickTextDocument *document, int position, const QString &action);
    Q_INVOKABLE void mark(QQuickTextDocument *document, int start, int end, const QString &marker,
                          const QString &url, const QString &label, const QColor &accent);
    void shutdown();

signals:
    void changed();
    void leavingNotebook();
    void notebookChanged();
    void notebookOpened(qint64 id, qint64 block, const QString &target);
    void notebooksChanged();
    void plansChanged();
    void recovered(const QString &title, const QString &source);
    void previewReady(const QVariantMap &document);
    void splitPreviewReady(const QVariantMap &document);
    void panelReady(const QVariantMap &document);
    void calendarReady(const QVariantList &days);
    void workspaceUpdated(const QString &op);
    void imported(const QString &title, const QString &source);
    void exported();
    void pdfExported();
    void referencesExported();
    void attachmentSaved();
    void editionExported(bool mail);
    void checkpointed(const QVariantMap &stats);
    void splitCheckpointed();
    void splitSaved(const QVariantMap &note);
    void stopped();

private:
    void openProjection(bool dashboard);
    QString projectionKey() const;
    QStringList &sources() { return m_dashboardOpen ? m_dashboardSources : m_includedPlans; }
    void savePlanSelection();
    void startNextPlan();
    void finishPlan(bool success);
    QProcess m_planReader;
    QList<Notebook> m_planQueue;
    QString m_readingPlan;
    QString m_bookQuery;
    QStringList m_includedPlans, m_unavailablePlans;
    QStringList m_dashboardSources;
    QVariantMap m_otherPlans, m_dashboards;
    bool m_plansOpen = false, m_dashboardOpen = false;
    bool notebookFailure(const QString &message);
    Notebook m_notebook, m_nextNotebook;
    QList<Notebook> m_books;
    QString m_notebookError;
    Q_SLOT void fileChosen(uint response, const QVariantMap &results);
    void chooseFile(const QString &title, const QString &suggested, const QJsonObject &operation);
    void portalError();
    QString m_requestPath, m_importFile;
    QJsonObject m_export;
    void send(QJsonObject message);
    void clearDraft();
    void receive();
    void receiveReply(const QJsonObject &data);
    void connectWorker();
    void finishSwitch();
    void retire(QProcess *worker);
    void disconnected();
    QJsonObject selection() const;
    QString workspaceKey(const QString &name = {}) const;
    QString m_workspaceFile;
    QProcess *m_process;
    QProcess *m_candidate = nullptr;
    QFileSystemWatcher m_watcher;
    QTimer m_reload;
    QVariantMap m_state;
    QString m_pending, m_error;
    QJsonObject m_nextBrowse;
    QJsonObject m_splitBase;
    bool m_splitConflict = false, m_splitCrlf = false;
    bool m_editing = false, m_new = false, m_conflict = false, m_stopping = false;
    bool m_crlf = false;
    int m_linkSerial = 0;
};
