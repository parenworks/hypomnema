pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

Basic.Popup {
    id: panel
    objectName: "applications"
    required property var host
    required property var adapter
    required property var editor
    property var dataSet: ({})
    property string key: ""
    property bool designing: false
    property var drafts: []
    property string createdKey: ""
    property bool reviewing: false
    property bool centre: false
    property bool commercial: false
    property bool financial: false
    property bool researching: false
    readonly property bool specialist: centre || commercial || financial || researching
    function openResearch(): void {
        select("research")
        researching = true
        if (!visible) open()
        else Qt.callLater(study.load)
    }
    function receiveResearch(data): void {
        if (!researching) return
        if (data.referenceImport) study.preview = data.referenceImport
        else study.result = data.research
    }
    function openFinance(): void {
        select("finance")
        financial = true
        if (!visible) open()
        else Qt.callLater(finance.load)
    }
    function receiveFinance(data): void { if (financial) finance.result = data }
    function openConsultancy(): void {
        select("consultancy")
        commercial = true
        if (!visible) open()
    }
    function openCentre(): void {
        select("development")
        centre = true
        if (!visible) open()
        else desk.focusTable()
    }
    function receiveRuns(data): void { desk.history = data }
    readonly property bool inReview: reviewing && !!grid?.review
    readonly property var catalogue: dataSet.catalogue || []
    readonly property var cards: catalogue.filter(c => c.definition.label.toLowerCase().includes(filter.text.toLowerCase())
        || c.definition.id.includes(filter.text.toLowerCase())).sort((a,b) =>
            Number(b.status === "enabled") - Number(a.status === "enabled") || a.definition.label.localeCompare(b.definition.label))
    readonly property var selected: catalogue.find(c => c.definition.id === key)
    readonly property var app: selected?.definition
    readonly property var grid: dataSet.grids?.find(g => g.id === key)
    readonly property var pinned: (dataSet.grids || []).filter(g => catalogue.some(c => c.definition.id === g.id && c.home))
        .sort((a, b) => (b.review?.attention || 0) - (a.review?.attention || 0))
    readonly property var types: app?.entities.map(e => e.kind) || []
    readonly property var schema: app?.entities[Math.max(0, kind.currentIndex - 1)]
    readonly property var columns: (schema?.fields || "").split(/[ ,]+/).filter(Boolean)
        .map(f => f.split(":")[0].replace(/^!/, ""))
    readonly property var rows: {
        const q = search.text.trim().toLowerCase()
        const list = (grid?.items || []).filter(r => (!kind.currentIndex || r.kind === kind.currentText) &&
            (!q || JSON.stringify(r).toLowerCase().includes(q)))
        if (mode.currentIndex === 1) return list.filter(r => r.due).sort((a,b) => a.due.localeCompare(b.due))
        if (mode.currentIndex === 2) return list.sort((a,b) => a.state.localeCompare(b.state))
        if (mode.currentIndex === 3) return list.filter(r => r.links.length)
        if (mode.currentIndex === 4) return list.filter(r => r.kind === schema?.kind)
        if (mode.currentIndex === 5) return list.sort((a,b) => a.order - b.order)
        return list
    }
    anchors.centerIn: Basic.Overlay.overlay
    modal: true; focus: true; padding: 18
    width: Math.min(host.width - 32, 1150); height: Math.min(host.height - 32, 740)
    Basic.Overlay.modal: Rectangle { color: "#aa020812" }
    background: Rectangle { color: panel.host.paper; radius: panel.host.rounding; border.color: panel.host.edge }
    function load() { if (!adapter.busy) adapter.command("module-list", {}) }
    function select(id) {
        researching = false
        financial = false
        centre = false
        commercial = false
        key = id
        designing = false
        reviewing = !!grid?.review?.cards.length
        kind.currentIndex = 0
        mode.currentIndex = 0
        search.clear()
    }
    function change(action) {
        adapter.command("module-action", {module: key, action: action, expected: selected.basis})
    }
    function advance(row, state) {
        adapter.command("record-set", {record: row.id, basis: row.revision, field: "state", value: state})
    }
    function install() {
        createdKey = identifier.text.trim()
        const definition = {id: createdKey, label: label.text.trim(), version: 1, requires: requires.text.trim(), entities: drafts}
        adapter.command("module-action", {module: createdKey, action: "install", expected: 0, definition: JSON.stringify(definition)})
    }
    function design() { centre = false; commercial = false; financial = false; researching = false; designing = true; label.forceActiveFocus() }
    function fieldValue(row, name) {
        return row.fields.find(f => f[0] === name)?.[2] ||
            row.links.filter(link => link.startsWith(name + ": ")).map(link => link.slice(name.length + 2)).join(", ")
    }
    function editType(index) {
        const spec = drafts[index]
        entity.text = spec.kind
        stages.text = spec.states
        fields.text = spec.fields
        gates.text = spec.gates
        pattern.text = spec.template
        drafts = drafts.filter((d, i) => i !== index)
    }
    onOpened: { load(); if (centre) desk.focusTable(); else filter.forceActiveFocus() }
    onClosed: { centre = false; commercial = false; financial = false; researching = false; dataSet = ({}) }
    Shortcut { sequence: "Alt+0"; enabled: panel.visible && !panel.editor.visible && !panel.designing
        onActivated: panel.researching ? panel.select("research") : panel.openResearch() }
    Shortcut { sequence: "Alt+5"; enabled: panel.visible && !panel.editor.visible && !panel.designing
        onActivated: panel.financial ? panel.select("finance") : panel.openFinance() }
    Shortcut { sequence: "Alt+4"; enabled: panel.visible && !panel.editor.visible && !panel.designing
        onActivated: panel.commercial ? panel.select("consultancy") : panel.openConsultancy() }
    Shortcut { sequence: "Alt+3"; enabled: panel.visible && !panel.editor.visible && !panel.designing
        onActivated: panel.centre ? panel.select("development") : panel.openCentre() }
    Shortcut { sequence: "Ctrl+N"; enabled: panel.visible && !panel.editor.visible && !panel.designing; onActivated: panel.design() }
    Shortcut { sequence: "Alt+1"; enabled: panel.visible && !panel.editor.visible && !panel.designing && panel.cards.length > 0
        onActivated: panel.select(panel.cards[0].definition.id) }
    Shortcut { sequence: "Alt+2"; enabled: panel.visible && !panel.editor.visible && !panel.designing && !!panel.grid?.review
        onActivated: { panel.centre = false; panel.commercial = false; panel.financial = false; panel.researching = false; panel.reviewing = !panel.reviewing } }
    Connections {
        target: panel.editor
        function onClosed() { if (panel.visible) panel.load() }
    }
    Connections {
        target: panel.adapter
        function onWorkspaceUpdated(op) {
            if (!panel.visible || panel.editor.visible) return
            if (op === "module-draft" || op === "consult-draft" || op === "manuscript-draft") { panel.close(); return }
            if (panel.researching && (op === "refs-import" || op === "refresh")) {
                if (op === "refs-import") study.preview = null
                Qt.callLater(panel.load)
                return
            }
            if (op === "record-set") { panel.load(); return }
            if (!panel.adapter.state.applications) return
            panel.dataSet = panel.adapter.state.applications
            if (panel.researching && panel.grid) Qt.callLater(study.load)
            if (panel.financial && panel.grid) Qt.callLater(finance.load)
            if (panel.centre && !panel.grid) panel.select("development")
            if (panel.commercial && !panel.grid) panel.select("consultancy")
            if (op === "consult-items") practice.pricing = false
            if (["consult-start", "consult-quote", "consult-number", "consult-items", "consult-edition"].includes(op))
                practice.selectRecord(panel.adapter.state.updatedRecord)
            if (op === "module-action" && panel.designing && panel.createdKey) {
                panel.select(panel.createdKey)
                panel.drafts = []
                panel.createdKey = ""
                identifier.clear(); label.clear(); requires.clear(); filter.clear()
            }
        }
    }
    component Label: Text {
        Layout.fillWidth: true; textFormat: Text.PlainText; color: panel.host.ink
        font.family: panel.host.font.family; font.pixelSize: 14; wrapMode: Text.Wrap
    }
    component Button: ActionButton { font: panel.host.font; ink: panel.host.mint; enabled: !panel.adapter.busy }
    component Field: Basic.TextField {
        Layout.fillWidth: true; Layout.preferredWidth: 155; padding: 9; font: panel.host.font
        color: panel.host.ink; placeholderTextColor: panel.host.muted; Accessible.name: placeholderText
        background: Rectangle { radius: 5; color: panel.host.panel; border.color: parent.activeFocus ? panel.host.mint : panel.host.edge }
    }
    component Pick: Controls.ComboBox {
        id: pick
        Layout.fillWidth: true; Layout.preferredWidth: 145; Layout.preferredHeight: 38
        contentItem: Label { text: pick.displayText; maximumLineCount: 1; elide: Text.ElideRight; verticalAlignment: Text.AlignVCenter }
        background: Rectangle { radius: 5; color: panel.host.panel; border.color: pick.activeFocus ? panel.host.mint : panel.host.edge }
    }
    component Metric: Rectangle {
        id: metric
        required property string caption
        required property int amount
        property color tone: panel.host.mint
        Layout.fillWidth: true; implicitHeight: 65; radius: 7; color: panel.host.panel; border.color: panel.host.edge
        ColumnLayout {
            anchors.fill: parent; anchors.margins: 9; spacing: 2
            Label { text: metric.caption; font.pixelSize: 12; color: panel.host.muted }
            Label { text: metric.amount; color: metric.tone; font.family: panel.host.displayFace; font.pixelSize: 20 }
        }
    }
    contentItem: ColumnLayout {
        LayoutMirroring.enabled: panel.host.rtl; LayoutMirroring.childrenInherit: true
        spacing: 12
        RowLayout {
            Label { text: panel.researching ? qsTr("Research centre") : panel.financial ? qsTr("Financial planning") : panel.centre ? qsTr("Development command centre") :
                          panel.commercial ? qsTr("Consultancy") : qsTr("Applications")
                font.family: panel.host.displayFace; font.pixelSize: panel.width < 900 ? 20 : 26 }
            Button { visible: !panel.centre && !panel.designing && panel.key === "development" && !!panel.grid
                text: qsTr("Command centre"); fill: panel.host.chosen; onClicked: panel.openCentre() }
            Button { visible: !panel.commercial && !panel.designing && panel.key === "consultancy" && !!panel.grid
                text: qsTr("Consultancy"); fill: panel.host.chosen; onClicked: panel.openConsultancy() }
            Button { visible: !panel.financial && !panel.designing && panel.key === "finance" && !!panel.grid
                text: qsTr("Financial planning"); fill: panel.host.chosen; onClicked: panel.openFinance() }
            Button { visible: !panel.researching && !panel.designing && ["research", "library", "writing"].includes(panel.key) && !!panel.grid
                text: qsTr("Research centre"); fill: panel.host.chosen; onClicked: panel.openResearch() }
            Button { text: panel.specialist ? qsTr("Applications") : qsTr("Home")
                onClicked: panel.select(panel.specialist ? panel.key : "") }
            Button { text: qsTr("Refresh"); onClicked: panel.load() }
            Button { visible: !panel.specialist; text: qsTr("Designer"); objectName: "appDesigner"; fill: panel.host.chosen; onClicked: panel.design() }
            Button { glyph: "close"; hint: qsTr("Close panel"); onClicked: panel.close() }
        }
        Label { visible: !!text; text: panel.adapter.error; color: panel.host.gold }
        DevelopmentCentre {
            id: desk
            visible: panel.centre
            panelHeight: panel.height
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredHeight: 1; Layout.preferredWidth: 1
            host: panel.host; adapter: panel.adapter; editor: panel.editor
            cards: panel.centre ? (panel.grid?.review?.cards || []) : []
            onNoteRequested: function(key) { panel.close(); panel.host.openNote(key) }
        }
        Consultancy {
            id: practice
            series: panel.dataSet.series || ({})
            visible: panel.commercial
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredHeight: 1; Layout.preferredWidth: 1
            host: panel.host; adapter: panel.adapter; editor: panel.editor
            review: panel.commercial ? panel.grid?.review : null
            items: panel.commercial ? (panel.grid?.items || []) : []
            onAdvance: (row, stage) => panel.advance(row, stage)
            upgraded: panel.types.includes("rate-card")
        }
        Finance {
            id: finance
            visible: panel.financial
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredHeight: 1; Layout.preferredWidth: 1
            host: panel.host; adapter: panel.adapter; editor: panel.editor
            installed: !!panel.grid && panel.financial
            upgraded: panel.types.includes("income-stream")
            onChange: action => panel.change(action)
        }
        Research {
            id: study
            visible: panel.researching
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredHeight: 1; Layout.preferredWidth: 1
            host: panel.host; adapter: panel.adapter; editor: panel.editor
            catalogue: panel.researching ? panel.catalogue : []
            onNoteRequested: key => { panel.close(); panel.host.openNote(key) }
        }
        RowLayout {
            visible: !panel.designing && !panel.specialist; Layout.fillHeight: true; spacing: 16
            ColumnLayout {
                Layout.preferredWidth: Math.min(260, panel.width * .27); Layout.maximumWidth: Layout.preferredWidth
                Layout.fillHeight: true
                Field { id: filter; objectName: "appFilter"; placeholderText: qsTr("Filter")
                    onAccepted: if (panel.cards.length) panel.select(panel.cards[0].definition.id) }
                ListView {
                    id: sidebar
                    keyNavigationEnabled: false
                    Layout.fillHeight: true; Layout.fillWidth: true; clip: true; spacing: 4
                    model: panel.cards
                    Controls.ScrollBar.vertical: Controls.ScrollBar {}
                    delegate: Basic.AbstractButton {
                        id: appButton
                        required property var modelData
                        objectName: "app:" + modelData.definition.id
                        width: sidebar.width - 12; padding: 10; hoverEnabled: true
                        Accessible.name: modelData.definition.label
                        onClicked: panel.select(modelData.definition.id)
                        background: Rectangle {
                            color: panel.key === appButton.modelData.definition.id ? panel.host.chosen :
                                appButton.hovered ? panel.host.panel : "transparent"
                            radius: 6; border.color: appButton.visualFocus ? panel.host.mint : "transparent"
                        }
                        contentItem: ColumnLayout {
                            Label { text: appButton.modelData.definition.label; font.bold: true }
                            Label { font.pixelSize: 12; color: appButton.modelData.status === "enabled" ? panel.host.mint : panel.host.muted
                                text: (appButton.modelData.status === "enabled" ? qsTr("Enabled")
                                    : appButton.modelData.status === "available" ? qsTr("Available") : qsTr("Disabled"))
                                    + "   /   v" + appButton.modelData.definition.version }
                        }
                    }
                }
            }
            Rectangle { implicitWidth: 1; Layout.fillHeight: true; color: panel.host.edge }
            ColumnLayout {
                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 9
                RowLayout {
                    Label { text: panel.app?.label || qsTr("Home"); font.family: panel.host.displayFace; font.pixelSize: 21 }
                    Button { visible: !!panel.grid?.review; objectName: "reviewToggle"
                        text: panel.inReview ? qsTr("Register") : qsTr("Review") + " (" + (panel.grid?.review?.attention || 0) + ")"
                        fill: panel.host.chosen; onClicked: panel.reviewing = !panel.reviewing }
                    Button { visible: !!panel.grid; text: panel.selected?.home ? qsTr("Hide from Home") : qsTr("Pin to Home")
                        onClicked: panel.change(panel.selected.home ? "hide" : "pin") }
                    Button { visible: !!panel.app; objectName: "appToggle"; fill: panel.host.chosen
                        text: panel.grid ? qsTr("Disable") : qsTr("Enable")
                        onClicked: panel.change(panel.grid ? "disable" : "enable") }
                }
                Label { visible: !!panel.app?.requires; color: panel.host.muted
                    text: qsTr("Requires: %1").arg(panel.app?.requires || "") }
                Label { visible: !panel.app && !panel.pinned.length; Layout.fillHeight: true
                    verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter; color: panel.host.muted
                    text: qsTr("Enable an application to add it to this notebook.") }
                ListView {
                    id: overview
                    keyNavigationEnabled: false
                    visible: !panel.app && panel.pinned.length > 0
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 9
                    model: panel.pinned
                    Controls.ScrollBar.vertical: Controls.ScrollBar {}
                    delegate: Basic.AbstractButton {
                        id: card
                        required property var modelData
                        width: overview.width - 12; padding: 14; Accessible.name: modelData.label
                        onClicked: panel.select(modelData.id)
                        background: Rectangle { radius: 7; color: panel.host.panel; border.color: card.visualFocus ? panel.host.mint : panel.host.edge }
                        contentItem: ColumnLayout {
                            RowLayout {
                                Label { text: card.modelData.label; font.pixelSize: 17; font.bold: true }
                                Label { horizontalAlignment: Text.AlignRight; color: card.modelData.late ? panel.host.gold : panel.host.mint
                                    text: qsTr("Open %1 / Overdue %2").arg(card.modelData.open).arg(card.modelData.late) }
                            }
                            Label { text: card.modelData.items.slice(0,3).map(i => i.title).join("   /   ")
                                color: panel.host.muted; visible: !!text; maximumLineCount: 2; elide: Text.ElideRight }
                            Label { visible: !!text; color: panel.host.gold
                                text: card.modelData.review?.attention ? qsTr("Needs attention") + ": " + card.modelData.review.attention +
                                    "   /   " + card.modelData.review.cards[0].status : "" }
                            Label { text: card.modelData.totals.join("   /   "); visible: !!text; color: panel.host.mint }
                        }
                    }
                }
                ListView {
                    id: definitions
                    keyNavigationEnabled: false
                    visible: !!panel.app && !panel.grid
                    Layout.fillHeight: true; Layout.fillWidth: true; clip: true; spacing: 10
                    model: panel.app?.entities || []
                    Controls.ScrollBar.vertical: Controls.ScrollBar {}
                    delegate: ColumnLayout {
                        id: spec
                        required property var modelData
                        width: definitions.width - 14
                        Label { text: spec.modelData.kind; font.bold: true }
                        Label { text: spec.modelData.states.split(/[ ,]+/).join("   /   "); color: panel.host.mint }
                        Label { text: spec.modelData.fields; color: panel.host.muted }
                        Label { text: spec.modelData.gates || ""; visible: !!text; color: panel.host.gold }
                    }
                }
                RowLayout {
                    visible: !!panel.grid && !panel.inReview; spacing: 8
                    Metric { caption: qsTr("Records"); amount: panel.grid?.total || 0 }
                    Metric { caption: qsTr("Open work"); amount: panel.grid?.open || 0 }
                    Metric { caption: qsTr("Overdue"); amount: panel.grid?.late || 0; tone: panel.host.gold }
                }
                Label { text: panel.grid?.totals.join("   /   ") || ""; visible: !!text && !panel.inReview; maximumLineCount: 2
                    elide: Text.ElideRight; color: panel.host.muted }
                RowLayout {
                    visible: !!panel.grid && !panel.inReview
                    Pick { id: kind; objectName: "appKind"; Accessible.name: qsTr("Type"); model: [qsTr("All records")].concat(panel.types) }
                    Pick { id: mode; objectName: "appView"; Accessible.name: qsTr("View")
                        model: [qsTr("Register"), qsTr("Schedule"), qsTr("By stage"), qsTr("Relationships"), qsTr("Grid"), qsTr("Hierarchy")]
                        onActivated: if (currentIndex === 4 && !kind.currentIndex) kind.currentIndex = 1 }
                    Field { id: search; placeholderText: qsTr("Filter") }
                }
                SpecialistReview {
                    visible: panel.inReview
                    Layout.fillWidth: true; Layout.fillHeight: true
                    host: panel.host; adapter: panel.adapter; editor: panel.editor
                    review: panel.inReview ? panel.grid.review : null
                }
                Controls.ScrollView {
                    id: sheet
                    visible: !!panel.grid && !panel.inReview && mode.currentIndex === 4
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                    contentWidth: 202 + 145 * (panel.columns.length + 1)
                    contentHeight: table.implicitHeight
                    Column {
                        id: table
                        width: sheet.contentWidth; spacing: 2
                        Repeater {
                            model: sheet.visible ? [null].concat(panel.rows) : []
                            delegate: Rectangle {
                                id: line
                                required property var modelData
                                required property int index
                                width: table.width; height: 42; radius: 4
                                color: !modelData ? panel.host.chosen : index % 2 ? panel.host.panel : panel.host.paper
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; spacing: 6
                                    Label { Layout.preferredWidth: 188; Layout.fillWidth: false; text: line.modelData?.title || qsTr("Title")
                                        font.bold: true; maximumLineCount: 1; elide: Text.ElideRight }
                                    Repeater {
                                        model: ["state"].concat(panel.columns)
                                        delegate: Label {
                                            required property string modelData
                                            Layout.preferredWidth: 138; maximumLineCount: 1; elide: Text.ElideRight
                                            color: line.modelData ? panel.host.ink : panel.host.mint
                                            text: line.modelData ? panel.fieldValue(line.modelData, modelData) : modelData
                                        }
                                    }
                                }
                                Basic.AbstractButton {
                                    id: cellButton
                                    anchors.fill: parent; enabled: !!line.modelData
                                    Accessible.name: line.modelData?.title || ""
                                    background: Rectangle { color: "transparent"; border.color: cellButton.visualFocus ? panel.host.mint : "transparent" }
                                    onClicked: panel.editor.showRecord(line.modelData.id)
                                }
                            }
                        }
                    }
                }
                ListView {
                    id: items
                    keyNavigationEnabled: false
                    visible: !!panel.grid && !panel.inReview && !sheet.visible; Layout.fillHeight: true; Layout.fillWidth: true; clip: true; spacing: 6
                    model: panel.rows
                    Controls.ScrollBar.vertical: Controls.ScrollBar {}
                    Label { anchors.centerIn: parent; visible: !items.count; text: qsTr("No records"); color: panel.host.muted }
                    delegate: Rectangle {
                        id: row
                        required property var modelData
                        readonly property real inset: mode.currentIndex === 5 ? Math.min(items.width * .22, 22 * modelData.depth) : 0
                        x: panel.host.rtl ? 0 : inset
                        width: items.width - 12 - inset; implicitHeight: info.implicitHeight + 20; radius: 6
                        color: panel.host.panel; border.color: panel.host.edge
                        ColumnLayout {
                            id: info
                            x: 12; y: 10; width: row.width - 24; spacing: 4
                            RowLayout {
                                Label { text: row.modelData.title; font.bold: true }
                                Label { text: row.modelData.state + (row.modelData.due ? "   /   " + row.modelData.due : "")
                                    color: row.modelData.late ? panel.host.gold : panel.host.mint; horizontalAlignment: Text.AlignRight }
                            }
                            Label { text: row.modelData.links.join("   /   "); color: panel.host.muted; visible: !!text }
                            RowLayout {
                                Label { color: panel.host.muted; font.pixelSize: 13
                                    text: row.modelData.kind + " #" + row.modelData.id + (row.modelData.advice ? "   /   " + row.modelData.advice : "") }
                                Button { text: qsTr("Previous"); visible: !!row.modelData.previous
                                    onClicked: panel.advance(row.modelData, row.modelData.previous) }
                                Button { text: qsTr("Next"); visible: !!row.modelData.next; objectName: "advance:" + row.modelData.id
                                    enabled: !!row.modelData.ready && !panel.adapter.busy; hint: row.modelData.next
                                    onClicked: panel.advance(row.modelData, row.modelData.next) }
                                Button { text: qsTr("Edit"); fill: panel.host.chosen; onClicked: panel.editor.showRecord(row.modelData.id) }
                            }
                        }
                    }
                }
                RowLayout {
                    visible: !!panel.grid
                    Button { text: qsTr("Draft report"); objectName: "appReport"
                        onClicked: panel.adapter.command("module-draft", {module: panel.key}) }
                    Item { Layout.fillWidth: true }
                    Pick { id: newKind; visible: panel.inReview; model: panel.types
                        Accessible.name: qsTr("Record type"); Layout.maximumWidth: 185 }
                    Button { text: qsTr("New record"); objectName: "appNew"; fill: panel.host.chosen
                        onClicked: panel.editor.createKind(panel.inReview ? newKind.currentText :
                                                          panel.types[Math.max(0, kind.currentIndex - 1)]) }
                }
            }
        }
        ColumnLayout {
            visible: panel.designing; Layout.fillHeight: true; spacing: 10
            Label { text: qsTr("New application"); font.pixelSize: 20; font.bold: true }
            RowLayout {
                Field { id: label; objectName: "appLabel"; placeholderText: qsTr("Name") }
                Field { id: identifier; objectName: "appId"; placeholderText: qsTr("Application ID") }
                Field { id: requires; placeholderText: qsTr("Dependencies") }
            }
            Label { text: qsTr("Use lower case IDs. Separate stages and fields with spaces."); color: panel.host.muted }
            RowLayout {
                Field { id: entity; objectName: "appEntity"; placeholderText: qsTr("Record type") }
                Field { id: stages; objectName: "appStages"; placeholderText: qsTr("Workflow stages"); text: "draft review complete" }
            }
            RowLayout {
                Field { id: fields; objectName: "appFields"; placeholderText: "due:date !price:money client:@person"; Accessible.name: qsTr("Properties") }
                Field { id: gates; placeholderText: "review:due complete:client"; Accessible.name: qsTr("Stage conditions") }
            }
            RowLayout {
                Field { id: pattern; placeholderText: qsTr("Report template"); text: "{title} / {state}" }
                Button { text: qsTr("Add type"); objectName: "appAddType"
                    enabled: !!entity.text.trim() && !!stages.text.trim() && !!pattern.text.trim()
                    onClicked: {
                        panel.drafts = panel.drafts.concat([{kind: entity.text.trim(), states: stages.text.trim(),
                            fields: fields.text.trim(), template: pattern.text.trim(), gates: gates.text.trim()}])
                        entity.clear(); fields.clear(); gates.clear(); pattern.text = "{title} / {state}"
                    } }
            }
            ListView {
                id: draftList
                keyNavigationEnabled: false
                Layout.fillHeight: true; Layout.fillWidth: true; clip: true; model: panel.drafts
                delegate: RowLayout {
                    id: draft
                    required property var modelData
                    required property int index
                    width: draftList.width
                    Label { text: draft.modelData.kind + "   /   " + draft.modelData.states + "   /   " + draft.modelData.fields }
                    Button { text: qsTr("Edit"); enabled: !entity.text && !fields.text && !gates.text; onClicked: panel.editType(draft.index) }
                    Button { text: qsTr("Remove"); onClicked: panel.drafts = panel.drafts.filter((d,i) => i !== draft.index) }
                }
            }
            RowLayout {
                Button { text: qsTr("Back"); onClicked: panel.designing = false }
                Item { Layout.fillWidth: true }
                Button { text: qsTr("Create application"); objectName: "appInstall"; fill: panel.host.chosen
                    enabled: !!label.text.trim() && !!identifier.text.trim() && !!panel.drafts.length && !entity.text && !fields.text && !gates.text && !panel.adapter.busy
                    onClicked: panel.install() }
            }
        }
    }
}
