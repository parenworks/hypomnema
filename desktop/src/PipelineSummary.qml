pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

ColumnLayout {
    id: panel
    required property var host
    required property var adapter
    required property var editor
    signal reschedule(var row)
    signal showProject(int key)
    readonly property var review: note.review || {}
    readonly property var note: host.note
    readonly property var fields: note.opportunity
    readonly property var actions: note.actions || []
    visible: host.reading && (!!fields || !!note.card || !!note.action || actions.length > 0)
    spacing: 9
    component Label: Text {
        font.family: panel.host.font.family; font.pixelSize: 14
        color: panel.host.ink; textFormat: Text.PlainText
        wrapMode: Text.Wrap; Layout.fillWidth: true
    }
    component Tool: ActionButton {
        ink: panel.host.mint; edge: panel.host.edge
        font.family: panel.host.font.family; font.pixelSize: 14
        implicitWidth: contentItem.implicitWidth + 18
        enabled: panel.host.available
    }
    component Link: Basic.AbstractButton {
        id: link
        required property var record
        objectName: "record:" + (record?.id || 0)
        Layout.fillWidth: true
        visible: !!record
        enabled: !record?.missing && panel.host.available
        Accessible.name: record?.title || ""
        onClicked: panel.host.openNote(record.id)
        contentItem: Label {
            text: link.record ? link.record.title + "  #" + link.record.id : ""
            color: link.enabled ? panel.host.mint : panel.host.muted
            font.underline: link.hovered || link.visualFocus
        }
    }
    component Detail: TextEdit {
        Layout.fillWidth: true; visible: !!text; readOnly: true; selectByMouse: true
        textFormat: TextEdit.PlainText; wrapMode: TextEdit.Wrap
        color: panel.host.ink; font.family: panel.host.font.family; font.pixelSize: 14
    }
    GridLayout {
        visible: !!panel.fields || !!panel.note.card; columns: 2; columnSpacing: 16; rowSpacing: 6
        Label { visible: !!panel.fields?.contact || !!panel.note.person; text: qsTr("Contact"); color: panel.host.muted; Layout.fillWidth: false }
        Link { record: panel.note.person }
        Label { visible: !panel.note.person && !!text; text: panel.fields?.contact || "" }
        Label { visible: !!panel.note.organisation; text: qsTr("Organisation"); color: panel.host.muted; Layout.fillWidth: false }
        Link { record: panel.note.organisation }
        Label { visible: !!panel.note.facility; text: qsTr("Facility"); color: panel.host.muted; Layout.fillWidth: false }
        Link { record: panel.note.facility }
        Label { visible: !!panel.note.card?.email; text: qsTr("Email"); color: panel.host.muted; Layout.fillWidth: false }
        Detail { text: panel.note.card?.email || "" }
        Label { visible: !!panel.note.card?.phone; text: qsTr("Phone"); color: panel.host.muted; Layout.fillWidth: false }
        Detail { text: panel.note.card?.phone || "" }
        Label { visible: !!panel.fields?.stage; text: qsTr("Stage"); color: panel.host.muted; Layout.fillWidth: false }
        Label { visible: !!text; text: panel.fields?.stage || ""; color: panel.host.mint }
        Label { visible: !!panel.fields?.type; text: qsTr("Type"); color: panel.host.muted; Layout.fillWidth: false }
        Label { visible: !!text; text: panel.fields?.type || "" }
        Label { visible: !!panel.fields?.value; text: qsTr("Potential value"); color: panel.host.muted; Layout.fillWidth: false }
        Label { visible: !!text; text: panel.fields?.value || "" }
        Label { visible: !!panel.review.evidence; text: qsTr("Evidence"); color: panel.host.muted; Layout.fillWidth: false }
        Label { visible: !!panel.review.evidence; text: panel.host.evidenceLabels[panel.host.evidenceKeys.indexOf(panel.review.evidence)] || ""
            color: panel.review.evidence === "confirmed" ? panel.host.mint : panel.host.gold }
        Label { visible: !!panel.review.reviewed; text: qsTr("Reviewed"); color: panel.host.muted; Layout.fillWidth: false }
        Detail { text: panel.review.reviewed || "" }
        Label { visible: !!panel.review.source; text: qsTr("Source"); color: panel.host.muted; Layout.fillWidth: false }
        Detail { text: panel.review.source || "" }
        Label { visible: !!panel.review.relevance; text: qsTr("Relevance"); color: panel.host.muted; Layout.fillWidth: false }
        Detail { text: panel.review.relevance || "" }
        Label { visible: !!panel.review.next; text: qsTr("Next step"); color: panel.host.muted; Layout.fillWidth: false }
        Detail { text: panel.review.next || "" }
    }
    Flow {
        Layout.fillWidth: true; spacing: 6
        Tool {
            objectName: "planFollowUp"; glyph: "calendar"; text: qsTr("Plan follow-up")
            visible: !panel.note.action || !!panel.fields
            fill: panel.host.chosen
            onClicked: panel.editor.start("follow-up", panel.note)
        }
        Tool {
            objectName: "logContact"; visible: !!panel.fields || !!panel.note.card; text: qsTr("Log contact")
            onClicked: panel.editor.start("log-contact", panel.note)
        }
        Tool {
            objectName: "editCard"; visible: !!panel.note.card
            text: panel.host.editLabel(panel.note.card?.kind || "")
            onClicked: panel.editor.start(panel.note.card.kind, panel.note)
        }
        Tool {
            visible: !!panel.note.review; objectName: "reviewEntry"; text: qsTr("Review details")
            onClicked: panel.editor.start("crm-review", panel.note)
        }
        Tool {
            objectName: "editOpportunity"; visible: !!panel.fields; text: qsTr("Edit opportunity")
            onClicked: panel.editor.start("opportunity", panel.note)
        }
        Tool {
            objectName: "scheduleFollowUp"; visible: !!panel.note.appointment
            text: qsTr("Edit event"); glyph: "calendar"
            onClicked: panel.reschedule(panel.note.appointment)
        }
        Tool {
            objectName: "finishFollowUp"; visible: !!panel.note.action?.date
            text: panel.note.action?.open ? qsTr("Done") : qsTr("Reopen")
            onClicked: panel.adapter.command("occurrence", {id: panel.note.id, revision: panel.note.revision,
                occurrence: panel.note.action.date})
        }
    }
    Repeater {
        model: panel.note.projects || []
        Tool {
            required property var modelData
            text: qsTr("Projects") + " / " + modelData.title + "  #" + modelData.id
            Layout.maximumWidth: panel.width
            onClicked: panel.showProject(modelData.id)
        }
    }
    Label {
        visible: !!panel.note.related?.length; text: qsTr("Linked records")
        color: panel.host.muted; Layout.topMargin: 5
    }
    Repeater {
        model: panel.note.related || []
        RowLayout {
            id: relation
            required property var modelData
            Layout.fillWidth: true; spacing: 9
            Glyph { name: relation.modelData.kind === "person" ? "contacts" : "pipeline"; ink: panel.host.muted; size: 17 }
            Link { record: relation.modelData }
        }
    }
    Label {
        visible: !!panel.fields && !panel.note.nextAction
        text: qsTr("No open follow-up"); color: panel.host.muted
    }
    Label {
        visible: panel.actions.length > 0; text: qsTr("Follow-ups")
        color: panel.host.muted; Layout.topMargin: 5
    }
    Repeater {
        model: panel.actions
        Rectangle {
            id: row
            required property var modelData
            readonly property bool overdue: !!modelData.open && modelData.date < panel.adapter.state.today
            Layout.fillWidth: true; implicitHeight: Math.max(62, line.implicitHeight + 18)
            radius: 6; color: panel.host.panel; border.color: panel.host.edge
            RowLayout {
                id: line
                anchors.fill: parent; anchors.margins: 9; spacing: 6
                Basic.AbstractButton {
                    id: openAction
                    Layout.fillWidth: true
                    objectName: "action:" + row.modelData.id
                    Accessible.name: row.modelData.title
                    onClicked: panel.host.openNote(row.modelData.id)
                    contentItem: ColumnLayout {
                        spacing: 3
                        Label {
                            font.weight: Font.DemiBold
                            text: row.modelData.title; font.strikeout: !row.modelData.open && !!row.modelData.date
                            color: openAction.visualFocus ? panel.host.mint : panel.host.ink
                        }
                        Label {
                            text: panel.host.actionLabel(row.modelData)
                            font.pixelSize: 13
                            color: row.overdue ? panel.host.gold : row.modelData.open ? panel.host.mint : panel.host.muted
                        }
                    }
                }
                Tool {
                    objectName: "complete:" + row.modelData.id
                    visible: !!row.modelData.date
                    text: row.modelData.open ? qsTr("Done") : qsTr("Reopen")
                    onClicked: panel.adapter.command("occurrence", {id: row.modelData.id, revision: row.modelData.revision,
                        occurrence: row.modelData.date, returnId: panel.note.id})
                }
            }
        }
    }
}
