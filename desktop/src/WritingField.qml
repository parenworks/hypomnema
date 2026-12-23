pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Basic

Basic.TextArea {
    id: field
    required property var host
    required property var viewport
    required property var adapter
    property bool formatted: false
    readonly property bool centering: visible && host.typewriter
    readonly property real inset: centering ? Math.max(0, Math.floor(viewport.height / 2)) : 0
    persistentSelection: true
    textFormat: TextEdit.PlainText
    wrapMode: TextEdit.Wrap; selectByMouse: true; color: host.ink
    readOnly: adapter.busy
    font.family: host.proseFace; font.pixelSize: host.writingSize; font.weight: Font.Medium
    background: Item {}
    padding: 0
    // Margins extend the scroll range without clipping the text viewport.
    Binding { target: field.viewport.contentItem; property: "topMargin"; value: field.inset }
    Binding { target: field.viewport.contentItem; property: "bottomMargin"; value: field.inset }

    function follow(): void {
        if (!activeFocus || viewport.contentItem.moving || !viewport.height) return
        const flick = viewport.contentItem
        if (!centering) {
            flick.returnToBounds()
            return
        }
        const y = cursorRectangle.y + cursorRectangle.height / 2 - viewport.height / 2
        flick.contentY = Math.max(-inset, Math.min(y, flick.contentHeight + inset - viewport.height))
    }
    onCursorRectangleChanged: if (centering) Qt.callLater(follow)
    onActiveFocusChanged: if (centering) Qt.callLater(follow)
    onInsetChanged: Qt.callLater(follow)

    Keys.onPressed: event => {
        if (inputMethodComposing || readOnly || selectedText.length) return
        const modifiers = event.modifiers & ~Qt.KeypadModifier
        if ((event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) &&
            (!modifiers || modifiers === Qt.ShiftModifier)) {
            event.accepted = adapter.editList(textDocument, cursorPosition,
                modifiers || event.key === Qt.Key_Backtab ? "outdent" : "indent")
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (formatted && modifiers === Qt.ControlModifier) {
                adapter.editParagraph(textDocument, cursorPosition, "toggle")
                event.accepted = true
            } else if (!modifiers) {
                event.accepted = adapter.editList(textDocument, cursorPosition, "return")
                    || (formatted && adapter.editParagraph(textDocument, cursorPosition, "return"))
            }
        } else if (formatted && !modifiers && (event.key === Qt.Key_Space || event.key === Qt.Key_Backspace)) {
            event.accepted = adapter.editParagraph(textDocument, cursorPosition,
                event.key === Qt.Key_Space ? "space" : "backspace")
        }
    }

    Rectangle {
        id: current
        objectName: field.objectName + "Highlight"
        visible: field.host.emphasis && field.activeFocus
        z: -1
        readonly property var bounds: {
            if (!visible || !field.width || !field.contentHeight) return [0, 0]
            const range = field.adapter.paragraphRange(field.textDocument, field.cursorPosition)
            const start = field.positionToRectangle(range[0])
            const end = field.positionToRectangle(range[1])
            return [start.y, end.y + end.height]
        }
        y: bounds[0]; height: bounds[1] - y; width: field.width
        color: Qt.alpha(field.host.mint, 0.095)
        radius: Math.min(4, field.host.rounding)
    }
}
