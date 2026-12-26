pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

Basic.Popup {
    id: inbox
    objectName: "requestInbox"
    required property var host
    required property var adapter
    required property var editor
    readonly property var projects: (adapter.state.records || []).filter(r => r.kind === "project")
    readonly property var entries: adapter.state.requests || []
    readonly property var pending: entries.filter(r => r.state === "pending")
    property var projectChoices: []
    property var contacts: []
    readonly property var categories: [qsTr("Task"), qsTr("Milestone"), qsTr("Deliverable"), qsTr("Risk"), qsTr("Decision")]
    property var selected: null
    property bool archive: false
    property bool composing: false
    property bool revising: false
    readonly property bool form: composing || revising
    readonly property bool unsaved: !!reason.text || (composing && !!(sender.text || body.text || subject.text || due.text))
        || (revising && !!selected && (subject.text !== selected.subject || due.text !== selected.due
            || adapter.state.workCategories[category.currentIndex] !== selected.category))
    property bool confirming: false
    readonly property bool changed: !!selected && !entries.some(r => r.id === selected.id && r.revision === selected.revision)
    readonly property bool editable: !!selected && selected.state === "pending" && !changed
    readonly property bool valid: !!subject.text.trim() && due.acceptableInput &&
        (!composing || (project.currentIndex >= 0 && !!sender.text.trim() && !!body.text.trim() && !!steps.text.trim()))
    anchors.centerIn: Basic.Overlay.overlay
    modal: true; focus: true; padding: 18
    width: Math.min(host.width - 32, 1050); height: Math.min(host.height - 32, 700)
    Basic.Overlay.modal: Rectangle { color: "#aa020812" }
    background: Rectangle { color: inbox.host.paper; radius: inbox.host.rounding; border.color: inbox.host.edge }
    function showRequest(key) {
        if (!form && !unsaved) {
            archive = true
            select(entries.find(r => r.id === key))
        }
        open()
    }
    function select(row) {
        confirming = false
        selected = row || null
        composing = revising = false
        reason.clear()
        detail.Controls.ScrollBar.vertical.position = 0
    }
    function start(edit) {
        revising = edit
        composing = !edit
        if (!edit) {
            selected = null
            projectChoices = projects.map(r => ({id: r.id, title: r.title + "  #" + r.id}))
            contacts = [{title: qsTr("Not linked"), id: 0}].concat((adapter.state.contacts || [])
                .map(r => ({id: r.id, title: r.title + "  #" + r.id})))
            project.currentIndex = contact.currentIndex = 0
        }
        if (!edit) steps.text = qsTr("Review")
        subject.text = edit ? selected.subject : ""
        due.text = edit ? selected.due : ""
        category.currentIndex = edit ? adapter.state.workCategories.indexOf(selected.category) : 0
        subject.forceActiveFocus()
    }
    function discard() {
        if (unsaved && !confirming) { confirming = true; return }
        sender.clear(); body.clear()
        select(selected || pending[0])
    }
    function decide(action) {
        adapter.command("request-review", {id: selected.id, revision: selected.revision, action: action,
            reason: reason.text, subject: subject.text.trim(), due: due.text,
            category: adapter.state.workCategories[category.currentIndex]})
    }
    onOpened: {
        if (form) subject.forceActiveFocus()
        else {
            if (!selected) select((archive ? entries : pending)[0])
            create.forceActiveFocus()
        }
    }
    onClosed: confirming = false
    Shortcut { sequence: "Ctrl+N"; enabled: inbox.visible && !inbox.editor.visible && !inbox.form && create.enabled
        onActivated: inbox.start(false) }
    Connections {
        target: inbox.adapter
        function onWorkspaceUpdated(op) {
            if (op !== "request-new" && op !== "request-review") return
            const row = inbox.entries.find(r => r.id === inbox.adapter.state.note.id)
            inbox.archive = row?.state !== "pending"
            inbox.select(row)
            sender.clear(); body.clear(); contact.currentIndex = 0
        }
    }
    component Label: Text {
        Layout.fillWidth: true; textFormat: Text.PlainText; wrapMode: Text.Wrap
        font.family: inbox.host.font.family; font.pixelSize: 14; color: inbox.host.ink
    }
    component Button: ActionButton { ink: inbox.host.mint; font: inbox.host.font; enabled: !inbox.adapter.busy }
    component Field: Basic.TextField {
        Layout.fillWidth: true; Layout.minimumWidth: 0; padding: 8
        color: inbox.host.ink; font: inbox.host.font; placeholderTextColor: inbox.host.muted
        Accessible.name: placeholderText; selectByMouse: true
        background: Rectangle { radius: 5; color: inbox.host.panel; border.color: parent.activeFocus ? inbox.host.mint : inbox.host.edge }
    }
    component Picker: Controls.ComboBox {
        id: choice
        Layout.fillWidth: true; Layout.preferredWidth: 130; Layout.preferredHeight: 36
        contentItem: Label { text: choice.displayText; elide: Text.ElideRight; maximumLineCount: 1; verticalAlignment: Text.AlignVCenter }
        background: Rectangle { radius: 5; color: inbox.host.panel; border.color: choice.activeFocus ? inbox.host.mint : inbox.host.edge }
    }
    contentItem: ColumnLayout {
        LayoutMirroring.enabled: inbox.host.rtl
        LayoutMirroring.childrenInherit: true
        spacing: 10
        RowLayout {
            Label { text: qsTr("Requests"); font.family: inbox.host.displayFace; font.pixelSize: 25 }
            Button { visible: !inbox.form; enabled: !inbox.unsaved && !inbox.adapter.busy; text: qsTr("Pending") + "  " + inbox.pending.length
                fill: inbox.archive ? "transparent" : inbox.host.chosen
                onClicked: { inbox.archive = false; inbox.select(inbox.pending[0]) } }
            Button { visible: !inbox.form; enabled: !inbox.unsaved && !inbox.adapter.busy; text: qsTr("All requests")
                fill: inbox.archive ? inbox.host.chosen : "transparent"
                onClicked: { inbox.archive = true; inbox.select(inbox.entries[0]) } }
            Button { id: create; objectName: "newRequest"; visible: !inbox.form
                glyph: "plus"; text: qsTr("New request"); enabled: !inbox.unsaved && !inbox.adapter.busy && inbox.projects.length > 0
                onClicked: inbox.start(false) }
            Button { glyph: "close"; hint: qsTr("Close panel"); onClicked: inbox.close() }
        }
        Label { visible: !!text; color: inbox.host.gold
            text: inbox.changed ? qsTr("Changed elsewhere. Select the request again.") : inbox.adapter.error }
        RowLayout {
            spacing: 16; visible: !inbox.form
            ListView {
                id: queue
                keyNavigationEnabled: false
                Layout.fillHeight: true; Layout.preferredWidth: Math.min(300, inbox.width * 0.3)
                clip: true; spacing: 6
                model: inbox.archive ? inbox.entries : inbox.pending
                delegate: Basic.AbstractButton {
                    id: entry
                    required property var modelData
                    width: queue.width - 10; padding: 11
                    enabled: !inbox.adapter.busy && !inbox.unsaved
                    Accessible.name: modelData.subject
                    background: Rectangle {
                        radius: 6; color: inbox.selected?.id === entry.modelData.id ? inbox.host.chosen : inbox.host.panel
                        border.color: entry.visualFocus || entry.hovered ? inbox.host.mint : inbox.host.edge
                    }
                    contentItem: ColumnLayout {
                        Label { color: inbox.host.mint; font.pixelSize: 12
                            text: "#" + entry.modelData.id + "   " + (entry.modelData.stage ||
                                (entry.modelData.work ? qsTr("Approved") : qsTr("Declined"))) }
                        Label { text: entry.modelData.subject; font.bold: true }
                        Label { text: entry.modelData.from; color: inbox.host.muted }
                    }
                    onClicked: inbox.select(modelData)
                }
                Controls.ScrollBar.vertical: Controls.ScrollBar {}
            }
            ColumnLayout {
                Layout.fillWidth: true; Layout.fillHeight: true
                Label { visible: !inbox.selected
                    text: !inbox.projects.length ? qsTr("Create a project first.") : qsTr("No pending requests.") }
                Controls.ScrollView {
                    id: detail
                    visible: !!inbox.selected; Layout.fillWidth: true; Layout.fillHeight: true
                    clip: true; contentWidth: availableWidth
                    ColumnLayout {
                        width: detail.availableWidth - 14; spacing: 10
                        Label { font.pixelSize: 21; font.bold: true; text: inbox.selected?.subject || "" }
                        Label { text: inbox.selected?.from || ""; color: inbox.host.mint }
                        Label { color: inbox.host.muted; text: inbox.selected ? [
                            inbox.projects.find(p => p.id === Number(inbox.selected.project))?.title,
                            inbox.categories[inbox.adapter.state.workCategories.indexOf(inbox.selected.category)],
                            inbox.selected.due, inbox.adapter.state.library.find(c => c.id === Number(inbox.selected.contact))?.title,
                            "b" + inbox.selected.revision].filter(Boolean).join("   /   ") : "" }
                        Label { text: inbox.selected?.message || ""; font.pixelSize: 16 }
                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: inbox.host.edge }
                        Label { color: inbox.host.gold; text: inbox.selected?.route || "" }
                        Label { color: inbox.host.muted; font.family: inbox.host.mono; font.pixelSize: 12
                            text: inbox.selected?.log || "" }
                    }
                }
                Field { id: reason; visible: inbox.editable || !!text; placeholderText: qsTr("Comment (required to decline)"); maximumLength: 500 }
                RowLayout {
                    visible: inbox.editable
                    Button { text: qsTr("Revise"); onClicked: inbox.start(true) }
                    Button { text: qsTr("Decline"); ink: inbox.host.gold; enabled: !inbox.adapter.busy && !!reason.text.trim()
                        onClicked: inbox.decide("decline") }
                    Item { Layout.fillWidth: true }
                    Button { objectName: "approveRequest"; fill: inbox.host.chosen
                        text: inbox.selected?.stage === inbox.selected?.route.split(", ").pop() ? qsTr("Approve and create") : qsTr("Approve step")
                        onClicked: inbox.decide("approve") }
                }
                Button { visible: !!inbox.selected?.work; text: qsTr("Open work item") + "  #" + (inbox.selected?.work || "")
                    onClicked: inbox.editor.showRecord(inbox.selected.work) }
            }
        }
        ColumnLayout {
            visible: inbox.form; Layout.fillWidth: true; Layout.fillHeight: true
            Label { text: inbox.revising ? qsTr("Revising restarts approval.") : qsTr("Paste plain text. Nothing is sent.") }
            RowLayout {
                Field { id: subject; objectName: "requestSubject"; placeholderText: qsTr("Subject"); maximumLength: 300 }
                Field { id: sender; objectName: "requestSender"; visible: inbox.composing; placeholderText: qsTr("From"); maximumLength: 300 }
            }
            RowLayout {
                Picker { id: project; visible: inbox.composing; model: inbox.projectChoices; textRole: "title"; Accessible.name: qsTr("Project") }
                Picker { id: category; model: inbox.categories; Accessible.name: qsTr("Category") }
                Field { id: due; placeholderText: "YYYY-MM-DD"; Layout.preferredWidth: 130
                    validator: RegularExpressionValidator { regularExpression: /([0-9]{4}-[0-9]{2}-[0-9]{2})?/ } }
            }
            RowLayout {
                visible: inbox.composing
                Picker { id: contact; model: inbox.contacts; textRole: "title"; Accessible.name: qsTr("Contact") }
                Field { id: steps; objectName: "requestSteps"; placeholderText: qsTr("Approval steps, comma separated")
                    Layout.preferredWidth: 260 }
            }
            Label { visible: inbox.composing; text: qsTr("Approval steps, comma separated"); color: inbox.host.muted; font.pixelSize: 12 }
            Controls.ScrollView {
                visible: inbox.composing; Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                Basic.TextArea {
                    id: body; objectName: "requestBody"; textFormat: TextEdit.PlainText; wrapMode: TextEdit.Wrap
                    font: inbox.host.font; color: inbox.host.ink; selectByMouse: true; padding: 10
                    placeholderText: qsTr("Incoming message"); placeholderTextColor: inbox.host.muted; Accessible.name: placeholderText
                    background: Rectangle { color: inbox.host.panel; radius: 6; border.color: inbox.host.edge }
                }
            }
            RowLayout {
                Button { text: inbox.confirming ? qsTr("Discard unsaved changes?") : qsTr("Cancel")
                    ink: inbox.confirming ? inbox.host.gold : inbox.host.mint; onClicked: inbox.discard() }
                Button { visible: inbox.confirming; text: qsTr("Keep editing"); onClicked: inbox.confirming = false }
                Item { Layout.fillWidth: true }
                Button { visible: !inbox.confirming; objectName: "saveRequest"; text: inbox.revising ? qsTr("Revise") : qsTr("Submit for review")
                    fill: inbox.host.chosen; enabled: inbox.valid && !inbox.adapter.busy && !inbox.changed
                    onClicked: {
                        if (inbox.revising) inbox.decide("revise")
                        else inbox.adapter.command("request-new", {project: inbox.projectChoices[project.currentIndex].id,
                            from: sender.text.trim(), subject: subject.text.trim(), category: inbox.adapter.state.workCategories[category.currentIndex],
                            due: due.text, route: steps.text, message: body.text, contact: inbox.contacts[contact.currentIndex].id})
                    }
                }
            }
        }
    }
}
