pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Dialogs
import QtQuick.Layouts

Basic.Popup {
    id: panel
    objectName: "mailReview"
    required property var host
    required property var adapter
    property var queue: []
    property var item: null
    readonly property var kinds: ["correspondence", "note", "task", "project"]
    readonly property var directions: ["unknown", "outgoing", "incoming"]
    readonly property bool ready: !!item && !item.duplicate && !adapter.busy
    anchors.centerIn: Basic.Overlay.overlay
    width: Math.min(host.width - 32, 980)
    height: Math.min(host.height - 32, 680)
    modal: true; focus: true; padding: 20
    closePolicy: Basic.Popup.CloseOnEscape
    Basic.Overlay.modal: Rectangle { color: "#aa020812" }
    background: Rectangle { color: panel.host.paper; radius: panel.host.rounding; border.color: panel.host.edge }
    onClosed: { queue = []; item = null }
    function choose(): void { picker.open() }
    function files(urls): bool {
        const inputs = Array.from(urls, u => ({path: adapter.localMessage(u)}))
        if (!inputs.length || inputs.some(s => !s.path)) return false
        review(inputs)
        return true
    }
    function review(inputs): void {
        queue = inputs
        open()
        preview()
    }
    function preview(): void {
        item = null
        if (queue.length) adapter.command("mail-preview", queue[0])
    }
    function choices(rows, type) {
        return [{id: 0, title: qsTr("Not linked")}].concat((rows || []).filter(r => r.kind === type)
            .map(r => ({id: r.id, title: r.title + "  #" + r.id})))
    }
    function receive(data): void {
        if (!visible || !queue.length) return
        item = data
        kind.currentIndex = Math.max(0, kinds.indexOf(queue[0].kind))
        direction.currentIndex = directions.indexOf(data.direction)
        project.model = choices(adapter.state.records, "project")
        contact.model = choices(adapter.state.contacts, "person")
        company.model = choices(adapter.state.contacts, "organisation")
        project.currentIndex = contact.currentIndex = company.currentIndex = 0
        day.clear()
        letter.contentY = 0
    }
    function next(): void {
        if (queue.length <= 1) close()
        else { queue = queue.slice(1); preview() }
    }
    function save(): void {
        adapter.command("mail-import", Object.assign({}, queue[0], {token: item.token,
            kind: kinds[kind.currentIndex], direction: directions[direction.currentIndex],
            project: project.currentValue, contact: contact.currentValue, organisation: company.currentValue,
            followUp: day.text.trim()}))
    }
    FileDialog {
        id: picker
        fileMode: FileDialog.OpenFiles
        title: qsTr("Import correspondence")
        nameFilters: ["Email (*.eml *.EML)"]
        onAccepted: panel.files(selectedFiles)
    }
    component Label: Text {
        Layout.fillWidth: true; font: panel.host.font; color: panel.host.ink
        textFormat: Text.PlainText; elide: Text.ElideRight
    }
    component Choice: Basic.ComboBox {
        Layout.fillWidth: true; font: panel.host.font; textRole: "title"; valueRole: "id"
        palette.text: panel.host.ink; palette.buttonText: panel.host.ink
        palette.button: panel.host.panel; palette.base: panel.host.paper
        palette.window: panel.host.paper; palette.windowText: panel.host.ink
        palette.highlight: panel.host.chosen; palette.highlightedText: panel.host.mint
    }
    component Button: ActionButton { font: panel.host.font; ink: panel.host.mint }
    contentItem: ColumnLayout {
        spacing: 10
        RowLayout {
            Label { text: qsTr("Import correspondence"); font.family: panel.host.displayFace; font.pixelSize: 24 }
            Label { Layout.fillWidth: false; color: panel.host.mint; text: panel.adapter.notebookName + "  /  " + panel.queue.length }
        }
        Label { visible: !!panel.adapter.error; text: panel.adapter.error; color: panel.host.gold; wrapMode: Text.Wrap }
        Label {
            visible: !!panel.item?.duplicate; color: panel.host.gold
            text: qsTr("Already captured in note #%1").arg(panel.item?.duplicate || 0)
        }
        RowLayout {
            Layout.fillHeight: true; spacing: 20
            Rectangle {
                Layout.fillWidth: true; Layout.minimumWidth: 260; Layout.fillHeight: true
                radius: panel.host.rounding; color: panel.host.panel
                Flickable {
                    id: letter
                    anchors.fill: parent; anchors.margins: 16; clip: true
                    contentWidth: width; contentHeight: content.implicitHeight
                    Basic.ScrollBar.vertical: Basic.ScrollBar {}
                    ColumnLayout {
                        id: content
                        width: letter.width - 12; spacing: 9
                        Label { text: panel.item?.subject || ""; font.pixelSize: 20; wrapMode: Text.Wrap }
                        Label { text: panel.item?.date || ""; color: panel.host.muted }
                        Label {
                            text: [panel.item?.from, panel.item?.to, panel.item?.cc].filter(Boolean).join("\n")
                            wrapMode: Text.Wrap
                        }
                        Repeater {
                            model: panel.item?.files || []
                            Label {
                                required property var modelData
                                color: panel.host.mint; wrapMode: Text.Wrap
                                text: [modelData.name, ...modelData.editions.map(e => e.reference)].join("   /   ")
                            }
                        }
                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: panel.host.edge }
                        Label { text: panel.item?.body || ""; wrapMode: Text.Wrap; elide: Text.ElideNone }
                    }
                }
            }
            Flickable {
                Layout.preferredWidth: Math.min(330, panel.width * 0.41); Layout.fillHeight: true
                contentWidth: width; contentHeight: controls.implicitHeight; clip: true
                Basic.ScrollBar.vertical: Basic.ScrollBar {}
                ColumnLayout {
                    id: controls
                    width: parent.width - 10; spacing: 7; enabled: panel.ready
                    Label { text: qsTr("Save as"); color: panel.host.muted }
                    Choice {
                        id: kind; textRole: ""; valueRole: ""
                        model: [qsTr("Correspondence"), qsTr("New note"), qsTr("Proposed task"), qsTr("Project")]
                    }
                    Choice {
                        id: direction; textRole: ""; valueRole: ""
                        model: [qsTr("Unspecified"), qsTr("Outgoing"), qsTr("Incoming")]
                    }
                    Label { text: qsTr("Project"); color: panel.host.muted }
                    Choice { id: project; objectName: "mailProject" }
                    Label { text: qsTr("Contact"); color: panel.host.muted }
                    Choice { id: contact }
                    Label { text: qsTr("Organisation"); color: panel.host.muted }
                    Choice { id: company }
                    Label { text: qsTr("Follow-up"); color: panel.host.muted }
                    Basic.TextField {
                        id: day; Layout.fillWidth: true; font: panel.host.font; padding: 9
                        placeholderText: "YYYY-MM-DD   /   09:00"; placeholderTextColor: panel.host.muted
                        color: panel.host.ink; background: Rectangle { color: panel.host.panel; radius: 5 }
                    }
                }
            }
        }
        RowLayout {
            Button { text: qsTr("Cancel"); onClicked: panel.close() }
            Button { text: qsTr("Refresh"); enabled: !panel.adapter.busy; onClicked: panel.preview() }
            Item { Layout.fillWidth: true }
            Button { text: qsTr("Skip"); visible: panel.queue.length > 1; enabled: !panel.adapter.busy; onClicked: panel.next() }
            Button {
                objectName: "mailSave"; text: qsTr("Save with original .eml")
                enabled: panel.ready && (kind.currentIndex < 2 || project.currentValue > 0)
                fill: panel.host.chosen; onClicked: panel.save()
            }
        }
    }
}
