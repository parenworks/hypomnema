pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic

Basic.Popup {
    id: studio
    objectName: "reportStudio"
    required property var host
    required property var adapter
    property var library: null
    property var preview: null
    property var sections: []
    property var extra: []
    property bool registerOpen: false
    property int edition: 0
    property string frozen: ""
    property string message: ""
    property string confirm: ""
    readonly property bool narrow: width < 930
    readonly property var labels: ({
        management: qsTr("Management review"), weekly: qsTr("Week ahead"), agenda: qsTr("Agenda"),
        projects: qsTr("Projects"), requests: qsTr("Requests"), career: qsTr("Career and pipeline"),
        development: qsTr("Development"), consultancy: qsTr("Consultancy"),
        finance: qsTr("Financial planning"), research: qsTr("Research centre")
    })
    readonly property var states: ({
        review: qsTr("Review"), approved: qsTr("Approved"), issued: qsTr("Issued"),
        withdrawn: qsTr("Withdrawn"), superseded: qsTr("Superseded"),
        approve: qsTr("Approve"), issue: qsTr("Issue"), withdraw: qsTr("Withdraw"),
        supersede: qsTr("Supersede"), distribute: qsTr("Log distribution")
    })
    required property var reasons
    readonly property var presets: Object.keys(labels).map(k => ({label: labels[k], spec: library?.presets[k]}))
        .concat((library?.saved || []).map(e => ({label: e.definition.title + "   b" + e.revision, spec: e.definition})))
    readonly property var scopes: [{title: qsTr("All work"), id: 0}].concat((adapter.state.records || [])
        .filter(r => ["project", "portfolio", "programme"].includes(r.kind)))
    readonly property var history: library?.history || []
    readonly property var editions: history.filter((e,i) => history.findIndex(r => r.edition === e.edition) === i)
    readonly property var selected: editions.find(e => e.edition === edition)
    readonly property var definition: ({
        title: titleField.text.trim(), sections: sections, scope: scopeId,
        briefing: scopeId && audience.currentIndex === 0 && briefing.text ? Number(briefing.text) : 0,
        period: ["all","week","month","range"][period.currentIndex],
        audience: audience.currentIndex === 1 ? "summary" : "private",
        layout: ["review","brief","letterhead"][layout.currentIndex],
        filter: attention.checked ? "attention" : "all",
        from: period.currentIndex === 3 ? fromDate.text.trim() : "",
        through: period.currentIndex === 3 ? throughDate.text.trim() : "",
        at: at.text.trim(), compare: prior.text.trim()
    })
    property int scopeId: 0
    readonly property var parameters: ({definition: definition, include: extra})
    readonly property bool ready: !!library && !adapter.busy
    readonly property bool valid: ready && !!definition.title &&
        (!!sections.length || (definition.briefing > 0 && !definition.compare)) && (!scopeId ||
        (!extra.length && scopes.some(s => s.id === scopeId) && sections.every(k => ["projects","agenda","requests","career"].includes(k))))
    readonly property var rows: {
        const list = []
        for (const source of preview?.sources || []) {
            list.push({kind: "book", title: source.name + "   /   " + source.day + "   b" + source.basis,
                sub: (source.window === "Open review" ? qsTr("Open review") : source.window)
                    + (source.before ? "   /   " + qsTr("Compared with %1").arg(source.before) : "")})
            if (source.briefing) {
                const note = source.briefing
                list.push({kind: "area", title: note.title, sub: "#" + note.id + " b" + note.revision})
                for (const line of note.lines)
                    if (line.text) list.push({kind: line.heading ? "area" : "item", title: line.text, sub: ""})
            }
            for (const s of source.sections) {
                const delta = s["before-count"] === undefined ? "" : "   /   " + qsTr("Previously: %1").arg(s["before-count"])
                list.push({kind: "area", title: labels[s.key],
                    sub: (s.available ? qsTr("%1 selected, %2 need attention, %3 overdue, %4 excluded")
                        .arg(s.count).arg(s.attention).arg(s.overdue).arg(s.excluded) : qsTr("Not enabled")) + delta
                        + (s.breakdown ? "\n" + s.breakdown : "")})
                for (const r of s.rows.concat(s.removed || [])) {
                    const change = s.removed?.includes(r) ? qsTr("Left selection") : r.change
                    list.push({kind: "item", title: r.title, attention: r.attention,
                        sub: ["#" + r.id + " b" + r.revision, r.overdue ? qsTr("Overdue") : "",
                              reasons[r.reason] || (r.reason === "closed" ? qsTr("Closed") : r.reason),
                              r.detail, r.runway !== undefined ? qsTr("Runway: %1 months").arg(r.runway) : "",
                              r.context, r.date, r.time, change].filter(Boolean).join("   /   ")})
                }
            }
        }
        return list
    }
    readonly property string signature: JSON.stringify(parameters)
    onSignatureChanged: { preview = null; message = "" }
    function loadSpec(index: int): void {
        const spec = presets[index]?.spec
        if (!spec) return
        preset.currentIndex = index
        titleField.text = index < Object.keys(labels).length ? presets[index].label : spec.title
        sections = spec.sections
        scopeId = spec.scope
        briefing.text = spec.briefing ? String(spec.briefing) : ""
        period.currentIndex = ["all","week","month","range"].indexOf(spec.period)
        audience.currentIndex = spec.audience === "summary" ? 1 : 0
        layout.currentIndex = ["review","brief","letterhead"].indexOf(spec.layout)
        attention.checked = spec.filter === "attention"
        fromDate.text = spec.from; throughDate.text = spec.through
        at.text = spec.at; prior.text = spec.compare
        extra = []
    }
    function reload(): void {
        if (!adapter.busy) adapter.command("studio-library", {})
    }
    function showPreview(): void {
        if (!valid) return
        message = ""; preview = null
        adapter.command("studio-preview", parameters)
    }
    function reviewed(): var {
        return Object.assign({}, parameters, {token: preview.token})
    }
    function identify(): var {
        return {edition: selected.edition, expected: selected.revision}
    }
    function showEdition(key: int): void {
        confirm = ""; message = ""; recipient.clear(); frozen = ""; edition = key
        if (selected) adapter.command("studio-read", identify())
    }
    function showRegister(value: bool): void {
        registerOpen = value
        if (value) showEdition(editions[0]?.edition || 0)
        else showEdition(0)
    }
    function transition(action: string): void {
        if (confirm !== action) { confirm = action; return }
        const params = identify()
        params.action = action
        if (action === "distribute") params.recipient = recipient.text.trim()
        confirm = ""
        adapter.command("studio-transition", params)
    }
    function receive(data): void {
        if (!visible) return
        if (data.library) {
            const initial = !library
            const priorSpec = presets[preset.currentIndex]?.spec
            library = data.library
            if (!initial && priorSpec) preset.currentIndex = presets.findIndex(p => JSON.stringify(p.spec) === JSON.stringify(priorSpec))
            if (initial) { loadSpec(0); showPreview() }
            else if (data.operation === "studio-save") {
                preset.currentIndex = Object.keys(labels).length
                preview = null; message = qsTr("Definition saved")
            } else if (data.operation === "studio-review" || data.operation === "studio-transition") {
                preview = null; registerOpen = true; showEdition(history[0].edition)
            } else if (registerOpen) showEdition(selected?.edition || editions[0]?.edition || 0)
            else showPreview()
        } else if (data.savedFile) message = qsTr("File saved")
        else if (data.edition === edition) frozen = data.org
        else if (data.preview) { preview = data.preview; results.positionViewAtBeginning() }
    }
    anchors.centerIn: Basic.Overlay.overlay
    width: Math.min(host.width - 28, 1150); height: Math.min(host.height - 28, 800)
    modal: true; focus: true; padding: narrow ? 12 : 20
    Basic.Overlay.modal: Rectangle { color: "#aa020812" }
    background: Rectangle { color: studio.host.paper; radius: studio.host.rounding; border.color: studio.host.edge }
    onOpened: { adapter.reloadNotebooks(); reload() }
    onClosed: {
        library = null; preview = null; extra = []; edition = 0; registerOpen = false; scopeId = 0
        confirm = ""; frozen = ""; message = ""; recipient.clear(); titleField.clear()
    }
    Shortcut { sequence: "Alt+1"; enabled: studio.opened && studio.ready; onActivated: studio.showRegister(false) }
    Shortcut { sequence: "Alt+2"; enabled: studio.opened && studio.ready; onActivated: studio.showRegister(true) }
    component Label: Text {
        Layout.fillWidth: true; color: studio.host.ink; font.family: studio.host.font.family; font.pixelSize: 14
        textFormat: Text.PlainText; wrapMode: Text.Wrap
    }
    component Tool: ActionButton { ink: studio.host.mint; font.family: studio.host.font.family; font.pixelSize: 14 }
    component Field: Basic.TextField {
        Layout.fillWidth: true; Layout.minimumWidth: 65; Layout.preferredWidth: 120
        padding: 8; color: studio.host.ink; font.family: studio.host.font.family; font.pixelSize: 14
        placeholderTextColor: studio.host.muted; Accessible.name: placeholderText
        background: Rectangle { color: studio.host.panel; radius: 5
            border.color: parent.activeFocus ? studio.host.mint : studio.host.edge }
    }
    component Choice: Controls.ComboBox {
        id: choice
        Layout.fillWidth: true; Layout.preferredWidth: 120; Layout.preferredHeight: 36
        contentItem: Label { text: choice.displayText; verticalAlignment: Text.AlignVCenter
            wrapMode: Text.NoWrap; elide: Text.ElideRight; rightPadding: 22; leftPadding: 5 }
        background: Rectangle { color: studio.host.panel; radius: 5
            border.color: choice.activeFocus ? studio.host.mint : studio.host.edge }
    }
    component Step: Tool {
        required property string operation
        objectName: "edition:" + operation
        text: studio.confirm === operation ? qsTr("Confirm: %1").arg(studio.states[operation]) : studio.states[operation]
        fill: studio.confirm === operation ? studio.host.chosen : "transparent"
        onClicked: studio.transition(operation)
    }
    contentItem: ColumnLayout {
        LayoutMirroring.enabled: studio.host.rtl; LayoutMirroring.childrenInherit: true
        spacing: 10
        RowLayout {
            Glyph { name: "journal"; ink: studio.host.mint; size: 22 }
            Label { text: qsTr("Report studio"); font.family: studio.host.displayFace; font.pixelSize: 25 }
            Tool { text: qsTr("Compose"); hint: text + "   Alt+1"; enabled: studio.ready
                fill: !studio.registerOpen ? studio.host.chosen : "transparent"; onClicked: studio.showRegister(false) }
            Tool { objectName: "studioRegister"; text: qsTr("Editions"); hint: text + "   Alt+2"; enabled: studio.ready
                fill: studio.registerOpen ? studio.host.chosen : "transparent"; onClicked: studio.showRegister(true) }
            Tool { glyph: "refresh"; hint: qsTr("Refresh") + "   Ctrl+R"; enabled: studio.ready; onClicked: studio.reload() }
            Tool { glyph: "close"; hint: qsTr("Close panel"); onClicked: studio.close() }
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: studio.host.edge }
        Label { visible: !!text; color: studio.adapter.error ? studio.host.gold : studio.host.mint
            text: studio.adapter.error || (studio.adapter.busy ? qsTr("Working") : studio.message) }
        RowLayout {
            Layout.fillHeight: true; Layout.fillWidth: true; spacing: 14; enabled: studio.ready
            Flickable {
                visible: !studio.registerOpen
                Layout.preferredWidth: studio.narrow ? 258 : 336; Layout.fillHeight: true; clip: true
                contentWidth: width; contentHeight: form.implicitHeight
                Basic.ScrollBar.vertical: Basic.ScrollBar {}
                ColumnLayout {
                    id: form
                    width: parent.width - 12; spacing: 7
                    Label { text: qsTr("Definition"); font.bold: true; color: studio.host.mint }
                    Choice { id: preset; objectName: "studioPreset"; model: studio.presets; textRole: "label"
                        Accessible.name: qsTr("Definition"); onActivated: index => studio.loadSpec(index) }
                    Field { id: titleField; objectName: "studioTitle"; placeholderText: qsTr("Title"); maximumLength: 160 }
                    Label { text: qsTr("Sections"); font.bold: true; color: studio.host.mint }
                    GridLayout {
                        columns: 2; rowSpacing: 2; columnSpacing: 4
                        Repeater {
                            model: Object.keys(studio.labels).slice(2)
                            Basic.AbstractButton {
                                id: option
                                required property string modelData
                                readonly property bool on: studio.sections.includes(modelData)
                                objectName: "reportArea:" + modelData
                                Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 36; padding: 5
                                Accessible.role: Accessible.CheckBox; Accessible.checked: on; Accessible.name: studio.labels[modelData]
                                background: Rectangle { color: option.on ? studio.host.chosen : studio.host.panel
                                    radius: 5; border.color: option.visualFocus ? studio.host.mint : "transparent" }
                                contentItem: RowLayout {
                                    Glyph { name: option.on ? "check" : "plus"; ink: studio.host.mint; size: 14 }
                                    Label { text: studio.labels[option.modelData]; font.pixelSize: 13; maximumLineCount: 2
                                        fontSizeMode: Text.Fit; minimumPixelSize: 10; elide: Text.ElideRight }
                                }
                                onClicked: studio.sections = on ? studio.sections.filter(k => k !== modelData)
                                                                : studio.sections.concat([modelData])
                            }
                        }
                    }
                    Label { text: qsTr("Notebooks"); font.bold: true; color: studio.host.mint }
                    Flow {
                        Layout.fillWidth: true; Layout.preferredHeight: implicitHeight; spacing: 4
                        Repeater {
                            model: studio.adapter.notebooks
                            Tool {
                                required property var modelData
                                required property int index
                                readonly property string folder: modelData.encrypted ? modelData.path.split("/").slice(-2)[0] : "Personal"
                                readonly property bool included: modelData.active || studio.extra.includes(folder)
                                objectName: "reportSource:" + index
                                text: modelData.name; glyph: included ? "check" : "plus"
                                fill: included ? studio.host.chosen : "transparent"
                                onClicked: if (!modelData.active) studio.extra = included
                                    ? studio.extra.filter(n => n !== folder) : studio.extra.concat([folder])
                            }
                        }
                    }
                    Label { text: qsTr("Scope and dates"); font.bold: true; color: studio.host.mint }
                    Choice { model: studio.scopes; textRole: "title"; Accessible.name: qsTr("Project")
                        currentIndex: studio.scopes.findIndex(s => s.id === studio.scopeId)
                        onActivated: index => { studio.scopeId = studio.scopes[index].id; briefing.clear() } }
                    Field {
                        id: briefing
                        objectName: "studioBriefing"
                        visible: studio.scopeId > 0 && audience.currentIndex === 0
                        placeholderText: qsTr("Include project note body (optional ID)")
                        validator: RegularExpressionValidator { regularExpression: /[1-9][0-9]{0,14}/ }
                    }
                    Label {
                        visible: studio.definition.briefing > 0
                        text: qsTr("For the note alone, deselect all sections and clear Compare with.")
                        color: studio.host.muted; font.pixelSize: 12
                    }
                    Label { visible: studio.scopeId > 0 && !studio.valid; color: studio.host.gold
                        text: qsTr("Use one notebook and only projects, requests, agenda or pipeline for a project scope.") }
                    Choice { id: period; Accessible.name: qsTr("Date range")
                        model: [qsTr("Open review"), qsTr("Week ahead"), qsTr("Calendar month"), qsTr("Date range")] }
                    RowLayout {
                        visible: period.currentIndex === 3
                        Field { id: fromDate; placeholderText: qsTr("From") }
                        Field { id: throughDate; placeholderText: qsTr("Through") }
                    }
                    RowLayout {
                        Field { id: at; objectName: "studioAt"; placeholderText: qsTr("As of") }
                        Field { id: prior; objectName: "studioCompare"; placeholderText: qsTr("Compare with") }
                    }
                    Label { text: qsTr("Use YYYY-MM-DD or b123. Leave dates empty for live totals.")
                        color: studio.host.muted; font.pixelSize: 12 }
                    Label { text: qsTr("Audience and layout"); font.bold: true; color: studio.host.mint }
                    RowLayout {
                        Choice { id: audience; objectName: "studioAudience"; Accessible.name: qsTr("Audience")
                            model: [qsTr("Private"), qsTr("Totals only")] }
                        Choice { id: layout; Accessible.name: qsTr("Layout")
                            model: [qsTr("Review"), qsTr("Brief"), qsTr("Letterhead")] }
                    }
                    Controls.CheckBox { id: attention; text: qsTr("Needs attention"); implicitHeight: 32 }
                }
            }
            ListView {
                id: registerList
                keyNavigationEnabled: false
                visible: studio.registerOpen
                Layout.preferredWidth: studio.narrow ? 215 : 300; Layout.fillHeight: true; clip: true
                model: studio.editions; spacing: 4
                Basic.ScrollBar.vertical: Basic.ScrollBar {}
                delegate: Basic.AbstractButton {
                    id: entry
                    required property var modelData
                    width: registerList.width - 10; padding: 10; Accessible.name: modelData.title
                    background: Rectangle { radius: 6; color: entry.modelData.edition === studio.edition ? studio.host.chosen : studio.host.panel
                        border.color: entry.visualFocus ? studio.host.mint : "transparent" }
                    contentItem: ColumnLayout {
                        Label { text: entry.modelData.title; font.bold: true }
                        Label { text: entry.modelData.reference + "   /   " + studio.states[entry.modelData.status]
                            color: studio.host.mint; font.pixelSize: 13 }
                    }
                    onClicked: studio.showEdition(modelData.edition)
                }
            }
            Rectangle { implicitWidth: 1; Layout.fillHeight: true; color: studio.host.edge }
            ColumnLayout {
                visible: !studio.registerOpen; Layout.fillHeight: true; Layout.fillWidth: true
                RowLayout {
                    Label { text: qsTr("Preview"); font.pixelSize: 20; font.bold: true }
                    Tool { text: qsTr("Save definition"); objectName: "studioSave"; enabled: studio.valid
                        onClicked: studio.adapter.command("studio-save", {definition: studio.definition}) }
                    Tool { text: qsTr("Preview"); glyph: "refresh"; objectName: "studioPreview"; enabled: studio.valid
                        fill: studio.host.chosen; onClicked: studio.showPreview() }
                }
                Label { visible: !studio.preview; color: studio.host.muted
                    text: qsTr("Preview changes before exporting or retaining an edition.") }
                ListView {
                    id: results
                    keyNavigationEnabled: false
                    objectName: "studioResults"
                    Layout.fillHeight: true; Layout.fillWidth: true; clip: true; model: studio.rows; spacing: 3
                    Basic.ScrollBar.vertical: Basic.ScrollBar {}
                    delegate: Rectangle {
                        id: row
                        required property var modelData
                        width: results.width - 10; height: textRow.implicitHeight + 15; radius: 5
                        color: modelData.kind === "area" ? studio.host.panel : modelData.kind === "book" ? studio.host.chosen : "transparent"
                        ColumnLayout {
                            id: textRow
                            anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.right: parent.right
                            anchors.margins: 10; spacing: 2
                            Label { text: row.modelData.title; font.bold: row.modelData.kind !== "item"
                                color: row.modelData.kind === "book" ? studio.host.mint : row.modelData.attention ? studio.host.gold : studio.host.ink }
                            Label { text: row.modelData.sub; color: studio.host.muted; font.pixelSize: 13 }
                        }
                    }
                }
                Label { color: studio.host.gold; font.pixelSize: 12
                    text: studio.extra.length && !studio.adapter.encrypted ? qsTr("For combined editions, start in an encrypted notebook.")
                        : qsTr("Exports are unencrypted. Check the selected sources and audience.") }
                Flow {
                    Layout.fillWidth: true; Layout.preferredHeight: implicitHeight; enabled: !!studio.preview; spacing: 3
                    Tool { text: qsTr("Export Org"); onClicked: studio.adapter.chooseReport("org", studio.reviewed()) }
                    Tool { text: qsTr("Export draft PDF"); onClicked: studio.adapter.chooseReport("pdf", studio.reviewed()) }
                    Tool { text: qsTr("Retain for review"); fill: studio.host.chosen; objectName: "studioRetain"
                        enabled: !studio.extra.length || studio.adapter.encrypted
                        onClicked: studio.adapter.command("studio-review", studio.reviewed()) }
                }
            }
            ColumnLayout {
                visible: studio.registerOpen; Layout.fillWidth: true; Layout.fillHeight: true
                Label { visible: !studio.selected; text: qsTr("No retained editions"); color: studio.host.muted }
                Label { visible: !!studio.selected; text: studio.selected?.title || ""; font.pixelSize: 18; font.bold: true }
                Label { visible: !!studio.selected; font.family: studio.host.mono; font.pixelSize: 11; color: studio.host.muted
                    text: "SHA-256   " + (studio.selected?.sha256 || ""); wrapMode: Text.WrapAnywhere }
                Basic.ScrollView {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    Basic.TextArea {
                        objectName: "retainedReport"
                        readOnly: true; textFormat: TextEdit.PlainText; wrapMode: TextEdit.Wrap
                        font.family: studio.host.mono; font.pixelSize: 12; color: studio.host.ink
                        text: studio.selected ? studio.history.filter(e => e.edition === studio.edition)
                             .map(e => [e.day, "b" + e.revision, studio.states[e.action], e.recipient].filter(Boolean).join("   "))
                             .join("\n") + "\n\n" + studio.frozen : ""
                        background: Rectangle { color: studio.host.panel; radius: 6 }
                    }
                }
                Flow {
                    visible: !!studio.frozen; Layout.fillWidth: true; Layout.preferredHeight: implicitHeight; spacing: 3
                    Tool { text: qsTr("Save retained PDF"); onClicked: studio.adapter.chooseReport("pdf", studio.identify()) }
                    Tool { text: qsTr("Export Org"); onClicked: studio.adapter.chooseReport("org", studio.identify()) }
                    Tool { text: "JSON"; onClicked: studio.adapter.chooseReport("json", studio.identify()) }
                    Step { operation: "approve"; visible: studio.selected?.status === "review" }
                    Step { operation: "issue"; visible: studio.selected?.status === "approved" }
                    Step { operation: "withdraw"; visible: ["review", "approved"].includes(studio.selected?.status) }
                    Step { operation: "supersede"; visible: studio.selected?.status === "issued" }
                }
                Field { id: recipient; visible: studio.selected?.status === "issued"; placeholderText: qsTr("Recipient")
                    objectName: "reportRecipient"; Layout.preferredWidth: 220; onTextEdited: studio.confirm = "" }
                Flow {
                    visible: recipient.visible; enabled: !!recipient.text.trim() && !!studio.frozen
                    Layout.fillWidth: true; Layout.preferredHeight: implicitHeight; spacing: 3
                    Tool { text: qsTr("Save unsent email")
                        onClicked: studio.adapter.chooseReport("eml", Object.assign(studio.identify(), {recipient: recipient.text.trim()})) }
                    Step { operation: "distribute" }
                }
                Label { visible: !!studio.selected; color: studio.host.gold; font.pixelSize: 12
                    text: qsTr("Exports are unencrypted. Logging distribution does not send email.") }
            }
        }
    }
}
