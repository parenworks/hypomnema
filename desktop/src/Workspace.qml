pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

FocusScope {
    id: win
    required property ApplicationWindow shell
    readonly property bool capture: shell.capture
    readonly property font font: shell.font
    readonly property Item contentItem: win
    function close(): void { shell.close() }
    property bool startToday: false
    property bool startDashboard: false
    property var planNote: 0
    property string planTarget: "note"
    property var planBlock: 0
    property bool captureStarted: false
    readonly property int writingFace: shell.writingFace
    readonly property int writingSize: shell.writingSize
    readonly property int writingWidth: shell.writingWidth
    readonly property int leading: shell.leading
    readonly property int startingMode: shell.startingMode
    readonly property bool typewriter: shell.typewriter
    readonly property bool emphasis: shell.emphasis
    readonly property string proseFace: [font.family, "serif", displayFace, mono][writingFace]
    property bool keepTitleFocus: false
    readonly property bool light: shell.light
    readonly property color paper: light ? "#fbfdfe" : Qt.tint(theme.light ? "#08111e" : theme.background, "#ab09192a")
    readonly property color rail: light ? "#102439" : "#071321"
    readonly property color panel: light ? "#f1f5f9" : "#0f1d2d"
    readonly property color ink: light ? "#102338" : "#eff6fc"
    readonly property color muted: light ? "#50677a" : "#a1b6c9"
    readonly property color edge: light ? "#d6e2eb" : "#26394b"
    readonly property color mint: light ? "#007667" : "#66e6cc"
    readonly property color gold: light ? "#a44d11" : "#ffc383"
    readonly property color chosen: light ? "#dcf2ee" : "#11333d"
    readonly property int rounding: Math.min(10, theme.radius || 7)
    readonly property string displayFace: "Space Grotesk Light"
    readonly property string mono: "IBM Plex Mono"
    readonly property string language: translator.language
    readonly property bool rtl: Qt.locale(language).textDirection === Qt.RightToLeft

    property var previewNote: null
    property string writingMode: "source"
    property var rowIds: []
    property bool movingRows: false
    property string requestedMode: "preview"
    readonly property bool rich: writingMode === "rich"
    onRichChanged: if (!rich) richField.checks = []
    readonly property var activeField: rich ? richField : bodyField
    property var pendingSelection: null
    function selectionOf(field) {
        return {start: field.selectionStart, end: field.selectionEnd, backwards: field.cursorPosition === field.selectionStart}
    }
    function transferSelection(selection, toSource: bool): void {
        const to = toSource ? bodyField : richField
        const range = backend.mapSelection(richField.textDocument, selection.start, selection.end, toSource)
        if (selection.backwards) to.select(range[1], range[0])
        else to.select(range[0], range[1])
    }
    function setHeading(level: int): void {
        backend.setHeading(richField.textDocument, richField.cursorPosition, level)
        richField.forceActiveFocus()
    }
    function changeMode(mode: string): void {
        if (!backend.editing || backend.busy || (rich && mode === "rich")) return
        if (finder.visible) finder.close()
        if (rich && mode !== "preview") transferSelection(selectionOf(richField), true)
        if (mode === "source") {
            writingMode = mode
            backend.setSpacing(bodyField.textDocument, leading)
            bodyField.forceActiveFocus()
        } else {
            requestedMode = mode
            pendingSelection = selectionOf(activeField)
            backend.preview(titleField.text || qsTr("Untitled note"), bodyField.rawText)
        }
    }
    function replaceOutline(text: string): void {
        movingRows = true
        backend.replaceSelection(bodyField.textDocument, 0, bodyField.length, text)
        movingRows = false
        changeMode("outline")
    }
    property bool recoveredDraft: false
    property bool draftSaved: false
    property var draftStats: null
    readonly property var stats: {
        if (reading || previewNote) return note.stats
        if (dirty) return draftStats
        return creating ? null : note.stats
    }
    readonly property var note: previewNote || backend.state.note || ({})
    readonly property var notes: backend.state.notes || []
    readonly property string section: backend.state.section || "all"
    readonly property bool available: !backend.busy && !!backend.state.section
    readonly property bool hasNote: !!note.id
    readonly property bool reading: !backend.editing
    readonly property bool compact: width < 1020
    property bool focused: capture
    property bool showRail: !compact
    property bool closeAfterDiscard: false
    property bool creating: false
    property string originalTitle: ""
    property string originalBody: ""
    readonly property bool dirty: backend.editing && (recoveredDraft || titleField.text !== originalTitle || bodyField.rawText !== originalBody)
    readonly property bool canSave: backend.editing && available && !!titleField.text.trim() && (dirty || backend.conflict)
    readonly property var headings: ({
        all: qsTr("All notes"), today: qsTr("Today"), calendar: qsTr("Calendar"), agenda: qsTr("Agenda"),
        pipeline: qsTr("Pipeline"), "follow-ups": qsTr("Follow-ups"), contacts: qsTr("Contacts"),
        lists: qsTr("Checklists"), favorites: qsTr("Favorites"), journal: qsTr("Journal"),
        development: qsTr("Development links")
    })
    function heading(key: string): string {
        return headings[key] || backend.state.sections?.find(item => item.key === key)?.label || key.slice(1)
    }
    function cardLabel(kind: string): string {
        return kind === "person" ? qsTr("Contact") : kind === "facility" ? qsTr("Facility")
            : kind === "resource" ? qsTr("Resource") : kind === "opportunity" ? qsTr("Opportunity") : qsTr("Organisation")
    }
    function editLabel(kind: string): string {
        return kind === "person" ? qsTr("Edit contact") : kind === "facility" ? qsTr("Edit facility")
            : kind === "resource" ? qsTr("Edit resource") : qsTr("Edit organisation")
    }
    readonly property var evidenceLabels: [qsTr("Not assessed"), qsTr("Lead"), qsTr("Listing to verify"), qsTr("Confirmed"), qsTr("Closed")]
    readonly property var evidenceKeys: ["", "lead", "listing", "confirmed", "closed"]
    function actionLabel(row): string {
        if (!row.date) return qsTr("Unscheduled")
        const status = !row.open ? qsTr("Done") : row.date < backend.state.today ? qsTr("Overdue")
            : row.date === backend.state.today ? qsTr("Today") : ""
        return [status, row.date, row.time].filter(Boolean).join("  ")
    }
    property var destination: null
    property int highlightedBlock: 0
    Timer { id: fadeBlock; interval: 3200; onTriggered: win.highlightedBlock = 0 }
    function openNote(id, block = 0) {
        search.clear()
        destination = block ? {id: id, block: block} : null
        if (block) folded = ({})
        backend.browse("all", "", id)
    }
    property var tabs: []
    property var marked: []
    property var pendingMenu: null
    readonly property bool noteDialog: actions.visible || details.visible || bookSearch.visible || dashboard.visible || studio.visible || localFile.visible || mail.visible
    function showActions(row, point): void {
        if (!navigating || !canSwitch || !row.id) return
        if (row.id === note.id) actions.show(point)
        else {
            pendingMenu = {id: row.id, point: point}
            backend.browse(section, search.text, row.id)
        }
    }
    function currentAction(key: string): void {
        if (!canSwitch || !hasNote) return
        switch (key) {
        case "edit": begin(false); break
        case "duplicate": case "organize": case "files": details.show(key); break
        case "link":
            backend.copyReference("[[hypo:" + note.id + "][" + note.title.replace(/\[/g, "(").replace(/\]/g, ")") + "]]")
            exported.show(qsTr("Note link copied"))
            break
        case "tab":
            if (tabs.includes(note.id)) tabs = tabs.filter(id => id !== note.id)
            else pinTab()
            break
        case "pin": case "favorite": backend.action(key, 0); break
        case "membership": pick(key); break
        case "schedule": board.scheduleNote(note); break
        case "follow-up": pipelineForm.start(key, note); break
        case "crm": pipelineForm.start(note.card?.kind || "opportunity", note); break
        case "timeline": backend.command(key, {}); break
        case "export": backend.chooseOrg(true); break
        case "trash": trash.confirm(); break
        }
    }
    function toggleMark(row): void {
        if (marked.some(pair => pair[0] === row.id)) marked = marked.filter(pair => pair[0] !== row.id)
        else marked = marked.concat([[row.id, row.revision]])
    }
    property var side: null
    property bool workspaceLoaded: false
    property var restoreSplit: 0
    function restoreWorkspace(name: string): bool {
        workspaceLoaded = true
        const saved = backend.workspace(name)
        if (!saved.tabs) return false
        side = null
        const ids = new Set(backend.state.library.map(n => n.id))
        tabs = saved.tabs.filter(id => ids.has(id))
        focused = saved.focused
        if (saved.layout) panes.restoreState(saved.layout)
        if (ids.has(saved.split)) restoreSplit = saved.split
        if (!planNote && ids.has(saved.selected) && (name.length || saved.selected !== note.id)) {
            openNote(saved.selected)
            return true
        }
        return false
    }
    property var trail: []
    property int visit: -1
    property int travelling: -1
    readonly property bool navigating: reading && !noteDialog && (available || backend.refreshing) && !navigator.visible && !trash.visible && !splitDraft.typing && !graph.visible &&
        !dayPlan.visible && !board.editing && !recordBook.visible && !development.visible && !projects.visible && !inbox.visible && !reports.visible && !guests.visible && !apps.visible &&
        !picker.visible && !help.visible && !board.visible && !pipelineForm.visible && !preferences.visible && !splitDraft.confirming && !layouts.visible
    readonly property bool layoutReady: reading && available && !backend.splitEditing && !capture && hasNote
    readonly property bool canSwitch: !capture && reading && !backend.busy && !backend.splitEditing && !inbox.unsaved
    function switchBook(index: int): void {
        if (canSwitch && backend.selectNotebook(index)) backend.activateNotebook()
    }
    function openSource(key, block, target): void {
        const state = backend.state
        if (target === "record" && state.records.some(r => r.id === key)) recordBook.showRecord(key)
        else if (target === "request" && state.requests.some(r => r.id === key)) inbox.showRequest(key)
        else if (target === "note" && state.library.some(n => n.id === key)) openNote(key, block)
        else exported.show(qsTr("This note is no longer available."))
    }
    function cycleBook(step: int): void {
        const availableBooks = backend.notebooks
        const active = availableBooks.findIndex(b => b.active)
        switchBook((active + step + availableBooks.length) % availableBooks.length)
    }
    function countFor(key: string): int {
        return backend.state.sections?.find(row => row.key === key)?.count || 0
    }
    function rememberVisit(): void {
        const state = backend.state
        if (!state.note?.id) return
        const entry = {id: state.note.id, section: state.section, query: state.query}
        if (travelling >= 0 && trail[travelling]?.id === entry.id) visit = travelling
        travelling = -1
        if (trail[visit]?.id === entry.id) {
            trail[visit] = entry
        } else {
            trail = trail.slice(0, visit + 1).concat([entry]).slice(-100)
            visit = trail.length - 1
        }
    }
    function travel(direction: int): void {
        const next = visit + direction
        const entry = trail[next]
        if (!entry || !navigating) return
        travelling = next
        search.text = entry.query
        backend.browse(entry.section, entry.query, entry.id)
    }
    function pinTab(): void {
        if (hasNote && !tabs.includes(note.id)) tabs = tabs.concat([note.id])
    }
    function togglePanel(op: string): void {
        if (backend.splitEditing) {
            if (op === "split") splitDraft.cancel(false)
            return
        }
        if (side && op === (side.timeline ? "timeline" : side.blocks ? "split" : "connections")) side = null
        else if (op === "split" && backend.editing) pick("split")
        else backend.command(op, {})
    }
    function activateRun(run): void {
        if (run.kind === "file") {
            localFile.path = run.url
            localFile.open()
        } else if (run.target) {
            if (reading) openNote(run.target, run.anchor || 0)
        } else backend.openLink(run.url)
    }
    readonly property var commands: [
        {title: qsTr("Import Org"), invoke: () => backend.chooseOrg(false)},
        {title: qsTr("App navigator"), invoke: () => navigator.showApps()},
        {title: qsTr("Trash"), invoke: () => trash.browse()},
        {title: qsTr("New note"), invoke: () => begin(true)},
        {title: qsTr("New contact"), invoke: () => pipelineForm.start("person", null)},
        {title: qsTr("New organisation"), invoke: () => pipelineForm.start("organisation", null)},
        {title: qsTr("New facility"), invoke: () => pipelineForm.start("facility", null)},
        {title: qsTr("New resource"), invoke: () => pipelineForm.start("resource", null)},
        {title: qsTr("New opportunity"), invoke: () => pipelineForm.start("opportunity", null)},
        {title: qsTr("New topic"), invoke: () => pick("topic")},
        {title: qsTr("Today's journal"), invoke: () => backend.action("journal", 0)},
        {title: qsTr("Toggle panes"), invoke: () => focused = !focused},
        {title: qsTr("Switch appearance"), invoke: () => shell.appearance = light ? 2 : 1},
        {title: qsTr("Shortcuts"), invoke: () => help.open()}
    ].concat(navigator.destinations.map(d => ({title: d.label, invoke: d.invoke})))
      .concat(backend.state.extensionsEnabled ? [{title: qsTr("Reload Lisp extensions"),
        invoke: () => backend.command("reload-extensions", {})}] : [])
      .concat((backend.state.commands || []).map(c => ({title: c.title,
        invoke: () => backend.command("extension", {name: c.key})}))).concat(hasNote ? [
        {title: qsTr("Export Org"), invoke: () => backend.chooseOrg(true)},
        {title: qsTr("Rename and organize"), invoke: () => currentAction("organize")},
        {title: qsTr("Duplicate note"), invoke: () => currentAction("duplicate")},
        {title: qsTr("Attachments"), invoke: () => currentAction("files")},
        {title: qsTr("Copy note link"), invoke: () => currentAction("link")},
        {title: qsTr("Schedule note"), invoke: () => board.scheduleNote(note)},
        {title: note.card ? editLabel(note.card.kind)
                          : note.opportunity ? qsTr("Edit opportunity") : qsTr("Track as opportunity"),
            invoke: () => pipelineForm.start(note.card?.kind || "opportunity", note)},
        {title: qsTr("Plan follow-up"), invoke: () => pipelineForm.start("follow-up", note)},
        {title: qsTr("Edit"), invoke: () => begin(false)},
        {title: qsTr("Keep in tab"), invoke: () => pinTab()},
        {title: qsTr("Workspaces"), invoke: () => { if (layoutReady) layouts.open() }},
        {title: qsTr("Split view"), invoke: () => togglePanel("split")},
        {title: qsTr("Document history"), invoke: () => togglePanel("timeline")},
        {title: qsTr("Local graph"), invoke: () => backend.command("graph", {})},
        {title: qsTr("Development links"), invoke: () => development.open()},
        {title: qsTr("References and backlinks"), invoke: () => togglePanel("connections")},
        {title: qsTr("Topics"), invoke: () => pick("membership")}
    ] : []).concat(hasNote && !note.protected ? [{title: qsTr("Delete note"), invoke: () => trash.confirm()}] : [])
    function pick(mode: string): void {
        picker.mode = mode
        filterField.clear()
        picker.open()
    }
    // StyledText sees only escaped text and tags we generate. Link targets
    // are indices, never user-supplied markup or resource URLs.
    function styled(runs): string {
        const tags = {"*": "b", "/": "i", "+": "s"}
        return runs.map((run, index) => {
            const text = run.text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
            if (run.kind === "link" || run.kind === "wiki" || run.kind === "file")
                return `<a href="u${index}">${text}</a>`
            let result = run.kind === "code" ? `<tt>${text}</tt>` : text
            for (const marker of run.marks || "") {
                const tag = tags[marker]
                result = `<${tag}>${result}</${tag}>`
            }
            return result
        }).join("")
    }
    property var folded: ({})
    onNoteChanged: if (reader.noteId !== note.id) {
        highlightedBlock = 0
        if (side && !side.blocks && side.id !== note.id) side = null
        folded = ({})
        reader.noteId = note.id || 0
        reader.positionViewAtBeginning()
    }
    function visibleBlocks(blocks, collapsed) {
        let depth = 0
        return blocks.filter(block => {
            if (depth && (!block.depth || block.depth > depth)) return false
            depth = collapsed[block.id] ? block.depth : 0
            return true
        })
    }
    function formatSelection(marker: string): void {
        const a = activeField.selectionStart, b = activeField.selectionEnd
        const text = backend.raw(activeField.textDocument).slice(a, b)
        if (marker === "link") {
            const url = backend.webAddress(text)
            address.text = url ? text : ""
            caption.text = url ? "" : text
            linkDialog.start = a
            linkDialog.end = b
            linkDialog.open()
            return
        }
        if (rich) {
            backend.mark(richField.textDocument, a, b, marker, "", "", mint)
            richField.forceActiveFocus()
            return
        }
        const wrapped = a > 0 && bodyField.rawText[a-1] === marker && bodyField.rawText[b] === marker
        backend.replaceSelection(bodyField.textDocument, wrapped ? a-1 : a, wrapped ? b+1 : b,
                                 wrapped ? text : marker + text + marker)
        bodyField.forceActiveFocus()
        bodyField.select(wrapped ? a-1 : a+1, wrapped ? b-1 : b+1)
    }
    readonly property bool canFind: backend.editing && writingMode !== "outline" && !previewNote && !backend.busy && !splitDraft.typing
        && !linkDialog.visible && !discard.visible && !picker.visible && !help.visible && !headingMenu.visible && !preferences.visible
    readonly property bool formatting: canFind && !finder.visible
    function togglePreview(): void {
        if (previewNote) {
            previewNote = null
            activeField.forceActiveFocus()
            const range = pendingSelection
            activeField.select(range.backwards ? range.end : range.start, range.backwards ? range.start : range.end)
        } else changeMode("preview")
    }
    function scheduleDraft(): void {
        if (!backend.editing) return
        draftSaved = false
        // Keep taking snapshots during sustained typing, not just pauses.
        if (!draftTimer.running) draftTimer.start()
    }
    Timer {
        id: draftTimer
        interval: 500
        onTriggered: backend.checkpoint(titleField.text, bodyField.rawText, win.dirty)
    }
    Connections {
        target: backend
        function onImported(title, source) {
            win.creating = true
            titleField.text = title
            bodyField.text = source
            backend.setSpacing(bodyField.textDocument, win.leading)
            bodyField.forceActiveFocus()
        }
        function onExported() { exported.show(qsTr("Org file saved")) }
        function onAttachmentSaved() { exported.show(qsTr("Attachment saved")) }
        function onPdfExported() { exported.show(qsTr("Draft PDF saved")) }
        function onReferencesExported() { exported.show(qsTr("References saved")) }
        function onEditionExported(mail) { exported.show(mail ? qsTr("Unsent email saved") : qsTr("Retained PDF saved")) }
        function onWorkspaceUpdated(op) {
            if (op === "mail-import") {
                search.clear()
                mail.next()
            } else if (win.reading && (win.shell.mailInput?.message || win.shell.mailInput?.path)) {
                const source = win.shell.mailInput
                win.shell.mailInput = {}
                mail.review([source])
            }
            details.saved(op)
            if (op === "duplicate") search.clear()
            if (op === "move-collection") exported.show(qsTr("Collection updated"))
            if (op !== "refresh" && op !== "browse") win.marked = []
            else if (win.marked.length)
                win.marked = win.marked.filter(pair => win.notes.some(n => n.id === pair[0] && n.revision === pair[1]))
            if (win.pendingMenu && op === "browse") {
                const pending = win.pendingMenu
                win.pendingMenu = null
                if (win.note.id === pending.id && win.canSwitch) actions.show(pending.point)
            }
            if (op === "trash" || op === "untrash") {
                trash.close()
                win.side = null
                if (op === "untrash") search.clear()
                exported.show(op === "trash" ? qsTr("Moved to Trash") : qsTr("Note restored"))
            }
            if (op === "refresh" || op === "trash") {
                const ids = new Set(backend.state.library.map(n => n.id))
                win.tabs = win.tabs.filter(id => ids.has(id))
                if (win.side?.id && !backend.splitEditing && !ids.has(win.side.id)) win.side = null
                if (win.trail.some(entry => !ids.has(entry.id))) {
                    win.trail = win.trail.filter(entry => ids.has(entry.id))
                    win.visit = win.trail.length - 1
                }
            }
            if (win.startToday && win.reading) {
                win.startToday = false
                dayPlan.open()
            }
            if (win.startDashboard && win.reading) {
                win.startDashboard = false
                dashboard.open()
            }
            if (["opportunity", "person", "organisation", "facility", "resource"].includes(op)) {
                search.clear()
                win.focused = false
                if (win.compact) win.showRail = false
            }
            if (!win.capture && !win.workspaceLoaded && win.restoreWorkspace("")) return
            if (win.planNote && win.reading) {
                const key = win.planNote
                win.planNote = 0
                win.restoreSplit = 0
                win.openSource(key, win.planBlock, win.planTarget)
                return
            }
            if (win.restoreSplit) {
                backend.command("split", {id: win.restoreSplit})
                win.restoreSplit = 0
            }
            win.rememberVisit()
            if (op === "browse" && win.destination) {
                const target = win.destination
                win.destination = null
                Qt.callLater(function() {
                    if (target.id !== win.note.id) return
                    const index = reader.model.findIndex(b => b.id === target.block)
                    if (index >= 0) {
                        reader.positionViewAtIndex(index, ListView.Center)
                        win.highlightedBlock = target.block
                        fadeBlock.restart()
                    } else missingPassage.open()
                })
            }
            if (win.capture && !win.captureStarted && win.reading) {
                win.captureStarted = true
                win.begin(true)
            } else if (win.captureStarted && op === "create") win.close()
        }
        function onPanelReady(document) {
            if (document.backup) {
                if (navigator.visible) navigator.backup = document.backup
                else exported.show(qsTr("Verified backup: %1").arg(document.backup))
            }
            else if (document.trash) { if (trash.visible) trash.rows = document.trash }
            else if (document.runs) apps.receiveRuns(document)
            else if (document.guests) guests.receive(document)
            else if (document.mail) mail.receive(document.mail)
            else if (document.studio) studio.receive(document.studio)
            else if (document.report) reports.result = document.report
            else if (document.forecast) projects.receiveForecast(document.forecast)
            else if (document.capacity) projects.receiveCapacity(document.capacity)
            else if (document.portfolio) projects.receivePortfolio(document.portfolio)
            else if (document.finance) apps.receiveFinance(document.finance)
            else if (document.research || document.referenceImport) apps.receiveResearch(document)
            else if (document.projects) { if (development.visible) development.projects = document.projects }
            else if (document.graph) { graph.connections = document; graph.open() }
            else if (!backend.splitEditing) win.side = document
        }
        function onPreviewReady(document) {
            if (win.requestedMode === "preview") win.previewNote = document
            else if (win.requestedMode === "rich") {
                if (backend.project(richField.textDocument, document.blocks, bodyField.rawText, win.mint)) {
                    backend.setSpacing(richField.textDocument, win.leading)
                    win.writingMode = "rich"
                    richField.refreshChecks()
                    // Qt resets the cursor when the preview request releases readOnly.
                    Qt.callLater(function() {
                        if (!win.rich) return
                        if (win.keepTitleFocus) titleField.forceActiveFocus()
                        else richField.forceActiveFocus()
                        win.keepTitleFocus = false
                        win.transferSelection(win.pendingSelection, false)
                    })
                } else win.keepTitleFocus = false
            } else {
                outline.rows = document.blocks
                win.writingMode = "outline"
                if (win.keepTitleFocus) titleField.forceActiveFocus()
                else outline.focusHeading()
                win.keepTitleFocus = false
            }
        }
        function onCheckpointed(stats) {
            if (win.dirty && stats.words !== undefined) win.draftStats = stats
            if (!draftTimer.running && win.dirty) win.draftSaved = true
        }
        function onRecovered(title, source) {
            win.workspaceLoaded = true
            win.creating = true
            win.recoveredDraft = true
            titleField.text = title
            bodyField.text = source
            backend.setSpacing(bodyField.textDocument, win.leading)
            bodyField.forceActiveFocus()
        }
    }
    function go(key: string): void {
        search.clear()
        backend.browse(key, "", 0)
        if (compact) showRail = false
    }
    function begin(create: bool): void { startDraft(create, "") }
    function startDraft(create: bool, annotation: string): void {
        if (!available || backend.editing || (!create && !hasNote)) return
        creating = create
        titleField.text = create ? "" : note.title
        bodyField.text = create ? "" : note.source
        backend.setSpacing(bodyField.textDocument, leading)
        originalTitle = titleField.text
        originalBody = bodyField.rawText
        draftStats = create ? null : note.stats
        rowIds = create ? [] : note.blocks.map(b => b.id)
        backend.edit(create, bodyField.textDocument)
        if (annotation && backend.editing) {
            titleField.text = qsTr("Annotation: %1").arg(note.title)
            bodyField.text = annotation + "\n\n"
            bodyField.cursorPosition = bodyField.length
            bodyField.forceActiveFocus()
        } else if (create) titleField.forceActiveFocus()
        else bodyField.forceActiveFocus()
        if (!annotation && !capture && startingMode && backend.editing) {
            keepTitleFocus = create
            changeMode(startingMode === 1 ? "rich" : "outline")
        }
    }
    function save(): void {
        if (!canSave) return
        search.clear()
        backend.save(titleField.text, bodyField.textDocument, rowIds)
    }
    function cancel(): void {
        if (backend.busy) return
        if (!dirty) backend.cancel()
        else { closeAfterDiscard = false; discard.open() }
    }
    function seek(delta: int): void {
        const i = notes.findIndex(entry => entry.id === note.id) + delta
        if (i >= 0 && i < notes.length) backend.browse(section, search.text, notes[i].id)
    }
    function rememberLayout(): void {
        if (workspaceLoaded && !recoveredDraft)
            backend.rememberWorkspace(tabs, side?.blocks && !side.past ? side.id : 0, panes.saveState(), focused)
    }
    function closing(event): void {
        if (inbox.unsaved) {
            event.accepted = false
            inbox.open()
        } else if (backend.splitEditing && splitDraft.dirty) {
            event.accepted = false
            splitDraft.cancel(true)
        } else if (backend.busy || dirty) {
            event.accepted = false
            if (!backend.busy) { closeAfterDiscard = true; discard.open() }
        } else {
            if (backend.editing) backend.checkpoint("", "", false)
            if (backend.splitEditing) backend.checkpointSplit("", "", false)
            rememberLayout()
        }
    }
    onReadingChanged: if (reading) {
        draftTimer.stop()
        finder.reset()
        draftStats = null
        writingMode = "source"
        richField.clear()
        outline.rows = []
        rowIds = []
        previewNote = null
        recoveredDraft = false
        draftSaved = false
        titleField.clear()
        bodyField.clear()
        originalBody = ""
        originalTitle = ""
    }
    onCompactChanged: showRail = !compact
    Shortcut { sequence: "Ctrl+Q"; onActivated: win.close() }
    Shortcut { sequence: "Shift+F10"; enabled: win.navigating && win.canSwitch && win.hasNote
        onActivated: win.showActions(win.note, Qt.point(win.width / 2, win.height / 3)) }
    Shortcut { sequence: "F2"; enabled: win.navigating && win.canSwitch && win.hasNote; onActivated: details.show("organize") }
    Shortcut { sequence: "Ctrl+D"; enabled: win.navigating && win.canSwitch && win.hasNote; onActivated: details.show("duplicate") }
    Shortcut { sequence: "Ctrl+Shift+J"; enabled: win.navigating && win.canSwitch && win.hasNote; onActivated: details.show("files") }
    Shortcut { sequence: "Ctrl+Shift+R"; enabled: win.navigating && win.canSwitch; onActivated: bookSearch.open() }
    Shortcut { sequence: "Ctrl+Shift+U"; enabled: win.navigating && win.canSwitch; onActivated: win.pick("recent") }
    Shortcut { sequence: "Ctrl+Del"; enabled: win.navigating && win.hasNote && win.canSwitch && !search.activeFocus && !win.note.protected; onActivated: trash.confirm() }
    Shortcut { sequence: "Ctrl+Shift+X"; enabled: win.navigating && win.canSwitch; onActivated: trash.browse() }
    Shortcut { sequence: "Ctrl+W"; enabled: trash.visible; onActivated: trash.close() }
    Shortcut { sequence: "Ctrl+W"; enabled: win.noteDialog
        onActivated: mail.visible ? mail.close() : localFile.visible ? localFile.close() : studio.visible ? studio.close() : dashboard.visible ? dashboard.close() : actions.visible ? actions.close() : details.visible ? details.close() : bookSearch.close() }
    Shortcut { sequence: "Ctrl+W"; enabled: !win.noteDialog && !trash.visible && !board.visible && !board.editing
        onActivated: navigator.visible ? navigator.close() : guests.visible ? guests.close() : recordBook.visible ? recordBook.close() : apps.visible ? apps.close() : reports.visible ? reports.close() : inbox.visible ? inbox.close() : projects.visible ? projects.close() : development.visible ? development.close() : dayPlan.visible ? dayPlan.close() : win.close() }
    Shortcut { sequence: "Ctrl+Shift+B"; enabled: win.canSwitch && (win.navigating || !backend.state.section)
        onActivated: navigator.showBooks() }
    Shortcut { sequence: "Ctrl+Shift+A"; enabled: win.navigating; onActivated: navigator.showApps() }
    Shortcut { sequence: "Ctrl+Alt+PgDown"; enabled: win.navigating && win.canSwitch && backend.managed
        onActivated: win.cycleBook(1) }
    Shortcut { sequence: "Ctrl+Alt+PgUp"; enabled: win.navigating && win.canSwitch && backend.managed
        onActivated: win.cycleBook(-1) }
    Shortcut { sequence: "Ctrl+N"; enabled: win.navigating; onActivated: win.begin(true) }
    Shortcut { sequence: "Ctrl+Shift+T"; enabled: win.navigating; onActivated: win.pick("topic") }
    Shortcut { sequence: "Ctrl+T"; enabled: win.navigating && win.hasNote; onActivated: win.pick("membership") }
    Shortcut { sequence: "Ctrl+Shift+P"; enabled: win.navigating; onActivated: win.pick("commands") }
    Shortcut { sequence: "Ctrl+Alt+C"; enabled: win.navigating; onActivated: board.open() }
    Shortcut { sequence: "Ctrl+Alt+P"; enabled: win.navigating; onActivated: { win.focused = false; win.go("pipeline") } }
    Shortcut { sequence: "Ctrl+Alt+T"; enabled: win.navigating; onActivated: dayPlan.open() }
    Shortcut { sequence: "Ctrl+Shift+D"; enabled: win.navigating && win.canSwitch; onActivated: dashboard.open() }
    Shortcut { sequence: "Ctrl+Alt+E"; enabled: win.navigating; onActivated: recordBook.open() }
    Shortcut { sequence: "Ctrl+Alt+B"; enabled: win.navigating; onActivated: projects.open() }
    Shortcut { sequence: "Ctrl+Alt+Y"; enabled: win.navigating; onActivated: projects.openCapacity() }
    Shortcut { sequence: "Ctrl+Alt+J"; enabled: win.navigating; onActivated: projects.openCapacity(6) }
    Shortcut { sequence: "Ctrl+Alt+R"; enabled: win.navigating; onActivated: inbox.open() }
    Shortcut { sequence: "Ctrl+Alt+L"; enabled: win.navigating; onActivated: reports.open() }
    Shortcut { sequence: "Ctrl+Alt+Z"; enabled: win.navigating && win.canSwitch; onActivated: studio.open() }
    Shortcut { sequence: "Ctrl+Alt+G"; enabled: win.navigating; onActivated: guests.open() }
    Shortcut { sequence: "Ctrl+Alt+M"; enabled: win.navigating; onActivated: apps.open() }
    Shortcut { sequence: "Ctrl+Alt+K"; enabled: win.navigating; onActivated: apps.openCentre() }
    Shortcut { sequence: "Ctrl+Alt+U"; enabled: win.navigating; onActivated: apps.openConsultancy() }
    Shortcut { sequence: "Ctrl+Alt+H"; enabled: win.navigating; onActivated: apps.openFinance() }
    Shortcut { sequence: "Ctrl+Alt+Q"; enabled: win.navigating; onActivated: apps.openResearch() }
    Shortcut { sequence: "Ctrl+Alt+D"; enabled: win.navigating && win.hasNote; onActivated: development.open() }
    Shortcut { sequence: "Ctrl+Alt+S"; enabled: win.navigating && win.hasNote; onActivated: board.scheduleNote(win.note) }
    Shortcut { sequence: "Ctrl+Alt+A"; enabled: win.navigating; onActivated: { win.focused = false; win.go("contacts") } }
    Shortcut { sequence: "Ctrl+Alt+I"; enabled: win.navigating; onActivated: pipelineForm.start("person", null) }
    Shortcut { sequence: "Ctrl+Alt+O"; enabled: win.navigating; onActivated: pipelineForm.start("organisation", null) }
    Shortcut { sequence: "Ctrl+Shift+N"; enabled: win.navigating; onActivated: pipelineForm.start("opportunity", null) }
    Shortcut { sequence: "Ctrl+Alt+F"; enabled: win.navigating && win.hasNote
        onActivated: pipelineForm.start("follow-up", win.note) }
    Shortcut { sequence: "Ctrl+Shift+F"; enabled: win.navigating; onActivated: { win.focused = false; win.go("follow-ups") } }
    Timer {
        interval: 30000; repeat: true; running: win.reading && !win.capture
        onTriggered: if (win.available && (dayPlan.visible || backend.state.today !== Qt.formatDate(new Date(), "yyyy-MM-dd"))) {
            backend.refresh()
            if (dayPlan.visible && !backend.loadingPlans) backend.refreshPlans()
        }
    }
    Shortcut { sequence: "Alt+Left"; enabled: win.navigating && win.visit > 0; onActivated: win.travel(-1) }
    Shortcut { sequence: "Ctrl+Alt+W"; enabled: win.layoutReady && !layouts.visible; onActivated: layouts.open() }
    Shortcut { sequence: "Alt+Right"; enabled: win.navigating && win.visit + 1 < win.trail.length; onActivated: win.travel(1) }
    Shortcut { sequence: "Ctrl+Shift+L"; enabled: win.reading && win.hasNote && !backend.splitEditing; onActivated: win.togglePanel("connections") }
    Shortcut { sequence: "Ctrl+Shift+S"; enabled: !win.capture && win.available && !picker.visible && !splitDraft.confirming &&
        (win.hasNote || backend.editing || !!win.side); onActivated: win.togglePanel("split") }
    Shortcut { sequence: "Ctrl+Shift+E"; enabled: !!win.side?.blocks && !win.side?.past && !backend.splitEditing && !backend.busy
        onActivated: splitDraft.start(win.side) }
    Shortcut { sequence: "F9"; enabled: backend.splitEditing && !splitDraft.confirming
        onActivated: {
            if (!splitDraft.typing) splitDraft.focusBody()
            else if (win.reading) directory.forceActiveFocus()
            else if (win.writingMode === "outline") outline.focusHeading()
            else win.activeField.forceActiveFocus()
        } }
    Shortcut { sequence: "Ctrl+Shift+H"; enabled: win.reading && win.hasNote && !backend.splitEditing; onActivated: win.togglePanel("timeline") }
    Shortcut { sequence: "Ctrl+Shift+G"; enabled: win.reading && win.hasNote; onActivated: backend.command("graph", {}) }
    Shortcut { sequence: "Ctrl+Shift+K"; enabled: win.formatting; onActivated: win.pick("wiki") }
    Shortcut { sequence: "Ctrl+Shift+O"; enabled: win.reading && win.hasNote; onActivated: win.pinTab() }
    Shortcut { sequence: "Ctrl+Tab"; enabled: win.navigating && win.tabs.length > 0
        onActivated: win.openNote(win.tabs[(win.tabs.indexOf(win.note.id) + 1) % win.tabs.length]) }
    Shortcut { sequence: "Ctrl+E"; enabled: win.navigating; onActivated: win.begin(false) }
    Shortcut { sequence: "Ctrl+S"; enabled: (splitDraft.typing ? splitDraft.canSave : win.canSave)
        && !discard.visible && !linkDialog.visible && !preferences.visible && !splitDraft.confirming
        onActivated: splitDraft.typing ? splitDraft.save() : win.save() }
    Shortcut { sequence: "Ctrl+P"; enabled: backend.editing && !backend.busy && !linkDialog.visible && !discard.visible && !preferences.visible
        onActivated: win.togglePreview() }
    Shortcut { sequence: "Ctrl+K"; enabled: win.formatting; onActivated: win.formatSelection("link") }
    Shortcut { sequence: "Ctrl+B"; enabled: win.formatting; onActivated: win.formatSelection("*") }
    Shortcut { sequence: "Ctrl+I"; enabled: win.formatting; onActivated: win.formatSelection("/") }
    Shortcut { sequence: "Ctrl+F"; enabled: win.canFind; onActivated: finder.open(false) }
    Shortcut { sequence: "Ctrl+H"; enabled: win.canFind; onActivated: finder.open(true) }
    Shortcut { sequence: "Ctrl+Alt+0"; enabled: win.formatting && win.rich; onActivated: win.setHeading(0) }
    Shortcut { sequence: "Ctrl+Alt+1"; enabled: win.formatting && win.rich; onActivated: win.setHeading(1) }
    Shortcut { sequence: "Ctrl+Alt+2"; enabled: win.formatting && win.rich; onActivated: win.setHeading(2) }
    Shortcut { sequence: "Ctrl+Alt+3"; enabled: win.formatting && win.rich; onActivated: win.setHeading(3) }
    Shortcut { sequence: "Ctrl+1"; enabled: (splitDraft.typing || (backend.editing && !win.previewNote)) && !preferences.visible
        onActivated: splitDraft.typing ? splitDraft.changeMode(false) : win.changeMode("source") }
    Shortcut { sequence: "Ctrl+2"; enabled: (splitDraft.typing || (backend.editing && !win.previewNote)) && !preferences.visible
        onActivated: splitDraft.typing ? splitDraft.changeMode(true) : win.changeMode("rich") }
    Shortcut { sequence: "Ctrl+3"; enabled: backend.editing && !splitDraft.typing && !win.previewNote && !preferences.visible; onActivated: win.changeMode("outline") }
    Shortcut { sequence: "Ctrl+,"; enabled: !help.visible && !picker.visible && !linkDialog.visible && !board.visible && !discard.visible && !graph.visible && !headingMenu.visible
        onActivated: preferences.visible ? preferences.close() : preferences.open() }
    Shortcut { sequence: "F7"; enabled: win.formatting; onActivated: win.shell.typewriter = !win.typewriter }
    Shortcut { sequence: "F8"; enabled: win.formatting; onActivated: win.shell.emphasis = !win.emphasis }
    Shortcut { sequence: "Ctrl+K"; enabled: win.reading && !win.noteDialog; onActivated: { win.focused = false; search.forceActiveFocus(); search.selectAll() } }
    Shortcut { sequence: "Ctrl+Down"; enabled: win.reading && !win.noteDialog && !splitDraft.typing; onActivated: win.seek(1) }
    Shortcut { sequence: "Ctrl+Up"; enabled: win.reading && !win.noteDialog && !splitDraft.typing; onActivated: win.seek(-1) }
    Shortcut { sequence: "Ctrl+R"; enabled: win.reading; onActivated: studio.visible ? studio.reload() : dashboard.visible ? dashboard.reload() : backend.refresh() }
    Shortcut { sequence: "F6"; onActivated: win.shell.appearance = win.light ? 2 : 1 }
    Shortcut { sequence: "F5"; onActivated: win.focused = !win.focused }
    Shortcut { sequence: "F1"; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "Ctrl+?"; onActivated: help.open() }
    Shortcut {
        sequence: "Escape"
        enabled: !win.noteDialog && !trash.visible && !navigator.visible && !apps.visible && !guests.visible && !projects.visible && !recordBook.visible && !development.visible && !dayPlan.visible && !board.editing && !help.visible && !discard.visible && !linkDialog.visible && !picker.visible && !pipelineForm.visible && !board.visible && !graph.visible && !headingMenu.visible && !preferences.visible && !splitDraft.confirming && !passage.visible && !layouts.visible
        onActivated: {
            if (splitDraft.typing) splitDraft.cancel(false)
            else if (finder.visible) finder.close()
            else if (win.previewNote) win.togglePreview()
            else if (backend.editing) win.cancel()
            else if (win.marked.length) win.marked = []
            else if (search.text) win.go(win.section)
            else win.focused = false
        }
    }
    component Caption: Text {
        color: win.ink
        font.family: win.font.family
        font.weight: Font.Medium
        font.pixelSize: 15
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    component RunText: Caption {
        id: prose
        required property var runs
        property string fallback: ""
        readonly property string destination: hoveredLink ? runs[Number(hoveredLink.slice(1))]?.url || "" : ""
        wrapMode: Text.Wrap; elide: Text.ElideNone
        textFormat: runs.length ? Text.StyledText : Text.PlainText
        text: runs.length ? win.styled(runs) : fallback
        linkColor: win.mint
        onLinkActivated: link => win.activateRun(runs[Number(link.slice(1))])
        ToolTip.text: destination
        ToolTip.visible: !!destination
        ToolTip.delay: 350
        HoverHandler { cursorShape: prose.destination ? Qt.PointingHandCursor : Qt.ArrowCursor }
    }
    component TableLine: Rectangle {
        id: line
        required property var dataRow
        readonly property var columns: dataRow.columns || []
        readonly property real total: columns.reduce((a, b) => a + b, 0)
        readonly property real minimum: Math.min(112, width / Math.max(1, columns.length))
        readonly property bool header: !!dataRow.tableHeader
        visible: !!dataRow.cells || !!dataRow.tableRule
        implicitHeight: dataRow.tableRule ? 2 : Math.max(32, contents.implicitHeight)
        color: dataRow.tableRule ? win.mint : header ? win.chosen : win.panel
        Row {
            id: contents
            width: parent.width
            Repeater {
                model: line.columns
                RunText {
                    required property int index
                    required property real modelData
                    objectName: "tableCell:" + line.dataRow.id + ":" + index
                    width: line.minimum + (line.width - line.minimum * line.columns.length) * modelData / line.total
                    runs: line.dataRow.cells[index] || []
                    padding: Math.min(9, width / 10)
                    font.family: win.proseFace
                    font.pixelSize: Math.max(13, win.writingSize - 2)
                    font.weight: line.header ? Font.Bold : Font.Normal
                    color: line.header ? win.mint : win.ink
                    Rectangle { visible: parent.index > 0; width: 1; height: line.height; color: win.edge }
                }
            }
        }
        Rectangle { visible: !line.dataRow.tableRule; width: parent.width; height: 1
            anchors.bottom: parent.bottom; color: win.edge }
    }
    component Fine: Caption {
        color: win.muted
        font.family: win.mono
        font.pixelSize: 12
    }
    component Tool: ActionButton {
        ink: win.muted
        rounding: win.rounding
        font.family: win.font.family
        font.pixelSize: 14
        font.weight: Font.DemiBold
    }
    component Primary: Tool {
        ink: win.light ? "white" : "#052b27"
        fill: win.mint
        font.weight: Font.Bold
    }
    component Rule: Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: win.edge }

    Navigator {
        id: navigator
        host: win; adapter: backend
        onChooseBook: index => win.switchBook(index)
        destinations: [
            {key: "dashboard", label: qsTr("Management dashboard"), icon: "dashboard", shortcut: "Ctrl+Shift+D",
                invoke: () => { if (win.canSwitch) dashboard.open() }},
            {key: "contacts", label: qsTr("Contacts"), icon: "contacts", shortcut: "Ctrl+Alt+A",
                count: win.countFor("contacts"), invoke: () => { win.focused = false; win.go("contacts") }},
            {key: "pipeline", label: qsTr("Pipeline"), icon: "pipeline", shortcut: "Ctrl+Alt+P",
                count: win.countFor("pipeline"), invoke: () => { win.focused = false; win.go("pipeline") }},
            {key: "follow-ups", label: qsTr("Follow-ups"), icon: "follow-ups", shortcut: "CRM",
                count: win.countFor("follow-ups"), invoke: () => { win.focused = false; win.go("follow-ups") }},
            {key: "today", label: qsTr("Today"), icon: "today", shortcut: "Ctrl+Alt+T", invoke: () => dayPlan.open()},
            {key: "calendar", label: qsTr("Calendar"), icon: "calendar", shortcut: "Ctrl+Alt+C", invoke: () => board.open()},
            {key: "projects", label: qsTr("Projects"), icon: "folder", shortcut: "Ctrl+Alt+B", invoke: () => projects.open()},
            {key: "capacity", label: qsTr("Capacity"), icon: "agenda", shortcut: "Ctrl+Alt+Y", invoke: () => projects.openCapacity()},
            {key: "portfolio", label: qsTr("Portfolio review"), icon: "lists", shortcut: "Ctrl+Alt+J", invoke: () => projects.openCapacity(6)},
            {key: "development", label: qsTr("Development command centre"), icon: "link", shortcut: "Ctrl+Alt+K", invoke: () => apps.openCentre()},
            {key: "consultancy", label: qsTr("Consultancy"), icon: "pipeline", shortcut: "Ctrl+Alt+U", invoke: () => apps.openConsultancy()},
            {key: "finance", label: qsTr("Financial planning"), icon: "agenda", shortcut: "Ctrl+Alt+H", invoke: () => apps.openFinance()},
            {key: "research", label: qsTr("Research centre"), icon: "books", shortcut: "Ctrl+Alt+Q", invoke: () => apps.openResearch()},
            {key: "requests", label: qsTr("Requests"), icon: "check", shortcut: "Ctrl+Alt+R", invoke: () => inbox.open()},
            {key: "correspondence", label: qsTr("Import correspondence"), icon: "clip", shortcut: ".eml", invoke: () => mail.choose()},
            {key: "reports", label: qsTr("Reports"), icon: "journal", shortcut: "Ctrl+Alt+L", invoke: () => reports.open()},
            {key: "studio", label: qsTr("Report studio"), icon: "journal", shortcut: "Ctrl+Alt+Z",
                invoke: () => { if (win.canSwitch) studio.open() }},
            {key: "guests", label: qsTr("Guest access"), icon: "lock", shortcut: "Ctrl+Alt+G", invoke: () => guests.open()},
            {key: "records", label: qsTr("Records"), icon: "all", shortcut: "Ctrl+Alt+E", invoke: () => recordBook.open()},
            {key: "apps", label: qsTr("Applications"), icon: "apps", shortcut: "Ctrl+Alt+M", invoke: () => { apps.select(""); apps.open() }},
            {key: "notebooks", label: qsTr("Notebooks"), icon: "books", shortcut: "Ctrl+Shift+B", invoke: () => navigator.showBooks()},
            {key: "search", label: qsTr("Search notebooks"), icon: "search", shortcut: "Ctrl+Shift+R", invoke: () => { if (win.canSwitch) bookSearch.open() }},
            {key: "recent", label: qsTr("Recent notes"), icon: "follow-ups", shortcut: "Ctrl+Shift+U", invoke: () => win.pick("recent")},
            {key: "preferences", label: qsTr("Writing preferences"), icon: "edit", shortcut: "Ctrl+,", invoke: () => preferences.open()}
        ]
    }

    SplitView {
        id: panes
        anchors.fill: parent
        LayoutMirroring.enabled: win.rtl
        LayoutMirroring.childrenInherit: true
        handle: Rectangle {
            implicitWidth: 1
            color: SplitHandle.pressed || SplitHandle.hovered ? win.mint : win.edge
            containmentMask: Item { x: -4; width: 9; height: panes.height }
        }
        Rectangle {
            visible: win.showRail && !win.focused && !(win.side && win.width < 1300)
            SplitView.minimumWidth: 196
            SplitView.preferredWidth: 230
            SplitView.maximumWidth: 310
            gradient: Gradient {
                GradientStop { position: 0; color: "#102b38" }
                GradientStop { position: 0.58; color: win.rail }
            }
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 15
                spacing: 10
                RowLayout {
                    Layout.preferredHeight: 48
                    spacing: 8
                    Image { source: "qrc:/mark.svg"; sourceSize: Qt.size(76, 62); Layout.preferredWidth: 34; Layout.preferredHeight: 28 }
                    Caption {
                        Layout.fillWidth: true
                        text: "Hypomnema"; color: "#f4f8fc"
                        font.family: win.displayFace; font.pixelSize: 22; font.weight: Font.DemiBold
                        font.letterSpacing: -0.8
                    }
                }
                RowLayout {
                    Layout.fillWidth: true; visible: backend.managed
                    Fine { Layout.fillWidth: true; text: qsTr("Notebooks").toUpperCase()
                        color: "#92acbe"; font.letterSpacing: 1.7; font.pixelSize: 11 }
                    Tool { objectName: "manageBooks"; glyph: "plus"; ink: "#68e7cc"; enabled: win.canSwitch
                        hint: qsTr("Notebooks") + "   Ctrl+Shift+B"; onClicked: navigator.showBooks() }
                }
                ListView {
                    id: books
                    keyNavigationEnabled: false
                    visible: backend.managed; Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(count, win.height < 610 ? 2 : 3) * 37
                    model: backend.notebooks; clip: true; spacing: 2
                    ScrollBar.vertical: ScrollBar {}
                    delegate: Basic.AbstractButton {
                        id: book
                        required property var modelData
                        required property int index
                        objectName: "notebook:" + index
                        width: books.width - 5; height: 35; hoverEnabled: true
                        enabled: win.canSwitch; Accessible.name: modelData.name
                        onClicked: modelData.active ? navigator.showBooks() : win.switchBook(index)
                        background: Rectangle { radius: win.rounding
                            color: book.modelData.active ? "#1a434b" : book.hovered ? "#182f40" : "transparent"
                            border.color: book.visualFocus ? "#68e7cc" : "transparent" }
                        contentItem: RowLayout {
                            spacing: 9
                            Glyph { name: book.modelData.encrypted ? "lock" : "all"; Layout.leftMargin: 10
                                ink: book.modelData.active ? "#68e7cc" : "#9eb7cb"; size: 17 }
                            Caption { Layout.fillWidth: true; text: book.modelData.name; font.weight: Font.DemiBold
                                color: book.modelData.active ? "#ffffff" : "#ccdae6"; font.pixelSize: 14 }
                            Glyph { visible: book.modelData.active; name: "check"; ink: "#68e7cc"; size: 16; Layout.rightMargin: 9 }
                        }
                    }
                }
                Tool {
                    Layout.fillWidth: true; Layout.preferredHeight: 39
                    objectName: "newNote"
                    glyph: "plus"; text: qsTr("New note"); hint: text + "   Ctrl+N"
                    fill: "#68e7cc"; ink: "#072a27"; font.weight: Font.Bold
                    enabled: win.available && win.reading
                    onClicked: win.begin(true)
                }
                Tool { Layout.fillWidth: true; objectName: "openNavigator"; glyph: "apps"; ink: "#68e7cc"
                    text: qsTr("App navigator"); hint: text + "   Ctrl+Shift+A"; edge: "#315361"
                    enabled: win.navigating; onClicked: navigator.showApps() }
                Tool { Layout.fillWidth: true; objectName: "openDashboard"; glyph: "dashboard"; ink: "#ccdae6"
                    text: qsTr("Dashboard"); hint: qsTr("Management dashboard") + "   Ctrl+Shift+D"
                    enabled: win.navigating && win.canSwitch; onClicked: dashboard.open() }
                Caption { visible: !!text; Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: backend.notebookError; font.pixelSize: 13; color: "#ffc383" }
                ListView {
                    keyNavigationEnabled: false
                    Layout.fillWidth: true; Layout.fillHeight: true
                    clip: true; spacing: 3
                    enabled: win.reading
                    opacity: enabled ? 1 : 0.65
                    model: {
                        const groups = (backend.state.sections || []).slice()
                        groups.splice(groups.findIndex(g => g.key === "journal")
                                      + (groups.some(g => g.key === "development") ? 2 : 1), 0, {key: "topics", count: 0})
                        groups.splice(2, 0, {key: "calendar", count: ""})
                        return groups
                    }
                    delegate: Column {
                        id: nav
                        required property var modelData
                        readonly property string key: modelData.key
                        readonly property bool folder: key.startsWith("@")
                        readonly property bool topic: key.startsWith("topic/")
                        readonly property bool active: win.section === key
                        width: ListView.view.width
                        Fine {
                            visible: nav.key === "all" || (nav.folder && nav.key === backend.state.sections.find(g => g.key.startsWith("@"))?.key)
                            height: 32; leftPadding: 10; topPadding: 9
                            color: "#92acbe"; font.letterSpacing: 1.7; font.pixelSize: 11
                            text: nav.folder ? qsTr("COLLECTIONS") : qsTr("WORKSPACE")
                        }
                        RowLayout {
                            visible: nav.key === "topics"; width: parent.width; height: 48
                            Fine { Layout.leftMargin: 10; Layout.fillWidth: true; text: qsTr("TOPICS")
                                color: "#92acbe"; font.letterSpacing: 1.7; font.pixelSize: 11 }
                            Tool { objectName: "addTopic"; glyph: "plus"; ink: "#68e7cc"
                                hint: qsTr("New topic") + "   Ctrl+Shift+T"; onClicked: win.pick("topic") }
                        }
                        Basic.AbstractButton {
                            id: link
                            objectName: "section:" + nav.key
                            visible: nav.key !== "topics"
                            width: parent.width; height: 38
                            hoverEnabled: true
                            Accessible.name: win.heading(nav.key)
                            onClicked: nav.key === "calendar" ? board.open() : nav.key === "today" ? dayPlan.open() : win.go(nav.key)
                            background: Rectangle {
                                color: nav.active ? "#244650" : link.hovered ? "#182f40" : "transparent"
                                radius: win.rounding
                                border.color: link.visualFocus ? win.mint : "transparent"
                            }
                            contentItem: RowLayout {
                                spacing: 12
                                Glyph {
                                    Layout.leftMargin: 11
                                    name: nav.topic ? "journal" : nav.key === "development" ? "link" : nav.key.startsWith("view/") ? "lists" : nav.folder ? "folder" : nav.key
                                    ink: nav.active ? "#63edcf" : "#9eb7cb"
                                }
                                Caption {
                                    Layout.fillWidth: true; font.pixelSize: 14
                                    text: nav.modelData.label || win.heading(nav.key); color: nav.active ? "#ffffff" : "#ccdae6"
                                }
                                Fine { Layout.rightMargin: 12; text: nav.modelData.count; color: nav.active ? "#63edcf" : "#9db5c6" }
                            }
                        }
                    }
                }
                Rule { color: "#243848" }
                Tool { Layout.fillWidth: true; objectName: "showTrash"; glyph: "trash"; text: qsTr("Trash")
                    hint: text + "   Ctrl+Shift+X"; ink: "#ccdae6"; enabled: win.navigating && win.canSwitch
                    onClicked: trash.browse() }
                RowLayout {
                    Glyph { name: backend.encrypted ? "lock" : "all"; ink: "#93adbf"; size: 16 }
                    Caption { Layout.fillWidth: true; font.pixelSize: 13; color: "#9eb4c7"
                        text: backend.encrypted ? qsTr("Encrypted") : qsTr("Local notebook") }
                    Tool { glyph: "help"; hint: qsTr("Shortcuts") + "   F1"; ink: "#9eb4c7"; onClicked: help.open() }
                }
            }
        }
        Rectangle {
            visible: !win.focused && !(win.compact && (win.showRail || win.side))
            SplitView.minimumWidth: 225
            SplitView.preferredWidth: win.compact ? 250 : 314
            SplitView.maximumWidth: Math.min(430, win.width * 0.37)
            color: win.panel
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 13
                spacing: 11
                RowLayout {
                    Layout.fillWidth: true; Layout.preferredHeight: 50
                    Caption {
                        Layout.leftMargin: 6; Layout.fillWidth: true
                        text: win.heading(win.section); font.family: win.displayFace
                        font.pixelSize: win.compact ? 21 : 25; font.weight: Font.DemiBold; font.letterSpacing: -0.75
                    }
                    Tool {
                        glyph: "plus"; hint: qsTr("New note"); visible: !win.showRail
                        enabled: win.reading; onClicked: win.begin(true)
                    }
                    Tool { glyph: win.light ? "moon" : "today"; hint: qsTr("Switch appearance") + "   F6"
                        onClicked: win.shell.appearance = win.light ? 2 : 1 }
                    Tool { glyph: "books"; hint: qsTr("Search notebooks") + "   Ctrl+Shift+R"
                        enabled: win.navigating && win.canSwitch; onClicked: bookSearch.open() }
                }
                Basic.TextField {
                    id: search
                    objectName: "search"
                    enabled: win.reading
                    Layout.fillWidth: true; Layout.preferredHeight: 42
                    leftPadding: win.rtl ? 55 : 39; rightPadding: win.rtl ? 39 : 55
                    verticalAlignment: TextInput.AlignVCenter
                    placeholderText: qsTr("Search notes"); color: win.ink; placeholderTextColor: win.muted
                    font: win.font
                    onTextEdited: backend.browse(win.section, text, 0)
                    onAccepted: if (win.hasNote) win.begin(false)
                    background: Rectangle {
                        color: win.paper; border.color: search.activeFocus ? win.mint : win.edge; radius: win.rounding
                        Glyph { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 12
                            name: "search"; ink: win.muted }
                        Fine { visible: !search.text; anchors.right: parent.right; anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter; text: "Ctrl K"; font.pixelSize: 10 }
                        Tool {
                            visible: !!search.text; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            glyph: "close"; hint: qsTr("Clear search"); onClicked: win.go(win.section)
                        }
                    }
                }
                Tool {
                    Layout.fillWidth: true; visible: win.section === "journal"
                    glyph: "journal"; ink: win.mint; text: qsTr("Today's journal"); enabled: win.reading && win.available
                    onClicked: { search.clear(); backend.action("journal", 0) }
                }
                Tool {
                    visible: win.section === "pipeline" && win.reading
                    Layout.fillWidth: true; glyph: "plus"; text: qsTr("New opportunity")
                    ink: win.mint; fill: win.chosen; hint: text + "   Ctrl+Shift+N"
                    onClicked: pipelineForm.start("opportunity", null)
                }
                Tool {
                    visible: win.section === "contacts" && win.reading
                    Layout.fillWidth: true; glyph: "plus"; text: qsTr("New contact")
                    ink: win.mint; fill: win.chosen; hint: text + "   Ctrl+Alt+I"
                    onClicked: pipelineForm.start("person", null)
                }
                Tool {
                    visible: win.section === "contacts" && win.reading
                    Layout.fillWidth: true; glyph: "plus"; text: qsTr("New organisation")
                    ink: win.mint; edge: win.edge; hint: text + "   Ctrl+Alt+O"
                    onClicked: pipelineForm.start("organisation", null)
                }
                RowLayout {
                    visible: win.marked.length > 0 && win.reading
                    Fine { text: win.marked.length; color: win.mint }
                    Tool { Layout.fillWidth: true; text: qsTr("Move to collection"); ink: win.mint; fill: win.chosen
                        font.pixelSize: directory.width < 255 ? 12 : 14
                        objectName: "moveMarked"; enabled: win.canSwitch
                        onClicked: details.show("move-collection", win.marked) }
                    Tool { glyph: "close"; hint: qsTr("Cancel"); onClicked: win.marked = [] }
                }
                ListView {
                    id: directory
                    keyNavigationEnabled: false
                    objectName: "directory"
                    Layout.fillHeight: true; Layout.fillWidth: true
                    clip: true; spacing: 5; model: win.notes
                    enabled: win.reading
                    opacity: enabled ? 1 : 0.65
                    currentIndex: win.notes.findIndex(entry => entry.id === win.note.id)
                    ScrollBar.vertical: ScrollBar {}
                    delegate: Basic.AbstractButton {
                        id: entry
                        required property var modelData
                        objectName: "noteRow:" + modelData.id
                        readonly property bool marked: win.marked.some(pair => pair[0] === modelData.id)
                        readonly property var pending: modelData.action || modelData.nextAction
                        readonly property bool active: ListView.isCurrentItem
                        width: ListView.view.width
                        height: row.implicitHeight + 30
                        hoverEnabled: true
                        Accessible.name: modelData.title
                        onClicked: {
                            if (win.marked.length) win.toggleMark(modelData)
                            else {
                                backend.browse(win.section, search.text, modelData.id)
                                reader.forceActiveFocus()
                            }
                        }
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            onTapped: point => win.showActions(entry.modelData, entry.mapToItem(win.contentItem, point.position))
                        }
                        onPressAndHold: if (!win.tabs.includes(modelData.id)) win.tabs = win.tabs.concat([modelData.id])
                        background: Rectangle {
                            color: entry.active || entry.marked ? win.chosen : entry.hovered ? Qt.alpha(win.muted, 0.09) : "transparent"
                            radius: win.rounding
                            border.color: entry.visualFocus ? win.mint : entry.active ? Qt.alpha(win.mint, 0.21) : "transparent"
                            Rectangle { visible: entry.active; width: 3; height: parent.height - 30; y: 15; color: win.mint }
                        }
                        contentItem: Item {
                            ColumnLayout {
                                id: row
                                anchors.verticalCenter: parent.verticalCenter; x: 15; width: parent.width - 30
                                spacing: 5
                                RowLayout {
                                    Layout.fillWidth: true
                                    Tool { visible: entry.hovered || win.marked.length > 0
                                        objectName: "markNote:" + entry.modelData.id
                                        implicitWidth: 23; implicitHeight: 23; edge: entry.marked ? win.mint : win.edge
                                        ink: win.mint; glyph: entry.marked ? "check" : ""; hint: qsTr("Select notes")
                                        Accessible.role: Accessible.CheckBox; Accessible.checked: entry.marked
                                        onClicked: win.toggleMark(entry.modelData) }
                                    Caption { Layout.fillWidth: true; text: entry.modelData.title; font.weight: Font.Bold; font.pixelSize: 16 }
                                    Glyph { visible: !!entry.modelData.attachments?.length; name: "clip"; size: 15; ink: win.muted }
                                    Tool { visible: entry.hovered && !win.marked.length
                                        implicitHeight: 23; implicitWidth: 26; glyph: "more"; hint: qsTr("Note actions")
                                        onClicked: win.showActions(entry.modelData, mapToItem(win.contentItem, 0, height)) }
                                    Glyph { visible: !!entry.modelData.favorite; name: "favorites"; size: 15; ink: win.gold }
                                    Glyph { visible: !!entry.modelData.pin; name: "pin"; size: 15; ink: win.mint }
                                }
                                Caption { Layout.fillWidth: true; color: win.muted; font.pixelSize: 14
                                    text: entry.modelData.card
                                        ? [win.cardLabel(entry.modelData.card.kind),
                                           entry.modelData.organisation?.title].filter(Boolean).join(" / ") + "  #" + entry.modelData.id
                                        : entry.modelData.opportunity
                                        ? [entry.modelData.review?.evidence ? win.evidenceLabels[win.evidenceKeys.indexOf(entry.modelData.review.evidence)] : "",
                                           entry.modelData.opportunity.stage, entry.modelData.person?.title || entry.modelData.opportunity.contact,
                                           entry.modelData.organisation?.title, entry.modelData.opportunity.type].filter(Boolean).join(" / ") || qsTr("Opportunity")
                                        : entry.modelData.parentNote?.title || (entry.modelData.topic ? qsTr("Topic page")
                                          : entry.modelData.preview || entry.modelData.collection || qsTr("Empty note")) }
                                Caption {
                                    visible: !!entry.modelData.nextAction; Layout.fillWidth: true; font.pixelSize: 14
                                    text: entry.modelData.nextAction?.title || ""
                                }
                                Fine {
                                    visible: !!text; Layout.fillWidth: true; Layout.topMargin: 4
                                    color: entry.pending?.open && entry.pending.date < backend.state.today ? win.gold : win.mint
                                    text: entry.pending ? win.actionLabel(entry.pending)
                                        : entry.modelData.opportunity ? qsTr("No open follow-up")
                                        : entry.modelData.date ? entry.modelData.date + "  " + entry.modelData.time
                                        : entry.modelData.total ? qsTr("%1 of %2 complete").arg(entry.modelData.done).arg(entry.modelData.total) : ""
                                }
                            }
                        }
                    }
                    Caption { anchors.centerIn: parent; visible: !directory.count && win.available; color: win.muted; text: qsTr("No matching notes") }
                }
            }
        }
        Rectangle {
            SplitView.fillWidth: true
            SplitView.minimumWidth: 380
            color: win.paper
            ColumnLayout {
                anchors.fill: parent; spacing: 0
                RowLayout {
                    Layout.fillWidth: true; Layout.preferredHeight: 68
                    Layout.leftMargin: 16; Layout.rightMargin: 18; spacing: 5
                    Tool {
                        glyph: "panel"; hint: win.compact && !win.showRail ? qsTr("Show library") : qsTr("Toggle panes") + "   F5"
                        onClicked: {
                            if (win.focused) win.focused = false
                            else if (win.compact) win.showRail = !win.showRail
                            else win.focused = true
                        }
                    }
                    Tool { visible: win.reading && win.trail.length > 1; glyph: "left"; hint: qsTr("Back") + "   Alt+Left"
                        enabled: win.navigating && win.visit > 0; onClicked: win.travel(-1) }
                    Tool { visible: win.reading && win.trail.length > 1; glyph: "right"; hint: qsTr("Forward") + "   Alt+Right"
                        enabled: win.navigating && win.visit + 1 < win.trail.length; onClicked: win.travel(1) }
                    Tool { visible: !win.capture && win.reading && (!win.showRail || win.focused || (win.side && win.width < 1300))
                        glyph: "apps"; hint: qsTr("App navigator") + "   Ctrl+Shift+A"
                        onClicked: win.available ? navigator.showApps() : navigator.showBooks() }
                    Caption {
                        Layout.fillWidth: true; color: win.muted; font.pixelSize: 14
                        text: backend.editing ? (win.previewNote ? qsTr("Preview") : win.rich ? qsTr("Rich text")
                              : win.writingMode === "outline" ? qsTr("Outline") : qsTr("Source editor"))
                              : [backend.notebookName, win.note.collection].filter(Boolean).join(" / ")
                    }
                    Tool { visible: win.reading; glyph: "agenda"; hint: qsTr("Command palette") + "   Ctrl+Shift+P"; onClicked: win.pick("commands") }
                    Tool { visible: !win.capture && !backend.splitEditing && (win.hasNote || backend.editing)
                            && (parent.width > 430 || !win.reading || win.trail.length < 2)
                        glyph: "split"; hint: qsTr("Split view") + "   Ctrl+Shift+S"
                        ink: win.side?.blocks ? win.mint : win.muted
                        enabled: win.available; onClicked: win.togglePanel("split") }
                    Tool { visible: win.reading && win.hasNote && !backend.splitEditing; glyph: "link"; hint: qsTr("References and backlinks") + "   Ctrl+Shift+L"
                        onClicked: win.togglePanel("connections") }
                    Tool { visible: win.reading && parent.width > 525; glyph: "refresh"; hint: qsTr("Refresh") + "   Ctrl+R"; onClicked: backend.refresh() }
                    Tool { visible: win.reading && win.hasNote && parent.width > 440; glyph: "folder"
                        hint: (win.note.topic ? qsTr("Link documents") : qsTr("Topics")) + "   Ctrl+T"
                        ink: win.note.topics?.length ? win.mint : win.muted
                        onClicked: win.pick("membership") }
                    Tool { visible: win.reading && win.hasNote && parent.width > 500; glyph: "favorites"; hint: qsTr("Favorite")
                        ink: win.note.favorite ? win.gold : win.muted; onClicked: backend.action("favorite", 0) }
                    Tool { visible: win.reading && win.hasNote && parent.width > 580; glyph: "pin"; hint: qsTr("Pin")
                        ink: win.note.pin ? win.mint : win.muted; onClicked: backend.action("pin", 0) }
                    Tool { visible: win.reading && win.hasNote && !win.capture; objectName: "moreNote"
                        glyph: "more"; hint: qsTr("Note actions") + "   Shift+F10"
                        enabled: win.canSwitch && win.navigating
                        onClicked: win.showActions(win.note, mapToItem(win.contentItem, 0, height)) }
                    Tool { visible: win.reading && win.hasNote && !win.capture && !win.note.protected; objectName: "deleteNote"
                        glyph: "trash"; hint: qsTr("Delete note") + "   Ctrl+Del"
                        enabled: win.canSwitch && win.navigating; onClicked: trash.confirm() }
                    Tool { visible: win.reading && win.hasNote; text: qsTr("Edit"); glyph: "edit"
                        edge: win.edge; ink: win.ink; hint: text + "   Ctrl+E"; onClicked: win.begin(false) }
                    Tool { visible: backend.editing && !win.previewNote && win.writingMode !== "outline" && !splitDraft.typing
                        glyph: "search"; hint: qsTr("Find in document") + "   Ctrl+F"
                        ink: finder.visible ? win.mint : win.muted
                        onClicked: finder.visible ? finder.close() : finder.open(false) }
                    Tool { visible: backend.editing; glyph: win.previewNote ? "edit" : "journal"
                        hint: (win.previewNote ? qsTr("Edit") : qsTr("Preview")) + "   Ctrl+P"
                        ink: win.mint; enabled: !backend.busy; onClicked: win.togglePreview() }
                    Tool { visible: backend.editing; text: qsTr("Cancel"); onClicked: win.cancel() }
                    Primary {
                        objectName: "save"
                        visible: backend.editing; text: backend.conflict || win.recoveredDraft ? qsTr("Save as copy") : qsTr("Save")
                        enabled: win.canSave; hint: text + "   Ctrl+S"; onClicked: win.save()
                    }
                }
                Rule {}
                FindBar {
                    id: finder
                    objectName: "findBar"
                    Layout.fillWidth: true
                    host: win; adapter: backend; field: win.activeField
                }
                ListView {
                    visible: win.tabs.length > 0; orientation: ListView.Horizontal; spacing: 4; clip: true
                    enabled: win.reading; Layout.fillWidth: true; Layout.preferredHeight: 38
                    model: win.tabs
                    delegate: Row {
                        required property int modelData
                        Tool { text: (backend.state.library || []).find(n => n.id === modelData)?.title || ""
                            fill: modelData === win.note.id ? win.chosen : "transparent"
                            ink: modelData === win.note.id ? win.mint : win.muted
                            onClicked: win.openNote(modelData) }
                        Tool { glyph: "close"; hint: qsTr("Close tab"); onClicked: win.tabs = win.tabs.filter(id => id !== modelData) }
                    }
                }
                Caption {
                    Layout.fillWidth: true; visible: !!backend.error || win.recoveredDraft
                    text: backend.error || qsTr("Recovered an unsaved draft. Save a copy to keep it.")
                    padding: 16; color: win.gold; wrapMode: Text.Wrap; elide: Text.ElideNone
                }
                Item {
                    Layout.fillHeight: true; Layout.fillWidth: true
                    ColumnLayout {
                        visible: win.reading && !win.hasNote
                        anchors.centerIn: parent; width: Math.min(parent.width - 50, 420); spacing: 15
                        Image { Layout.fillWidth: true; Layout.preferredHeight: Math.min(188, parent.parent.height * 0.35)
                            source: "qrc:/threads.webp"; fillMode: Image.PreserveAspectFit }
                        Caption { Layout.alignment: Qt.AlignHCenter; font.family: win.displayFace; font.pixelSize: 29
                            text: !backend.state.section ? qsTr("Opening notebook") : win.section === "all" && !search.text
                                ? qsTr("Your notebook") : win.section === "follow-ups" && !search.text
                                ? qsTr("No open follow-up") : qsTr("No matching notes") }
                        Primary { Layout.alignment: Qt.AlignHCenter; Layout.topMargin: 8; enabled: win.available
                            readonly property bool crm: win.section === "pipeline" || win.section === "follow-ups"
                            text: crm ? qsTr("New opportunity") : win.section === "contacts" ? qsTr("New contact") : qsTr("New note"); glyph: "plus"
                            onClicked: crm ? pipelineForm.start("opportunity", null)
                                : win.section === "contacts" ? pipelineForm.start("person", null) : win.begin(true) }
                    }
                    ListView {
                        id: reader
                        keyNavigationEnabled: false
                        objectName: "noteReader"
                        // Do not scroll past a tall opportunity header to select the first body block.
                        currentIndex: -1
                        visible: (win.reading && win.hasNote) || !!win.previewNote
                        anchors.fill: parent; clip: true
                        readonly property real measure: Math.min(win.writingWidth, width * 0.87)
                        property int noteId: 0
                        model: win.visibleBlocks(win.note.blocks || [], win.folded)
                        ScrollBar.vertical: ScrollBar {}
                        bottomMargin: 44
                        header: Item {
                            width: reader.width; height: hero.height + 60 + (pipelineInfo.visible ? pipelineInfo.height + 16 : 0)
                            onHeightChanged: if (pipelineInfo.visible && !win.highlightedBlock && !win.destination)
                                Qt.callLater(reader.positionViewAtBeginning)
                            RowLayout {
                                id: hero
                                y: 32; anchors.horizontalCenter: parent.horizontalCenter
                                width: reader.measure; spacing: 5
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 12
                                    RowLayout {
                                        Rectangle { implicitWidth: 21; implicitHeight: 2; color: win.gold }
                                        Fine { text: win.note.card ? win.cardLabel(win.note.card.kind) + "  #" + win.note.id
                                                : win.note.opportunity ? qsTr("Opportunity") : win.note.action ? qsTr("Follow-up")
                                                : win.note.topic ? qsTr("Topic page") : win.note.total ? qsTr("CHECKLIST") : win.note.date ? qsTr("EVENT") : qsTr("NOTE")
                                            color: win.gold; font.letterSpacing: 1.6 }
                                    }
                                    Caption {
                                        objectName: "readingTitle"
                                        Layout.fillWidth: true; text: win.note.title || ""
                                        wrapMode: Text.Wrap; elide: Text.ElideNone
                                        font.family: win.displayFace; font.pixelSize: Math.min(45, Math.max(30, reader.width / 20))
                                        font.weight: Font.DemiBold; font.letterSpacing: -1.3
                                    }
                                    Fine {
                                        Layout.fillWidth: true
                                        text: win.previewNote ? qsTr("Preview") : win.note.action ? win.actionLabel(win.note.action)
                                            : win.note.date ? win.note.date + "  " + win.note.time
                                            : win.note.tags || qsTr("Revision %1").arg(win.note.revision || 0)
                                    }
                                    RowLayout {
                                        visible: !!win.note.total; spacing: 10
                                        Rectangle {
                                            implicitHeight: 5; implicitWidth: Math.min(110, reader.width / 6)
                                            color: win.edge; radius: 2
                                            Rectangle { height: parent.height; radius: 2; color: win.mint
                                                width: win.note.total ? parent.width * win.note.done / win.note.total : 0 }
                                        }
                                        Fine { color: win.mint; text: qsTr("%1 of %2 complete").arg(win.note.done || 0).arg(win.note.total || 0) }
                                    }
                                }
                                Image {
                                    visible: reader.width > 515 && !pipelineInfo.visible
                                    source: "qrc:/threads.webp"; fillMode: Image.PreserveAspectFit
                                    Layout.preferredWidth: reader.measure * 0.4; Layout.preferredHeight: reader.measure * 0.24
                                }
                            }
                            PipelineSummary {
                                id: pipelineInfo
                                y: hero.y + hero.height + 16
                                width: reader.measure; anchors.horizontalCenter: parent.horizontalCenter
                                host: win; adapter: backend; editor: pipelineForm
                                onShowProject: key => recordBook.showRecord(key)
                                onReschedule: row => board.edit(row)
                            }
                            Rectangle { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom
                                color: win.edge; width: reader.measure; height: 1 }
                        }
                        footer: Column {
                            width: reader.measure
                            x: (reader.width - width) / 2
                            spacing: 4
                            visible: win.reading && (!!win.note.topic || !!win.note.topics?.length)
                            topPadding: 24
                            RowLayout {
                                width: parent.width
                                Caption { Layout.fillWidth: true; text: win.note.topic ? qsTr("Linked documents") : qsTr("Topics")
                                    font.family: win.displayFace; font.pixelSize: 21 }
                                Tool { glyph: "plus"; text: win.note.topic ? qsTr("Link documents") : qsTr("Topics")
                                    ink: win.mint; onClicked: win.pick("membership") }
                            }
                            Repeater {
                                model: win.note.topic ? win.note.members || [] :
                                    (backend.state.topics || []).filter(t => win.note.topics?.includes(t.id))
                                Tool {
                                    required property var modelData
                                    text: modelData.title; glyph: win.note.topic ? "all" : "journal"; ink: win.mint
                                    onClicked: win.note.topic ? backend.browse("topic/" + win.note.id, "", modelData.id)
                                                              : win.go("topic/" + modelData.id)
                                }
                            }
                        }
                        delegate: Item {
                            id: block
                            required property var modelData
                            readonly property bool check: modelData.kind === "check"
                            readonly property bool heading: modelData.kind === "heading"
                            readonly property bool quote: modelData.region === "quote"
                            readonly property bool code: modelData.region === "src"
                            readonly property bool label: code && modelData.edge === "open"
                            readonly property bool divider: !!modelData.rule
                            readonly property bool table: !!modelData.cells || !!modelData.tableRule
                            readonly property var runs: modelData.runs || []
                            width: reader.width
                            height: table ? tableLine.implicitHeight : divider ? 28 : modelData.edge && !label ? 9
                                : Math.max(check ? 43 : 25, blockText.implicitHeight + (heading ? 36 : label ? 14 : code ? 1 : 6))
                            Rectangle {
                                visible: win.reading && win.highlightedBlock === block.modelData.id
                                anchors.centerIn: parent; width: reader.measure + 12; height: parent.height
                                color: win.chosen; radius: 4
                            }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                enabled: win.reading && win.available && !block.divider && !block.modelData.tableRule
                                    && !block.modelData.edge && !!block.modelData.text.trim()
                                onTapped: eventPoint => {
                                    const point = block.mapToItem(win.contentItem, eventPoint.position)
                                    passage.show(block.modelData, point)
                                }
                            }
                            Rectangle {
                                visible: block.divider || block.code || block.quote
                                objectName: block.divider ? "sectionRule" : ""
                                anchors.centerIn: parent
                                width: reader.measure; height: block.divider ? 1 : parent.height
                                color: block.divider ? win.edge : block.quote ? Qt.alpha(win.mint, 0.055) : win.panel
                                Rectangle {
                                    visible: block.quote; width: 3; height: parent.height
                                    anchors.left: parent.left; color: win.mint
                                }
                            }
                            Basic.AbstractButton {
                                visible: block.check; anchors.fill: parent; enabled: win.available && win.reading
                                objectName: block.check ? "checkbox:" + block.modelData.id : ""
                                Accessible.role: Accessible.CheckBox
                                Accessible.checked: !!block.modelData.checked
                                Accessible.onToggleAction: backend.action("check", block.modelData.id)
                                Accessible.name: block.modelData.text
                                onClicked: backend.action("check", block.modelData.id)
                            }
                            Tool {
                                visible: block.heading
                                width: 26; height: 32
                                x: Math.max(0, (reader.width - reader.measure) / 2 - width)
                                anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 7
                                glyph: win.folded[block.modelData.id] ? "right" : "down"
                                hint: qsTr("Fold or expand section")
                                objectName: block.heading ? "foldHeading" : ""
                                onClicked: {
                                    const key = block.modelData.id
                                    const next = Object.assign({}, win.folded)
                                    next[key] = !next[key]
                                    win.folded = next
                                }
                            }
                            TableLine {
                                id: tableLine
                                dataRow: block.modelData
                                width: reader.measure
                                anchors.horizontalCenter: parent.horizontalCenter
                            }
                            RowLayout {
                                visible: !block.table && !block.divider && (!block.modelData.edge || block.label)
                                width: reader.measure - (block.quote ? 48 : block.code ? 32 : 0)
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: block.heading ? 7 : 0
                                spacing: 13
                                Rectangle {
                                    visible: block.check; implicitWidth: 19; implicitHeight: 19; radius: 4
                                    color: block.modelData.checked ? win.mint : "transparent"
                                    border.color: block.modelData.checked ? win.mint : win.muted
                                    Glyph { anchors.centerIn: parent; name: "check"; visible: !!block.modelData.checked; ink: win.paper; size: 16 }
                                }
                                Tool {
                                    visible: block.check && win.reading && !!block.modelData.date
                                    text: block.modelData.date || ""; ink: win.mint; hint: qsTr("Schedule task")
                                    onClicked: win.planItem(block.modelData)
                                }
                                RunText {
                                    id: blockText
                                    objectName: block.label ? "codeLanguage" : block.quote ? "quotation" : runs.length ? "formattedBlock" : ""
                                    Layout.fillWidth: true
                                    runs: block.table ? [] : block.runs
                                    fallback: block.label ? (block.modelData.language || qsTr("Code")).toUpperCase() : block.modelData.text
                                    font.family: block.heading ? win.displayFace : block.code ? win.mono : win.proseFace
                                    font.pixelSize: block.label ? 13 : win.writingSize + (block.heading ? (block.modelData.depth === 1 ? 6 : 3) : block.code ? -1 : 0)
                                    font.italic: block.quote
                                    font.weight: block.heading ? Font.DemiBold : Font.Medium
                                    font.strikeout: !!block.modelData.checked
                                    color: block.label ? win.mint : block.modelData.checked ? win.muted : win.ink
                                    lineHeight: win.leading / 100
                                }
                            }
                        }
                    }
                    ColumnLayout {
                        visible: backend.editing && !win.previewNote
                        anchors.centerIn: parent; width: reader.measure
                        height: parent.height - (finder.visible ? 24 : 48)
                        spacing: finder.visible ? 10 : 18
                        Basic.TextField {
                            id: titleField
                            visible: !finder.visible || win.height >= 580
                            Accessible.name: qsTr("Title")
                            onTextChanged: win.scheduleDraft()
                            objectName: "titleField"
                            Layout.fillWidth: true; placeholderText: qsTr("Untitled note")
                            readOnly: backend.busy; color: win.ink; placeholderTextColor: win.muted
                            font.family: win.displayFace; font.pixelSize: 32; font.weight: Font.DemiBold
                            background: Item {}
                            padding: 0
                            onAccepted: win.writingMode === "outline" ? outline.focusHeading() : win.activeField.forceActiveFocus()
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 4; enabled: !backend.busy
                            Repeater {
                                model: [qsTr("Source"), qsTr("Rich text"), qsTr("Outline")]
                                Tool {
                                    required property int index
                                    required property string modelData
                                    readonly property string mode: ["source", "rich", "outline"][index]
                                    text: modelData; hint: text + "   Ctrl+" + (index + 1)
                                    ink: win.writingMode === mode ? win.mint : win.muted
                                    fill: win.writingMode === mode ? win.chosen : "transparent"
                                    enabled: win.writingMode !== mode || win.writingMode === "source"
                                    opacity: 1
                                    onClicked: win.changeMode(mode)
                                }
                            }
                            Item { Layout.fillWidth: true }
                            Tool { text: "Aa"; hint: qsTr("Writing preferences") + "   Ctrl+,"
                                ink: win.mint; onClicked: preferences.open() }
                        }
                        RowLayout {
                            spacing: 2; visible: win.writingMode !== "outline" && !finder.visible
                            enabled: win.formatting || headingMenu.visible
                            Tool {
                                id: headingButton
                                objectName: "headingButton"
                                visible: win.rich; enabled: level >= 0
                                property int level: -1
                                text: level > 0 ? "H" + level : "H"
                                ink: level > 0 ? win.mint : win.muted
                                hint: qsTr("Heading level")
                                onClicked: headingMenu.open()
                                Popup {
                                    id: headingMenu
                                    objectName: "headingMenu"
                                    y: headingButton.height
                                    modal: true; focus: true; padding: 6
                                    background: Rectangle { color: win.panel; border.color: win.edge; radius: win.rounding }
                                    onClosed: richField.forceActiveFocus()
                                    contentItem: ColumnLayout {
                                        spacing: 1
                                        Repeater {
                                            model: 4
                                            Tool {
                                                required property int index
                                                objectName: "level" + index
                                                Layout.fillWidth: true
                                                text: index ? qsTr("Heading %1").arg(index) : qsTr("Paragraph")
                                                hint: text + "   Ctrl+Alt+" + index
                                                ink: index === headingButton.level ? win.mint : win.ink
                                                onClicked: { headingMenu.close(); win.setHeading(index) }
                                            }
                                        }
                                    }
                                }
                            }
                            Tool { text: "B"; font.bold: true; hint: qsTr("Bold") + "   Ctrl+B"; onClicked: win.formatSelection("*") }
                            Tool { text: "I"; font.italic: true; hint: qsTr("Italic") + "   Ctrl+I"; onClicked: win.formatSelection("/") }
                            Tool { text: "S"; font.strikeout: true; hint: qsTr("Strike through"); onClicked: win.formatSelection("+") }
                            Tool { text: "</>"; hint: qsTr("Code"); onClicked: win.formatSelection("=") }
                            Tool { visible: win.rich; glyph: "lists"; hint: qsTr("Add or toggle task") + "   Ctrl+Return"
                                onClicked: richField.toggleTask(richField.cursorPosition) }
                            Tool { glyph: "link"; ink: win.mint; text: reader.measure > 460 ? qsTr("Insert link") : ""
                                hint: qsTr("Insert link") + "   Ctrl+K"
                                onClicked: win.formatSelection("link") }
                            Tool { glyph: "all"; hint: qsTr("Link note") + "   Ctrl+Shift+K"
                                onClicked: win.pick("wiki") }
                        }
                        ScrollView {
                            id: sourceScroll
                            objectName: "sourceScroll"
                            visible: win.writingMode === "source"
                            Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                            WritingField {
                                id: bodyField
                                host: win; adapter: backend; viewport: sourceScroll
                                objectName: "bodyField"
                                Accessible.name: qsTr("Source editor")
                                property string rawText: ""
                                onTextChanged: {
                                    const text = backend.raw(textDocument)
                                    if (text === rawText) return
                                    rawText = text
                                    if (win.rowIds.length && !win.movingRows &&
                                        (win.writingMode === "source" || rawText.split("\n").length !== win.rowIds.length))
                                        win.rowIds = []
                                    win.scheduleDraft()
                                }
                                placeholderText: qsTr("Start writing. Use * for a heading or - [ ] for a task.")
                                placeholderTextColor: win.muted
                            }
                        }
                        ScrollView {
                            id: richScroll
                            objectName: "richScroll"
                            visible: win.rich
                            Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                            RichField {
                                id: richField
                                host: win; adapter: backend; viewport: richScroll
                                sourceField: bodyField; projecting: win.rich; interactive: win.formatting
                                objectName: "richField"
                                onHeadingChanged: headingButton.level = heading
                            }
                        }
                        OutlineEditor {
                            id: outline
                            host: win
                            sourceText: bodyField.rawText
                            visible: win.writingMode === "outline"
                            enabled: !backend.busy
                            Layout.fillWidth: true; Layout.fillHeight: true
                            onReplaced: text => win.replaceOutline(text)
                            onRenamed: text => bodyField.text = text
                            onReordered: (first, middle, last) => {
                                const ids = win.rowIds
                                if (ids.length) win.rowIds = ids.slice(0, first).concat(ids.slice(middle, last),
                                    ids.slice(first, middle), ids.slice(last))
                            }
                        }
                    }
                }
                Rule {}
                RowLayout {
                    id: statusLine
                    Layout.fillWidth: true; Layout.preferredHeight: 39; Layout.leftMargin: 20; Layout.rightMargin: 20
                    Rectangle { implicitWidth: 7; implicitHeight: 7; radius: 4; color: win.dirty || backend.error ? win.gold : win.mint }
                    Fine { Layout.fillWidth: true; text: backend.error ? qsTr("Attention") : backend.busy ? qsTr("Working")
                            : win.dirty ? (win.draftSaved ? qsTr("Draft saved") : qsTr("Modified"))
                            : backend.editing && win.creating ? qsTr("New note") : backend.encrypted ? qsTr("Encrypted") : qsTr("Local notebook") }
                    Fine {
                        objectName: "wordCount"
                        visible: !!win.stats
                        text: qsTr("%Ln words", "", win.stats?.words || 0)
                        color: win.muted
                        ToolTip.text: qsTr("%Ln characters", "", win.stats?.characters || 0)
                        ToolTip.visible: countHover.hovered
                        HoverHandler { id: countHover }
                    }
                    Fine { visible: !!win.stats && statusLine.width > 600
                        text: qsTr("%Ln characters", "", win.stats?.characters || 0); leftPadding: 10 }
                    Fine { visible: !!win.stats?.minutes && statusLine.width > 320
                        text: qsTr("%1 min read").arg(win.stats?.minutes || 0); leftPadding: 10 }
                    Fine { visible: win.hasNote && !win.previewNote && !(backend.editing && win.creating) && statusLine.width > 440
                        leftPadding: 10
                        text: qsTr("Revision %1").arg(win.note.revision || 0) }
                }
            }
        }
        Rectangle {
            id: referencePane
            objectName: "referencePane"
            visible: !!win.side; color: win.panel
            SplitView.preferredWidth: 370; SplitView.minimumWidth: 280; SplitView.maximumWidth: win.width * 0.45
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 16
                RowLayout {
                    Caption { Layout.fillWidth: true; font.pixelSize: 18; font.family: win.displayFace
                        text: backend.splitEditing ? qsTr("Split editor") : win.side?.timeline ? qsTr("Document history") : win.side?.title || qsTr("References and backlinks") }
                    Tool { visible: !!win.side?.blocks && !win.side?.past && !backend.splitEditing
                        objectName: "editSplit"; glyph: "edit"; hint: qsTr("Split editor") + "   Ctrl+Shift+E"
                        enabled: !backend.busy; onClicked: splitDraft.start(win.side) }
                    Tool { visible: !!win.side?.past; glyph: "agenda"; hint: qsTr("Document history")
                        enabled: win.reading; onClicked: backend.command("timeline", {id: win.side.id}) }
                    Tool { glyph: "close"; hint: qsTr("Close panel")
                        onClicked: { if (backend.splitEditing) splitDraft.cancel(false); else win.side = null } }
                }
                Rule {}
                SplitDraft {
                    id: splitDraft
                    host: win; adapter: backend
                    Layout.fillWidth: true; Layout.fillHeight: true
                }
                ListView {
                    id: referenceList
                    keyNavigationEnabled: false
                    visible: !backend.splitEditing
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                    ScrollBar.vertical: ScrollBar {}
                    model: win.side?.blocks || win.side?.timeline || (win.side ? [{heading: qsTr("References")}].concat(
                        win.side.references, [{heading: qsTr("Linked documents")}], win.side.outgoing,
                        [{heading: qsTr("Backlinks")}], win.side.backlinks,
                        win.side.mentions?.length ? [{heading: qsTr("Unlinked mentions")}].concat(win.side.mentions) : []) : [])
                    delegate: Basic.AbstractButton {
                        id: referenceRow
                        required property var modelData
                        width: referenceList.width; padding: modelData.cells || modelData.tableRule ? 0 : 6
                        enabled: !!win.side?.blocks || (!!modelData.title && (win.reading || !!modelData.url))
                        onClicked: {
                            if (win.side.blocks) return
                            if (win.side.timeline) backend.command("past", {basis: modelData.revision, id: modelData.id})
                            else if (modelData.url) backend.openLink(modelData.url)
                            else win.openNote(modelData.id, modelData.block || 0)
                        }
                        ToolTip.visible: hovered && !!modelData.url
                        ToolTip.text: modelData.url || ""
                        contentItem: ColumnLayout {
                            spacing: 4
                            TableLine {
                                dataRow: referenceRow.modelData
                                Layout.fillWidth: true
                            }
                            RunText {
                                Layout.fillWidth: true
                                visible: !referenceRow.modelData.cells && !referenceRow.modelData.tableRule
                                runs: referenceRow.modelData.runs || []
                                fallback: win.side?.timeline ? qsTr("Revision %1").arg(referenceRow.modelData.revision || 0)
                                    + "   " + referenceRow.modelData.title
                                    : referenceRow.modelData.heading || referenceRow.modelData.title || referenceRow.modelData.text || ""
                                font.pixelSize: referenceRow.modelData.heading || referenceRow.modelData.depth ? 19 : 15
                                color: referenceRow.modelData.title ? win.mint : win.ink
                            }
                            Caption {
                                Layout.fillWidth: true; visible: !!text
                                objectName: text ? "backlinkContext" : ""
                                text: referenceRow.modelData.context || (referenceRow.modelData.relationship ? qsTr("Linked record")
                                    : referenceRow.modelData.membership ? qsTr("Topic membership") : "")
                                wrapMode: Text.Wrap; maximumLineCount: 4; color: win.muted; font.pixelSize: 14
                            }
                        }
                    }
                }
            }
        }
    }
    ToolTip { id: exported; timeout: 2500; anchors.centerIn: Overlay.overlay }
    Popup {
        id: layouts
        objectName: "workspaces"
        anchors.centerIn: Overlay.overlay; modal: true; focus: true; padding: 20
        width: Math.min(520, win.width - 40)
        property var names: []
        property string removing: ""
        property bool failed: false
        function reload(): void {
            names = backend.layoutNames()
            removing = ""
            layoutName.clear()
        }
        function store(): void {
            if (!saveLayout.enabled) return
            failed = !backend.rememberWorkspace(win.tabs, win.side?.blocks && !win.side.past ? win.side.id : 0,
                panes.saveState(), win.focused, layoutName.text.trim())
            if (!failed) reload()
        }
        onOpened: { failed = false; reload(); layoutName.forceActiveFocus() }
        background: Rectangle { color: win.panel; border.color: win.edge; radius: win.rounding }
        contentItem: ColumnLayout {
            LayoutMirroring.enabled: win.rtl; LayoutMirroring.childrenInherit: true
            spacing: 12
            RowLayout {
                Caption { Layout.fillWidth: true; text: qsTr("Workspaces"); font.pixelSize: 23; font.family: win.displayFace }
                Tool { glyph: "close"; hint: qsTr("Close panel"); onClicked: layouts.close() }
            }
            RowLayout {
                Basic.TextField {
                    id: layoutName
                    objectName: "layoutName"
                    Layout.fillWidth: true; color: win.ink; padding: 10; maximumLength: 64
                    placeholderText: qsTr("New workspace name"); placeholderTextColor: win.muted
                    Accessible.name: placeholderText
                    background: Rectangle { color: win.paper; radius: win.rounding; border.color: layoutName.activeFocus ? win.mint : win.edge }
                    onAccepted: layouts.store()
                }
                Primary { id: saveLayout; text: qsTr("Save"); onClicked: layouts.store()
                    enabled: win.layoutReady && !!layoutName.text.trim() && !layouts.names.includes(layoutName.text.trim()) }
            }
            Fine { visible: layouts.failed; text: qsTr("Could not save workspace settings."); color: win.gold }
            ListView {
                id: savedLayouts
                keyNavigationEnabled: false
                Layout.fillWidth: true; Layout.preferredHeight: Math.min(count * 46, win.height * 0.44)
                clip: true; model: layouts.names
                ScrollBar.vertical: ScrollBar {}
                delegate: RowLayout {
                    id: saved
                    required property string modelData
                    width: savedLayouts.width - 8; height: 46
                    Basic.AbstractButton {
                        Layout.fillWidth: true; Layout.fillHeight: true; enabled: win.layoutReady
                        objectName: "openLayout:" + saved.modelData
                        contentItem: Caption { text: saved.modelData; color: win.mint; verticalAlignment: Text.AlignVCenter }
                        onClicked: {
                            if (!backend.workspace(saved.modelData).tabs) { layouts.reload(); return }
                            layouts.close()
                            win.restoreWorkspace(saved.modelData)
                        }
                    }
                    Tool {
                        readonly property bool asking: layouts.removing === saved.modelData
                        glyph: "close"; hint: qsTr("Remove workspace")
                        text: asking ? qsTr("Remove workspace") : ""
                        ink: asking ? win.gold : win.muted
                        onClicked: {
                            if (!asking) layouts.removing = saved.modelData
                            else {
                                layouts.failed = !backend.forgetLayout(saved.modelData)
                                layouts.reload()
                            }
                        }
                    }
                }
            }
        }
    }
    function planItem(row): void {
        board.edit({id: note.id, revision: note.revision, block: row.id, title: row.text, date: row.date, done: row.checked})
    }
    ToolTip { id: missingPassage; text: qsTr("Passage no longer present"); timeout: 3500; anchors.centerIn: Overlay.overlay }
    Popup {
        id: passage
        objectName: "passageMenu"
        property var blockRow: ({})
        property string reference: ""
        property int sourceId: 0
        modal: true; focus: true; padding: 8
        function show(row, point): void {
            blockRow = row
            sourceId = win.note.id
            const label = win.note.title.replace(/\[/g, "(").replace(/\]/g, ")")
            reference = "[[hypo:" + sourceId + "#" + row.id + "][" + label + "]]"
            x = Math.max(4, Math.min(win.width - width - 4, point.x))
            y = Math.max(4, Math.min(win.height - height - 4, point.y))
            open()
        }
        background: Rectangle { color: win.panel; border.color: win.edge; radius: win.rounding }
        contentItem: ColumnLayout {
            LayoutMirroring.enabled: win.rtl; LayoutMirroring.childrenInherit: true
            enabled: win.reading && win.available && passage.sourceId === win.note.id
            Tool { text: qsTr("Copy block link"); glyph: "link"; objectName: "copyBlock"
                onClicked: { backend.copyReference(passage.reference); passage.close() } }
            Tool { text: qsTr("Annotate passage"); glyph: "edit"; objectName: "annotate"
                onClicked: { passage.close(); win.startDraft(true, passage.reference) } }
            Tool { text: qsTr("Schedule task"); glyph: "calendar"; visible: passage.blockRow.kind === "check"
                objectName: "planItem"; onClicked: { passage.close(); win.planItem(passage.blockRow) } }
        }
    }
    NoteActions { id: actions; host: win; adapter: backend; onChosen: key => win.currentAction(key) }
    NoteDetails { id: details; host: win; adapter: backend }
    NotebookSearch { id: bookSearch; host: win; adapter: backend }
    CalendarBoard { id: board; host: win; adapter: backend; onTrashNote: row => trash.confirm(row) }
    DayPlan { id: dayPlan; host: win; adapter: backend; calendar: board }
    Dashboard { id: dashboard; host: win; adapter: backend }
    ProjectPlan { id: projects; host: win; adapter: backend; editor: recordBook }
    GuestAccess { id: guests; host: win; adapter: backend }
    Applications { id: apps; host: win; adapter: backend; editor: recordBook }
    RequestInbox { id: inbox; host: win; adapter: backend; editor: recordBook }
    Correspondence { id: mail; host: win; adapter: backend }
    DropArea {
        anchors.fill: parent
        enabled: win.navigating && win.canSwitch
        onEntered: drag => { drag.accepted = drag.hasUrls && drag.urls.every(u => !!backend.localMessage(u)) }
        onDropped: drop => { if (mail.files(drop.urls)) drop.acceptProposedAction() }
    }
    ReportStudio { id: studio; host: win; adapter: backend; reasons: dashboard.reasons }
    ReportBook { id: reports; host: win; adapter: backend; editor: recordBook
        onPublish: studio.open()
        onReview: key => inbox.showRequest(key) }
    RecordBook { id: recordBook; host: win; adapter: backend }
    DevelopmentLinks { id: development; host: win; adapter: backend }
    PipelineForm { id: pipelineForm; host: win; adapter: backend }
    Popup {
        id: graph
        objectName: "researchGraph"
        property var connections: ({})
        property int depth: 1
        property bool network: false
        Shortcut { sequence: "Alt+N"; enabled: graph.opened; onActivated: graph.network = !graph.network }
        Shortcut { sequence: "Alt+1"; enabled: graph.opened; onActivated: graph.depth = 1 }
        Shortcut { sequence: "Alt+2"; enabled: graph.opened; onActivated: graph.depth = 2 }
        Shortcut { sequence: "Alt+3"; enabled: graph.opened; onActivated: graph.depth = 3 }
        function matches(row): bool {
            const topic = topicFilter.currentValue || 0
            return (!topic || row.id === topic || row.topics?.includes(topic))
                && row.title.toLowerCase().includes(graphFilter.text.trim().toLowerCase())
        }
        onClosed: { graphFilter.clear(); topicFilter.currentIndex = 0; depth = 1; network = false }
        anchors.centerIn: Overlay.overlay
        width: Math.min(1000, win.width - 60); height: Math.min(590, win.height - 60)
        modal: true; focus: true; padding: 20
        background: Rectangle { color: win.paper; border.color: win.edge; radius: win.rounding }
        Overlay.modal: Rectangle { color: "#aa020812" }
        contentItem: ColumnLayout {
            LayoutMirroring.enabled: win.rtl; LayoutMirroring.childrenInherit: true
            spacing: 14
            RowLayout {
                Caption { Layout.fillWidth: true; text: qsTr("Local graph"); font.family: win.displayFace; font.pixelSize: 24 }
                Tool { text: qsTr("Network"); hint: text + "   Alt+N"; objectName: "networkToggle"
                    fill: graph.network ? win.chosen : win.panel; ink: graph.network ? win.mint : win.ink
                    onClicked: graph.network = !graph.network }
                Tool { glyph: "close"; hint: qsTr("Close panel"); onClicked: graph.close() }
            }
            RowLayout {
                Repeater {
                    model: [qsTr("Direct"), qsTr("2 hops"), qsTr("3 hops")]
                    Tool {
                        required property string modelData
                        required property int index
                        objectName: "depth" + (index + 1)
                        text: modelData; hint: modelData + "   Alt+" + (index + 1)
                        ink: graph.depth === index + 1 ? win.mint : win.muted
                        fill: graph.depth === index + 1 ? win.chosen : "transparent"
                        onClicked: graph.depth = index + 1
                    }
                }
                Basic.TextField {
                    id: graphFilter
                    objectName: "graphFilter"
                    Layout.fillWidth: true; padding: 9; font: win.font
                    color: win.ink; placeholderText: qsTr("Filter"); placeholderTextColor: win.muted
                    Accessible.name: placeholderText
                    background: Rectangle { color: win.panel; border.color: graphFilter.activeFocus ? win.mint : win.edge; radius: win.rounding }
                }
                ComboBox {
                    id: topicFilter
                    objectName: "graphTopic"
                    Layout.preferredWidth: Math.min(208, graph.width * 0.27)
                    model: [{title: qsTr("All topics"), id: 0}].concat(backend.state.topics || [])
                    textRole: "title"; valueRole: "id"; Accessible.name: qsTr("Topics")
                }
            }
            NetworkView {
                visible: graph.network
                Layout.fillWidth: true; Layout.fillHeight: true
                host: win; graph: graph; paths: routes.model
                onChosen: key => { graph.close(); win.openNote(key) }
            }
            Item {
                id: mapArea
                visible: !graph.network && graph.depth === 1
                Layout.fillWidth: true; Layout.fillHeight: true
                Rectangle {
                    id: centre
                    width: parent.width * 0.26; height: 76; anchors.centerIn: parent
                    color: win.chosen; radius: win.rounding; border.color: win.mint
                    Caption { anchors.centerIn: parent; width: parent.width-16; text: win.note.title || ""
                        color: win.mint; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 18; font.bold: true }
                }
                Repeater {
                    model: [graph.connections.backlinks || [], graph.connections.outgoing || []]
                    Column {
                        id: branch
                        required property int index
                        required property var modelData
                        width: mapArea.width * 0.3; x: index ? mapArea.width - width : 0
                        anchors.verticalCenter: parent.verticalCenter; spacing: 6
                        Fine { text: branch.index ? qsTr("Linked documents") : qsTr("Backlinks") }
                        ListView {
                            id: nodes
                            keyNavigationEnabled: false
                            width: branch.width; height: Math.min(mapArea.height - 40, Math.max(50, count * 50))
                            model: branch.modelData.filter(row => graph.matches(row))
                            ScrollBar.vertical: ScrollBar {}
                            Fine { visible: !nodes.count; anchors.centerIn: parent; text: qsTr("No matches") }
                            delegate: Basic.AbstractButton {
                                id: node
                                required property var modelData
                                width: nodes.width; height: 46; padding: 10
                                visible: y >= nodes.contentY - 1 && y + height <= nodes.contentY + nodes.height + 1
                                onClicked: { graph.close(); win.openNote(modelData.id) }
                                background: Rectangle { color: win.panel; border.color: node.hovered ? win.mint : win.edge; radius: win.rounding }
                                contentItem: Caption { text: node.modelData.title }
                                Rectangle {
                                    readonly property real dx: (branch.index ? -1 : 1) * (mapArea.width - centre.width - 2 * nodes.width) / 2
                                    readonly property real dy: mapArea.height/2 - branch.y - nodes.y - node.y + nodes.contentY - node.height/2
                                    x: branch.index ? 0 : node.width; y: node.height/2
                                    width: Math.hypot(dx, dy); height: 1; color: win.mint; opacity: 0.55
                                    transformOrigin: Item.Left; rotation: Math.atan2(dy, dx) * 180 / Math.PI
                                }
                            }
                        }
                    }
                }
            }
            ListView {
                id: routes
                keyNavigationEnabled: false
                objectName: "graphPaths"
                visible: !graph.network && graph.depth > 1
                Layout.fillWidth: true; Layout.fillHeight: true
                spacing: 8; clip: true
                ScrollBar.vertical: ScrollBar {}
                model: (graph.connections.paths || []).filter(row => row.steps.length <= graph.depth && graph.matches(row))
                Caption { visible: !routes.count; anchors.centerIn: parent; text: qsTr("No matches"); color: win.muted }
                delegate: RowLayout {
                    id: route
                    required property var modelData
                    width: routes.width - 12; height: 56
                    spacing: 6
                    Repeater {
                        model: route.modelData.steps
                        RowLayout {
                            id: step
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true; Layout.preferredWidth: 1
                            Caption {
                                Layout.fillWidth: true
                                text: step.modelData.title
                                color: step.index ? win.ink : win.muted
                                font.pixelSize: 14; maximumLineCount: 2; wrapMode: Text.Wrap
                            }
                            Glyph { name: !!step.modelData.out !== win.rtl ? "right" : "left"; ink: win.mint }
                        }
                    }
                    Basic.AbstractButton {
                        id: endpoint
                        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true; padding: 9
                        hoverEnabled: true
                        onClicked: { graph.close(); win.openNote(route.modelData.id) }
                        background: Rectangle {
                            color: endpoint.hovered ? win.chosen : win.panel
                            border.color: endpoint.visualFocus ? win.mint : win.edge; radius: win.rounding
                        }
                        contentItem: Caption {
                            text: route.modelData.title; color: route.modelData.topic ? win.gold : win.mint
                            verticalAlignment: Text.AlignVCenter
                            maximumLineCount: 2; wrapMode: Text.Wrap
                        }
                    }
                }
            }
            Fine { visible: (graph.network || graph.depth > 1) && !!graph.connections.limited; text: qsTr("Showing the first 250 neighbours") }
        }
    }
    Popup {
        id: picker
        objectName: "picker"
        property string mode: ""
        readonly property bool creatingTopic: mode === "topic"
        readonly property string prompt: mode === "recent" ? qsTr("Recent notes")
            : mode === "split" ? qsTr("Split view") : mode === "commands" ? qsTr("Command palette") : mode === "wiki" ? qsTr("Link note") : creatingTopic ? qsTr("New topic")
            : win.note.topic ? qsTr("Link documents") : qsTr("Topics")
        readonly property var choices: mode === "commands" ? win.commands.concat(backend.state.library || [])
            : mode === "recent" ? recent
            : (win.note.topic || mode === "wiki" || mode === "split" ? backend.state.library || [] : backend.state.topics || [])
        readonly property var recent: {
            if (mode !== "recent") return []
            const index = new Map((backend.state.library || []).map(row => [row.id, row]))
            const ids = new Set(win.trail.slice().reverse().map(entry => entry.id))
            return Array.from(ids).map(id => index.get(id)).filter(Boolean)
        }
        function linked(id: int): bool {
            return win.note.topic ? !!win.note.members?.some(m => m.id === id) : !!win.note.topics?.includes(id)
        }
        function choose(row): void {
            if (!win.available) return
            if ((mode === "commands" || mode === "recent") && row) {
                close()
                if (row.invoke) Qt.callLater(row.invoke)
                else win.openNote(row.id)
                return
            } else if (mode === "split" && row) {
                backend.command("split", {id: row.id})
            } else if (mode === "wiki" && row) {
                const label = row.title.replace(/\[/g, "(").replace(/\]/g, ")")
                const start = win.activeField.selectionStart
                if (win.rich) {
                    backend.mark(richField.textDocument, start, richField.selectionEnd, "wiki", "hypo:" + row.id, label, win.mint)
                } else {
                    const ref = "[[hypo:" + row.id + "][" + label + "]]"
                    backend.replaceSelection(bodyField.textDocument, start, bodyField.selectionEnd, ref)
                    bodyField.cursorPosition = start + ref.length
                }
                win.activeField.forceActiveFocus()
            } else if (creatingTopic) {
                if (!filterField.text.trim()) return
                search.clear()
                backend.command("topic", {name: filterField.text.trim()})
            } else if (row) {
                backend.command("membership", {target: row.id, targetRevision: row.revision})
            } else return
            close()
        }
        anchors.centerIn: Overlay.overlay; modal: true; focus: true; padding: 22
        width: Math.min(490, win.width - 48)
        onOpened: filterField.forceActiveFocus()
        Overlay.modal: Rectangle { color: Qt.alpha("#020b16", 0.6) }
        background: Rectangle { color: win.panel; border.color: win.edge; radius: win.rounding }
        contentItem: ColumnLayout {
            LayoutMirroring.enabled: win.rtl; LayoutMirroring.childrenInherit: true
            spacing: 12
            Caption { text: picker.prompt; font.family: win.displayFace; font.pixelSize: 23 }
            Basic.TextField {
                id: filterField
                objectName: "pickerField"
                Layout.fillWidth: true; color: win.ink; padding: 11; font: win.font
                placeholderText: picker.creatingTopic ? qsTr("Topic name") : qsTr("Filter")
                placeholderTextColor: win.muted
                background: Rectangle { color: win.paper; border.color: win.mint; radius: win.rounding }
                Keys.onDownPressed: options.incrementCurrentIndex()
                Keys.onUpPressed: options.decrementCurrentIndex()
                onAccepted: picker.choose(options.model[options.currentIndex])
            }
            ListView {
                id: options
                visible: !picker.creatingTopic
                clip: true; Layout.fillWidth: true
                Layout.preferredHeight: Math.min(Math.max(44, count * 44), win.height * 0.45)
                model: picker.choices.filter(row => (row.invoke || picker.mode === "split" || (picker.mode === "wiki" && win.creating) || row.id !== win.note.id) &&
                    row.title.toLowerCase().includes(filterField.text.toLowerCase()))
                onModelChanged: currentIndex = count ? 0 : -1
                ScrollBar.vertical: ScrollBar {}
                Caption { visible: !options.count; anchors.centerIn: parent; color: win.muted; text: qsTr("No matches") }
                delegate: Basic.AbstractButton {
                    id: option
                    required property var modelData
                    width: options.width; height: 44; padding: 10; hoverEnabled: true
                    background: Rectangle { radius: win.rounding; color: option.hovered || option.ListView.isCurrentItem ? win.chosen : "transparent" }
                    contentItem: RowLayout {
                        Glyph { name: picker.mode !== "membership" ? (option.modelData.invoke ? "right" : "all")
                            : picker.linked(option.modelData.id) ? "check" : "plus"; ink: win.mint }
                        Caption { Layout.fillWidth: true; text: option.modelData.title }
                    }
                    onClicked: picker.choose(modelData)
                }
            }
            RowLayout {
                Tool { visible: picker.mode === "membership"; text: qsTr("New topic"); glyph: "plus"; ink: win.mint
                    onClicked: { picker.mode = "topic"; filterField.forceActiveFocus() } }
                Item { Layout.fillWidth: true }
                Tool { text: qsTr("Cancel"); onClicked: picker.close() }
                Primary { visible: picker.creatingTopic; text: qsTr("Create topic"); enabled: !!filterField.text.trim()
                    onClicked: picker.choose(null) }
            }
        }
    }
    Popup {
        id: localFile
        objectName: "localFile"
        property string path: ""
        anchors.centerIn: Overlay.overlay
        width: Math.min(520, win.width - 48)
        modal: true; focus: true; padding: 20
        background: Rectangle { color: win.panel; border.color: win.edge; radius: win.rounding }
        contentItem: ColumnLayout {
            spacing: 16
            Caption {
                Layout.fillWidth: true
                text: localFile.path; font.family: win.mono
                wrapMode: Text.Wrap; elide: Text.ElideNone
            }
            RowLayout {
                Tool { text: qsTr("Copy"); onClicked: { backend.copyReference(localFile.path); localFile.close() } }
                Item { Layout.fillWidth: true }
                Tool { text: qsTr("Cancel"); onClicked: localFile.close() }
                Primary {
                    objectName: "openLocalFile"
                    text: qsTr("Open file")
                    visible: localFile.path.startsWith("/") && !localFile.path.startsWith("//")
                    onClicked: { backend.openLocalDocument(localFile.path); localFile.close() }
                }
            }
        }
    }
    Popup {
        id: linkDialog
        objectName: "linkDialog"
        property int start: 0
        property int end: 0
        anchors.centerIn: Overlay.overlay
        width: Math.min(460, win.width - 48)
        modal: true; focus: true; padding: 24
        Overlay.modal: Rectangle { color: Qt.alpha("#020b16", 0.6) }
        onOpened: (address.text ? caption : address).forceActiveFocus()
        onClosed: win.activeField.forceActiveFocus()
        background: Rectangle { color: win.panel; border.color: win.edge; radius: win.rounding }
        function insert(): void {
            if (!addLink.enabled) return
            const url = address.text.trim(), label = caption.text.trim()
            const ref = label ? `[[${url}][${label}]]` : `[[${url}]]`
            if (win.rich) backend.mark(richField.textDocument, start, end, "link", url, label, win.mint)
            else {
                backend.replaceSelection(bodyField.textDocument, start, end, ref)
                bodyField.cursorPosition = start + ref.length
            }
            close()
        }
        contentItem: ColumnLayout {
            LayoutMirroring.enabled: win.rtl; LayoutMirroring.childrenInherit: true
            spacing: 12
            Caption { text: qsTr("Insert link"); font.family: win.displayFace; font.pixelSize: 23 }
            Caption { text: qsTr("Web address"); color: win.muted }
            Basic.TextField {
                id: address
                objectName: "address"
                Layout.fillWidth: true; padding: 11; color: win.ink; placeholderText: "https://"
                placeholderTextColor: win.muted
                background: Rectangle { color: win.paper; radius: win.rounding; border.color: address.activeFocus ? win.mint : win.edge }
                onAccepted: linkDialog.insert()
            }
            Caption { text: qsTr("Label (optional)"); color: win.muted }
            Basic.TextField {
                id: caption
                Layout.fillWidth: true; padding: 11; color: win.ink
                background: Rectangle { color: win.paper; radius: win.rounding; border.color: caption.activeFocus ? win.mint : win.edge }
                onAccepted: linkDialog.insert()
            }
            RowLayout {
                Layout.topMargin: 6
                Item { Layout.fillWidth: true }
                Tool { text: qsTr("Cancel"); onClicked: linkDialog.close() }
                Primary {
                    id: addLink
                    text: qsTr("Insert link")
                    enabled: backend.webAddress(address.text.trim()) && !/[[\]]/.test(caption.text)
                    onClicked: linkDialog.insert()
                }
            }
        }
    }
    Basic.Popup {
        id: trash
        objectName: "trash"
        property var target: null
        property var rows: []
        function confirm(row = win.note): void {
            if (!row.id || !win.canSwitch) return
            target = {id: row.id, revision: row.revision, title: row.title, repeat: row.repeat || row.appointment?.repeat}
            open()
        }
        function browse(): void {
            if (!win.canSwitch) return
            target = null
            open()
            backend.command("trash-list", {})
        }
        onClosed: { rows = []; target = null }
        anchors.centerIn: Overlay.overlay
        modal: true; focus: true; padding: 22
        width: target ? 480 : 620
        height: target ? contentItem.implicitHeight + 44 : Math.min(520, win.height - 42)
        Overlay.modal: Rectangle { color: "#aa020812" }
        background: Rectangle { color: win.paper; border.color: win.edge; radius: win.rounding }
        contentItem: ColumnLayout {
            spacing: 15
            LayoutMirroring.enabled: win.rtl; LayoutMirroring.childrenInherit: true
            RowLayout {
                Glyph { name: "trash"; ink: trash.target ? win.gold : win.mint; size: 22 }
                Caption { Layout.fillWidth: true; font.family: win.displayFace; font.pixelSize: 23
                    text: trash.target ? qsTr("Move to Trash?") : qsTr("Trash") + " / " + backend.notebookName }
                Tool { glyph: "close"; hint: qsTr("Close panel"); onClicked: trash.close() }
            }
            Caption { visible: !!trash.target; Layout.fillWidth: true; font.bold: true
                text: trash.target?.title || ""; wrapMode: Text.Wrap; maximumLineCount: 3 }
            Caption { visible: !!trash.target; Layout.fillWidth: true; color: win.muted; wrapMode: Text.Wrap
                text: trash.target?.repeat ? qsTr("This moves the note and the entire series to Trash. To skip one date, use This occurrence.")
                    : qsTr("The note and its reminders will leave your workspace. Restore it from Trash at any time.") }
            Caption { visible: !!text; Layout.fillWidth: true; color: win.gold; wrapMode: Text.Wrap; text: backend.error }
            RowLayout {
                visible: !!trash.target
                Item { Layout.fillWidth: true }
                Tool { text: qsTr("Cancel"); onClicked: trash.close() }
                Tool { objectName: "confirmTrash"; glyph: "trash"; text: qsTr("Move to Trash"); ink: win.gold
                    fill: Qt.alpha(win.gold, 0.12); enabled: win.canSwitch && !!trash.target
                    onClicked: backend.command("trash", {id: trash.target.id, revision: trash.target.revision}) }
            }
            ListView {
                id: binList
                keyNavigationEnabled: false
                visible: !trash.target
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 6
                model: trash.rows
                ScrollBar.vertical: ScrollBar {}
                Caption { anchors.centerIn: parent; color: win.muted; visible: !binList.count && !backend.error
                    text: backend.busy ? qsTr("Working") : qsTr("Trash is empty") }
                delegate: Rectangle {
                    id: discarded
                    required property var modelData
                    width: binList.width - 12; height: 62; radius: win.rounding; color: win.panel
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 10
                        Caption { Layout.fillWidth: true; text: discarded.modelData.title }
                        Fine { text: "#" + discarded.modelData.id + "  b" + discarded.modelData.revision }
                        Tool { objectName: "restoreNote:" + discarded.modelData.id; text: qsTr("Restore")
                            ink: win.mint; fill: win.chosen; enabled: win.canSwitch
                            onClicked: backend.command("untrash", {id: discarded.modelData.id, revision: discarded.modelData.revision}) }
                    }
                }
            }
        }
    }
    Popup {
        id: discard
        objectName: "discard"
        anchors.centerIn: Overlay.overlay
        modal: true; focus: true; padding: 25
        background: Rectangle { color: win.panel; border.color: win.edge; radius: win.rounding }
        ColumnLayout {
            LayoutMirroring.enabled: win.rtl; LayoutMirroring.childrenInherit: true
            spacing: 22
            Caption { text: qsTr("Discard unsaved changes?"); font.pixelSize: 20; font.weight: Font.Bold }
            RowLayout {
                Tool { text: qsTr("Discard"); ink: win.gold
                    onClicked: {
                        discard.close()
                        if (win.closeAfterDiscard) {
                            win.recoveredDraft = false
                            win.originalBody = bodyField.rawText
                            win.originalTitle = titleField.text
                            win.close()
                        }
                        else backend.cancel()
                    }
                }
                Primary { text: qsTr("Keep editing"); onClicked: discard.close() }
            }
        }
    }
    WritingPanel {
        id: preferences
        objectName: "writingPreferences"
        host: win
        onClosed: {
            if (backend.splitEditing) splitDraft.applySpacing()
            if (backend.editing && !win.previewNote && win.writingMode !== "outline") {
                backend.setSpacing(win.activeField.textDocument, win.leading)
                if (!titleField.activeFocus && !finder.visible && !splitDraft.typing) win.activeField.forceActiveFocus()
            }
        }
    }
    Popup {
        id: help
        objectName: "help"
        anchors.centerIn: Overlay.overlay; modal: true; focus: true; padding: 24
        width: Math.min(520, win.width - 40); height: Math.min(700, win.height - 40)
        background: Rectangle { color: win.panel; border.color: win.edge; radius: win.rounding }
        contentItem: ColumnLayout {
            LayoutMirroring.enabled: win.rtl; LayoutMirroring.childrenInherit: true
            spacing: 12
            Caption { text: qsTr("Shortcuts"); font.pixelSize: 24; font.family: win.displayFace }
            ListView {
                id: keyList
                keyNavigationEnabled: false
                clip: true; Layout.fillWidth: true; Layout.fillHeight: true; focus: true
                ScrollBar.vertical: ScrollBar {}
                model: [["Ctrl+N", qsTr("New note")], ["Ctrl+K", backend.editing ? qsTr("Insert link") : qsTr("Search notes")], ["Ctrl+E", qsTr("Edit")],
                    ["Ctrl+Shift+P", qsTr("Command palette")], ["Ctrl+Alt+C", qsTr("Calendar")],
                    ["Ctrl+Alt+E", qsTr("Records")], ["Ctrl+Alt+D", qsTr("Development links")],
                    ["Ctrl+Alt+B", qsTr("Projects")],
                    ["Ctrl+Alt+Y", qsTr("Capacity")],
                    ["Ctrl+Alt+J", qsTr("Portfolio review")],
                    ["Ctrl+Alt+R", qsTr("Requests")],
                    ["Ctrl+Alt+L", qsTr("Reports")],
                    ["Ctrl+Alt+G", qsTr("Guest access")],
                    ["Ctrl+Alt+M", qsTr("Applications")],
                    ["Ctrl+Alt+K", qsTr("Development command centre")],
                    ["Ctrl+Alt+U", qsTr("Consultancy")],
                    ["Ctrl+Alt+H", qsTr("Financial planning")], ["Ctrl+Shift+D", qsTr("Management dashboard")],
                    ["Ctrl+Alt+Z", qsTr("Report studio")],
                    ["Ctrl+Shift+B", qsTr("Notebooks")], ["Ctrl+Shift+A", qsTr("App navigator")],
                    ["Ctrl+Del", qsTr("Delete note")], ["Ctrl+Shift+X", qsTr("Trash")],
                    ["Shift+F10", qsTr("Note actions")], ["F2", qsTr("Rename and organize")],
                    ["Ctrl+D", qsTr("Duplicate note")], ["Ctrl+Shift+J", qsTr("Attachments")],
                    ["Ctrl+Shift+R", qsTr("Search notebooks")], ["Ctrl+Shift+U", qsTr("Recent notes")],
                    ["Ctrl+Alt+Q", qsTr("Research centre")],
                    ["Ctrl+Alt+V", qsTr("Cycle calendar filters")], ["Ctrl+Alt+N", qsTr("New event")],
                    ["Ctrl+Alt+S", qsTr("Schedule note")], ["Ctrl+Alt+T", qsTr("Today")],
                    ["Ctrl+Alt+P", qsTr("Pipeline")], ["Ctrl+Shift+N", qsTr("New opportunity")],
                    ["Ctrl+Alt+A", qsTr("Contacts")], ["Ctrl+Alt+I", qsTr("New contact")],
                    ["Ctrl+Alt+O", qsTr("New organisation")],
                    ["Ctrl+Alt+F", qsTr("Plan follow-up")], ["Ctrl+Shift+F", qsTr("Follow-ups")],
                    ["Ctrl+Shift+T", qsTr("New topic")], ["Ctrl+T", qsTr("Topics")],
                    ["Ctrl+1 / 2 / 3", qsTr("Source") + " / " + qsTr("Rich text") + " / " + qsTr("Outline")],
                    ["Ctrl+Shift+O", qsTr("Keep in tab")], ["Ctrl+Tab", qsTr("Next")],
                    ["Ctrl+Shift+K", qsTr("Link note")], ["Ctrl+Shift+L", qsTr("References and backlinks")],
                    ["Ctrl+Shift+S", qsTr("Split view")], ["Ctrl+Shift+H", qsTr("Document history")],
                    ["Ctrl+Shift+E", qsTr("Split editor")], ["F9", qsTr("Switch pane")],
                    ["Alt+Left / Right", qsTr("Back") + " / " + qsTr("Forward")],
                    ["Ctrl+Shift+G", qsTr("Local graph")], ["Alt+N", qsTr("Network")],
                    ["Ctrl+Alt+W", qsTr("Workspaces")],
                    ["Ctrl+Return", qsTr("Add or toggle task")],
                    ["Tab / Shift+Tab", qsTr("Indent / outdent list item")],
                    ["Ctrl+,", qsTr("Writing preferences")],
                    ["F7", qsTr("Typewriter scrolling")], ["F8", qsTr("Highlight paragraph")],
                    ["Ctrl+F / Ctrl+H", qsTr("Find and replace")],
                    ["Ctrl+Alt+1 / 2 / 3", qsTr("Heading level")], ["Ctrl+Alt+0", qsTr("Paragraph")],
                    ["Ctrl+B / I", qsTr("Bold") + " / " + qsTr("Italic")],
                    ["Ctrl+P", qsTr("Preview")],
                    ["Ctrl+S", qsTr("Save")], ["Esc", qsTr("Cancel")], ["Ctrl+R", qsTr("Refresh")],
                    ["Ctrl+Up / Down", qsTr("Previous / next note")], ["Up / Down / PgUp / PgDn", qsTr("Scroll")],
                    ["F5", qsTr("Toggle panes")],
                    ["F6", qsTr("Switch appearance")], ["Ctrl+Q", qsTr("Quit")]]
                delegate: RowLayout {
                    required property var modelData
                    width: keyList.width; height: 30
                    Fine { Layout.preferredWidth: 170; color: win.mint; text: parent.modelData[0] }
                    Caption { Layout.fillWidth: true; text: parent.modelData[1] }
                }
            }
        }
    }
}
