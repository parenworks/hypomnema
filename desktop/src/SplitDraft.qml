pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

ColumnLayout {
    id: pane
    required property var host
    required property var adapter
    readonly property bool typing: visible && (body.activeFocus || title.activeFocus)
    readonly property bool dirty: adapter.splitEditing && (title.text !== originalTitle || body.rawText !== originalText)
    readonly property bool canSave: !adapter.busy && !!title.text.trim() && (dirty || adapter.splitConflict)
    property string originalTitle: ""
    property string originalText: ""
    property bool written: false
    property bool closingWindow: false
    readonly property bool confirming: confirm.visible
    visible: adapter.splitEditing
    spacing: 10

    function start(note): void {
        if (!note?.blocks || note.past || adapter.busy || adapter.splitEditing) return
        title.text = note.title
        body.text = note.source
        originalTitle = title.text
        originalText = body.rawText
        written = false
        adapter.setSpacing(body.textDocument, host.leading)
        adapter.beginSplit(note, body.textDocument)
        if (adapter.splitEditing) body.forceActiveFocus()
    }
    function checkpoint(): void {
        if (!adapter.splitEditing) return
        written = false
        if (!timer.running) timer.start()
    }
    function save(): void {
        if (canSave) adapter.saveSplit(title.text, body.textDocument)
    }
    function cancel(closeWindow: bool): void {
        if (adapter.busy) return
        closingWindow = closeWindow
        if (dirty) confirm.open()
        else discard()
    }
    function discard(): void {
        adapter.cancelSplit()
        if (closingWindow) host.close()
        else host.side = null
    }
    function focusBody(): void { body.forceActiveFocus() }
    function applySpacing(): void { adapter.setSpacing(body.textDocument, host.leading) }

    Timer {
        id: timer
        interval: 500
        onTriggered: pane.adapter.checkpointSplit(title.text, body.rawText, pane.dirty)
    }
    Connections {
        target: pane.adapter
        function onSplitCheckpointed() { if (!timer.running && pane.dirty) pane.written = true }
        function onSplitSaved(note) { pane.host.side = note }
        function onChanged() {
            if (!pane.adapter.splitEditing && pane.originalTitle) {
                timer.stop()
                pane.originalTitle = ""
                pane.originalText = ""
                body.clear()
                title.clear()
            }
        }
    }
    Basic.TextField {
        id: title
        objectName: "splitTitle"; Layout.fillWidth: true
        readOnly: pane.adapter.busy
        font.family: pane.host.displayFace; font.pixelSize: 20
        color: pane.host.ink; padding: 5
        Accessible.name: qsTr("Title")
        background: Item {}
        onTextEdited: pane.checkpoint()
        onAccepted: body.forceActiveFocus()
    }
    Basic.ScrollView {
        id: scroll
        Layout.fillHeight: true; Layout.fillWidth: true; clip: true
        WritingField {
            id: body
            objectName: "splitBody"
            host: pane.host; viewport: scroll; adapter: pane.adapter
            Accessible.name: qsTr("Split editor")
            property string rawText: ""
            onTextChanged: rawText = adapter.raw(textDocument)
            onRawTextChanged: pane.checkpoint()
        }
    }
    Text {
        Layout.fillWidth: true; wrapMode: Text.Wrap; font.pixelSize: 13
        color: pane.dirty ? pane.host.gold : pane.host.muted
        text: pane.adapter.splitConflict ? qsTr("Changed elsewhere. Your draft is intact. Save a copy or cancel to reload.")
            : pane.dirty ? (pane.written ? qsTr("Draft saved") : qsTr("Modified"))
            : qsTr("Revision %1").arg(pane.host.side?.revision || 0)
    }
    RowLayout {
        ActionButton {
            text: qsTr("Cancel"); ink: pane.host.muted
            enabled: !pane.adapter.busy; onClicked: pane.cancel(false)
        }
        Item { Layout.fillWidth: true }
        ActionButton {
            objectName: "splitSave"
            text: pane.adapter.splitConflict ? qsTr("Save as copy") : qsTr("Save")
            ink: pane.host.paper; fill: pane.host.mint
            enabled: pane.canSave; onClicked: pane.save()
        }
    }
    Item {
        visible: false
        Basic.Popup {
            id: confirm
            objectName: "discardSplit"
            anchors.centerIn: Overlay.overlay
            modal: true; focus: true; padding: 24
            background: Rectangle { color: pane.host.panel; border.color: pane.host.edge; radius: pane.host.rounding }
            contentItem: ColumnLayout {
                LayoutMirroring.enabled: pane.host.rtl; LayoutMirroring.childrenInherit: true
                spacing: 16
                Text { text: qsTr("Discard the split draft?"); color: pane.host.ink; font.pixelSize: 20 }
                RowLayout {
                    ActionButton { text: qsTr("Discard"); ink: pane.host.gold
                        onClicked: { confirm.close(); pane.discard() } }
                    ActionButton { text: qsTr("Keep editing"); ink: pane.host.mint; onClicked: confirm.close() }
                }
            }
        }
    }
}
