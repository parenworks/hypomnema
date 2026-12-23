pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Basic

WritingField {
    id: field
    required property var sourceField
    required property bool projecting
    required property bool interactive
    property string checkPrefix: "draftCheck"
    property var checks: []
    property int heading: 0
    formatted: true
    Accessible.name: qsTr("Rich text")
    onCursorPositionChanged: if (projecting) heading = adapter.headingLevel(textDocument, cursorPosition)
    leftPadding: !host.rtl && checks.length ? 32 : 0
    rightPadding: host.rtl && checks.length ? 32 : 0
    function refreshChecks(): void {
        heading = adapter.headingLevel(textDocument, cursorPosition)
        const rows = adapter.draftChecks(textDocument)
        if (rows.length !== checks.length || rows.some((r, i) =>
            r.position !== checks[i].position || r.done !== checks[i].done ||
            r.label !== checks[i].label || r.indent !== checks[i].indent))
            checks = rows
    }
    function toggleTask(position: int): void {
        adapter.editParagraph(textDocument, position, "toggle")
        forceActiveFocus()
    }
    onTextChanged: if (projecting) {
        sourceField.text = adapter.orgText(textDocument)
        refreshChecks()
    }
    Repeater {
        model: field.checks
        Basic.AbstractButton {
            id: taskBox
            required property var modelData
            required property int index
            objectName: field.checkPrefix + index
            readonly property rect line: {
                if (!field.width || !field.contentHeight) return Qt.rect(0, 0, 0, 0)
                return field.positionToRectangle(Math.min(modelData.position, field.length))
            }
            x: field.host.rtl ? field.width - width - modelData.indent : modelData.indent
            y: line.y + (line.height - height) / 2
            width: 23; height: 23
            enabled: field.interactive
            Accessible.role: Accessible.CheckBox
            Accessible.name: modelData.label || qsTr("Add or toggle task")
            Accessible.checked: modelData.done
            hoverEnabled: true
            onClicked: field.toggleTask(modelData.position)
            background: Item {
                Rectangle {
                    anchors.centerIn: parent; width: 18; height: 18; radius: 4
                    color: taskBox.modelData.done ? field.host.mint : "transparent"
                    border.color: taskBox.modelData.done || taskBox.hovered || taskBox.visualFocus ? field.host.mint : field.host.muted
                    Glyph { anchors.centerIn: parent; name: "check"; visible: taskBox.modelData.done; ink: field.host.paper; size: 15 }
                }
            }
        }
    }
}
