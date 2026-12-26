pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

Basic.Popup {
    id: panel
    objectName: "reportBook"
    required property var host
    required property var adapter
    required property var editor
    signal review(int key)
    signal publish()
    property var result: null
    property int scope: 0
    property int filter: 0
    property string endpoint: ""
    property string baseline: ""
    readonly property bool live: !endpoint || endpoint === "now"
    readonly property var scopes: [{id: 0, title: qsTr("All work")}].concat((adapter.state.records || [])
        .filter(r => ["programme", "project", "portfolio"].includes(r.kind)).sort((a, b) => a.id - b.id)
        .map(r => ({id: r.id, title: r.title + "  #" + r.id})))
    readonly property var names: ({
        "task": qsTr("Task"), "milestone": qsTr("Milestone"), "deliverable": qsTr("Deliverable"),
        "risk": qsTr("Risk"), "decision": qsTr("Decision"), "request": qsTr("Requests"),
        "check": qsTr("Checklist"), "event": qsTr("Event"), "follow-up": qsTr("Follow-ups"),
        "done": qsTr("Done"), "blocked": qsTr("Blocked"), "ready": qsTr("Ready"),
        "doing": qsTr("In progress"), "pending": qsTr("Pending"), "open": qsTr("Outstanding")
    })
    readonly property var filtered: (result?.items || []).filter(i => [
        true, i.state !== "done", i.late, i.state === "blocked", i.kind === "milestone", i.kind === "request"
    ][filter])
    anchors.centerIn: Basic.Overlay.overlay
    modal: true; focus: true; padding: 18
    width: Math.min(host.width - 32, 1140); height: Math.min(host.height - 32, 780)
    Basic.Overlay.modal: Rectangle { color: "#aa020812" }
    background: Rectangle { color: panel.host.paper; radius: panel.host.rounding; border.color: panel.host.edge }
    function load() {
        adapter.command("report", {scope: scope, at: endpoint, compare: baseline})
    }
    function applyDates() {
        endpoint = at.text.trim()
        baseline = prior.text.trim()
        result = null
        load()
    }
    onOpened: { load(); contentItem.forceActiveFocus() }
    Connections {
        target: panel.adapter
        function onWorkspaceUpdated(op) {
            if (panel.visible && panel.live && !panel.adapter.busy) panel.load()
        }
    }
    component Label: Text {
        Layout.fillWidth: true; textFormat: Text.PlainText; elide: Text.ElideRight
        color: panel.host.ink; font.family: panel.host.font.family; font.pixelSize: 14
    }
    component Button: ActionButton { ink: panel.host.mint; font: panel.host.font }
    component Field: Basic.TextField {
        Layout.fillWidth: true; Layout.preferredWidth: 155; Layout.minimumWidth: 100
        padding: 9; color: panel.host.ink; font: panel.host.font; selectByMouse: true
        placeholderTextColor: panel.host.muted; Accessible.name: placeholderText
        background: Rectangle { radius: 5; color: panel.host.panel; border.color: parent.activeFocus ? panel.host.mint : panel.host.edge }
        onAccepted: if (!panel.adapter.busy) panel.applyDates()
    }
    contentItem: ColumnLayout {
        LayoutMirroring.enabled: panel.host.rtl
        LayoutMirroring.childrenInherit: true
        spacing: panel.height < 530 ? 6 : 12
        RowLayout {
            Label { text: qsTr("Reports"); font.family: panel.host.displayFace; font.pixelSize: 26 }
            Label { Layout.fillWidth: false; color: panel.host.mint; font.family: panel.host.mono
                text: panel.result ? (panel.live ? qsTr("Live") : qsTr("Snapshot")) + "   " + panel.result.day + "   b" + panel.result.basis : "" }
            Button { glyph: "journal"; text: qsTr("Report studio"); enabled: panel.host.canSwitch
                onClicked: { panel.close(); panel.publish() } }
            Button { glyph: "close"; hint: qsTr("Close panel"); onClicked: panel.close() }
        }
        RowLayout {
            Controls.ComboBox {
                id: selector
                Layout.fillWidth: true; Layout.preferredWidth: 260; Layout.preferredHeight: 38
                model: panel.scopes; textRole: "title"; Accessible.name: qsTr("Project")
                currentIndex: panel.scopes.findIndex(r => r.id === panel.scope)
                enabled: !panel.adapter.busy
                onActivated: index => { panel.scope = panel.scopes[index].id; panel.applyDates() }
                contentItem: Label { text: panel.result?.scope || selector.displayText; verticalAlignment: Text.AlignVCenter }
                background: Rectangle { radius: 5; color: panel.host.panel; border.color: selector.activeFocus ? panel.host.mint : panel.host.edge }
            }
            Field { id: at; objectName: "reportAt"; placeholderText: qsTr("As of") }
            Field { id: prior; objectName: "reportBefore"; placeholderText: qsTr("Compare with") }
            Button { text: qsTr("Apply"); enabled: !panel.adapter.busy; fill: panel.host.chosen; onClicked: panel.applyDates() }
            Button { text: qsTr("Live"); enabled: !panel.adapter.busy; onClicked: { at.clear(); prior.clear(); panel.applyDates() } }
        }
        Label { color: panel.adapter.error ? panel.host.gold : panel.host.muted; font.pixelSize: 13; wrapMode: Text.Wrap
            text: panel.adapter.error ? qsTr("Check the dates, revision and project at both points.")
                : panel.result?.before ? qsTr("Compared with %1").arg(panel.result.before.day + "   b" + panel.result.before.basis)
                : qsTr("Use YYYY-MM-DD or b123. Leave dates empty for live totals.") }
        RowLayout {
            visible: !!panel.result
            spacing: 8
            Repeater {
                model: [[qsTr("Done"), "done", "total"], [qsTr("Milestones"), "reached", "milestones"],
                    [qsTr("Open work"), "open"], [qsTr("Open actions"), "actions"], [qsTr("Overdue"), "overdue"]]
                Rectangle {
                    id: metric
                    required property var modelData
                    readonly property string key: modelData[1]
                    readonly property int count: panel.result?.[key] || 0
                    readonly property int total: panel.result?.[modelData[2]] || 0
                    readonly property int delta: count - (panel.result?.before?.[key] || 0)
                    Layout.fillWidth: true; Layout.preferredWidth: 120; implicitHeight: panel.height < 530 ? 74 : 96
                    color: panel.host.panel; radius: 7; border.color: panel.host.edge
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 10; spacing: 1
                        Label { text: metric.modelData[0]; color: panel.host.muted; font.pixelSize: 13 }
                        RowLayout {
                            Label { text: metric.count + (metric.modelData[2] ? "/" + metric.total : "")
                                font.family: panel.host.displayFace; font.pixelSize: metric.width < 155 ? 19 : 26
                                color: metric.key === "overdue" && metric.count ? panel.host.gold : panel.host.ink }
                            Label { visible: !!panel.result?.before; Layout.fillWidth: false; font.pixelSize: 12
                                color: panel.host.mint; text: (metric.delta > 0 ? "+" : "") + metric.delta }
                        }
                        Rectangle {
                            Layout.fillWidth: true; implicitHeight: 3; color: panel.host.edge
                            Rectangle { height: 3; width: metric.total ? parent.width * metric.count / metric.total : 0; color: panel.host.mint }
                        }
                    }
                }
            }
        }
        Flow {
            Layout.fillWidth: true; Layout.preferredHeight: implicitHeight; spacing: 2
            Repeater {
                model: [qsTr("All work"), qsTr("Outstanding"), qsTr("Overdue"), qsTr("Blocked") + " " + (panel.result?.blocked || 0),
                        qsTr("Milestones"), qsTr("Requests") + " " + (panel.result?.pending || 0)]
                Button {
                    required property string modelData
                    required property int index
                    text: modelData; font.pixelSize: 13; fill: panel.filter === index ? panel.host.chosen : "transparent"
                    onClicked: panel.filter = index
                }
            }
        }
        Label { visible: !!panel.result && !panel.filtered.length; text: qsTr("No matching items."); color: panel.host.muted }
        ListView {
            id: items
            keyNavigationEnabled: false
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 2
            model: panel.filtered
            delegate: Basic.AbstractButton {
                id: line
                required property var modelData
                width: items.width - 12; padding: 11
                enabled: panel.live && !panel.adapter.busy
                Accessible.name: modelData.title
                onClicked: {
                    if (modelData.kind === "request") { panel.close(); panel.review(modelData.id) }
                    else if (modelData.record) panel.editor.showRecord(modelData.id)
                    else { panel.close(); panel.host.openNote(modelData.id) }
                }
                background: Rectangle {
                    color: line.hovered || line.visualFocus ? panel.host.chosen : panel.host.paper
                    Rectangle { width: parent.width; height: 1; color: panel.host.edge }
                }
                contentItem: RowLayout {
                    spacing: 12
                    Label { text: line.modelData.due || qsTr("Undated"); Layout.preferredWidth: 103; Layout.fillWidth: false
                        font.family: panel.host.mono; font.pixelSize: 13; color: line.modelData.late ? panel.host.gold : panel.host.muted }
                    ColumnLayout {
                        Label { text: line.modelData.title; font.bold: true; wrapMode: Text.Wrap }
                        Label { color: panel.host.muted; font.pixelSize: 12; wrapMode: Text.Wrap
                            text: [panel.names[line.modelData.kind], "#" + line.modelData.id, line.modelData.detail].filter(Boolean).join("   /   ") }
                    }
                    Label { Layout.fillWidth: false; text: panel.names[line.modelData.state]
                        color: line.modelData.state === "blocked" ? panel.host.gold : panel.host.mint }
                }
            }
            Controls.ScrollBar.vertical: Controls.ScrollBar {}
        }
    }
}
