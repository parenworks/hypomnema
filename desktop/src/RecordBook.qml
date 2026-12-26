pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

Basic.Popup {
    id: panel
    objectName: "recordBook"
    required property var host
    required property var adapter
    property var snapshot: ({})
    readonly property var rows: snapshot.records || []
    readonly property var types: snapshot.recordTypes || []
    readonly property var views: snapshot.recordViews || []
    property var selected: null
    property bool refreshing: false
    property int requested: 0
    property string newKind: ""
    function createKind(kind: string): void {
        newKind = kind
        open()
    }
    function showRecord(key: int): void {
        requested = key
        open()
    }
    property var drafts: ({})
    readonly property var schema: types.find(t => t.key === selected?.kind)
    readonly property var fields: (schema?.fields || []).filter(f => !f.target)
    readonly property var roles: [{name: "document", target: ""}].concat((schema?.fields || []).filter(f => f.target))
    readonly property var role: roles[relation.currentIndex]
    readonly property var targets: role?.target ? rows.filter(r => r.kind === role.target && r.id !== selected?.id)
                                               : snapshot.library || []
    readonly property var target: targets[targetChoice.currentIndex]
    readonly property var visibleRows: {
        const view = views[viewChoice.currentIndex - 1]
        const list = view ? view.ids.map(key => rows.find(r => r.id === key)).filter(Boolean) : rows
        const q = filter.text.toLowerCase()
        return list.filter(r => [r.title, r.kind, "#" + r.id].concat(r.fields.map(f => f[2]))
                           .some(v => v.toLowerCase().includes(q)))
    }
    readonly property bool creating: !selected
    anchors.centerIn: Basic.Overlay.overlay
    modal: true; focus: true; padding: 20
    width: Math.min(host.width - 40, 1000); height: Math.min(host.height - 40, 740)
    Basic.Overlay.modal: Rectangle { color: "#aa020812" }
    background: Rectangle { color: panel.host.paper; radius: panel.host.rounding; border.color: panel.host.edge }
    // Pin revisions and picker options together. A background refresh cannot
    // substitute a different target or silently advance the editing basis.
    function load(key, preserve = false): void {
        snapshot = adapter.state
        select(rows.find(r => r.id === key) || rows[0] || null, preserve)
    }
    function select(row, preserve = false): void {
        selected = row
        if (!preserve) {
            drafts = ({})
            name.text = row?.title || ""
        }
        relation.currentIndex = 0
        if (!preserve) scroll.Controls.ScrollBar.vertical.position = 0
        targetChoice.currentIndex = Math.max(0, targets.findIndex(n => n.id === snapshot.note?.id))
        if (!row) name.forceActiveFocus()
    }
    function update(op: string, data): void {
        if (!adapter.busy) adapter.command(op, Object.assign({record: selected?.id, basis: selected?.revision}, data))
    }
    function saveName(): void {
        if (name.text.trim() && !adapter.busy)
            update(creating ? "record-new" : "record-name", {title: name.text.trim(), kind: types[type.currentIndex]?.key})
    }
    function linkedTitle(pair): string {
        const list = pair[0] === "document" ? snapshot.library || [] : rows
        return (list.find(r => r.id === pair[1])?.title || qsTr("Unavailable")) + "  #" + pair[1]
    }
    onOpened: {
        filter.clear()
        viewChoice.currentIndex = 0
        load(requested)
        if (newKind || requested < 0) {
            select(null)
            type.currentIndex = types.findIndex(t => t.key === (newKind || "project"))
            newKind = ""
        }
        requested = 0
        if (!creating) filter.forceActiveFocus()
    }
    Connections {
        target: panel.adapter
        function onWorkspaceUpdated(op) {
            if (!panel.visible) return
            if (op.startsWith("record-")) panel.load(panel.adapter.state.updatedRecord, op !== "record-new")
            if (op === "refresh" && panel.refreshing) {
                panel.refreshing = false
                panel.load(panel.selected?.id)
            }
        }
    }
    component Label: Text {
        Layout.fillWidth: true; color: panel.host.ink; textFormat: Text.PlainText
        font.family: panel.host.font.family; font.pixelSize: 14; elide: Text.ElideRight
    }
    component Button: ActionButton { ink: panel.host.mint; font: panel.host.font; enabled: !panel.adapter.busy }
    component Field: Basic.TextField {
        Layout.fillWidth: true; Layout.preferredWidth: 125; padding: 10; font: panel.host.font
        color: panel.host.ink; placeholderTextColor: panel.host.muted; Accessible.name: placeholderText
        background: Rectangle { radius: panel.host.rounding; color: panel.host.panel
            border.color: parent.activeFocus ? panel.host.mint : panel.host.edge }
    }
    component Choice: Controls.ComboBox {
        id: box
        Layout.fillWidth: true; Layout.preferredWidth: 135; Layout.preferredHeight: 40
        leftPadding: mirrored ? 35 : 10; rightPadding: mirrored ? 10 : 35
        contentItem: Label { text: box.displayText; verticalAlignment: Text.AlignVCenter }
        background: Rectangle { radius: panel.host.rounding; color: panel.host.panel
            border.color: box.activeFocus ? panel.host.mint : panel.host.edge }
    }
    contentItem: ColumnLayout {
        LayoutMirroring.enabled: panel.host.rtl; LayoutMirroring.childrenInherit: true
        spacing: 12
        RowLayout {
            Label { text: qsTr("Records"); font.family: panel.host.displayFace; font.pixelSize: 27 }
            Button { glyph: "plus"; text: qsTr("New record"); objectName: "newRecord"
                fill: panel.host.chosen; onClicked: panel.select(null) }
            Button { text: qsTr("Refresh"); onClicked: { panel.refreshing = true; panel.adapter.refresh() } }
            Button { glyph: "close"; hint: qsTr("Close panel"); onClicked: panel.close() }
        }
        Label { text: panel.adapter.error; color: panel.host.gold; visible: !!text }
        RowLayout {
            Layout.fillWidth: true; Layout.fillHeight: true; spacing: 18
            ColumnLayout {
                Layout.preferredWidth: Math.min(285, panel.width * 0.29); Layout.fillHeight: true
                Field { id: filter; placeholderText: qsTr("Filter"); onAccepted: if (list.count) panel.select(panel.visibleRows[0]) }
                Choice { id: viewChoice; visible: panel.views.length > 0; Accessible.name: qsTr("Records")
                    model: [qsTr("All records")].concat(panel.views.map(v => v.label)) }
                ListView {
                    id: list
                    keyNavigationEnabled: false
                    Layout.fillWidth: true; Layout.fillHeight: true; spacing: 4; clip: true
                    model: panel.visibleRows
                    Controls.ScrollBar.vertical: Controls.ScrollBar {}
                    Label { anchors.centerIn: parent; visible: !list.count; color: panel.host.muted; text: qsTr("No records") }
                    delegate: Basic.AbstractButton {
                        id: row
                        required property var modelData
                        width: list.width - 8; height: 62; padding: 9; hoverEnabled: true
                        Accessible.name: modelData.title
                        onClicked: panel.select(modelData)
                        background: Rectangle {
                            radius: panel.host.rounding
                            color: panel.selected?.id === row.modelData.id ? panel.host.chosen
                                 : row.hovered ? panel.host.panel : "transparent"
                            border.color: row.visualFocus ? panel.host.mint : "transparent"
                        }
                        contentItem: ColumnLayout {
                            Label { text: row.modelData.title; font.bold: true }
                            Label { text: row.modelData.kind + "   #" + row.modelData.id; color: panel.host.muted; font.pixelSize: 12 }
                        }
                    }
                }
            }
            Rectangle { Layout.fillHeight: true; implicitWidth: 1; color: panel.host.edge }
            Controls.ScrollView {
                id: scroll
                Layout.fillHeight: true; Layout.fillWidth: true; clip: true
                contentWidth: availableWidth
                ColumnLayout {
                    width: scroll.availableWidth - 12; spacing: 10
                    Label { color: panel.host.mint; font.bold: true
                        text: panel.creating ? qsTr("New record") : (panel.schema?.label || panel.selected.kind)
                            + "   #" + panel.selected.id + "   /   b" + panel.selected.revision }
                    Choice { id: type; objectName: "recordType"; visible: panel.creating
                        Accessible.name: qsTr("Type"); model: panel.types.map(t => t.label) }
                    RowLayout {
                        Field { id: name; objectName: "recordName"; placeholderText: qsTr("Name"); onAccepted: panel.saveName() }
                        Button { text: qsTr("Save"); objectName: "saveRecord"; fill: panel.host.chosen
                            enabled: !!name.text.trim() && name.text.trim() !== panel.selected?.title && !panel.adapter.busy
                            onClicked: panel.saveName() }
                    }
                    Label { text: qsTr("Relationships"); visible: !panel.creating; color: panel.host.mint; font.bold: true; topPadding: 9 }
                    RowLayout {
                        visible: !panel.creating
                        Choice { id: relation; Accessible.name: qsTr("Relationships"); model: panel.roles.map(r => r.name)
                            Layout.preferredWidth: 134; Layout.fillWidth: false
                            onActivated: targetChoice.currentIndex = 0 }
                        Choice { id: targetChoice; Accessible.name: qsTr("Target"); objectName: "linkTarget"
                            model: panel.targets.map(n => n.title + "  #" + n.id) }
                        Button { text: qsTr("Add"); objectName: "linkRecord"
                            enabled: !panel.adapter.busy && !!panel.target && panel.selected?.id > 0
                                && !panel.selected.links.some(p => p[0] === panel.role.name && p[1] === panel.target.id)
                            onClicked: panel.update("record-link", {role: panel.role.name, target: panel.target.id}) }
                    }
                    Label { text: qsTr("Properties"); visible: !panel.creating; color: panel.host.mint; font.bold: true; topPadding: 9 }
                    Repeater {
                        model: panel.fields
                        delegate: RowLayout {
                            id: field
                            required property var modelData
                            readonly property string saved: panel.selected?.fields.find(f => f[0] === modelData.name)?.[2] || ""
                            function save(): void {
                                if (apply.enabled) panel.update("record-set", {field: modelData.name, value: input.text || null})
                            }
                            Label { text: field.modelData.name; Layout.preferredWidth: 94; Layout.fillWidth: false }
                            Field {
                                id: input
                                objectName: "property:" + field.modelData.name
                                text: panel.drafts["field/" + field.modelData.name] ?? field.saved
                                onTextEdited: panel.drafts["field/" + field.modelData.name] = text
                                Accessible.name: field.modelData.name
                                placeholderText: panel.selected?.kind === "work-item" && field.modelData.name === "category"
                                    ? (panel.snapshot.workCategories || []).join(" / ")
                                    : panel.selected?.kind === "work-item" && field.modelData.name === "state" ? "ready / doing / done"
                                    : field.modelData.kind === "boolean" ? "true / false"
                                    : field.modelData.kind === "date" ? "YYYY-MM-DD" : field.modelData.kind
                                onAccepted: field.save()
                            }
                            Button { id: apply; text: qsTr("Save"); enabled: !panel.adapter.busy && input.text !== field.saved
                                onClicked: field.save() }
                        }
                    }
                    Repeater {
                        model: (panel.selected?.fields || []).filter(f => !panel.fields.some(s => s.name === f[0]))
                        delegate: Label { required property var modelData; text: modelData[0] + ": " + modelData[2]; wrapMode: Text.Wrap }
                    }
                    Label { text: qsTr("Relationships"); visible: !!panel.selected?.links.length
                        color: panel.host.mint; font.bold: true; topPadding: 9 }
                    Repeater {
                        model: panel.selected?.links || []
                        delegate: RowLayout {
                            id: connectionRow
                            required property var modelData
                            Label { text: connectionRow.modelData[0]; color: panel.host.muted; Layout.fillWidth: false; Layout.preferredWidth: 94 }
                            Basic.AbstractButton {
                                Layout.fillWidth: true; implicitHeight: 36; Accessible.name: panel.linkedTitle(connectionRow.modelData)
                                contentItem: Label { text: panel.linkedTitle(connectionRow.modelData); color: panel.host.mint; verticalAlignment: Text.AlignVCenter }
                                onClicked: {
                                    const key = connectionRow.modelData[1]
                                    if (connectionRow.modelData[0] === "document") { panel.close(); panel.host.openNote(key) }
                                    else panel.select(panel.rows.find(r => r.id === key))
                                }
                            }
                            Button { text: qsTr("Unlink"); ink: panel.host.gold
                                onClicked: panel.update("record-unlink", {role: connectionRow.modelData[0], target: connectionRow.modelData[1]}) }
                        }
                    }
                }
            }
        }
    }
}
