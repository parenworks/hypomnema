pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic

ColumnLayout {
    id: desk
    objectName: "researchDesk"
    required property var host
    required property var adapter
    required property var editor
    required property var catalogue
    signal noteRequested(int key)
    property var result: null
    property var preview: null
    property int page: 0
    property int selected: 0
    property bool flagged: false
    property bool reading: false
    property string copied: ""
    readonly property var groups: [
        {label: qsTr("Sources"), kinds: ["publication", "book", "author", "bibliography", "loan"]},
        {label: qsTr("Evidence"), kinds: ["claim", "question", "quotation"]},
        {label: qsTr("Experiments"), kinds: ["experiment", "dataset"]},
        {label: qsTr("Writing"), kinds: ["manuscript", "chapter", "submission"]}
    ]
    readonly property var modules: ["research", "library", "writing"].map(key => catalogue.find(c => c.definition.id === key))
    readonly property bool installed: modules[0]?.status === "enabled"
    readonly property bool writing: modules[2]?.status === "enabled"
    readonly property var upgrade: modules.find(m => m?.status === "enabled" && m.definition.version < 2)
    readonly property bool past: !!point.text
    readonly property var cards: result?.cards || []
    readonly property var entries: {
        const q = filter.text.trim().toLowerCase()
        const kinds = groups[page].kinds
        return cards.filter(c => kinds.includes(c.kind) && (!flagged || c.attention) &&
            (!reading || ["unread", "queued", "reading"].includes(c.state)) &&
            (!q || [c.title, c.kind, c.state, c.summary, "#" + c.id].concat(c.details, c.issues,
                c.related.map(r => r.label), c.documents.map(d => d.label)).join(" ").toLowerCase().includes(q)))
            .sort((a,b) => kinds.indexOf(a.kind) - kinds.indexOf(b.kind) || a.title.localeCompare(b.title))
    }
    readonly property var current: entries.find(c => c.id === selected) || entries[0]
    readonly property bool manuscript: current?.kind === "manuscript"
    readonly property var workflow: modules.reduce((items, m) => items.concat(m?.definition.entities || []), [])
        .find(e => e.kind === current?.kind)
    readonly property string nextStage: {
        if (!current || !workflow) return ""
        const stages = workflow.states.split(" ")
        return stages[stages.indexOf(current.state) + 1] || ""
    }
    function load(): void {
        if (!visible || !installed || editor.visible || adapter.busy || !point.acceptableInput) return
        result = null
        adapter.command("research", point.text ? {at: Number(point.text.slice(1))} : {})
    }
    function change(module, action): void {
        adapter.command("module-action", {module: module.definition.id, expected: module.basis, action: action})
    }
    function go(index: int, key: int): void {
        filter.clear()
        flagged = false
        reading = false
        page = index
        selected = key
        list.positionViewAtBeginning()
        if (key) Qt.callLater(() => list.positionViewAtIndex(list.currentIndex, ListView.Contain))
    }
    function follow(key: int): void {
        const entry = cards.find(c => c.id === key)
        if (entry) go(groups.findIndex(g => g.kinds.includes(entry.kind)), key)
    }
    onCurrentChanged: { copied = ""; detail.contentY = 0 }
    onVisibleChanged: if (!visible) {
        preview = null; result = null; point.clear(); go(0, 0)
    }
    Shortcut { sequence: "Alt+6"; enabled: desk.visible && !desk.editor.visible; onActivated: desk.go(0, 0) }
    Shortcut { sequence: "Alt+7"; enabled: desk.visible && !desk.editor.visible; onActivated: desk.go(1, 0) }
    Shortcut { sequence: "Alt+8"; enabled: desk.visible && !desk.editor.visible; onActivated: desk.go(2, 0) }
    Shortcut { sequence: "Alt+9"; enabled: desk.visible && !desk.editor.visible; onActivated: desk.go(3, 0) }
    component Label: Text {
        Layout.fillWidth: true; textFormat: Text.PlainText; color: desk.host.ink
        font.family: desk.host.font.family; font.pixelSize: 14; wrapMode: Text.Wrap
    }
    component Button: ActionButton {
        font: desk.host.font; ink: desk.host.mint; enabled: !desk.adapter.busy
        implicitWidth: contentItem.implicitWidth + 17
    }
    component Field: Basic.TextField {
        Layout.fillWidth: true; padding: 8; font: desk.host.font; color: desk.host.ink
        placeholderTextColor: desk.host.muted; Accessible.name: placeholderText
        background: Rectangle { radius: 5; color: desk.host.panel
            border.color: parent.activeFocus ? desk.host.mint : desk.host.edge }
    }
    component Link: Basic.AbstractButton {
        id: link
        Layout.fillWidth: true; padding: 9; hoverEnabled: true
        background: Rectangle { radius: 5; color: link.hovered || link.visualFocus ? desk.host.chosen : desk.host.panel }
        contentItem: Label { text: link.text; color: link.enabled ? desk.host.mint : desk.host.muted }
    }
    spacing: 10
    RowLayout {
        visible: !!desk.modules[0] && (!desk.installed || !!desk.upgrade || (desk.page === 3 && !desk.writing))
        Label { text: !desk.installed ? qsTr("Enable Research and Library in this notebook.") :
            desk.upgrade ? qsTr("Upgrade %1 for the new fields.").arg(desk.upgrade.definition.label) :
            qsTr("Enable Writing to manage chapters and submissions.") }
        Button { text: desk.installed && desk.upgrade ? qsTr("Upgrade") : qsTr("Enable")
            objectName: "studyEnable"; fill: desk.host.chosen
            onClicked: !desk.installed ? desk.change(desk.modules[0], "enable") :
                desk.upgrade ? desk.change(desk.upgrade, "upgrade") : desk.change(desk.modules[2], "enable") }
    }
    RowLayout {
        visible: desk.installed && !desk.preview
        Repeater {
            model: desk.groups
            delegate: Button {
                required property var modelData
                required property int index
                objectName: "studyTab:" + index
                text: modelData.label + "  " + desk.cards.filter(c => modelData.kinds.includes(c.kind)).length
                fill: desk.page === index ? desk.host.chosen : "transparent"
                onClicked: desk.go(index, 0)
            }
        }
        Item { Layout.fillWidth: true }
        Label { Layout.fillWidth: false; color: desk.host.muted; text: desk.result ? "b" + desk.result.basis : "" }
        Field {
            id: point; objectName: "studyBasis"; placeholderText: qsTr("As of"); Layout.maximumWidth: 87
            enabled: !desk.adapter.busy
            validator: RegularExpressionValidator { regularExpression: /(b[1-9][0-9]*)?/ }
            onTextEdited: desk.result = null
            onAccepted: desk.load()
        }
        Button { text: qsTr("Preview"); objectName: "studyPreview"; enabled: point.acceptableInput && !desk.adapter.busy
            onClicked: desk.load() }
    }
    RowLayout {
        visible: !!desk.result && !desk.preview
        Field { id: filter; objectName: "studyFilter"; placeholderText: qsTr("Search this section") }
        Button { text: qsTr("Needs review"); fill: desk.flagged ? desk.host.chosen : "transparent"
            objectName: "studyIssues"; onClicked: desk.flagged = !desk.flagged }
        Button { visible: desk.page === 0; text: qsTr("Reading queue"); fill: desk.reading ? desk.host.chosen : "transparent"
            onClicked: desk.reading = !desk.reading }
        Button { visible: !desk.past && desk.page === 0 && desk.width >= 930; text: qsTr("Import references")
            onClicked: desk.adapter.chooseResearch("import", 0, 0) }
        Controls.ComboBox {
            id: kind
            visible: !desk.past && (desk.page !== 3 || desk.writing)
            Layout.preferredWidth: 155; Layout.preferredHeight: 38
            model: desk.groups[desk.page].kinds
            leftPadding: mirrored ? 32 : 9; rightPadding: mirrored ? 9 : 32
            contentItem: Label { text: kind.displayText; verticalAlignment: Text.AlignVCenter }
            background: Rectangle { radius: 5; color: desk.host.panel
                border.color: kind.activeFocus ? desk.host.mint : desk.host.edge }
        }
        Button { visible: kind.visible; text: qsTr("New record"); fill: desk.host.chosen
            onClicked: desk.editor.createKind(kind.currentText) }
    }
    Button { visible: !!desk.result && !desk.preview && !desk.past && desk.page === 0 && desk.width < 930
        text: qsTr("Import references"); onClicked: desk.adapter.chooseResearch("import", 0, 0) }
    ColumnLayout {
        visible: !!desk.preview
        Label { text: qsTr("Review %1 new references. Matching identifiers are skipped.").arg(desk.preview?.count || 0) }
        ListView {
            keyNavigationEnabled: false
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true
            model: desk.preview?.messages || []
            Controls.ScrollBar.vertical: Controls.ScrollBar {}
            delegate: Label { required property string modelData; width: ListView.view.width - 15; padding: 6; text: modelData }
        }
        RowLayout {
            Button { text: qsTr("Cancel"); onClicked: desk.preview = null }
            Button { text: qsTr("Import references"); fill: desk.host.chosen; enabled: !desk.adapter.busy && !!desk.preview?.count
                onClicked: desk.adapter.command("refs-import", {path: desk.preview.path, token: desk.preview.token}) }
        }
    }
    RowLayout {
        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 15
        visible: !desk.preview && !!desk.result
        ListView {
            id: list; objectName: "studyList"
            keyNavigationEnabled: false
            Layout.fillHeight: true; Layout.preferredWidth: Math.min(340, desk.width * 0.34)
            spacing: 5; clip: true; model: desk.entries
            currentIndex: desk.entries.findIndex(c => c.id === desk.current?.id)
            Keys.onDownPressed: if (currentIndex + 1 < count) desk.selected = desk.entries[currentIndex + 1].id
            Keys.onUpPressed: if (currentIndex > 0) desk.selected = desk.entries[currentIndex - 1].id
            Controls.ScrollBar.vertical: Controls.ScrollBar {}
            delegate: Basic.AbstractButton {
                id: row
                required property var modelData
                width: list.width - 11; padding: 10; hoverEnabled: true
                objectName: "studyRow:" + modelData.id
                Accessible.name: modelData.title
                background: Rectangle { radius: 6
                    color: row.modelData.id === desk.current?.id ? desk.host.chosen : desk.host.panel
                    border.color: row.visualFocus || row.hovered ? desk.host.mint : "transparent" }
                contentItem: ColumnLayout {
                    Label { text: row.modelData.title; font.bold: true }
                    Label { text: row.modelData.kind + "   /   " + row.modelData.state + "   #" + row.modelData.id
                        color: row.modelData.attention ? desk.host.gold : desk.host.muted; font.pixelSize: 12 }
                }
                onClicked: desk.selected = modelData.id
            }
        }
        Rectangle { Layout.fillHeight: true; implicitWidth: 1; color: desk.host.edge }
        Label { visible: !desk.current; text: desk.cards.length ? qsTr("No matching records.") :
            qsTr("Import a BibTeX or CSL JSON file, or create a source to begin.") }
        Flickable {
            id: detail; visible: !!desk.current
            Layout.fillHeight: true; Layout.fillWidth: true; clip: true
            contentWidth: width; contentHeight: body.implicitHeight; boundsBehavior: Flickable.StopAtBounds
            Controls.ScrollBar.vertical: Controls.ScrollBar {}
            ColumnLayout {
                id: body; width: detail.width - 13; spacing: 10
                Label { text: desk.current?.title || ""; objectName: "studyTitle"
                    font.family: desk.host.displayFace; font.pixelSize: 23 }
                Label { color: desk.host.mint; text: desk.current?.summary || ""; font.pixelSize: 16 }
                Label { color: desk.host.muted; text: !desk.current ? "" : desk.current.kind + "   /   " +
                    desk.current.state + "   /   #" + desk.current.id + "   /   b" + desk.current.revision }
                Flow {
                    Layout.fillWidth: true; spacing: 5
                    Button { visible: !desk.past; text: qsTr("Edit"); onClicked: desk.editor.showRecord(desk.current.id) }
                    Button { visible: !desk.past && !!desk.nextStage; text: qsTr("Next") + ": " + desk.nextStage
                        objectName: "studyNext"
                        onClicked: desk.adapter.command("record-set", {record: desk.current.id, basis: desk.current.revision,
                                                                     field: "state", value: desk.nextStage}) }
                    Button { visible: !!desk.current?.marker; objectName: "studyCopy"
                        text: desk.copied || qsTr("Copy citation")
                        onClicked: { desk.adapter.copyReference(desk.current.marker); desk.copied = desk.current.marker } }
                    Button { visible: !!desk.current?.editionBasis && !!desk.current?.manuscript && !desk.past && !desk.current?.attention
                        text: qsTr("Preview") + " b" + (desk.current?.editionBasis || "")
                        onClicked: { const record = desk.current; point.text = "b" + record.editionBasis
                            desk.go(3, record.manuscript); desk.load() } }
                    Button { visible: !desk.past && desk.manuscript; text: qsTr("Create Org draft"); objectName: "studyDraft"
                        enabled: !desk.adapter.busy && !desk.current?.attention
                        onClicked: desk.adapter.command("manuscript-draft", {record: desk.current.id, basis: desk.result.basis}) }
                    Button { visible: !desk.past && desk.manuscript; text: qsTr("Export draft PDF")
                        enabled: !desk.adapter.busy && !desk.current?.attention
                        onClicked: desk.adapter.chooseResearch("pdf", desk.current.id, desk.result.basis) }
                    Button { visible: desk.manuscript || desk.current?.kind === "bibliography"; text: "CSL JSON"
                        enabled: !desk.adapter.busy && !desk.current?.attention
                        onClicked: desk.adapter.chooseResearch("csl", desk.current.id, desk.result.basis) }
                    Button { visible: desk.manuscript || desk.current?.kind === "bibliography"; text: "BibTeX"
                        enabled: !desk.adapter.busy && !desk.current?.attention
                        onClicked: desk.adapter.chooseResearch("bib", desk.current.id, desk.result.basis) }
                }
                Label { visible: desk.manuscript; color: desk.host.muted
                    text: qsTr("Drafts include the full note linked to each chapter. Review the text before sharing.") }
                Repeater {
                    model: desk.current?.issues || []
                    delegate: Label { required property string modelData; text: modelData; color: desk.host.gold }
                }
                Repeater {
                    model: desk.current?.details || []
                    delegate: Label { required property string modelData; text: modelData
                        color: modelData.startsWith("Contradicts:") || modelData.startsWith("Contrary-book:") ? desk.host.gold :
                            modelData.startsWith("Supports:") ? desk.host.mint : desk.host.ink }
                }
                Label { visible: !!desk.current?.related.length; text: qsTr("Linked records"); font.bold: true; topPadding: 5 }
                Repeater {
                    model: desk.current?.related || []
                    delegate: Link { required property var modelData; text: modelData.label
                        objectName: "studyLink:" + modelData.id; onClicked: desk.follow(modelData.id) }
                }
                Label { visible: !!desk.current?.documents.length; text: qsTr("Notes and attachments"); font.bold: true; topPadding: 5 }
                Repeater {
                    model: desk.current?.documents || []
                    delegate: Link { required property var modelData; text: [modelData.label].concat(modelData.files).join("   /   ") +
                            (modelData.development ? "   /   " + qsTr("Development links") + ": " + modelData.development : "")
                        enabled: !desk.past && !desk.adapter.busy; onClicked: desk.noteRequested(modelData.id) }
                }
            }
        }
    }
}
