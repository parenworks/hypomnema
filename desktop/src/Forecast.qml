pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

ColumnLayout {
    id: sheet
    objectName: "forecastSheet"
    required property var host
    required property var adapter
    required property var editor
    required property int scope
    property var result: null
    property bool details: false
    property string compare: ""
    readonly property var notes: !result ? [] : [
        qsTr("Effort: %1 min planned, %2 spent").arg(result.effort).arg(result.spent),
        ...result.projects.map(p => p.text),
        ...result.conflicts,
        ...result.costs,
        ...(result.changes || [])
    ]
    function load() {
        if (visible && !editor.visible && !adapter.busy)
            adapter.command("forecast", {scope: scope, compare: compare})
    }
    onVisibleChanged: {
        if (visible) Qt.callLater(load)
        else result = null
    }
    onScopeChanged: {
        compare = ""
        priorField.clear()
        result = null
        Qt.callLater(load)
    }
    Connections {
        target: sheet.adapter
        function onWorkspaceUpdated(op) {
            if (op === "forecast-save" && sheet.result) {
                sheet.compare = "b" + sheet.result.basis
                priorField.text = sheet.compare
            }
            sheet.load()
        }
    }
    Connections {
        target: sheet.editor
        function onClosed() { Qt.callLater(sheet.load) }
    }
    component Label: Text {
        Layout.fillWidth: true; color: sheet.host.ink; textFormat: Text.PlainText
        font.family: sheet.host.font.family; font.pixelSize: 14
        wrapMode: Text.Wrap
    }
    component Button: ActionButton { ink: sheet.host.mint; font: sheet.host.font; enabled: !sheet.adapter.busy }
    spacing: 9
    RowLayout {
        Button { text: qsTr("Timeline"); fill: sheet.details ? "transparent" : sheet.host.chosen
            onClicked: sheet.details = false }
        Button { objectName: "forecastCosts"; text: qsTr("Load and costs")
            fill: sheet.details ? sheet.host.chosen : "transparent"; onClicked: sheet.details = true }
        Basic.TextField {
            id: priorField
            objectName: "forecastCompare"; placeholderText: qsTr("Compare with")
            Accessible.name: placeholderText; color: sheet.host.ink; placeholderTextColor: sheet.host.muted
            font: sheet.host.font; padding: 9; Layout.fillWidth: true; Layout.minimumWidth: 70
            background: Rectangle { radius: 5; color: sheet.host.panel
                border.color: parent.activeFocus ? sheet.host.mint : sheet.host.edge }
            onAccepted: if (apply.enabled) apply.clicked()
        }
        Button { id: apply; text: qsTr("Apply")
            onClicked: { sheet.compare = priorField.text.trim(); sheet.result = null; sheet.load() } }
        Button { text: qsTr("Save baseline"); objectName: "saveBaseline"; fill: sheet.host.chosen
            enabled: !!sheet.result?.items.length && !sheet.adapter.busy
            onClicked: sheet.adapter.command("forecast-save", {scope: sheet.scope, basis: sheet.result.basis}) }
    }
    RowLayout {
        visible: !!sheet.result
        Label {
            font.family: sheet.host.displayFace; font.pixelSize: 19
            text: sheet.result?.span ? sheet.result.start + "   /   " + sheet.result.finish : qsTr("No work scheduled")
            color: sheet.result?.late ? sheet.host.gold : sheet.host.ink
        }
        Label { Layout.fillWidth: false; text: qsTr("Critical: %1").arg(sheet.result?.critical || 0); color: sheet.host.gold }
        Label { Layout.fillWidth: false; text: qsTr("Over capacity: %1").arg(sheet.result?.conflicts.length || 0)
            color: sheet.result?.conflicts.length ? sheet.host.gold : sheet.host.mint }
        Label { Layout.fillWidth: false; color: sheet.host.muted; text: "b" + (sheet.result?.basis || 0) }
    }
    Label {
        visible: !!text; color: sheet.host.muted
        text: !sheet.result ? "" : [
            sheet.result.deadline ? qsTr("Deadline: %1").arg(sheet.result.deadline) : "",
            sheet.result.budget,
            sheet.result.baseline ? qsTr("Compared with %1").arg("b" + sheet.result.baseline + "   /   " + sheet.result.previousFinish) : ""
        ].filter(Boolean).join("     /     ")
    }
    ListView {
        id: ledger
        keyNavigationEnabled: false
        visible: sheet.details
        Layout.fillHeight: true; Layout.fillWidth: true; clip: true; spacing: 6
        model: sheet.notes
        Controls.ScrollBar.vertical: Controls.ScrollBar {}
        delegate: Rectangle {
            id: line
            required property string modelData
            width: ledger.width - 12; implicitHeight: info.implicitHeight + 24
            radius: 6; color: sheet.host.panel
            Label { id: info; x: 12; y: 12; width: line.width - 24; text: line.modelData
                color: sheet.result?.conflicts.includes(text) ? sheet.host.gold : sheet.host.ink }
        }
    }
    ListView {
        id: bars
        keyNavigationEnabled: false
        visible: !sheet.details
        Layout.fillHeight: true; Layout.fillWidth: true; clip: true; spacing: 6
        model: sheet.result?.items || []
        Controls.ScrollBar.vertical: Controls.ScrollBar {}
        delegate: Basic.AbstractButton {
            id: bar
            required property var modelData
            readonly property color tone: !modelData.float ? sheet.host.gold : sheet.host.mint
            objectName: "forecast:" + modelData.id
            width: bars.width - 12; padding: 12; hoverEnabled: true
            Accessible.name: modelData.title; enabled: !sheet.adapter.busy
            onClicked: sheet.editor.showRecord(modelData.id)
            background: Rectangle {
                radius: 7; color: bar.hovered ? sheet.host.chosen : sheet.host.panel
                border.color: bar.visualFocus ? sheet.host.mint : sheet.host.edge
            }
            contentItem: ColumnLayout {
                spacing: 6
                RowLayout {
                    Label { font.bold: true; font.pixelSize: 16; text: bar.modelData.title
                        Layout.leftMargin: Math.min(0.15 * bars.width, bar.modelData.depth * 17) }
                    Label { Layout.fillWidth: false; text: bar.modelData.start + "   /   " + bar.modelData.finish
                        font.pixelSize: 13; color: bar.modelData.late ? sheet.host.gold : sheet.host.muted }
                    Label { Layout.fillWidth: false; color: bar.tone; text: bar.modelData.float
                        ? qsTr("Float: %1").arg(bar.modelData.float) : qsTr("Critical") }
                }
                Rectangle {
                    id: track
                    Layout.fillWidth: true; implicitHeight: 10; radius: 3; color: sheet.host.edge
                    Rectangle {
                        readonly property real scaleDay: track.width / Math.max(1, sheet.result?.span || 1)
                        width: bar.modelData.duration ? Math.max(3, bar.modelData.span * scaleDay) : 10
                        height: 10; radius: 2; rotation: bar.modelData.duration ? 0 : 45
                        x: Math.max(0, Math.min(track.width - width, scaleDay * bar.modelData.offset))
                        color: Qt.alpha(bar.tone, bar.modelData.duration ? 0.50 : 1)
                        Rectangle { height: parent.height; radius: 2; color: bar.tone
                            width: parent.width * bar.modelData.percent / 100 }
                    }
                }
                Label { font.pixelSize: 13; color: sheet.host.muted
                    text: "#" + bar.modelData.id + "   /   " + bar.modelData.percent + "%   /   " + bar.modelData.lane +
                        (bar.modelData.delta ? "   /   " + (bar.modelData.delta > 0 ? "+" : "") + bar.modelData.delta + "d" : "") +
                        (bar.modelData.detail ? "   /   " + bar.modelData.detail : "") }
            }
        }
    }
}
