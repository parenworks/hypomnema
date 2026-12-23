import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

AbstractButton {
    id: button
    property string glyph: ""
    property string hint: text
    property color ink: palette.text
    property color fill: "transparent"
    property color edge: "transparent"
    property int rounding: 6
    implicitWidth: text ? contentItem.implicitWidth + 28 : 36
    implicitHeight: 36
    hoverEnabled: true
    opacity: enabled ? 1 : 0.48
    Accessible.name: hint
    ToolTip.visible: hovered && hint !== text
    ToolTip.text: hint
    ToolTip.delay: 450
    background: Rectangle {
        radius: button.rounding
        color: button.hovered ? Qt.tint(button.fill, Qt.alpha(button.ink, button.down ? 0.2 : 0.1)) : button.fill
        border.color: button.visualFocus ? button.ink : button.edge
        Behavior on color { ColorAnimation { duration: 110 } }
    }
    contentItem: Item {
        implicitWidth: row.implicitWidth
        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: 8
            Glyph { visible: !!button.glyph; name: button.glyph; ink: button.ink }
            Text {
                visible: !!button.text
                text: button.text
                textFormat: Text.PlainText
                color: button.ink
                font: button.font
            }
        }
    }
}
