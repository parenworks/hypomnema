pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

Basic.Popup {
    id: plan
    objectName: "projectPlan"
    required property var host
    required property var adapter
    required property var editor
    property int mode: 1
    property int scopeId: 0
    function openCapacity(view = 5) {
        mode = view
        if (!name.text && !date.text && scope?.kind !== "portfolio")
            scopeId = scopes.find(r => r.kind === "portfolio")?.id || 0
        open()
    }
    function receiveForecast(data) {
        if (data.scopeId === scopeId) timeline.result = data
    }
    function receiveCapacity(data) {
        if (data.scopeId === scopeId) capacity.result = data
        else Qt.callLater(capacity.load)
    }
    function receivePortfolio(data) {
        if (data.scopeId === scopeId && mode === 6) review.receive(data)
    }
    readonly property var scopes: (adapter.state.records || []).filter(r => ["project", "programme", "portfolio"].includes(r.kind))
                                     .sort((a, b) => a.id - b.id)
    readonly property var scope: scopes.find(r => r.id === scopeId)
    readonly property var directory: (adapter.state.directories || []).find(r => r.id === scopeId)?.entries || []
    readonly property var items: (adapter.state.work || []).filter(r => !scopeId || r.scopes.includes(scopeId))
    readonly property var lanes: ["ready", "doing", "blocked", "done"]
    readonly property var labels: [qsTr("Ready"), qsTr("In progress"), qsTr("Blocked"), qsTr("Done")]
    readonly property var categories: [qsTr("Task"), qsTr("Milestone"), qsTr("Deliverable"), qsTr("Risk"), qsTr("Decision")]
    readonly property int completed: items.filter(r => r.lane === "done").length
    readonly property var ordered: mode === 2 ? items.slice().sort((a, b) =>
        (a.due || "z").localeCompare(b.due || "z")) : items
    property bool adding: false
    anchors.centerIn: Basic.Overlay.overlay
    modal: true; focus: true; padding: 18
    width: Math.min(host.width - 32, 1250); height: Math.min(host.height - 32, 810)
    Basic.Overlay.modal: Rectangle { color: "#aa020812" }
    background: Rectangle { color: plan.host.paper; radius: plan.host.rounding; border.color: plan.host.edge }
    onOpened: {
        if (mode < 5 && !scope && !name.text && !date.text)
            scopeId = scopes.find(r => r.kind === "project")?.id || 0
        contentItem.forceActiveFocus()
    }
    Connections {
        target: plan.adapter
        function onWorkspaceUpdated(op) {
            if (op === "record-work" && plan.adding) {
                plan.adding = false
                name.clear()
                date.clear()
                name.forceActiveFocus()
            }
            if (op === "record-new" && plan.visible && !name.text && !date.text &&
                plan.scopes.some(r => r.id === plan.adapter.state.updatedRecord))
                plan.scopeId = plan.adapter.state.updatedRecord
        }
    }
    Shortcut { sequence: "Alt+1"; enabled: plan.visible && !plan.editor.visible; onActivated: plan.mode = 0 }
    Shortcut { sequence: "Alt+2"; enabled: plan.visible && !plan.editor.visible; onActivated: plan.mode = 1 }
    Shortcut { sequence: "Alt+3"; enabled: plan.visible && !plan.editor.visible; onActivated: plan.mode = 2 }
    Shortcut { sequence: "Alt+4"; enabled: plan.visible && !plan.editor.visible; onActivated: plan.mode = 3 }
    Shortcut { sequence: "Alt+5"; enabled: plan.visible && !plan.editor.visible; onActivated: plan.mode = 4 }
    Shortcut { sequence: "Alt+6"; enabled: plan.visible && !plan.editor.visible; onActivated: plan.mode = 5 }
    Shortcut { sequence: "Alt+7"; enabled: plan.visible && !plan.editor.visible; onActivated: plan.mode = 6 }
    component Label: Text {
        Layout.fillWidth: true; color: plan.host.ink; textFormat: Text.PlainText
        font.family: plan.host.font.family; font.pixelSize: 14; elide: Text.ElideRight
    }
    component Button: ActionButton { ink: plan.host.mint; font: plan.host.font; enabled: !plan.adapter.busy }
    component Picker: Controls.ComboBox {
        id: box
        Layout.preferredHeight: 38
        leftPadding: mirrored ? 34 : 10; rightPadding: mirrored ? 10 : 34
        contentItem: Label { text: box.displayText; verticalAlignment: Text.AlignVCenter }
        background: Rectangle { radius: 6; color: plan.host.panel
            border.color: box.activeFocus ? plan.host.mint : plan.host.edge }
    }
    component Field: Basic.TextField {
        padding: 9; font: plan.host.font; color: plan.host.ink; placeholderTextColor: plan.host.muted
        Accessible.name: placeholderText
        background: Rectangle { radius: 6; color: plan.host.panel
            border.color: parent.activeFocus ? plan.host.mint : plan.host.edge }
        onAccepted: if (add.enabled) add.clicked()
    }
    component Card: Rectangle {
        id: card
        required property var entry
        readonly property bool waiting: entry.lane === "blocked"
        color: plan.host.panel; radius: 8; border.color: plan.host.edge
        implicitHeight: info.implicitHeight + 22
        ColumnLayout {
            id: info
            x: 12; y: 11; width: card.width - 24; spacing: 4
            Label {
                font.pixelSize: 12; font.bold: true; color: card.waiting ? plan.host.gold : plan.host.mint
                text: plan.categories[(plan.adapter.state.workCategories || []).indexOf(card.entry.category)]
                      + "   /   #" + card.entry.id
                      + (plan.mode === 1 ? "" : "   /   " + plan.labels[plan.lanes.indexOf(card.entry.lane)])
            }
            Basic.AbstractButton {
                id: titleButton
                Layout.fillWidth: true; implicitHeight: titleText.implicitHeight + 6
                objectName: "workTitle:" + card.entry.id
                Accessible.name: card.entry.title
                contentItem: Label {
                    id: titleText
                    text: card.entry.title; font.pixelSize: 17; font.bold: true
                    font.underline: titleButton.hovered || titleButton.visualFocus
                    wrapMode: Text.Wrap; maximumLineCount: 3; verticalAlignment: Text.AlignVCenter
                }
                onClicked: plan.editor.showRecord(card.entry.id)
            }
            Label { visible: !!text; color: plan.host.muted; text: card.entry.projects; wrapMode: Text.Wrap }
            Label { visible: !!text; text: card.entry.assignees; wrapMode: Text.Wrap }
            Label { visible: card.waiting; text: qsTr("Waiting for %1").arg(card.entry.blocked)
                color: plan.host.gold; wrapMode: Text.Wrap }
            RowLayout {
                Label { color: card.entry.overdue ? plan.host.gold : plan.host.muted
                    text: card.entry.due || qsTr("Undated"); font.pixelSize: 13 }
                Button {
                    visible: !card.waiting; objectName: "advance:" + card.entry.id
                    text: card.entry.lane === "done" ? qsTr("Reopen") : card.entry.lane === "doing" ? qsTr("Done") : qsTr("Start")
                    fill: plan.host.chosen
                    onClicked: plan.adapter.command("record-set", {record: card.entry.id, basis: card.entry.revision,
                        field: "state", value: card.entry.lane === "done" ? "ready" : card.entry.lane === "doing" ? "done" : "doing"})
                }
            }
        }
    }
    contentItem: ColumnLayout {
        LayoutMirroring.enabled: plan.host.rtl; LayoutMirroring.childrenInherit: true
        spacing: 12
        RowLayout {
            Label { text: qsTr("Projects"); font.family: plan.host.displayFace; font.pixelSize: 27 }
            Repeater {
                model: [qsTr("List"), qsTr("Board"), qsTr("Schedule"), qsTr("Directory")]
                delegate: Button {
                    required property string modelData
                    required property int index
                    text: modelData; fill: plan.mode === index ? plan.host.chosen : "transparent"
                    onClicked: plan.mode = index
                }
            }
            Button { text: qsTr("New project"); objectName: "newProject"; glyph: "plus"; onClicked: plan.editor.showRecord(-1) }
            Button { glyph: "close"; hint: qsTr("Close panel"); onClicked: plan.close() }
        }
        RowLayout {
            Picker {
                id: scopeChoice; objectName: "planScope"
                enabled: !name.text && !date.text && !plan.adapter.busy
                Layout.fillWidth: true; Layout.preferredWidth: 300; Layout.minimumWidth: 100
                Accessible.name: qsTr("Projects")
                model: [qsTr("All work")].concat(plan.scopes.map(r =>
                    (r.kind === "project" ? qsTr("Project") : r.kind === "portfolio" ? qsTr("Portfolio") :
                     qsTr("Programme")) + "   /   " + r.title + "  #" + r.id))
                currentIndex: 1 + plan.scopes.findIndex(r => r.id === plan.scopeId)
                onActivated: index => plan.scopeId = plan.scopes[index - 1]?.id || 0
            }
            Button { visible: !!plan.scope; text: qsTr("Edit"); onClicked: plan.editor.showRecord(plan.scopeId) }
            Button { text: qsTr("Forecast"); objectName: "workForecast"; fill: plan.mode === 4 ? plan.host.chosen : "transparent"
                onClicked: plan.mode = 4 }
            Button { text: qsTr("Capacity"); objectName: "workCapacity"; fill: plan.mode === 5 ? plan.host.chosen : "transparent"
                onClicked: plan.mode = 5 }
            Button { text: qsTr("Review"); objectName: "workReview"; fill: plan.mode === 6 ? plan.host.chosen : "transparent"
                onClicked: plan.mode = 6 }
            Rectangle {
                visible: plan.width > 1020
                Layout.preferredWidth: Math.min(plan.width * 0.18, 175); implicitHeight: 6
                radius: 3; color: plan.host.edge
                Rectangle { height: parent.height; radius: 3; color: plan.host.mint
                    width: plan.items.length ? parent.width * plan.completed / plan.items.length : 0 }
            }
            Label { visible: plan.width > 820; Layout.fillWidth: false; text: plan.completed + " / " + plan.items.length + "   " + qsTr("Done") }
        }
        RowLayout {
            visible: plan.mode < 3 && plan.scope?.kind === "project"
            enabled: !plan.adapter.busy
            Picker { id: kind; model: plan.categories; Layout.preferredWidth: 150; Accessible.name: qsTr("Type") }
            Field { id: name; objectName: "workName"; placeholderText: qsTr("New work item")
                Layout.fillWidth: true; Layout.preferredWidth: 180 }
            Field { id: date; objectName: "workDue"; Layout.preferredWidth: 146; placeholderText: "YYYY-MM-DD"
                validator: RegularExpressionValidator { regularExpression: /([0-9]{4}-[0-9]{2}-[0-9]{2})?/ } }
            Button {
                id: add; text: qsTr("Add"); fill: plan.host.chosen; objectName: "addWork"
                enabled: !!name.text.trim() && date.acceptableInput && !plan.adapter.busy
                onClicked: {
                    plan.adding = true
                    plan.adapter.command("record-work", {project: plan.scopeId, category: plan.adapter.state.workCategories[kind.currentIndex],
                                                          title: name.text.trim(), due: date.text || null})
                }
            }
        }
        Label { visible: !!text; text: plan.adapter.error; color: plan.host.gold; wrapMode: Text.Wrap }
        Forecast {
            id: timeline
            visible: plan.mode === 4
            Layout.fillWidth: true; Layout.fillHeight: true
            host: plan.host; adapter: plan.adapter; editor: plan.editor; scope: plan.scopeId
        }
        Capacity {
            id: capacity
            visible: plan.mode === 5
            Layout.fillWidth: true; Layout.fillHeight: true
            host: plan.host; adapter: plan.adapter; editor: plan.editor; scope: plan.scopeId
        }
        Portfolio {
            id: review
            visible: plan.mode === 6
            Layout.fillWidth: true; Layout.fillHeight: true
            host: plan.host; adapter: plan.adapter; editor: plan.editor; scope: plan.scopeId
        }
        Label { visible: plan.mode < 3 && !plan.items.length; text: plan.scope?.kind === "project" ? qsTr("Add your first work item above.")
            : qsTr("Choose a project to add work, or create one with New project.")
            Layout.fillHeight: true; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; wrapMode: Text.Wrap }
        Label {
            visible: plan.mode === 3
            text: qsTr("Choose a scope. Use Edit to link contacts and opportunities as documents.")
            color: plan.host.muted; wrapMode: Text.Wrap
        }
        ListView {
            id: directoryView
            keyNavigationEnabled: false
            visible: plan.mode === 3
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 7
            model: visible ? plan.directory : []
            delegate: Basic.AbstractButton {
                id: entryButton
                required property var modelData
                objectName: "directory:" + modelData.id
                width: directoryView.width - 12; padding: 12
                Accessible.name: modelData.title
                onClicked: { plan.close(); plan.host.openNote(modelData.id) }
                background: Rectangle {
                    color: entryButton.hovered || entryButton.visualFocus ? plan.host.chosen : plan.host.panel
                    radius: 6; border.color: plan.host.edge
                }
                contentItem: ColumnLayout {
                    Label { text: plan.host.cardLabel(entryButton.modelData.kind) + "   /   #" + entryButton.modelData.id
                        color: plan.host.mint; font.pixelSize: 12 }
                    Label { text: entryButton.modelData.title; font.bold: true; font.pixelSize: 16 }
                    Label { visible: !!text; text: entryButton.modelData.next; color: plan.host.muted; wrapMode: Text.Wrap }
                }
            }
            Controls.ScrollBar.vertical: Controls.ScrollBar {}
        }
        ListView {
            id: list
            keyNavigationEnabled: false
            visible: (plan.mode === 0 || plan.mode === 2) && plan.items.length > 0
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 9
            model: visible ? plan.ordered : []
            section.property: plan.mode === 2 ? "due" : ""
            section.delegate: Label { required property string section; text: section || qsTr("Undated")
                font.bold: true; color: plan.host.mint; height: 32; verticalAlignment: Text.AlignVCenter }
            delegate: Card { required property var modelData; entry: modelData; width: list.width - 12 }
            Controls.ScrollBar.vertical: Controls.ScrollBar {}
        }
        Flickable {
            id: board
            visible: plan.mode === 1 && plan.items.length > 0
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true
            contentHeight: height; contentWidth: columns.width
            readonly property int visibleLanes: Math.max(1, Math.min(4, Math.floor((width + 12) / 260)))
            Controls.ScrollBar.horizontal: Controls.ScrollBar {
                policy: board.visibleLanes < 4 ? Controls.ScrollBar.AlwaysOn : Controls.ScrollBar.AsNeeded
            }
            Row {
                id: columns
                height: board.height - 12; spacing: 12
                Repeater {
                    model: board.visible ? plan.lanes : []
                    delegate: ColumnLayout {
                        id: lane
                        required property string modelData
                        required property int index
                        width: (board.width + 12) / board.visibleLanes - 12; height: columns.height; spacing: 9
                        Label { text: plan.labels[lane.index] + "   /   " + cards.count; font.bold: true; font.pixelSize: 16 }
                        Rectangle { Layout.fillWidth: true; implicitHeight: 2
                            color: lane.index === 2 ? plan.host.gold : lane.index === 3 ? plan.host.mint : plan.host.edge }
                        ListView {
                            id: cards
                            keyNavigationEnabled: false
                            Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 9
                            model: plan.items.filter(r => r.lane === lane.modelData)
                            delegate: Card { required property var modelData; entry: modelData; width: cards.width - 6 }
                            Controls.ScrollBar.vertical: Controls.ScrollBar {}
                        }
                    }
                }
            }
        }
    }
}
