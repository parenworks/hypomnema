pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic

ColumnLayout {
    id: sheet
    objectName: "capacitySheet"
    required property var host
    required property var adapter
    required property var editor
    required property int scope
    property var result: null
    property string start: ""
    property int selectedPerson: 0
    property int selectedDay: 0
    property bool pending: false
    readonly property var people: result?.people || []
    readonly property var person: people.find(p => p.id === selectedPerson)
    readonly property var day: person?.days[selectedDay]
    function duration(minutes: int): string {
        const hours = Math.floor(minutes / 60)
        return hours + ":" + String(minutes % 60).padStart(2, "0")
    }
    function load(): void {
        if (!visible || editor.visible) return
        pending = adapter.busy
        if (!pending) adapter.command("capacity", {scope: scope, start: start})
    }
    function move(offset: int): void {
        const date = new Date(result.start + "T12:00:00Z")
        date.setUTCDate(date.getUTCDate() + offset)
        start = date.toISOString().slice(0, 10)
        load()
    }
    onResultChanged: {
        if (!result) return
        const first = result.people.find(p => p.conflicts) || result.people[0]
        selectedPerson = first?.id || 0
        selectedDay = first ? Math.max(0, first.days.findIndex(d => d.excess)) : 0
    }
    onVisibleChanged: {
        if (visible) Qt.callLater(load)
        else result = null
    }
    onScopeChanged: { result = null; Qt.callLater(load) }
    Connections {
        target: sheet.adapter
        function onChanged() {
            if (sheet.pending && !sheet.adapter.busy) Qt.callLater(sheet.load)
        }
        function onWorkspaceUpdated(op) {
            if (op === "refresh") Qt.callLater(sheet.load)
        }
    }
    Connections {
        target: sheet.editor
        function onClosed() { Qt.callLater(sheet.load) }
    }
    component Label: Text {
        Layout.fillWidth: true
        color: sheet.host.ink; textFormat: Text.PlainText
        font.family: sheet.host.font.family; font.pixelSize: 14; wrapMode: Text.Wrap
    }
    component Button: ActionButton {
        font: sheet.host.font; ink: sheet.host.mint; enabled: !sheet.adapter.busy
        implicitWidth: contentItem.implicitWidth + 18
    }
    spacing: 10
    RowLayout {
        Label { objectName: "capacityRange"; text: sheet.result ? sheet.result.start + "   /   " + sheet.result.end : ""
            font.family: sheet.host.displayFace; font.pixelSize: sheet.width < 800 ? 16 : 20 }
        Button { text: qsTr("Previous"); enabled: !!sheet.result && !sheet.adapter.busy
            onClicked: sheet.move(-28) }
        Button { text: qsTr("Today"); onClicked: { sheet.start = ""; sheet.load() } }
        Button { text: qsTr("Next"); objectName: "capacityNext"; enabled: !!sheet.result && !sheet.adapter.busy
            onClicked: sheet.move(28) }
        Button { text: qsTr("New portfolio"); objectName: "newPortfolio"; fill: sheet.host.chosen
            onClicked: sheet.editor.createKind("portfolio") }
    }
    RowLayout {
        visible: !!sheet.result
        Label { color: sheet.host.mint; font.bold: true
            text: qsTr("Free: %1").arg(sheet.duration(sheet.result?.free || 0)) }
        Label { color: sheet.result?.excess ? sheet.host.gold : sheet.host.muted; font.bold: true
            text: qsTr("Overbooked: %1").arg(sheet.duration(sheet.result?.excess || 0)) }
        Label { text: qsTr("Person-days over: %1").arg(sheet.result?.conflicts || 0) }
        Label { text: qsTr("Unassigned work") + ": " + (sheet.result?.unassigned.length || 0) }
        Label { Layout.fillWidth: false; color: sheet.host.muted; text: "b" + (sheet.result?.basis || 0) }
    }
    Flickable {
        id: scroll
        Layout.fillWidth: true; Layout.fillHeight: true; clip: true
        contentWidth: width; contentHeight: body.implicitHeight; boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar {}
        ColumnLayout {
            id: body
            width: scroll.width - 12; spacing: 10
            Label {
                visible: !!sheet.result && !sheet.people.length
                text: qsTr("Link a person as a member or assign a work item to see capacity.")
            }
            Label {
                visible: !!sheet.people.length
                text: qsTr("Hours:minutes   /   Select a day to inspect bookings. Gold marks overload.")
                color: sheet.host.muted
            }
            Repeater {
                model: sheet.people
                delegate: Rectangle {
                    id: card
                    required property var modelData
                    Layout.fillWidth: true; implicitHeight: rows.implicitHeight + 22
                    color: sheet.host.panel; radius: 7
                    ColumnLayout {
                        id: rows
                        x: 12; y: 11; width: card.width - 24; spacing: 9
                        RowLayout {
                            Label { text: card.modelData.name + "  #" + card.modelData.id; font.bold: true; font.pixelSize: 16 }
                            Label { Layout.fillWidth: false; text: qsTr("Outside: %1").arg(sheet.duration(card.modelData.outside))
                                color: sheet.host.muted }
                            Label { Layout.fillWidth: false; Layout.leftMargin: 12
                                text: qsTr("Booked: %1 of %2").arg(sheet.duration(card.modelData.booked)).arg(sheet.duration(card.modelData.capacity)) }
                            Label { Layout.fillWidth: false; Layout.leftMargin: 12; color: card.modelData.excess ? sheet.host.gold : sheet.host.mint
                                text: card.modelData.excess ? qsTr("Overbooked: %1").arg(sheet.duration(card.modelData.excess)) :
                                    qsTr("Free: %1").arg(sheet.duration(card.modelData.free)) }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 2; uniformCellSizes: true
                            Repeater {
                                model: card.modelData.days
                                delegate: Basic.AbstractButton {
                                    id: cell
                                    required property var modelData
                                    required property int index
                                    objectName: "load:" + card.modelData.id + ":" + index
                                    Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.minimumWidth: 1
                                    Layout.preferredHeight: 35
                                    readonly property bool chosen: sheet.selectedDay === index && sheet.selectedPerson === card.modelData.id
                                    readonly property color tone: modelData.excess ? sheet.host.gold : sheet.host.mint
                                    Accessible.name: modelData.date + "   " + qsTr("Booked: %1 of %2")
                                        .arg(sheet.duration(modelData.booked)).arg(sheet.duration(modelData.capacity))
                                    Controls.ToolTip.visible: hovered
                                    Controls.ToolTip.text: Accessible.name
                                    hoverEnabled: true
                                    onClicked: { sheet.selectedPerson = card.modelData.id; sheet.selectedDay = index }
                                    background: Rectangle {
                                        color: cell.modelData.capacity ? sheet.host.paper : sheet.host.edge; radius: 3
                                        Rectangle {
                                            width: parent.width; anchors.bottom: parent.bottom; radius: 3
                                            color: Qt.alpha(cell.tone, 0.35)
                                            height: parent.height * Math.min(1, cell.modelData.booked / Math.max(1, cell.modelData.capacity))
                                        }
                                        border.color: cell.chosen || cell.visualFocus || cell.hovered ? cell.tone : "transparent"
                                        Rectangle {
                                            visible: cell.index > 0 && !(cell.index % 7)
                                            height: 3; width: parent.width; y: -4; color: sheet.host.muted
                                        }
                                    }
                                    contentItem: Text {
                                        text: cell.modelData.date.slice(-2)
                                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                        font.family: sheet.host.font.family; font.pixelSize: sheet.width < 800 ? 11 : 13
                                        font.bold: !!cell.modelData.excess
                                        color: cell.modelData.capacity || cell.modelData.booked ? sheet.host.ink : sheet.host.muted
                                    }
                                }
                            }
                        }
                        ColumnLayout {
                            visible: sheet.selectedPerson === card.modelData.id
                            Layout.fillWidth: true
                            Label { color: sheet.day?.excess ? sheet.host.gold : sheet.host.mint
                                text: !sheet.day ? "" : sheet.day.date + "    /    " +
                                    qsTr("Booked: %1 of %2").arg(sheet.duration(sheet.day.booked)).arg(sheet.duration(sheet.day.capacity)) +
                                    "    /    " + (sheet.day.excess ? qsTr("Overbooked: %1").arg(sheet.duration(sheet.day.excess)) :
                                        qsTr("Free: %1").arg(sheet.duration(sheet.day.free))) }
                            Repeater {
                                model: sheet.selectedPerson === card.modelData.id ? (sheet.day?.work || []) : []
                                delegate: Basic.AbstractButton {
                                    id: booking
                                    required property var modelData
                                    Layout.fillWidth: true; padding: 4
                                    objectName: "booking:" + modelData.id
                                    contentItem: Label {
                                        text: sheet.duration(booking.modelData.minutes) + "    " + booking.modelData.title +
                                            (booking.modelData.outside ? "    /    " + qsTr("Outside scope") : "")
                                        color: booking.visualFocus || booking.hovered ? sheet.host.mint : sheet.host.ink
                                    }
                                    onClicked: sheet.editor.showRecord(modelData.id)
                                }
                            }
                        }
                    }
                }
            }
            Repeater {
                model: sheet.result?.unassigned || []
                delegate: Basic.AbstractButton {
                    id: unassigned
                    required property var modelData
                    Layout.fillWidth: true; padding: 6
                    contentItem: Label { text: qsTr("Unassigned work") + "    /    " + unassigned.modelData.title
                        color: unassigned.visualFocus || unassigned.hovered ? sheet.host.mint : sheet.host.gold }
                    onClicked: sheet.editor.showRecord(modelData.id)
                }
            }
        }
    }
}
