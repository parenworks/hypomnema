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
    readonly property var rows: {
        if (!visible) return []
        const result = []
        const plans = adapter.otherPlans
        const groups = ["alert", "overdue", "today", "deadline", "follow-up", "task"]
        for (const book of adapter.notebooks) {
            if (!book.included) continue
            const items = book.active ? adapter.state.plan : plans[book.path]
            for (const row of items || [])
                result.push(Object.assign({}, row, {book: book.name, path: book.path, local: book.active}))
        }
        return result.sort((a, b) => groups.indexOf(a.group) - groups.indexOf(b.group)
            || (a.date || "z").localeCompare(b.date || "z") || a.time.localeCompare(b.time))
    }
    readonly property var labels: ({alert: qsTr("Reminders"), overdue: qsTr("Overdue"),
        today: qsTr("Today"), deadline: qsTr("Upcoming deadlines"), "follow-up": qsTr("Follow-ups"), task: qsTr("Open tasks")})
    objectName: "dayPlan"
    anchors.centerIn: Overlay.overlay
    width: Math.min(host.width - 40, 880); height: Math.min(host.height - 40, 940)
    modal: true; focus: true; padding: 22
    Overlay.modal: Rectangle { color: "#aa020812" }
    background: Rectangle { color: plan.host.paper; radius: plan.host.rounding; border.color: plan.host.edge }
    function visit(row): void {
        if (!row.local) {
            if (host.canSwitch && adapter.visitPlan(row.path, row.id, row.block)) adapter.activateNotebook()
            return
        }
        close()
        host.openNote(row.id, row.block)
    }
    onOpened: {
        adapter.openPlans()
        list.currentIndex = 0
        list.forceActiveFocus()
        if (!adapter.busy) adapter.refresh()
    }
    onClosed: adapter.closePlans()
    function toggleSource(index: int): void {
        const book = adapter.notebooks[index]
        if (book && !book.active) adapter.includePlan(book.path, !book.included)
    }
    Shortcut { sequence: "Alt+1"; enabled: plan.opened; onActivated: plan.toggleSource(0) }
    Shortcut { sequence: "Alt+2"; enabled: plan.opened; onActivated: plan.toggleSource(1) }
    Shortcut { sequence: "Alt+3"; enabled: plan.opened; onActivated: plan.toggleSource(2) }
    Shortcut { sequence: "Alt+4"; enabled: plan.opened; onActivated: plan.toggleSource(3) }
    Shortcut { sequence: "Alt+5"; enabled: plan.opened; onActivated: plan.toggleSource(4) }
    Shortcut { sequence: "Alt+6"; enabled: plan.opened; onActivated: plan.toggleSource(5) }
    Shortcut { sequence: "Alt+7"; enabled: plan.opened; onActivated: plan.toggleSource(6) }
    Shortcut { sequence: "Alt+8"; enabled: plan.opened; onActivated: plan.toggleSource(7) }
    Shortcut { sequence: "Alt+9"; enabled: plan.opened; onActivated: plan.toggleSource(8) }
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
            Button { text: qsTr("Current only"); visible: plan.adapter.notebooks.some(b => b.included && !b.active)
                      || plan.adapter.unavailablePlans.length > 0
                onClicked: plan.adapter.onlyCurrentPlan() }
            Button { glyph: "refresh"; hint: qsTr("Refresh"); enabled: !plan.adapter.busy && !plan.adapter.loadingPlans
                onClicked: { plan.adapter.refresh(); plan.adapter.refreshPlans() } }
            Button { text: qsTr("Calendar"); onClicked: { plan.close(); plan.calendar.open() } }
            Button { glyph: "close"; hint: qsTr("Close panel"); onClicked: plan.close() }
        }
        Flickable {
            Layout.fillWidth: true; Layout.preferredHeight: 43
            visible: plan.adapter.managed && plan.adapter.notebooks.length > 1
            contentWidth: sources.implicitWidth; contentHeight: height; clip: true
            ScrollBar.horizontal: ScrollBar {}
            Row {
                id: sources
                x: plan.host.rtl ? Math.max(0, parent.width - width) : 0
                spacing: 7
                Repeater {
                    model: plan.adapter.notebooks
                    delegate: Button {
                        id: source
                        required property var modelData
                        required property int index
                        objectName: "planSource:" + index
                        text: modelData.name
                        glyph: modelData.included ? "check" : "plus"
                        ink: modelData.included ? plan.host.mint : plan.host.muted
                        edge: modelData.active ? plan.host.mint : plan.host.edge
                        fill: modelData.included ? plan.host.chosen : "transparent"
                        hint: modelData.active ? qsTr("Current notebook") : (modelData.included
                              ? qsTr("Exclude from Today") : qsTr("Include in Today")) + (index < 9 ? "   Alt+" + (index + 1) : "")
                        Accessible.name: text + " / " + hint
                        onClicked: plan.toggleSource(index)
                    }
                }
            }
        }
        Label { visible: !!text; Layout.fillWidth: true; wrapMode: Text.Wrap; color: plan.host.gold
            text: plan.adapter.unavailablePlans.length ? qsTr("Unavailable: %1").arg(plan.adapter.unavailablePlans.join(", "))
                  : plan.adapter.notebookError }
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
            Label { anchors.centerIn: parent; visible: !list.count && !plan.adapter.unavailablePlans.length
                text: plan.adapter.loadingPlans ? qsTr("Working") : qsTr("Nothing outstanding"); color: plan.host.muted }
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
                        hoverEnabled: true; Accessible.name: card.modelData.book + " / " + card.modelData.title
                        enabled: card.modelData.local || plan.host.canSwitch
                        onClicked: plan.visit(card.modelData)
                        contentItem: ColumnLayout {
                            spacing: 3
                            Label { Layout.fillWidth: true; font.pixelSize: 16; font.weight: Font.DemiBold; text: card.modelData.title }
                            Label { Layout.fillWidth: true; color: plan.host.muted
                                text: [card.modelData.book, card.modelData.date || qsTr("Unscheduled"), card.modelData.time,
                                       card.modelData.followUp && card.modelData.group !== "follow-up" ? qsTr("Follow-up") : "",
                                       card.modelData.due ? qsTr("Deadline") : "", card.modelData.parent].filter(Boolean).join("   /   ") }
                        }
                    }
                    Button {
                        visible: card.modelData.local && !!card.modelData.block; glyph: "calendar"; hint: qsTr("Schedule task")
                        objectName: visible ? "dateTask:" + card.modelData.block : ""
                        onClicked: plan.calendar.edit(card.modelData)
                    }
                    Button {
                        visible: card.modelData.local && card.alarm; text: qsTr("Snooze 15 min")
                        objectName: visible ? "snooze:" + card.modelData.id : ""
                        onClicked: plan.adapter.command("reminder", Object.assign({minutes: 15}, card.key))
                    }
                    Button {
                        visible: card.modelData.local
                        text: card.alarm ? qsTr("Acknowledge") : qsTr("Done")
                        objectName: visible ? card.modelData.group + ":" + card.modelData.id : ""
                        fill: plan.host.chosen
                        onClicked: plan.adapter.command(card.alarm ? "reminder" : card.modelData.block ? "check" : "occurrence", card.key)
                    }
                    Button {
                        visible: !card.modelData.local; enabled: plan.host.canSwitch
                        objectName: visible ? "visitPlan:" + card.modelData.id : ""
                        text: qsTr("Open notebook"); glyph: plan.host.rtl ? "left" : "right"
                        onClicked: plan.visit(card.modelData)
                    }
                }
            }
        }
    }
}
