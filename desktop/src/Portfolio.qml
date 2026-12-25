pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic

ColumnLayout {
    id: sheet
    required property var host
    required property var adapter
    required property var editor
    required property int scope
    property var result: null
    property var options: null
    property var team: []
    property int person: 0
    property int page: 0
    property int selected: -1
    property bool pending: false
    readonly property var load: result?.load
    readonly property bool valid: start.acceptableInput && days.acceptableInput &&
        (!person || (week.acceptableInput && minutes.acceptableInput && rate.acceptableInput &&
                     new Set(week.text).size === week.text.length && Number(rate.text.split(" ")[0]) > 0))
    function invalidate(): void {
        result = null
        selected = -1
    }
    function preview(): void {
        if (!visible || editor.visible || !valid) return
        pending = adapter.busy
        if (pending) return
        invalidate()
        options = {scope: scope, start: start.text, days: Number(days.text), person: person,
                   weekdays: week.text, minutes: Number(minutes.text), rate: rate.text}
        adapter.command("portfolio", options)
    }
    function receive(data): void {
        if (!visible) return
        team = data.team
        result = data
        selected = -1
    }
    function reset(): void {
        invalidate()
        person = 0
        team = []
        page = 0
        Qt.callLater(preview)
    }
    function rating(n: int): string { return n < 0 ? "?" : String(n) }
    onScopeChanged: reset()
    onVisibleChanged: reset()
    onPageChanged: { selected = -1; scroll.contentY = 0 }
    Connections {
        target: sheet.adapter
        function onChanged() {
            if (sheet.pending && !sheet.adapter.busy) Qt.callLater(sheet.preview)
        }
        function onWorkspaceUpdated(op) {
            if (!sheet.visible) return
            if (op === "level-apply" || op === "refresh") sheet.reset()
        }
    }
    Connections {
        target: sheet.editor
        function onClosed() { if (sheet.visible) sheet.reset() }
    }
    component Label: Text {
        Layout.fillWidth: true; textFormat: Text.PlainText; color: sheet.host.ink
        font.family: sheet.host.font.family; font.pixelSize: 14; wrapMode: Text.Wrap
    }
    component Button: ActionButton {
        font: sheet.host.font; ink: sheet.host.mint; implicitWidth: contentItem.implicitWidth + 18
        enabled: !sheet.adapter.busy
    }
    component Field: Basic.TextField {
        Layout.fillWidth: true; padding: 8; font: sheet.host.font; color: sheet.host.ink
        placeholderTextColor: sheet.host.muted; Accessible.name: placeholderText
        background: Rectangle { radius: 5; color: sheet.host.panel
            border.color: parent.activeFocus ? sheet.host.mint : sheet.host.edge }
        onTextEdited: sheet.invalidate()
        onAccepted: sheet.preview()
    }
    spacing: 10
    RowLayout {
        enabled: !sheet.adapter.busy
        Label { text: qsTr("Start"); Layout.fillWidth: false }
        Field { id: start; objectName: "offerStart"; placeholderText: "YYYY-MM-DD"; text: sheet.adapter.state.today || ""
            Layout.preferredWidth: 125; Layout.minimumWidth: 112; Layout.maximumWidth: 154
            validator: RegularExpressionValidator { regularExpression: /[0-9]{4}-[0-9]{2}-[0-9]{2}/ } }
        Label { text: qsTr("Days"); Layout.fillWidth: false }
        Field { id: days; placeholderText: "1:366"; text: "28"; Layout.minimumWidth: 50; Layout.maximumWidth: 68
            validator: IntValidator { bottom: 1; top: 366 } }
        Controls.ComboBox {
            id: selector
            objectName: "offerPerson"
            Layout.fillWidth: true; Layout.minimumWidth: 100; Layout.preferredHeight: 38
            model: [qsTr("Current plan")].concat(sheet.team.map(p => qsTr("Offer for %1").arg(p.name)))
            currentIndex: sheet.team.findIndex(p => p.id === sheet.person) + 1
            onActivated: index => {
                sheet.person = sheet.team[index - 1]?.id || 0
                sheet.invalidate()
                if (!sheet.person) sheet.preview()
            }
            leftPadding: mirrored ? 34 : 10; rightPadding: mirrored ? 10 : 34
            contentItem: Label { text: selector.displayText; elide: Text.ElideRight; wrapMode: Text.NoWrap
                verticalAlignment: Text.AlignVCenter }
            background: Rectangle { radius: 5; color: sheet.host.panel
                border.color: selector.activeFocus ? sheet.host.mint : sheet.host.edge }
        }
        Button { text: qsTr("Preview"); objectName: "offerPreview"; fill: sheet.host.chosen
            enabled: sheet.valid && !sheet.adapter.busy; onClicked: sheet.preview() }
    }
    RowLayout {
        visible: sheet.person > 0; enabled: !sheet.adapter.busy
        Label { text: qsTr("Weekdays (Mon = 1)"); Layout.fillWidth: false }
        Field { id: week; objectName: "offerWeek"; placeholderText: "12345"; text: "1234"
            Layout.minimumWidth: 82; validator: RegularExpressionValidator { regularExpression: /[1-7]{1,7}/ } }
        Label { text: qsTr("Minutes per day"); Layout.fillWidth: false }
        Field { id: minutes; placeholderText: "1:1440"; text: "420"; Layout.minimumWidth: 60
            validator: IntValidator { bottom: 1; top: 1440 } }
        Label { text: qsTr("Day rate"); Layout.fillWidth: false }
        Field { id: rate; objectName: "offerRate"; placeholderText: "600 GBP"; text: "600 GBP"
            Layout.minimumWidth: 105; validator: RegularExpressionValidator { regularExpression: /[0-9]+(\.[0-9]+)? [A-Z]{3}/ } }
    }
    Label {
        visible: !sheet.result
        text: qsTr("Preview only. Choose a person to test a contract. No bookings are created.")
        color: sheet.host.muted
    }
    ColumnLayout {
        visible: !!sheet.result
        Layout.fillWidth: true; spacing: 10
        Label {
            objectName: "offerSummary"; font.pixelSize: 18; font.bold: true
            color: sheet.load?.extra ? sheet.host.gold : sheet.host.mint
            text: !sheet.result || !sheet.load ? "" : sheet.person ?
                qsTr("%1 days, %2 gross. %3 days clash, %4 extra minutes over.").arg(sheet.load.days)
                    .arg(sheet.load.fee).arg(sheet.load.clashes).arg(sheet.load.extra) :
                qsTr("Current plan") + "    /    " + sheet.result.start + "    /    " + sheet.result.end
        }
        Label {
            text: !sheet.result || !sheet.load ? "" : sheet.person ?
                qsTr("Team minutes   /   Free: %1 to %2   /   Over: %3 to %4   /   Unassigned: %5")
                    .arg(sheet.load.free).arg(sheet.load.spare).arg(sheet.load.before).arg(sheet.load.after).arg(sheet.result.unassigned) :
                qsTr("Team minutes   /   Free: %1   /   Over: %2   /   Unassigned: %3")
                    .arg(sheet.load.free).arg(sheet.load.before).arg(sheet.result.unassigned)
        }
        RowLayout {
            Repeater {
                model: [qsTr("Priorities"), qsTr("Conflicts"), qsTr("Alternatives")]
                delegate: Button {
                    required property int index
                    required property string modelData
                    objectName: "reviewTab:" + index
                    text: modelData + "  " + ([sheet.result?.projects.length, sheet.load?.conflicts.length,
                        sheet.result?.moves.length][index] || 0)
                    fill: sheet.page === index ? sheet.host.chosen : "transparent"
                    onClicked: sheet.page = index
                }
            }
            Item { Layout.fillWidth: true }
            Label { Layout.fillWidth: false; text: "b" + (sheet.result?.basis || 0); color: sheet.host.muted }
        }
        Label {
            color: sheet.host.muted
            text: sheet.page === 0 ? qsTr("Rate commercial value, strategic importance and risk from 0 to 5. A question mark means unrated.") :
                sheet.page === 1 ? qsTr("Minutes over capacity before and after the offer, including outside work.") :
                qsTr("Independent options. Check availability and skills. Approval changes one real task, not the offer.")
        }
    }
    Flickable {
        id: scroll
        Layout.fillWidth: true; Layout.fillHeight: true; clip: true
        contentWidth: width; contentHeight: body.implicitHeight; boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar {}
        ColumnLayout {
            id: body
            width: scroll.width - 12; spacing: 8
            Label { visible: !!sheet.result && !cards.count
                text: [qsTr("No projects in this scope."), qsTr("No capacity conflicts."), qsTr("No suitable move in this window.")][sheet.page] }
            Repeater {
                id: cards
                model: !sheet.result ? [] : [sheet.result.projects, sheet.result.load.conflicts, sheet.result.moves][sheet.page]
                delegate: Rectangle {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property var entry: modelData
                    Layout.fillWidth: true; implicitHeight: info.implicitHeight + 22
                    color: sheet.host.panel; radius: 6
                    RowLayout {
                        id: info
                        x: 12; y: 11; width: row.width - 24; spacing: 15
                        Label {
                            Layout.fillWidth: false; visible: sheet.page === 0
                            text: row.entry.score === undefined ? "" : row.entry.score + "/100"
                            font.family: sheet.host.displayFace; font.pixelSize: 21; color: sheet.host.mint
                        }
                        ColumnLayout {
                            Label { font.bold: true; font.pixelSize: 16
                                text: row.entry.date ? row.entry.date + "    /    " + row.entry.person :
                                    row.entry.title + "   #" + row.entry.id }
                            Label {
                                color: sheet.host.muted
                                text: row.entry.date ? qsTr("%1 to %2 min over").arg(row.entry.before).arg(row.entry.after) +
                                        "    " + row.entry.work.join(", ") :
                                    row.entry.target ? row.entry.from + "   " + row.entry.before + "   >   " +
                                        row.entry.start + "   " + row.entry.after :
                                    qsTr("Commercial %1   /   Strategic %2   /   Risk %3   /   Urgency %4   /   %5 min, %6 unknown")
                                        .arg(sheet.rating(row.entry.commercial)).arg(sheet.rating(row.entry.strategic))
                                        .arg(sheet.rating(row.entry.risk)).arg(row.entry.urgency).arg(row.entry.effort).arg(row.entry.unknown)
                            }
                        }
                        Button {
                            visible: sheet.page !== 1; objectName: "reviewAction:" + row.index
                            text: sheet.page === 0 ? qsTr("Edit") : sheet.selected === row.index ? qsTr("Approve move") : qsTr("Review")
                            fill: sheet.selected === row.index ? sheet.host.chosen : "transparent"
                            onClicked: {
                                if (sheet.page === 0) sheet.editor.showRecord(row.entry.id)
                                else if (sheet.selected !== row.index) sheet.selected = row.index
                                else {
                                    const args = Object.assign({}, sheet.options, {record: row.entry.id,
                                        basis: sheet.result.basis, target: row.entry.target})
                                    sheet.selected = -1
                                    sheet.adapter.command("level-apply", args)
                                }
                            }
                        }
                        Button { visible: sheet.selected === row.index; text: qsTr("Cancel"); onClicked: sheet.selected = -1 }
                    }
                }
            }
        }
    }
}
