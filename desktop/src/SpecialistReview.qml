pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

ColumnLayout {
    id: desk
    required property var host
    required property var adapter
    required property var editor
    required property var review
    property bool attentionOnly: false
    readonly property var rows: {
        const q = filter.text.trim().toLowerCase()
        return (review?.cards || []).filter(c => (!attentionOnly || c.attention) &&
            [c.title, c.kind, c.state, c.status, c.summary, "#" + c.id].concat(c.details, c.related.map(r => r.label))
                .some(s => s.toLowerCase().includes(q)))
    }
    readonly property string reviewTitle: review?.title || ""
    onReviewTitleChanged: {
        attentionOnly = false
        filter.clear()
    }
    spacing: 8
    component Label: Text {
        textFormat: Text.PlainText; color: desk.host.ink
        font.family: desk.host.font.family; font.pixelSize: 14
        wrapMode: Text.Wrap; Layout.fillWidth: true
    }
    component Button: ActionButton {
        font: desk.host.font; ink: desk.host.mint; enabled: !desk.adapter.busy
    }
    component Field: Basic.TextField {
        Layout.fillWidth: true; Layout.preferredWidth: 125; padding: 9; font: desk.host.font
        color: desk.host.ink; placeholderTextColor: desk.host.muted; Accessible.name: placeholderText
        background: Rectangle {
            radius: 5; color: desk.host.paper
            border.color: parent.activeFocus ? desk.host.mint : desk.host.edge
        }
    }
    Label { text: desk.reviewTitle; color: desk.host.muted; font.pixelSize: 15 }
    RowLayout {
        Button { text: qsTr("All records") + "  " + (desk.review?.cards.length || 0)
            fill: desk.attentionOnly ? "transparent" : desk.host.chosen
            onClicked: desk.attentionOnly = false }
        Button { objectName: "reviewAttention"; ink: desk.host.gold
            text: qsTr("Needs attention") + "  " + (desk.review?.attention || 0)
            fill: desk.attentionOnly ? desk.host.chosen : "transparent"
            onClicked: desk.attentionOnly = true }
        Field { id: filter; placeholderText: qsTr("Filter"); objectName: "reviewFilter"
            onAccepted: if (desk.rows.length) desk.editor.showRecord(desk.rows[0].id) }
    }
    ListView {
        id: list
        objectName: "reviewList"
        Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 9
        model: desk.rows
        Controls.ScrollBar.vertical: Controls.ScrollBar {}
        Label { anchors.centerIn: parent; visible: !list.count; color: desk.host.muted
            text: desk.attentionOnly && !filter.text ? qsTr("Nothing outstanding") : qsTr("No records") }
        delegate: Rectangle {
            id: card
            required property var modelData
            property bool observing: false
            readonly property color tone: modelData.attention ? desk.host.gold : desk.host.mint
            width: list.width - 12; implicitHeight: content.implicitHeight + 24
            radius: 7; color: desk.host.panel; border.color: desk.host.edge
            Rectangle { x: desk.host.rtl ? card.width - 4 : 1; y: 10; width: 3; height: 30; color: card.tone; radius: 2 }
            ColumnLayout {
                id: content
                x: 15; y: 12; width: card.width - 30; spacing: 6
                RowLayout {
                    Label { text: card.modelData.title; font.pixelSize: 17; font.bold: true }
                    Label { text: card.modelData.status; color: card.tone
                        Layout.fillWidth: false; Layout.maximumWidth: content.width * 0.45; font.bold: true }
                }
                Label { text: card.modelData.summary }
                Repeater {
                    model: card.modelData.details
                    delegate: Label {
                        required property string modelData
                        text: modelData; color: desk.host.muted
                    }
                }
                Flow {
                    visible: card.modelData.related.length > 0
                    Layout.fillWidth: true; spacing: 5
                    Repeater {
                        model: card.modelData.related
                        delegate: Basic.AbstractButton {
                            id: target
                            required property var modelData
                            width: Math.min(content.width, implicitWidth); padding: 6
                            Accessible.name: modelData.label; enabled: !desk.adapter.busy
                            contentItem: Label { text: target.modelData.label; color: desk.host.mint; font.pixelSize: 13 }
                            background: Rectangle { color: desk.host.paper; radius: 4
                                border.color: target.visualFocus ? desk.host.mint : desk.host.edge }
                            onClicked: desk.editor.showRecord(modelData.id)
                        }
                    }
                }
                RowLayout {
                    Label { text: card.modelData.kind + " #" + card.modelData.id + "   /   " + card.modelData.state
                        color: desk.host.muted; font.pixelSize: 12 }
                    Button { visible: card.modelData.kind === "repository"; objectName: "observe:" + card.modelData.id
                        text: card.observing ? qsTr("Cancel") : qsTr("Check Git")
                        onClicked: {
                            card.observing = !card.observing
                            checkout.clear()
                            if (card.observing) checkout.forceActiveFocus()
                        } }
                    Button { text: qsTr("Edit"); fill: desk.host.chosen; objectName: "reviewEdit:" + card.modelData.id
                        onClicked: desk.editor.showRecord(card.modelData.id) }
                }
                Label { visible: card.observing; color: desk.host.muted
                    text: qsTr("Choose a trusted local checkout. No fetch. The path is not saved.") }
                RowLayout {
                    visible: card.observing
                    Field { id: checkout; objectName: "checkout:" + card.modelData.id
                        placeholderText: qsTr("Absolute checkout path") }
                    Button { text: qsTr("Record status"); objectName: "recordGit:" + card.modelData.id
                        enabled: checkout.text.startsWith("/") && !desk.adapter.busy
                        onClicked: desk.adapter.command("module-git", {record: card.modelData.id,
                            basis: card.modelData.revision, checkout: checkout.text}) }
                }
            }
        }
    }
}
