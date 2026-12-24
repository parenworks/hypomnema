pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

Basic.Popup {
    id: plan
    required property var host
    required property var adapter
    required property var calendar
    readonly property var rows: adapter.state.plan || []
    readonly property var labels: ({alert: qsTr("Reminders"), overdue: qsTr("Overdue"),
        today: qsTr("Today"), deadline: qsTr("Upcoming deadlines"), task: qsTr("Open tasks")})
    objectName: "dayPlan"
    anchors.centerIn: Overlay.overlay
    width: Math.min(host.width - 40, 880); height: Math.min(host.height - 40, 940)
    modal: true; focus: true; padding: 22
    Overlay.modal: Rectangle { color: "#aa020812" }
    background: Rectangle { color: plan.host.paper; radius: plan.host.rounding; border.color: plan.host.edge }
    function visit(row): void {
        close()
        host.openNote(row.id, row.block)
    }
    onOpened: {
        list.currentIndex = 0
        list.forceActiveFocus()
        if (!adapter.busy) adapter.refresh()
    }
    component Label: Text {
        color: plan.host.ink; textFormat: Text.PlainText; elide: Text.ElideRight
        font.family: plan.host.font.family; font.pixelSize: 14
    }
    component Button: ActionButton { ink: plan.host.mint; font: plan.host.font }
    contentItem: ColumnLayout {
        LayoutMirroring.enabled: plan.host.rtl; LayoutMirroring.childrenInherit: true
        spacing: 12
        RowLayout {
            Label { text: qsTr("Today"); font.family: plan.host.displayFace; font.pixelSize: 28 }
            Label { Layout.leftMargin: 12; Layout.fillWidth: true; color: plan.host.muted; text: plan.adapter.state.today || "" }
            Button { text: qsTr("Calendar"); onClicked: { plan.close(); plan.calendar.open() } }
            Button { glyph: "close"; hint: qsTr("Close panel"); onClicked: plan.close() }
        }
        Label { visible: !!text; text: plan.adapter.error; Layout.fillWidth: true; color: plan.host.gold }
        ListView {
            id: list
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true
            model: plan.rows; spacing: 3
            ScrollBar.vertical: ScrollBar {}
            Keys.onReturnPressed: if (currentItem && !plan.adapter.busy) plan.visit(plan.rows[currentIndex])
            section.property: "group"
            section.delegate: Label {
                required property string section
                width: ListView.view.width; height: 39; verticalAlignment: Text.AlignVCenter
                font.bold: true; color: section === "overdue" || section === "alert" ? plan.host.gold : plan.host.mint
                text: plan.labels[section]
            }
            Label { anchors.centerIn: parent; visible: !list.count; text: qsTr("Nothing outstanding"); color: plan.host.muted }
            delegate: Rectangle {
                id: card
                required property var modelData
                readonly property bool alarm: modelData.group === "alert"
                readonly property var key: ({id: modelData.id, revision: modelData.revision, block: modelData.block,
                    date: modelData.date, occurrence: modelData.date})
                width: ListView.view.width - 10; height: 56; radius: plan.host.rounding
                color: open.hovered ? plan.host.chosen : plan.host.panel
                border.color: (ListView.isCurrentItem && list.activeFocus) || open.visualFocus ? plan.host.mint : "transparent"
                RowLayout {
                    anchors.fill: parent; anchors.margins: 7; spacing: 6
                    enabled: !plan.adapter.busy
                    Basic.AbstractButton {
                        id: open
                        Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumWidth: 0
                        hoverEnabled: true; Accessible.name: card.modelData.title
                        onClicked: plan.visit(card.modelData)
                        contentItem: ColumnLayout {
                            spacing: 3
                            Label { Layout.fillWidth: true; font.pixelSize: 16; font.weight: Font.DemiBold; text: card.modelData.title }
                            Label { Layout.fillWidth: true; color: plan.host.muted
                                text: [card.modelData.date || qsTr("Unscheduled"), card.modelData.time,
                                       card.modelData.due ? qsTr("Deadline") : "", card.modelData.parent].filter(Boolean).join("   /   ") }
                        }
                    }
                    Button {
                        visible: !!card.modelData.block; glyph: "calendar"; hint: qsTr("Schedule task")
                        objectName: "dateTask:" + card.modelData.block
                        onClicked: plan.calendar.edit(card.modelData)
                    }
                    Button {
                        visible: card.alarm; text: qsTr("Snooze 15 min"); objectName: "snooze:" + card.modelData.id
                        onClicked: plan.adapter.command("reminder", Object.assign({minutes: 15}, card.key))
                    }
                    Button {
                        text: card.alarm ? qsTr("Acknowledge") : qsTr("Done")
                        objectName: card.modelData.group + ":" + card.modelData.id
                        fill: plan.host.chosen
                        onClicked: plan.adapter.command(card.alarm ? "reminder" : card.modelData.block ? "check" : "occurrence", card.key)
                    }
                }
            }
        }
    }
}
