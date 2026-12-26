pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Basic

Basic.Popup {
    id: panel
    objectName: "navigator"
    required property var host
    required property var adapter
    required property var destinations
    property bool managing: false
    readonly property var matches: destinations.filter(d => d.label.toLowerCase().includes(search.text.trim().toLowerCase()))
    signal chooseBook(int index)
    function showBooks(): void {
        adapter.reloadNotebooks()
        managing = true
        open()
    }
    function showApps(): void {
        managing = false
        open()
        search.forceActiveFocus()
    }
    function launch(destination): void {
        if (!destination || adapter.busy) return
        close()
        Qt.callLater(destination.invoke)
    }
    property string backup: ""
    onClosed: { search.clear(); name.clear(); backup = "" }
    anchors.centerIn: Basic.Overlay.overlay
    modal: true; focus: true; padding: 20
    width: Math.min(host.width - 40, managing ? 670 : 890)
    height: Math.min(host.height - 40, managing ? 600 : 575)
    Basic.Overlay.modal: Rectangle { color: "#aa020812" }
    background: Rectangle { color: panel.host.paper; radius: panel.host.rounding; border.color: panel.host.edge }
    component Label: Text {
        textFormat: Text.PlainText; color: panel.host.ink; font: panel.host.font; elide: Text.ElideRight
    }
    component Button: ActionButton {
        ink: panel.host.mint; font: panel.host.font
    }
    component Field: Basic.TextField {
        Layout.fillWidth: true; padding: 10; font: panel.host.font; color: panel.host.ink
        placeholderTextColor: panel.host.muted; Accessible.name: placeholderText
        background: Rectangle { radius: 6; color: panel.host.panel
            border.color: parent.activeFocus ? panel.host.mint : panel.host.edge }
    }
    contentItem: ColumnLayout {
        spacing: 13
        LayoutMirroring.enabled: panel.host.rtl; LayoutMirroring.childrenInherit: true
        RowLayout {
            Glyph { name: panel.managing ? "books" : "apps"; ink: panel.host.mint; size: 24 }
            Label { Layout.fillWidth: true; font.family: panel.host.displayFace; font.pixelSize: 24
                text: panel.managing ? qsTr("Notebooks") : qsTr("App navigator") }
            Button { visible: panel.managing; glyph: "refresh"; hint: qsTr("Refresh"); onClicked: panel.adapter.reloadNotebooks() }
            Button { visible: panel.adapter.managed && !!panel.adapter.state.section
                text: panel.managing ? qsTr("App navigator") : qsTr("Notebooks")
                glyph: panel.managing ? "apps" : "books"
                onClicked: panel.managing ? panel.showApps() : panel.showBooks() }
            Button { glyph: "close"; hint: qsTr("Close panel"); onClicked: panel.close() }
        }
        Field { id: search; objectName: "appSearch"; visible: !panel.managing; placeholderText: qsTr("Find an application")
            onAccepted: panel.launch(panel.matches[0]) }
        GridView {
            id: grid; visible: !panel.managing
            keyNavigationEnabled: false
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true
            cellWidth: width / (width >= 780 ? 3 : 2); cellHeight: 71
            model: panel.matches
            Basic.ScrollBar.vertical: Basic.ScrollBar {}
            delegate: Basic.AbstractButton {
                id: tile
                required property var modelData
                width: grid.cellWidth - 8; height: grid.cellHeight - 8; padding: 11
                objectName: "destination:" + modelData.key; hoverEnabled: true
                Accessible.name: modelData.label
                background: Rectangle {
                    radius: 7; color: tile.hovered || tile.visualFocus ? panel.host.chosen : panel.host.panel
                    border.color: tile.visualFocus ? panel.host.mint : panel.host.edge
                }
                contentItem: RowLayout {
                    spacing: 11
                    Glyph { name: tile.modelData.icon; ink: panel.host.mint; size: 21 }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Label { Layout.fillWidth: true; text: tile.modelData.label; font.weight: Font.DemiBold
                            font.pixelSize: 14; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12; elide: Text.ElideNone }
                        Label { Layout.fillWidth: true; color: panel.host.muted; font.pixelSize: 12; font.family: panel.host.mono
                            text: tile.modelData.shortcut }
                    }
                    Label { visible: tile.modelData.count !== undefined; text: tile.modelData.count ?? ""
                        color: panel.host.mint; font.family: panel.host.mono }
                }
                onClicked: panel.launch(modelData)
            }
            Label { anchors.centerIn: parent; visible: !grid.count; text: qsTr("No matching records.") }
        }
        ListView {
            id: shelf; visible: panel.managing
            keyNavigationEnabled: false
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 5
            model: panel.adapter.notebooks
            Basic.ScrollBar.vertical: Basic.ScrollBar {}
            delegate: Basic.AbstractButton {
                id: entry
                required property var modelData
                required property int index
                objectName: "openBook:" + index
                width: shelf.width - 12; height: 62; padding: 11; hoverEnabled: true
                Accessible.name: modelData.name
                background: Rectangle {
                    radius: 7; color: entry.modelData.active || entry.hovered ? panel.host.chosen : panel.host.panel
                    border.color: entry.visualFocus ? panel.host.mint : panel.host.edge
                }
                contentItem: RowLayout {
                    spacing: 12
                    Glyph { name: entry.modelData.encrypted ? "lock" : "all"; ink: panel.host.mint }
                    ColumnLayout {
                        spacing: 3
                        Label { Layout.fillWidth: true; text: entry.modelData.name; font.bold: true }
                        Label { Layout.fillWidth: true; color: panel.host.muted; font.family: panel.host.mono
                            elide: Text.ElideMiddle; font.pixelSize: 12; text: entry.modelData.path }
                    }
                    Label { text: entry.modelData.encrypted ? qsTr("Encrypted") : qsTr("Local notebook")
                        font.pixelSize: 13; color: panel.host.muted }
                    Glyph { name: entry.modelData.active ? "check" : panel.host.rtl ? "left" : "right"; ink: panel.host.mint }
                }
                onClicked: modelData.active ? panel.close() : panel.chooseBook(index)
            }
        }
        Label { visible: panel.managing && !!text; Layout.fillWidth: true; color: panel.host.gold
            wrapMode: Text.Wrap; text: panel.adapter.notebookError || panel.adapter.error }
        RowLayout {
            visible: panel.managing
            Label { Layout.fillWidth: true; text: panel.adapter.notebookName; font.bold: true }
            Button { glyph: "folder"; text: qsTr("Open folder"); onClicked: panel.adapter.locateNotebook() }
            Button { objectName: "backupBook"; glyph: "lock"; text: qsTr("Back up locally")
                enabled: !panel.adapter.busy && !!panel.adapter.state.canBackup
                fill: panel.host.chosen; onClicked: { panel.backup = ""; panel.adapter.command("backup-local", {}) } }
        }
        Label { visible: panel.managing && !!panel.adapter.state.section && !panel.adapter.state.canBackup
            Layout.fillWidth: true; color: panel.host.muted; font.pixelSize: 13; wrapMode: Text.Wrap
            text: qsTr("Set HYPO_BACKUP_KEY_FILE to back up this notebook.") }
        Label { visible: panel.managing && !!panel.backup; Layout.fillWidth: true; color: panel.host.mint
            wrapMode: Text.Wrap; font.pixelSize: 13; text: qsTr("Verified backup: %1").arg(panel.backup) }
        ColumnLayout {
            visible: panel.managing && panel.adapter.managed
            Label { text: qsTr("New encrypted notebook"); font.bold: true }
            Label { Layout.fillWidth: true; color: panel.host.muted; wrapMode: Text.Wrap; font.pixelSize: 13
                text: qsTr("Keep a separate secure copy of notebook.key from the new folder. Without it you cannot reopen the notebook.") }
            RowLayout {
                Field { id: name; objectName: "bookName"; maximumLength: 64; placeholderText: qsTr("Notebook name")
                    onAccepted: if (create.enabled) create.clicked() }
                Button { id: create; objectName: "createBook"; text: qsTr("Create notebook"); fill: panel.host.chosen
                    enabled: !panel.adapter.busy && !!name.text.trim()
                    onClicked: if (panel.adapter.createNotebook(name.text.trim())) {
                        const key = name.text.trim().toLowerCase()
                        name.clear()
                        shelf.positionViewAtIndex(panel.adapter.notebooks.findIndex(b => b.name.toLowerCase() === key), ListView.Contain)
                    } }
            }
        }
    }
}
