pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

Popup {
    id: board
    required property var host
    required property var adapter
    property bool weekly: false
    property date current: new Date()
    property var days: []
    property var moving: null
    readonly property var colours: ({ mint:"#69dfc6", blue:"#89b6ff", amber:"#ffc778",
        rose:"#ff93a4", lilac:"#cbacff", sky:"#7cdbff" })
    readonly property string stamp: Qt.formatDate(current, "yyyy-MM-dd")
    readonly property string today: Qt.formatDate(new Date(), "yyyy-MM-dd")
    objectName: "calendarBoard"
    anchors.centerIn: Overlay.overlay
    width: host.width - 32; height: host.height - 32
    modal: true; focus: true; padding: 20
    background: Rectangle { color: board.host.paper; border.color: board.host.edge; radius: board.host.rounding }
    Overlay.modal: Rectangle { color: "#a0000814" }
    function load(): void {
        if (visible && !adapter.busy) adapter.command("calendar", {date: stamp, period: weekly ? "week" : "month"})
    }
    function step(direction: int): void {
        const d = new Date(current)
        if (weekly) d.setDate(d.getDate() + 7 * direction)
        else { d.setDate(1); d.setMonth(d.getMonth() + direction) }
        if (d.getFullYear() >= 1900 && d.getFullYear() <= 9999) { current = d; load() }
    }
    onOpened: load()
    Shortcut { sequence: "Ctrl+W"; enabled: board.visible && !form.visible
        onActivated: { board.weekly = !board.weekly; board.load() } }
    Shortcut { sequence: "Ctrl+Alt+N"; enabled: board.visible && !form.visible
        onActivated: form.edit({date: board.stamp}) }
    Connections {
        target: board.adapter
        function onCalendarReady(days) {
            board.days = days
            const expected = board.weekly ? board.stamp : board.stamp.slice(0,8) + "01"
            if (days.length !== (board.weekly ? 7 : 42) || !days.some(d => d.date === expected))
                Qt.callLater(board.load)
        }
        function onWorkspaceUpdated(op) {
            if (op === "event") form.close()
            if (board.visible) Qt.callLater(board.load)
        }
    }
    component LabelText: Text {
        textFormat: Text.PlainText; color: board.host.ink; elide: Text.ElideRight
        font.family: board.host.font.family; font.pixelSize: 14
    }
    component ButtonItem: ActionButton { ink: board.host.muted; font: board.host.font }
    contentItem: ColumnLayout {
        LayoutMirroring.enabled: board.host.rtl; LayoutMirroring.childrenInherit: true
        spacing: 10
        RowLayout {
            LabelText { Layout.fillWidth: true; font.family: board.host.displayFace; font.pixelSize: 25
                text: board.weekly && board.days.length ? board.days[0].date + " / " + board.days[board.days.length-1].date
                                                        : board.current.toLocaleDateString(Qt.locale(board.host.language), "MMMM yyyy") }
            ButtonItem { glyph: "right"; rotation: 180; hint: qsTr("Previous"); onClicked: board.step(-1) }
            ButtonItem { glyph: "right"; hint: qsTr("Next"); onClicked: board.step(1) }
            ButtonItem { text: qsTr("Today"); onClicked: { board.current = new Date(); board.load() } }
            ButtonItem { text: qsTr("Month"); fill: board.weekly ? "transparent" : board.host.chosen
                onClicked: { board.weekly = false; board.load() } }
            ButtonItem { text: qsTr("Week"); fill: board.weekly ? board.host.chosen : "transparent"
                onClicked: { board.weekly = true; board.load() } }
            ButtonItem { text: qsTr("New event"); glyph: "plus"; ink: board.host.mint
                onClicked: form.edit({date: board.stamp}) }
            ButtonItem { glyph: "close"; hint: qsTr("Close panel"); onClicked: board.close() }
        }
        LabelText { visible: !!board.adapter.error; text: board.adapter.error; color: board.host.gold; Layout.fillWidth: true }
        GridLayout {
            id: grid
            Layout.fillWidth: true; Layout.fillHeight: true; columns: 7
            rowSpacing: 3; columnSpacing: 3
            Repeater {
                model: 7
                LabelText {
                    required property int index
                    text: Qt.locale(board.host.language).dayName((index+1)%7, Locale.ShortFormat)
                    color: board.host.muted; Layout.leftMargin: 10
                }
            }
            Repeater {
                model: board.days
                Rectangle {
                    id: day
                    required property var modelData
                    objectName: "day:" + modelData.date
                    Layout.fillWidth: true; Layout.fillHeight: true
                    Layout.preferredWidth: 1; Layout.preferredHeight: 1
                    color: drop.containsDrag ? board.host.chosen : board.host.panel
                    radius: 5; border.color: modelData.date === board.today ? board.host.mint : board.host.edge
                    DropArea {
                        id: drop
                        anchors.fill: parent
                        keys: ["appointment"]
                        onDropped: event => {
                            const item = board.moving
                            if (!item || board.adapter.busy || day.modelData.date === item.date) return
                            board.adapter.command("move", {id: item.id, revision: item.revision, date: day.modelData.date})
                            event.acceptProposedAction()
                        }
                    }
                    Basic.AbstractButton {
                        id: dateButton
                        width: parent.width; height: Math.min(31, day.height / 2); padding: 7
                        onClicked: form.edit({date: day.modelData.date})
                        contentItem: LabelText {
                            text: day.modelData.date.slice(8); font.bold: true
                            color: day.modelData.date === board.today ? board.host.mint :
                                board.weekly || day.modelData.date.slice(0,7) === board.stamp.slice(0,7) ? board.host.ink : board.host.muted
                        }
                    }
                    ListView {
                        anchors { top: dateButton.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; margins: 3 }
                        clip: true; spacing: 3; model: day.modelData.events
                        ScrollBar.vertical: ScrollBar {}
                        delegate: Rectangle {
                            id: chip
                            required property var modelData
                            objectName: "event:" + modelData.id
                            readonly property color accent: board.colours[modelData.colour] || board.host.mint
                            width: ListView.view.width; height: board.weekly ? 68 : 24; radius: 4
                            color: Qt.alpha(accent, board.host.light ? 0.32 : 0.15)
                            Rectangle { width: 3; height: parent.height; color: chip.accent }
                            LabelText {
                                anchors.fill: parent; anchors.margins: 4; anchors.leftMargin: 8
                                font.pixelSize: 12; font.strikeout: !!chip.modelData.done
                                text: (chip.modelData.due ? qsTr("Deadline") : board.weekly ? chip.modelData.range : chip.modelData.time)
                                    + (board.weekly ? "\n" : " ") + chip.modelData.title
                                    + (board.weekly ? "\n" + chip.modelData.calendar : "")
                                maximumLineCount: board.weekly ? 3 : 1
                            }
                            MouseArea {
                                anchors.fill: parent
                                property point start
                                preventStealing: true
                                onPressed: mouse => { start = Qt.point(mouse.x, mouse.y) }
                                onPositionChanged: mouse => {
                                    if (!pressed || chip.modelData.done || chip.modelData.repeat || chip.modelData.due) return
                                    if (!board.moving && Math.hypot(mouse.x - start.x, mouse.y - start.y) < 8) return
                                    board.moving = chip.modelData
                                    const p = mapToItem(ghost.parent, mouse.x, mouse.y)
                                    ghost.x = p.x-12
                                    ghost.y = p.y-12
                                    ghost.Drag.active = true
                                }
                                onReleased: {
                                    if (board.moving) {
                                        ghost.Drag.drop()
                                        board.moving = null
                                    } else form.edit(chip.modelData)
                                }
                                onCanceled: { ghost.Drag.cancel(); board.moving = null }
                            }
                        }
                    }
                }
            }
        }
    }
    Rectangle {
        id: ghost
        parent: board.contentItem.parent
        visible: !!board.moving; color: board.host.mint; width: 24; height: 24; radius: 12; z: 100
        Drag.keys: ["appointment"]; Drag.hotSpot.x: 12; Drag.hotSpot.y: 12
    }
    component Input: Basic.TextField {
        Layout.fillWidth: true; Layout.preferredWidth: 180
        color: board.host.ink; placeholderTextColor: board.host.muted; padding: 9
        background: Rectangle { color: board.host.paper; radius: 5; border.color: parent.activeFocus ? board.host.mint : board.host.edge }
    }
    Popup {
        id: form
        property var original: ({})
        property string colour: "mint"
        objectName: "appointment"
        anchors.centerIn: Overlay.overlay; modal: true; focus: true; width: 514; padding: 19
        Overlay.modal: Rectangle { color: "#aa020812" }
        background: Rectangle { color: board.host.panel; radius: board.host.rounding; border.color: board.host.edge }
        function edit(row): void {
            original = row
            name.text = row.title || ""
            date.text = row.date
            time.text = row.time || ""
            duration.text = row.duration || ""
            lead.text = row.lead || ""
            deadline.text = row.deadline || ""
            calendar.text = row.calendar || ""
            colour = row.colour || "mint"
            repeat.currentIndex = Math.max(0, repeat.values.indexOf(row.repeat))
            open()
        }
        onOpened: name.forceActiveFocus()
        contentItem: ColumnLayout {
            LayoutMirroring.enabled: board.host.rtl; LayoutMirroring.childrenInherit: true
            spacing: 9
            LabelText { font.pixelSize: 21; text: form.original.id ? qsTr("Edit event") : qsTr("New event") }
            Input { id: name; objectName: "eventTitle"; placeholderText: qsTr("Title") }
            GridLayout {
                columns: 2; rowSpacing: 5; columnSpacing: 12
                LabelText { text: qsTr("Date") }
                LabelText { text: qsTr("Time") }
                Input { id: date; placeholderText: "YYYY-MM-DD" }
                Input { id: time; placeholderText: "HH:MM" }
                LabelText { text: qsTr("Duration (minutes)") }
                LabelText { text: qsTr("Reminder (minutes before)") }
                Input { id: duration; placeholderText: "60" }
                Input { id: lead; placeholderText: "15" }
                LabelText { text: qsTr("Deadline") }
                LabelText { text: qsTr("Repeat") }
                Input { id: deadline; placeholderText: "YYYY-MM-DD" }
                ComboBox { id: repeat; Layout.fillWidth: true; Layout.preferredWidth: 180
                    readonly property var values: ["", "daily", "weekly", "monthly", "yearly"]
                    model: [qsTr("Once"), qsTr("Daily"), qsTr("Weekly"), qsTr("Monthly"), qsTr("Yearly")] }
            }
            RowLayout {
                Input { id: calendar; placeholderText: qsTr("Calendar") }
                Repeater {
                    model: Object.keys(board.colours)
                    Basic.AbstractButton {
                        id: swatch
                        required property string modelData
                        implicitHeight: 26; implicitWidth: 26
                        Accessible.name: modelData
                        background: Rectangle { radius: 13; color: board.colours[swatch.modelData]
                            border.width: form.colour === swatch.modelData ? 3 : 0; border.color: board.host.ink }
                        onClicked: form.colour = modelData
                    }
                }
            }
            LabelText { Layout.fillWidth: true; visible: !!board.adapter.error; text: board.adapter.error
                wrapMode: Text.Wrap; color: board.host.gold }
            RowLayout {
                ButtonItem { text: qsTr("Cancel"); onClicked: form.close() }
                Item { Layout.fillWidth: true }
                ButtonItem { text: qsTr("Save"); ink: board.host.mint; fill: board.host.chosen
                    enabled: !board.adapter.busy && !!name.text.trim() && !!date.text
                    onClicked: board.adapter.command("event", {id: form.original.id || 0, revision: form.original.revision || 0,
                        title: name.text, date: date.text, time: time.text, duration: duration.text, lead: lead.text,
                        deadline: deadline.text, repeat: repeat.values[repeat.currentIndex], calendar: calendar.text.trim(), colour: form.colour}) }
            }
        }
    }
}
