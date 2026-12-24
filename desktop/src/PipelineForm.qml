pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

Basic.Popup {
    id: panel
    required property var host
    required property var adapter
    property var original: ({})
    property string operation: ""
    readonly property bool opportunity: operation === "opportunity"
    readonly property bool follow: operation === "follow-up"
    readonly property bool valid: !!name.text.trim() && (!follow || (date.acceptableInput
        && (!clock.text || clock.acceptableInput) && (!lead.text || lead.acceptableInput)))
    objectName: "pipelineForm"
    modal: true; focus: true; padding: 21
    closePolicy: Basic.Popup.CloseOnEscape
    anchors.centerIn: Basic.Overlay.overlay
    width: Math.min(548, host.width - 48)
    background: Rectangle { color: panel.host.panel; border.color: panel.host.edge; radius: panel.host.rounding }
    Basic.Overlay.modal: Rectangle { color: "#aa020812" }
    function start(op: string, note): void {
        if (!host.reading || visible || adapter.busy) return
        operation = op
        original = note || {}
        const fields = original.opportunity || {}
        name.text = opportunity ? original.title || "" : ""
        contact.text = fields.contact || ""
        stage.text = fields.stage || ""
        kind.text = fields.type || ""
        value.text = fields.value || ""
        date.text = Qt.formatDate(new Date(), "yyyy-MM-dd")
        clock.clear()
        lead.clear()
        open()
    }
    function save(): void {
        if (!valid || adapter.busy) return
        const request = {id: original.id || 0, revision: original.revision || 0}
        if (opportunity) Object.assign(request, {title: name.text.trim(), contact: contact.text,
            stage: stage.text, type: kind.text, value: value.text})
        else if (follow) Object.assign(request, {title: name.text.trim(), date: date.text,
            time: clock.text, lead: lead.text})
        else request.text = name.text.trim()
        adapter.command(operation, request)
    }
    Connections {
        target: panel.adapter
        function onWorkspaceUpdated(op) {
            if (panel.visible && op === panel.operation) panel.close()
        }
    }
    onOpened: { name.forceActiveFocus(); name.selectAll() }
    Shortcut { sequence: "Ctrl+S"; enabled: panel.opened; onActivated: panel.save() }
    component Label: Text {
        font.family: panel.host.font.family; font.pixelSize: 14; color: panel.host.muted
        textFormat: Text.PlainText; elide: Text.ElideRight; Layout.fillWidth: true
    }
    component Field: Basic.TextField {
        Layout.fillWidth: true; Layout.preferredWidth: 146
        font: panel.host.font; color: panel.host.ink; placeholderTextColor: panel.host.muted
        padding: 10; selectByMouse: true
        onAccepted: panel.save()
        background: Rectangle { color: panel.host.paper; radius: 5
            border.color: parent.activeFocus ? panel.host.mint : panel.host.edge }
    }
    contentItem: ColumnLayout {
        LayoutMirroring.enabled: panel.host.rtl; LayoutMirroring.childrenInherit: true
        spacing: 9
        Label {
            color: panel.host.ink; font.family: panel.host.displayFace; font.pixelSize: 24
            text: panel.follow ? qsTr("Plan follow-up") : !panel.opportunity ? qsTr("Log contact")
                : panel.original.opportunity ? qsTr("Edit opportunity")
                : panel.original.id ? qsTr("Track as opportunity") : qsTr("New opportunity")
        }
        Label { visible: !panel.opportunity; color: panel.host.mint; text: panel.original.title || "" }
        Label { id: prompt; text: panel.opportunity ? qsTr("Title") : panel.follow ? qsTr("Next action") : qsTr("Add a dated note") }
        Field { id: name; objectName: "pipelineTitle"; Accessible.name: prompt.text }
        GridLayout {
            visible: panel.opportunity
            columns: 2; columnSpacing: 14; rowSpacing: 8
            Label { text: qsTr("Contact") }
            Label { text: qsTr("Stage") }
            Field { id: contact; objectName: "contact"; Accessible.name: qsTr("Contact") }
            Field { id: stage; objectName: "stage"; Accessible.name: qsTr("Stage") }
            Label { text: qsTr("Type") }
            Label { text: qsTr("Potential value") }
            Field { id: kind; objectName: "opportunityType"; Accessible.name: qsTr("Type") }
            Field { id: value; objectName: "potentialValue"; Accessible.name: qsTr("Potential value") }
        }
        GridLayout {
            visible: panel.follow
            columns: 3; columnSpacing: 10; rowSpacing: 8
            Label { text: qsTr("Date") }
            Label { text: qsTr("Time") }
            Label { text: qsTr("Reminder (minutes before)") }
            Field {
                id: date; objectName: "followDate"; placeholderText: "YYYY-MM-DD"; Accessible.name: qsTr("Date")
                validator: RegularExpressionValidator { regularExpression: /\d{4}-\d{2}-\d{2}/ }
            }
            Field {
                id: clock; objectName: "followTime"; placeholderText: "HH:MM"; Accessible.name: qsTr("Time")
                Layout.preferredWidth: 86
                validator: RegularExpressionValidator { regularExpression: /([01]\d|2[0-3]):[0-5]\d/ }
            }
            Field {
                id: lead; objectName: "followLead"; placeholderText: "0 ... 10080"
                Accessible.name: qsTr("Reminder (minutes before)")
                validator: IntValidator { bottom: 0; top: 10080 }
            }
        }
        Label {
            visible: panel.follow; text: qsTr("Leave time blank for an all-day follow-up.")
            wrapMode: Text.Wrap
        }
        Label {
            visible: !!panel.adapter.error
            text: panel.adapter.error; wrapMode: Text.Wrap; color: panel.host.gold
        }
        RowLayout {
            Layout.topMargin: 7
            ActionButton { text: qsTr("Cancel"); font: panel.host.font; ink: panel.host.muted; onClicked: panel.close() }
            Item { Layout.fillWidth: true }
            ActionButton {
                objectName: "savePipeline"; text: qsTr("Save"); hint: text + "   Ctrl+S"
                font: panel.host.font; ink: panel.host.mint; fill: panel.host.chosen
                enabled: panel.valid && !panel.adapter.busy
                onClicked: panel.save()
            }
        }
    }
}
