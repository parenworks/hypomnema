pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Basic

Item {
    id: week
    required property var planner
    readonly property var host: planner.host
    readonly property var days: visible && planner.days.length === 7 ? planner.days : []
    readonly property string monday: days[0]?.date || ""
    readonly property var bounds: {
        let start = 8, end = 19, count = 1
        for (const day of days) {
            let all = 0
            for (const row of day.events) {
                if (row.start === undefined) ++all
                else {
                    start = Math.min(start, Math.floor(row.start / 60))
                    end = Math.max(end, Math.ceil(row.end / 60))
                }
            }
            count = Math.max(count, all)
        }
        return {start, end, count}
    }
    readonly property int first: planner.fullDay ? 0 : bounds.start
    readonly property int hours: (planner.fullDay ? 24 : bounds.end) - first
    readonly property int rowHeight: Math.max(64, Math.floor(scroll.height / hours))
    readonly property int gutter: 72
    readonly property real dayWidth: (width - gutter) / 7
    readonly property int allHeight: Math.min(height < 420 ? 1 : 3, bounds.count) * 28 + 6
    property date now: new Date()
    property int cursorDay: 0
    property int cursorMinute: 540
    property bool keyboard: false
    activeFocusOnTab: true
    objectName: "weekGrid"
    Accessible.role: Accessible.Pane
    Accessible.name: (days[cursorDay]?.date || "") + " " + clock(cursorMinute)
    function clock(minute: int): string {
        return String(Math.floor(minute / 60)).padStart(2, "0") + ":" + String(minute % 60).padStart(2, "0")
    }
    function slot(y: real): int {
        return Math.max(first * 60, Math.min((first + hours) * 60 - 15, first * 60 + 15 * Math.floor(4 * y / rowHeight)))
    }
    function offset(minute: int): real { return (minute / 60 - first) * rowHeight }
    function reveal(): void {
        const top = offset(cursorMinute)
        if (top < scroll.contentY) scroll.contentY = top
        else if (top + 24 > scroll.contentY + scroll.height) scroll.contentY = top + 24 - scroll.height
    }
    function create(): void {
        const date = days[cursorDay]?.date
        if (date?.length === 10) planner.edit({date, time: clock(cursorMinute)})
    }
    function moveCursor(dx: int, dy: int): void {
        keyboard = true
        const next = cursorDay + (host.rtl ? -dx : dx)
        if (days[next]?.date.length === 10) cursorDay = next
        cursorMinute = Math.min((first + hours) * 60 - 15, Math.max(first * 60, cursorMinute + dy))
        reveal()
    }
    Keys.onLeftPressed: moveCursor(-1, 0)
    Keys.onRightPressed: moveCursor(1, 0)
    Keys.onUpPressed: moveCursor(0, -15)
    Keys.onDownPressed: moveCursor(0, 15)
    Keys.onReturnPressed: create()
    Keys.onEnterPressed: create()
    onActiveFocusChanged: if (!activeFocus) keyboard = false
    onVisibleChanged: if (visible) forceActiveFocus()
    // Keep the selected quarter hour across same-week notebook refreshes.
    onMondayChanged: {
        if (!monday) return
        cursorDay = Math.max(0, days.findIndex(day => day.date === planner.stamp))
        cursorMinute = 540
        scroll.contentY = 0
        now = new Date()
    }
    onFirstChanged: if (visible) Qt.callLater(function() {
        week.cursorMinute = Math.min((week.first + week.hours) * 60 - 15, Math.max(week.first * 60, week.cursorMinute))
        scroll.contentY = 0
    })
    Timer { running: week.visible; repeat: true; interval: 30000; onTriggered: week.now = new Date() }

    component Label: Text {
        textFormat: Text.PlainText; elide: Text.ElideRight
        font.family: week.host.font.family; font.pixelSize: 13
        color: week.host.muted
        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
    }
    Row {
        id: header
        width: parent.width; height: 44 + week.allHeight
        Item {
            width: week.gutter; height: header.height
            Label { width: parent.width; height: 42; text: qsTr("Time") }
            Label { width: parent.width; y: 44; height: week.allHeight; text: qsTr("All day") }
        }
        Repeater {
            model: week.days
            Item {
                id: head
                required property var modelData
                required property int index
                readonly property string date: modelData.date
                readonly property bool today: date === Qt.formatDate(week.now, "yyyy-MM-dd")
                width: week.dayWidth; height: header.height
                enabled: date.length === 10
                opacity: enabled ? 1 : 0
                Basic.AbstractButton {
                    id: heading
                    width: parent.width - 2; height: 40
                    hoverEnabled: true
                    Accessible.name: qsTr("New event") + "  " + head.date
                    onClicked: week.planner.edit({date: head.date})
                    background: Rectangle {
                        radius: 6
                        color: head.today || heading.hovered ? week.host.chosen : week.host.panel
                        border.color: heading.visualFocus ? week.host.mint : "transparent"
                    }
                    contentItem: Label {
                        text: Qt.locale(week.host.language).dayName((head.index + 1) % 7, Locale.ShortFormat)
                            + "  " + head.date.slice(8)
                        font.pixelSize: week.width < 850 ? 13 : 15; font.bold: true
                        color: head.today ? week.host.mint : week.host.ink
                    }
                }
                Rectangle {
                    y: 43; height: week.allHeight; width: parent.width - 2; radius: 4
                    color: allDrop.containsDrag || addAll.containsMouse ? week.host.chosen : week.host.panel
                    MouseArea {
                        id: addAll
                        objectName: "allDay:" + head.date
                        anchors.fill: parent; hoverEnabled: true
                        onClicked: week.planner.edit({date: head.date})
                    }
                    DropArea {
                        id: allDrop
                        anchors.fill: parent; keys: ["appointment"]
                        enabled: week.planner.moving?.time === ""
                        onDropped: event => { week.planner.moveTo(head.date, ""); event.acceptProposedAction() }
                    }
                    ListView {
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 3 }
                        height: Math.min(count * 28, week.allHeight - 6)
                        visible: count > 0
                        clip: true; spacing: 3
                        model: head.modelData.events.filter(row => row.start === undefined)
                        Basic.ScrollBar.vertical: Basic.ScrollBar {}
                        delegate: CalendarEntry {
                            required property var modelData
                            planner: week.planner; entry: modelData
                            width: ListView.view.width; height: 25
                        }
                    }
                }
            }
        }
    }
    Flickable {
        id: scroll
        objectName: "weekScroll"
        anchors { top: header.bottom; topMargin: 6; bottom: parent.bottom; left: parent.left; right: parent.right }
        contentWidth: width; contentHeight: week.hours * week.rowHeight + 23
        clip: true; boundsBehavior: Flickable.StopAtBounds
        Basic.ScrollBar.vertical: Basic.ScrollBar {}
        Row {
            width: scroll.width; height: scroll.contentHeight
            Column {
                width: week.gutter
                Repeater {
                    model: week.hours
                    Label {
                        required property int index
                        width: week.gutter; height: week.rowHeight; topPadding: 3
                        verticalAlignment: Text.AlignTop
                        font.family: week.host.mono; font.pixelSize: 12
                        text: week.clock((week.first + index) * 60)
                    }
                }
            }
            Repeater {
                model: week.days
                Rectangle {
                    id: day
                    required property var modelData
                    required property int index
                    readonly property string date: modelData.date
                    readonly property bool today: date === Qt.formatDate(week.now, "yyyy-MM-dd")
                    readonly property bool selected: week.keyboard && week.activeFocus && week.cursorDay === index
                    readonly property int marker: target.containsDrag ? week.slot(target.drag.y)
                        : surface.containsMouse && !week.keyboard && !week.planner.moving ? week.slot(surface.mouseY)
                        : selected ? week.cursorMinute : -1
                    objectName: "hours:" + date
                    width: week.dayWidth; height: scroll.contentHeight
                    color: today ? Qt.alpha(week.host.mint, 0.045) : "transparent"
                    enabled: date.length === 10
                    opacity: enabled ? 1 : 0
                    Rectangle { anchors.left: parent.left; width: 1; height: parent.height; color: week.host.edge }
                    Repeater {
                        model: week.hours
                        Item {
                            required property int index
                            y: index * week.rowHeight; height: week.rowHeight; width: day.width
                            Rectangle { width: parent.width; height: 1; color: week.host.edge }
                            Rectangle { y: parent.height / 2; width: parent.width; height: 1; color: Qt.alpha(week.host.edge, 0.43) }
                        }
                    }
                    MouseArea {
                        id: surface
                        width: parent.width; height: week.hours * week.rowHeight
                        hoverEnabled: true
                        onPositionChanged: week.keyboard = false
                        onClicked: mouse => {
                            week.cursorDay = day.index
                            week.cursorMinute = week.slot(mouse.y)
                            week.create()
                        }
                    }
                    DropArea {
                        id: target
                        width: parent.width; height: surface.height; keys: ["appointment"]
                        enabled: !!week.planner.moving?.time
                        onDropped: event => {
                            week.planner.moveTo(day.date, week.clock(week.slot(event.y)))
                            event.acceptProposedAction()
                        }
                    }
                    Repeater {
                        model: day.modelData.events.filter(row => row.start !== undefined)
                        CalendarEntry {
                            required property var modelData
                            planner: week.planner; entry: modelData; timed: true
                            readonly property real span: (day.width - 4) / entry.lanes
                            x: 3 + span * (week.host.rtl ? entry.lanes - 1 - entry.lane : entry.lane)
                            y: week.offset(entry.start) + 1
                            width: Math.max(1, span - 2)
                            height: Math.max(20, week.offset(entry.end) - week.offset(entry.start) - 2)
                        }
                    }
                    Rectangle {
                        visible: day.today && y >= 0 && y < surface.height
                        y: week.offset(week.now.getHours() * 60 + week.now.getMinutes())
                        width: parent.width; height: 2; color: week.host.gold
                        Rectangle { anchors.left: parent.left; y: -3; width: 8; height: 8; radius: 4; color: parent.color }
                    }
                    Rectangle {
                        visible: day.marker >= 0
                        y: week.offset(day.marker); width: day.width; height: 21; radius: 4
                        color: week.host.chosen; border.color: week.host.mint
                        Label { anchors.fill: parent; color: week.host.mint; text: "+ " + week.clock(day.marker) }
                    }
                }
            }
        }
    }
}
