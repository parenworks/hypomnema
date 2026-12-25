pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

Basic.Popup {
    id: menu
    required property var host
    required property var adapter
    property var target: ({})
    signal chosen(string key)
    objectName: "noteActions"
    modal: true; focus: true; padding: 7
    width: 315
    height: Math.min(host.height - 12, 58 + options.length * 33)
    readonly property var options: [
        ["edit", "edit", qsTr("Edit"), "Ctrl+E"],
        ["organize", "folder", qsTr("Rename and organize"), "F2"],
        ["duplicate", "copy", qsTr("Duplicate note"), "Ctrl+D"],
        ["files", "clip", qsTr("Attachments"), "Ctrl+Shift+J"],
        ["link", "link", qsTr("Copy note link")],
        ["tab", "panel", host.tabs.includes(target.id) ? qsTr("Close tab") : qsTr("Keep in tab")],
        ["favorite", "favorites", target.favorite ? qsTr("Remove from favorites") : qsTr("Favorite")],
        ["pin", "pin", target.pin ? qsTr("Unpin") : qsTr("Pin")],
        ["membership", "books", target.topic ? qsTr("Link documents") : qsTr("Topics"), "Ctrl+T"],
        ["schedule", "calendar", qsTr("Schedule note"), "Ctrl+Alt+S"],
        ["follow-up", "follow-ups", qsTr("Plan follow-up"), "Ctrl+Alt+F"],
        ["timeline", "agenda", qsTr("Document history"), "Ctrl+Shift+H"],
        ["export", "journal", qsTr("Export Org")]
    ].concat(target.card || target.opportunity ? [["crm", "contacts", target.card
        ? host.editLabel(target.card.kind) : qsTr("Edit opportunity")]] : [])
     .concat(target.protected ? [] : [["trash", "trash", qsTr("Delete note"), "Ctrl+Del"]])
    function show(point): void {
        target = host.note
        x = Math.max(6, Math.min(host.width - width - 6, point.x - (host.rtl ? width : 0)))
        y = Math.max(6, Math.min(host.height - height - 6, point.y))
        open()
        rows.currentIndex = 0
        rows.positionViewAtBeginning()
        rows.forceActiveFocus()
    }
    function choose(key: string): void {
        if (adapter.busy) return
        close()
        if (target.id === host.note.id && target.revision === host.note.revision) chosen(key)
    }
    background: Rectangle { radius: menu.host.rounding; color: menu.host.panel; border.color: menu.host.edge }
    contentItem: ColumnLayout {
        LayoutMirroring.enabled: menu.host.rtl; LayoutMirroring.childrenInherit: true
        spacing: 4
        Text {
            Layout.fillWidth: true; Layout.preferredHeight: 34
            leftPadding: 10; rightPadding: 10; verticalAlignment: Text.AlignVCenter
            textFormat: Text.PlainText; elide: Text.ElideRight
            text: menu.target.title || ""; font: menu.host.font; color: menu.host.mint
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: menu.host.edge }
        ListView {
            id: rows
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true
            model: menu.options; keyNavigationWraps: true
            Basic.ScrollBar.vertical: Basic.ScrollBar {}
            Keys.onReturnPressed: if (currentItem) menu.choose(menu.options[currentIndex][0])
            Keys.onEnterPressed: if (currentItem) menu.choose(menu.options[currentIndex][0])
            delegate: Basic.AbstractButton {
                id: action
                required property var modelData
                required property int index
                objectName: "noteAction:" + modelData[0]
                width: rows.width; height: 33; hoverEnabled: true
                leftPadding: 10; rightPadding: 10
                Accessible.name: modelData[2]
                onHoveredChanged: if (hovered) rows.currentIndex = index
                onClicked: menu.choose(modelData[0])
                background: Rectangle {
                    radius: 5; color: action.ListView.isCurrentItem || action.visualFocus ? menu.host.chosen : "transparent"
                }
                contentItem: RowLayout {
                    spacing: 11
                    Glyph { name: action.modelData[1]; size: 17; ink: label.color }
                    Text {
                        id: label
                        Layout.fillWidth: true; text: action.modelData[2]; elide: Text.ElideRight
                        font.family: menu.host.font.family; font.pixelSize: 14
                        color: action.modelData[0] === "trash" ? menu.host.gold : menu.host.ink
                    }
                    Text {
                        text: action.modelData[3] || ""; font.family: menu.host.mono; font.pixelSize: 11
                        color: menu.host.muted
                    }
                }
            }
        }
    }
}
