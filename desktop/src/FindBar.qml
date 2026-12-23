pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

Rectangle {
    id: bar
    required property var host
    required property var adapter
    required property var field
    property bool replacing: false
    property bool blocked: false
    property var hits: []
    property int current: -1
    property int origin: 0
    visible: false
    implicitHeight: rows.implicitHeight + 16
    color: host.panel
    radius: host.rounding
    enabled: !adapter.busy

    function open(replace: bool): void {
        const selected = field.selectedText
        if (!visible) {
            origin = field.selectionStart
            if (selected && !/[\r\n\u2029]/.test(selected)) query.text = selected
        }
        replacing = replace
        visible = true
        query.forceActiveFocus()
        query.selectAll()
        scan(origin)
    }
    function close(): void {
        visible = false
        field.forceActiveFocus()
    }
    function reset(): void {
        visible = false
        hits = []
        query.clear()
        substitute.clear()
    }
    function scan(from: int): void {
        if (!visible) return
        blocked = false
        hits = adapter.matches(field.textDocument, query.text, exact.checked)
        showHit(Math.max(0, hits.findIndex(pos => pos >= from)))
    }
    function showHit(index: int): void {
        blocked = false
        if (!hits.length) {
            current = -1
            field.cursorPosition = Math.min(origin, field.length)
            return
        }
        current = (index + hits.length) % hits.length
        const position = hits[current]
        field.select(position, position + query.text.length)
    }
    function replace(all: bool): void {
        if (current < 0 || adapter.busy) return
        const at = hits[current]
        if (!adapter.replaceMatches(field.textDocument, query.text, substitute.text,
                                    exact.checked, all ? -1 : at, host.rich)) {
            blocked = true
            return
        }
        origin = at + substitute.text.length
        if (all) close()
        else scan(origin)
    }

    Shortcut { sequence: "F3"; enabled: bar.visible; onActivated: bar.showHit(bar.current + 1) }
    Shortcut { sequence: "Shift+F3"; enabled: bar.visible; onActivated: bar.showHit(bar.current - 1) }
    Connections {
        target: bar.field
        function onActiveFocusChanged() { if (bar.field.activeFocus) bar.visible = false }
    }

    component Field: Basic.TextField {
        Layout.fillWidth: true; Layout.minimumWidth: 52
        color: bar.host.ink; font: bar.host.font
        padding: 8; placeholderTextColor: bar.host.muted
        Accessible.name: placeholderText
        background: Rectangle {
            color: bar.host.paper; radius: bar.host.rounding
            border.color: parent.activeFocus ? bar.host.mint : bar.host.edge
        }
    }
    component Button: ActionButton {
        ink: bar.host.muted; rounding: bar.host.rounding
        font.family: bar.host.font.family; font.pixelSize: 14
        implicitWidth: text ? contentItem.implicitWidth + 18 : 30
    }
    ColumnLayout {
        id: rows
        anchors.fill: parent; anchors.margins: 8; spacing: 5
        RowLayout {
            spacing: 2
            Button {
                glyph: bar.replacing ? "down" : "right"
                hint: qsTr("Find and replace") + "   Ctrl+H"
                onClicked: bar.replacing = !bar.replacing
            }
            Field {
                id: query
                objectName: "documentQuery"
                placeholderText: qsTr("Find in document")
                onTextEdited: bar.scan(bar.origin)
                onAccepted: bar.showHit(bar.current + 1)
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Return && event.modifiers & Qt.ShiftModifier) {
                        bar.showHit(bar.current - 1)
                        event.accepted = true
                    }
                }
                KeyNavigation.tab: bar.replacing ? substitute : exact
            }
            Text {
                objectName: "matchCount"
                text: !query.text ? "" : bar.hits.length ? (bar.current + 1) + "/" + bar.hits.length : qsTr("No matches")
                font.family: bar.host.mono; font.pixelSize: 12
                color: bar.hits.length ? bar.host.muted : bar.host.gold
                leftPadding: 5; rightPadding: 5
            }
            Button {
                id: exact
                objectName: "matchCase"
                text: "Aa"; hint: qsTr("Match case")
                checkable: true
                ink: checked ? bar.host.mint : bar.host.muted
                fill: checked ? bar.host.chosen : "transparent"
                onClicked: bar.scan(bar.origin)
            }
            Button { glyph: "down"; rotation: 180; enabled: !!bar.hits.length; hint: qsTr("Previous") + "   Shift+F3"
                onClicked: bar.showHit(bar.current - 1) }
            Button { glyph: "down"; enabled: !!bar.hits.length; hint: qsTr("Next") + "   F3"
                onClicked: bar.showHit(bar.current + 1) }
            Button { glyph: "close"; hint: qsTr("Close panel") + "   Esc"; onClicked: bar.close() }
        }
        RowLayout {
            visible: bar.replacing
            Field {
                id: substitute
                objectName: "replacement"
                placeholderText: qsTr("Replace with")
                onAccepted: bar.replace(false)
                onTextEdited: bar.blocked = false
            }
            Button { text: qsTr("Replace"); enabled: !!bar.hits.length; onClicked: bar.replace(false) }
            Button {
                objectName: "replaceAll"
                text: qsTr("Replace all"); enabled: !!bar.hits.length
                ink: bar.host.mint; fill: bar.host.chosen
                onClicked: bar.replace(true)
            }
        }
        Text {
            Layout.fillWidth: true
            visible: bar.blocked
            text: qsTr("This would change formatting or a link. Use Source instead.")
            font: bar.host.font; color: bar.host.gold; wrapMode: Text.Wrap
        }
    }
}
