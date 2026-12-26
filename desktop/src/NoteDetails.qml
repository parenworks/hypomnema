pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

Basic.Popup {
    id: panel
    required property var host
    required property var adapter
    property string mode: ""
    property var target: ({})
    property var batch: []
    property string removing: ""
    readonly property bool files: mode === "files"
    readonly property bool multiple: mode === "move-collection"
    readonly property bool copying: mode === "duplicate"
    readonly property bool stale: !multiple && (target.id !== host.note.id || target.revision !== host.note.revision)
    objectName: "noteDetails"
    anchors.centerIn: Basic.Overlay.overlay
    modal: true; focus: true; padding: 20
    width: 560
    height: files ? Math.min(456, host.height - 32) : contentItem.implicitHeight + padding * 2
    Basic.Overlay.modal: Rectangle { color: "#aa020812" }
    background: Rectangle { color: panel.host.paper; border.color: panel.host.edge; radius: panel.host.rounding }
    function show(action: string, selected = []): void {
        mode = action
        target = host.note
        batch = selected
        removing = ""
        title.text = copying ? qsTr("Copy of %1").arg(target.title) : target.title || ""
        collection.text = multiple ? "" : target.collection || ""
        tags.text = target.tags || ""
        open()
        if (files) attach.forceActiveFocus()
        else if (multiple) collection.forceActiveFocus()
        else { title.forceActiveFocus(); title.selectAll() }
    }
    function saved(op: string): void {
        if (!visible) return
        if (op === mode) close()
        if (files && (op === "attach" || op === "detach") && target.id === host.note.id) {
            target = host.note
            removing = ""
        }
    }
    function submit(): void {
        if (!save.enabled || files) return
        const path = collection.text.trim()
        if (multiple) adapter.command(mode, {selections: batch, collection: path})
        else adapter.command(mode, {id: target.id, revision: target.revision,
                                   title: title.text.trim(), collection: path, tags: tags.text.trim()})
    }
    component Label: Text {
        textFormat: Text.PlainText; Layout.fillWidth: true
        font: panel.host.font; color: panel.host.ink; elide: Text.ElideRight
    }
    component Button: ActionButton { ink: panel.host.mint; font: panel.host.font }
    component Field: Basic.TextField {
        Layout.fillWidth: true; padding: 9; font: panel.host.font
        color: panel.host.ink; placeholderTextColor: panel.host.muted
        background: Rectangle { radius: 5; color: panel.host.panel
            border.color: parent.activeFocus ? panel.host.mint : panel.host.edge }
        onAccepted: panel.submit()
    }
    contentItem: ColumnLayout {
        LayoutMirroring.enabled: panel.host.rtl; LayoutMirroring.childrenInherit: true
        spacing: 10
        RowLayout {
            Glyph { name: panel.files ? "clip" : panel.copying ? "copy" : "folder"; ink: panel.host.mint; size: 23 }
            Label { font.family: panel.host.displayFace; font.pixelSize: 23
                text: panel.files ? qsTr("Attachments") : panel.multiple ? qsTr("Move to collection")
                    : panel.copying ? qsTr("Duplicate note") : qsTr("Rename and organize") }
            Button { glyph: "close"; hint: qsTr("Close panel"); onClicked: panel.close() }
        }
        Label { color: panel.host.muted; visible: panel.files || panel.multiple
            text: panel.multiple ? qsTr("Selected notes: %1").arg(panel.batch.length) : panel.target.title || "" }
        ColumnLayout {
            visible: !panel.files; spacing: 6
            Label { visible: !panel.multiple; text: qsTr("Title") }
            Field { id: title; objectName: "detailsTitle"; visible: !panel.multiple; Accessible.name: qsTr("Title") }
            Label { text: qsTr("Collection") }
            Field { id: collection; objectName: "detailsCollection"; Accessible.name: qsTr("Collection")
                placeholderText: qsTr("Work/Research or blank for no collection") }
            Label { visible: !panel.multiple; text: qsTr("Tags") }
            Field { id: tags; objectName: "detailsTags"; visible: !panel.multiple; Accessible.name: qsTr("Tags")
                placeholderText: qsTr("Separate tags with spaces or commas") }
            Label { visible: panel.copying; color: panel.host.muted; wrapMode: Text.Wrap
                text: qsTr("Copies text, topics and attachments. Schedules, sharing and workflow status stay with the original.") }
        }
        ListView {
            id: filesList
            keyNavigationEnabled: false
            visible: panel.files; Layout.fillWidth: true; Layout.fillHeight: true
            model: panel.files ? panel.target.attachments || [] : []
            clip: true; spacing: 5
            Basic.ScrollBar.vertical: Basic.ScrollBar {}
            Label { anchors.centerIn: parent; visible: !filesList.count; text: qsTr("No attachments"); color: panel.host.muted }
            delegate: Rectangle {
                id: file
                required property string modelData
                width: filesList.width - 10; height: 52; radius: 6; color: panel.host.panel
                RowLayout {
                    anchors.fill: parent; anchors.margins: 8; enabled: !panel.adapter.busy && !panel.stale
                    Label { text: file.modelData; elide: Text.ElideMiddle }
                    Button { visible: panel.removing !== file.modelData; text: qsTr("Save as")
                        onClicked: panel.adapter.chooseAttachment(panel.target.id, panel.target.revision, file.modelData) }
                    Button { visible: panel.removing !== file.modelData; glyph: "trash"; hint: qsTr("Remove attachment")
                        objectName: "detach:" + file.modelData; ink: panel.host.gold
                        onClicked: panel.removing = file.modelData }
                    Button { visible: panel.removing === file.modelData; text: qsTr("Cancel"); onClicked: panel.removing = "" }
                    Button { visible: panel.removing === file.modelData; text: qsTr("Remove attachment"); ink: panel.host.gold
                        objectName: "confirmDetach:" + file.modelData
                        onClicked: panel.adapter.command("detach", {id: panel.target.id, revision: panel.target.revision,
                                                                    name: file.modelData}) }
                }
            }
        }
        Label { visible: !!text; wrapMode: Text.Wrap; color: panel.host.gold
            text: panel.stale ? qsTr("Changed elsewhere. Refresh before trying again.") : panel.adapter.error }
        RowLayout {
            Label { color: panel.host.muted; visible: panel.files; font.pixelSize: 13
                text: panel.removing ? qsTr("Earlier revisions keep the file.") : qsTr("Up to 4 MiB per file") }
            Item { Layout.fillWidth: true; visible: !panel.files }
            Button { text: panel.files ? qsTr("Done") : qsTr("Cancel"); ink: panel.host.muted; onClicked: panel.close() }
            Button { id: attach; objectName: "attachFile"; visible: panel.files; glyph: "plus"; text: qsTr("Attach file")
                enabled: !panel.adapter.busy && !panel.stale; fill: panel.host.chosen
                onClicked: panel.adapter.chooseAttachment(panel.target.id, panel.target.revision, "") }
            Button { id: save; objectName: "saveDetails"; visible: !panel.files; fill: panel.host.chosen
                enabled: !panel.adapter.busy && !panel.stale && (panel.multiple || !!title.text.trim())
                text: panel.copying ? qsTr("Duplicate note") : panel.multiple ? qsTr("Move to collection") : qsTr("Save")
                onClicked: panel.submit() }
        }
    }
}
