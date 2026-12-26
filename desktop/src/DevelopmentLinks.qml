pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

Basic.Popup {
    id: panel
    objectName: "developmentLinks"
    required property var host
    required property var adapter
    property var original: ({})
    property var projects: []
    anchors.centerIn: Basic.Overlay.overlay
    modal: true; focus: true; padding: 20
    width: Math.min(host.width - 40, 810); height: Math.min(host.height - 40, 650)
    Basic.Overlay.modal: Rectangle { color: "#aa020812" }
    background: Rectangle { color: panel.host.paper; radius: panel.host.rounding; border.color: panel.host.edge }
    onOpened: {
        original = host.note
        path.clear()
        line.clear()
        column.clear()
        path.forceActiveFocus()
    }
    onClosed: { projects = []; excerpt.clear(); original = ({}) }
    function submit(op: string, fields): void {
        if (!adapter.busy) adapter.command(op, Object.assign({id: original.id, revision: original.revision}, fields))
    }
    Connections {
        target: panel.adapter
        function onWorkspaceUpdated(op) {
            if (panel.visible && op.startsWith("dev-")) {
                if (panel.host.note.id !== panel.original.id) panel.close()
                else panel.original = panel.host.note
                if (op === "dev-caline") excerpt.clear()
                if (op === "dev-sextant") path.clear()
            }
        }
    }
    component Label: Text {
        Layout.fillWidth: true; color: panel.host.ink; textFormat: Text.PlainText
        font.family: panel.host.font.family; font.pixelSize: 14; elide: Text.ElideRight
    }
    component Button: ActionButton { ink: panel.host.mint; font: panel.host.font; enabled: !panel.adapter.busy }
    component Field: Basic.TextField {
        padding: 10; font: panel.host.font; color: panel.host.ink
        placeholderTextColor: panel.host.muted; Accessible.name: placeholderText
        background: Rectangle { radius: panel.host.rounding; color: panel.host.panel
            border.color: parent.activeFocus ? panel.host.mint : panel.host.edge }
    }
    contentItem: ColumnLayout {
        LayoutMirroring.enabled: panel.host.rtl; LayoutMirroring.childrenInherit: true
        spacing: 10
        RowLayout {
            Label { text: qsTr("Development links"); font.family: panel.host.displayFace; font.pixelSize: 25 }
            Label { text: panel.original.title || ""; color: panel.host.mint; horizontalAlignment: Text.AlignRight }
            Button { glyph: "close"; hint: qsTr("Close panel"); onClicked: panel.close() }
        }
        Label { text: panel.adapter.error; visible: !!text; color: panel.host.gold }
        ListView {
            keyNavigationEnabled: false
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 6
            model: panel.original.development || []
            Controls.ScrollBar.vertical: Controls.ScrollBar {}
            Label { anchors.centerIn: parent; visible: !parent.count; text: qsTr("No development links"); color: panel.host.muted }
            delegate: RowLayout {
                id: ref
                required property var modelData
                width: ListView.view.width - 14
                Label { text: ref.modelData.text; wrapMode: Text.Wrap; maximumLineCount: 6 }
                Button { text: qsTr("Copy"); onClicked: panel.adapter.copyReference(ref.modelData.text) }
                Button { text: qsTr("Unlink"); ink: panel.host.gold
                    onClicked: panel.submit("dev-unlink", {target: ref.modelData.id}) }
            }
        }
        RowLayout {
            visible: !!panel.adapter.state.mnemosyneEnabled
            Button { text: qsTr("Load Mnemosyne"); onClicked: { panel.projects = []; panel.submit("dev-catalog", {}) } }
            Controls.ComboBox {
                id: project
                Layout.fillWidth: true; Layout.preferredWidth: 250; Layout.preferredHeight: 40
                model: panel.projects.map(p => p.text)
                Accessible.name: qsTr("Project or decision")
                contentItem: Label { text: project.displayText; verticalAlignment: Text.AlignVCenter }
            }
            Button { text: qsTr("Add"); enabled: !panel.adapter.busy && !!panel.projects[project.currentIndex]
                onClicked: panel.submit("dev-link", panel.projects[project.currentIndex]) }
        }
        Label { text: qsTr("Sextant location"); color: panel.host.mint }
        RowLayout {
            Field { id: path; objectName: "sourcePath"; Layout.fillWidth: true; placeholderText: qsTr("Absolute source path") }
            Field { id: line; objectName: "sourceLine"; Layout.preferredWidth: 90; placeholderText: qsTr("Line"); validator: IntValidator { bottom: 1 } }
            Field { id: column; objectName: "sourceColumn"; Layout.preferredWidth: 94; placeholderText: qsTr("Column"); validator: IntValidator { bottom: 1 } }
            Button { text: qsTr("Add"); objectName: "addLocation"
                enabled: !panel.adapter.busy && path.text.startsWith("/") && line.acceptableInput && column.acceptableInput
                onClicked: panel.submit("dev-sextant", {path: path.text, line: Number.fromLocaleString(Qt.locale(), line.text),
                                                        column: Number.fromLocaleString(Qt.locale(), column.text)}) }
        }
        Label { text: qsTr("Review one Caline message. Saving keeps it in notebook history."); color: panel.host.gold }
        Controls.ScrollView {
            Layout.fillWidth: true; Layout.preferredHeight: panel.height < 520 ? 60 : 100
            Basic.TextArea {
                id: excerpt
                objectName: "calineExcerpt"
                placeholderText: qsTr("Paste a message copied with source")
                Accessible.name: placeholderText
                wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText; padding: 10
                font: panel.host.font; color: panel.host.ink; placeholderTextColor: panel.host.muted
                background: Rectangle { radius: panel.host.rounding; color: panel.host.panel; border.color: panel.host.edge }
            }
        }
        Button { text: qsTr("Save excerpt"); objectName: "saveExcerpt"; Layout.alignment: Qt.AlignRight; fill: panel.host.chosen
            enabled: !panel.adapter.busy && /^IRC .+ #[^\s,]+ \| .+ \| <[^<>]+> .+$/.test(excerpt.text)
            onClicked: panel.submit("dev-caline", {text: excerpt.text}) }
    }
}
