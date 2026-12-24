pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

Basic.Popup {
    id: panel
    required property var host
    required property var adapter
    property var original: ({})
    property string operation: ""
    readonly property bool opportunity: operation === "opportunity"
    readonly property bool card: ["person", "organisation", "facility", "resource"].includes(operation)
    readonly property bool review: operation === "crm-review"
    readonly property bool follow: operation === "follow-up"
    readonly property bool valid: review ? reviewed.acceptableInput &&
        (host.evidenceKeys[evidence.currentIndex] !== "confirmed" || (!!origin.text.trim() && !!reviewed.text))
        : !!name.text.trim() && (!follow || (date.acceptableInput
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
        name.text = opportunity || card ? original.title || "" : ""
        email.text = original.card?.email || ""
        phone.text = original.card?.phone || ""
        person.choose("person", original.person)
        company.choose("organisation", original.organisation)
        facility.choose("facility", original.facility)
        evidence.options = host.evidenceLabels.map((label, i) => ({title: label, id: 0}))
        evidence.currentIndex = Math.max(0, host.evidenceKeys.indexOf(original.review?.evidence || ""))
        reviewed.text = original.review?.reviewed || Qt.formatDate(new Date(), "yyyy-MM-dd")
        origin.text = original.review?.source || ""
        relevance.text = original.review?.relevance || ""
        nextStep.text = original.review?.next || ""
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
        if (review) Object.assign(request, {evidence: host.evidenceKeys[evidence.currentIndex],
            reviewed: reviewed.text, source: origin.text, relevance: relevance.text, next: nextStep.text})
        else if (opportunity) Object.assign(request, {title: name.text.trim(), contact: contact.text,
            person: person.selected, organisation: company.selected, facility: facility.selected,
            stage: stage.text, type: kind.text, value: value.text})
        else if (card) Object.assign(request, {title: name.text.trim(), email: email.text,
            phone: phone.text, organisation: operation === "organisation" ? 0 : company.selected})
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
    onOpened: {
        if (review) origin.forceActiveFocus()
        else { name.forceActiveFocus(); name.selectAll() }
    }
    Shortcut { sequence: "Ctrl+S"; enabled: panel.opened; onActivated: panel.save() }
    component Label: Text {
        font.family: panel.host.font.family; font.pixelSize: 14; color: panel.host.muted
        textFormat: Text.PlainText; elide: Text.ElideRight; Layout.fillWidth: true
    }
    component Field: Basic.TextField {
        Layout.fillWidth: true; Layout.preferredWidth: 146
        font: panel.host.font; color: panel.host.ink; placeholderTextColor: panel.host.muted
        padding: panel.host.height < 560 ? 5 : 10; selectByMouse: true
        onAccepted: panel.save()
        background: Rectangle { color: panel.host.paper; radius: 5
            border.color: parent.activeFocus ? panel.host.mint : panel.host.edge }
    }
    component DirectoryChoice: Controls.ComboBox {
        id: choice
        Layout.fillWidth: true; Layout.preferredWidth: 150; Layout.preferredHeight: panel.host.height < 560 ? 32 : 42
        leftPadding: mirrored ? 36 : 10
        rightPadding: mirrored ? 10 : 36
        property var options: []
        readonly property int selected: options[currentIndex]?.id || 0
        model: options.map(row => row.id ? row.title + "  #" + row.id : row.title)
        // Snapshot the options by ID so a refresh cannot change the selection mid-edit.
        function choose(kind: string, record): void {
            const rows = (panel.adapter.state.contacts || []).filter(c => c.kind === kind)
            if (record?.missing) rows.push({id: record.id, title: qsTr("Unavailable")})
            options = [{id: 0, title: qsTr("Not linked")}].concat(rows)
            currentIndex = Math.max(0, options.findIndex(c => c.id === record?.id))
        }
        contentItem: Text {
            text: choice.displayText; textFormat: Text.PlainText; elide: Text.ElideMiddle
            color: choice.selected ? panel.host.ink : panel.host.muted
            verticalAlignment: Text.AlignVCenter; font: panel.host.font
        }
        background: Rectangle {
            radius: 5; color: panel.host.paper
            border.color: choice.activeFocus ? panel.host.mint : panel.host.edge
        }
    }
    contentItem: ColumnLayout {
        LayoutMirroring.enabled: panel.host.rtl; LayoutMirroring.childrenInherit: true
        spacing: panel.host.height < 540 ? 6 : 9
        Label {
            color: panel.host.ink; font.family: panel.host.displayFace; font.pixelSize: 24
            text: panel.review ? qsTr("Review details")
                : panel.card && panel.original.id ? panel.host.editLabel(panel.operation)
                : panel.operation === "person" ? qsTr("New contact")
                : panel.operation === "organisation" ? qsTr("New organisation")
                : panel.operation === "facility" ? qsTr("New facility")
                : panel.operation === "resource" ? qsTr("New resource")
                : panel.follow ? qsTr("Plan follow-up") : !panel.opportunity ? qsTr("Log contact")
                : panel.original.opportunity ? qsTr("Edit opportunity")
                : panel.original.id ? qsTr("Track as opportunity") : qsTr("New opportunity")
        }
        Label { visible: !panel.opportunity && !panel.card; color: panel.host.mint; text: panel.original.title || "" }
        Label { id: prompt; visible: !panel.review; text: panel.card ? qsTr("Name") : panel.opportunity ? qsTr("Title") : panel.follow ? qsTr("Next action") : qsTr("Add a dated note") }
        Field { id: name; visible: !panel.review; objectName: "pipelineTitle"; Accessible.name: prompt.text }
        GridLayout {
            visible: panel.review; columns: 2; columnSpacing: 12
            Label { visible: !!panel.original.opportunity; text: qsTr("Evidence") }
            Label { text: qsTr("Reviewed") }
            DirectoryChoice { id: evidence; visible: !!panel.original.opportunity; objectName: "crmEvidence"; Accessible.name: qsTr("Evidence") }
            Field { id: reviewed; objectName: "crmReviewed"; placeholderText: "YYYY-MM-DD"; Accessible.name: qsTr("Reviewed")
                validator: RegularExpressionValidator { regularExpression: /([0-9]{4}-[0-9]{2}-[0-9]{2})?/ } }
        }
        Label { visible: panel.review; text: qsTr("Source") }
        Field { id: origin; visible: panel.review; objectName: "crmSource"; Accessible.name: qsTr("Source") }
        Label { visible: panel.review; text: qsTr("Relevance") }
        Field { id: relevance; visible: panel.review; objectName: "crmRelevance"; Accessible.name: qsTr("Relevance") }
        Label { visible: panel.review; text: qsTr("Next step") }
        Field { id: nextStep; visible: panel.review; objectName: "crmNext"; Accessible.name: qsTr("Next step") }
        GridLayout {
            visible: panel.opportunity
            columns: 2; columnSpacing: 14; rowSpacing: 8
            Label { text: qsTr("Contact text") }
            Label { text: qsTr("Stage") }
            Field { id: contact; objectName: "contact"; Accessible.name: qsTr("Contact text")
                enabled: !person.selected; opacity: enabled ? 1 : 0.55 }
            Field { id: stage; objectName: "stage"; Accessible.name: qsTr("Stage") }
            Label { text: qsTr("Type") }
            Label { text: qsTr("Potential value") }
            Field { id: kind; objectName: "opportunityType"; Accessible.name: qsTr("Type") }
            Field { id: value; objectName: "potentialValue"; Accessible.name: qsTr("Potential value") }
        }
        GridLayout {
            visible: panel.card; columns: 2; columnSpacing: 14; rowSpacing: 8
            Label { text: qsTr("Email") }
            Label { text: qsTr("Phone") }
            Field { id: email; objectName: "contactEmail"; Accessible.name: qsTr("Email") }
            Field { id: phone; objectName: "contactPhone"; Accessible.name: qsTr("Phone") }
        }
        GridLayout {
            visible: panel.opportunity || (panel.card && panel.operation !== "organisation")
            columns: panel.opportunity ? 3 : 1; columnSpacing: 10; rowSpacing: 6
            Label { visible: panel.opportunity; text: qsTr("Linked contact") }
            Label { text: qsTr("Organisation") }
            Label { visible: panel.opportunity; text: qsTr("Facility") }
            DirectoryChoice { id: person; objectName: "linkedPerson"; visible: panel.opportunity
                Accessible.name: qsTr("Linked contact") }
            DirectoryChoice { id: company; objectName: "linkedOrganisation"; Accessible.name: qsTr("Organisation") }
            DirectoryChoice { id: facility; visible: panel.opportunity; objectName: "linkedFacility"; Accessible.name: qsTr("Facility") }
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
