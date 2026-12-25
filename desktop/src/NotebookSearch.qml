pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Basic

Basic.Popup {
    id: panel
    required property var host
    required property var adapter
    property var selected: []
    property bool submitted: false
    readonly property var results: {
        const rows = []
        if (visible && submitted) {
            for (const book of adapter.notebooks)
                for (const row of adapter.otherPlans[book.path] || [])
                    rows.push({book: book, id: row.id, title: row.title})
        }
        return rows
    }
    objectName: "notebookSearch"
    anchors.centerIn: Basic.Overlay.overlay
    width: Math.min(host.width - 40, 730); height: Math.min(host.height - 40, 560)
    modal: true; focus: true; padding: 20
    background: Rectangle { color: panel.host.paper; border.color: panel.host.edge; radius: panel.host.rounding }
    Basic.Overlay.modal: Rectangle { color: "#aa020812" }
    function start(): void {
        if (!query.text.trim()) return
        submitted = true
        adapter.searchBooks(selected, query.text)
        list.currentIndex = 0
        list.forceActiveFocus()
    }
    function clearResults(): void {
        submitted = false
        adapter.closePlans()
    }
    function visit(row): void {
        if (!row || !host.canSwitch) return
        if (row.book.active) {
            close()
            host.openNote(row.id)
        } else if (adapter.visitPlan(row.book.path, row.id, 0)) adapter.activateNotebook()
    }
    onOpened: { adapter.reloadNotebooks(); query.forceActiveFocus() }
    onClosed: { clearResults(); selected = []; query.clear() }
    component Label: Text {
        textFormat: Text.PlainText; font: panel.host.font; color: panel.host.ink; elide: Text.ElideRight
    }
    component Button: ActionButton { ink: panel.host.mint; font: panel.host.font }
    contentItem: ColumnLayout {
        spacing: 12
        LayoutMirroring.enabled: panel.host.rtl; LayoutMirroring.childrenInherit: true
        RowLayout {
            Glyph { name: "search"; ink: panel.host.mint; size: 24 }
            Label { Layout.fillWidth: true; text: qsTr("Search notebooks"); font.family: panel.host.displayFace; font.pixelSize: 25 }
            Button { glyph: "close"; hint: qsTr("Close panel"); onClicked: panel.close() }
        }
        RowLayout {
            Basic.TextField {
                id: query
                objectName: "bookQuery"
                Layout.fillWidth: true; padding: 11; color: panel.host.ink; font: panel.host.font
                placeholderText: qsTr("Text, #tag or @collection"); placeholderTextColor: panel.host.muted
                Accessible.name: placeholderText
                background: Rectangle { radius: 6; color: panel.host.panel
                    border.color: parent.activeFocus ? panel.host.mint : panel.host.edge }
                onTextEdited: if (panel.submitted) panel.clearResults()
                onAccepted: panel.start()
            }
            Button { text: qsTr("Search"); fill: panel.host.chosen; enabled: !!query.text.trim()
                objectName: "runBookSearch"; onClicked: panel.start() }
        }
        ListView {
            orientation: ListView.Horizontal; Layout.fillWidth: true; Layout.preferredHeight: 44; clip: true; spacing: 6
            model: panel.adapter.notebooks
            Basic.ScrollBar.horizontal: Basic.ScrollBar {}
            delegate: Button {
                id: source
                required property var modelData
                required property int index
                readonly property bool included: modelData.active || panel.selected.includes(modelData.path)
                objectName: "searchSource:" + index
                glyph: included ? "check" : "plus"; text: modelData.name
                edge: modelData.active ? panel.host.mint : panel.host.edge
                fill: included ? panel.host.chosen : "transparent"
                ink: included ? panel.host.mint : panel.host.muted
                Accessible.role: Accessible.CheckBox; Accessible.checked: included
                onClicked: {
                    if (modelData.active) return
                    panel.selected = included ? panel.selected.filter(path => path !== modelData.path)
                                              : panel.selected.concat([modelData.path])
                    if (panel.submitted) panel.start()
                }
            }
        }
        Label { visible: !!text; color: panel.host.gold; Layout.fillWidth: true; wrapMode: Text.Wrap
            text: panel.adapter.unavailablePlans.length ? qsTr("Unavailable: %1").arg(panel.adapter.unavailablePlans.join(", "))
                                                        : panel.adapter.notebookError }
        ListView {
            id: list
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 4
            model: panel.results; currentIndex: count ? 0 : -1
            Basic.ScrollBar.vertical: Basic.ScrollBar {}
            Keys.onReturnPressed: panel.visit(panel.results[currentIndex])
            Keys.onUpPressed: event => {
                if (currentIndex === 0) query.forceActiveFocus()
                else event.accepted = false
            }
            Label {
                anchors.centerIn: parent; color: panel.host.muted
                visible: !list.count && !panel.adapter.unavailablePlans.length
                text: !panel.submitted ? qsTr("Choose notebooks for this search only.")
                    : panel.adapter.loadingPlans ? qsTr("Working") : qsTr("No matching notes")
            }
            delegate: Basic.AbstractButton {
                id: result
                required property var modelData
                objectName: "bookResult:" + modelData.book.name + ":" + modelData.id
                width: list.width - 10; height: 49; padding: 12; hoverEnabled: true
                Accessible.name: modelData.title + " / " + modelData.book.name
                background: Rectangle { radius: 6; color: result.hovered || result.ListView.isCurrentItem
                    ? panel.host.chosen : panel.host.panel }
                contentItem: RowLayout {
                    Label { Layout.fillWidth: true; text: result.modelData.title }
                    Glyph { name: result.modelData.book.encrypted ? "lock" : "all"; ink: panel.host.muted; size: 15 }
                    Label { color: panel.host.mint; text: result.modelData.book.name; Layout.maximumWidth: 190 }
                    Glyph { name: panel.host.rtl ? "left" : "right"; ink: panel.host.muted; size: 15 }
                }
                onClicked: panel.visit(modelData)
            }
        }
    }
}
