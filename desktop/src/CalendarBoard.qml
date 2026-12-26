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
    property bool fullDay: false
    property date current: new Date()
    property var days: []
    readonly property var calendars: adapter.state.calendars || []
    property var filterName: null
    readonly property var filters: [{name: null, label: qsTr("All calendars")}].concat(calendars,
        [{name: "", label: qsTr("Unassigned")}])
    readonly property int filterIndex: filters.findIndex(c => c.name === filterName)
    function calendarFor(name: string): var {
        return calendars.find(c => c.name.toLowerCase() === name.trim().toLowerCase())
    }
    function selectCalendar(name): void {
        if ((adapter.busy && !adapter.refreshing) || holdingEntry || filterName === name) return
        filterName = name
        load()
        if (weekly) timetable.forceActiveFocus()
    }
    property bool holdingEntry: false
    property var deferredDays: null
    property var pendingDrop: null
    property var moving: null
    property string moveDate: ""
    readonly property var colours: ({ mint:"#69dfc6", blue:"#89b6ff", amber:"#ffc778",
        rose:"#ff93a4", lilac:"#cbacff", sky:"#7cdbff" })
    readonly property string stamp: Qt.formatDate(current, "yyyy-MM-dd")
    readonly property string today: Qt.formatDate(new Date(), "yyyy-MM-dd")
    objectName: "calendarBoard"
    signal trashNote(var row)
    anchors.centerIn: Overlay.overlay
    width: host.width - 32; height: host.height - 32
    modal: true; focus: true; padding: 20
    background: Rectangle { color: board.host.paper; border.color: board.host.edge; radius: board.host.rounding }
    Overlay.modal: Rectangle { color: "#a0000814" }
    function load(): void {
        if (!visible || adapter.busy || pendingDrop) return
        if (!calendars.length) filterName = null
        else if (filterName) filterName = calendarFor(filterName)?.name ?? null
        const fields = {date: stamp, period: weekly ? "week" : "month"}
        if (filterName !== null) fields.filter = filterName
        adapter.command("calendar", fields)
    }
    readonly property bool editing: form.visible || task.visible || occurrence.visible
    function edit(row): void {
        if (row.block) task.edit(row)
        else form.edit(row)
    }
    function scheduleNote(note): void {
        form.edit(note.appointment || {id: note.id, revision: note.revision, title: note.title,
                                      date: board.adapter.state.today, unscheduled: true})
    }
    function dragEntry(row, point): void {
        moving = row
        ghost.x = point.x - 12
        ghost.y = point.y - 12
        ghost.Drag.active = true
    }
    function finishDrag(cancel: bool): void {
        if (cancel) ghost.Drag.cancel()
        else ghost.Drag.drop()
        moving = null
    }
    function moveTo(day: string, time: string): void {
        if (!moving || pendingDrop || day.length !== 10 || (moving.date === day && moving.time === time)) return
        const fields = {id: moving.id, revision: moving.revision, date: day}
        if (time) fields.time = time
        pendingDrop = fields
        sendDrop()
    }
    function sendDrop(): void {
        if (!pendingDrop || adapter.busy) return
        // Submit once, with the revision grabbed by the pointer, even if a read was in flight.
        const fields = pendingDrop
        pendingDrop = null
        moveDate = fields.date
        adapter.command("move", fields)
    }
    function acceptDays(rows): void {
        // Replacing the model destroys the delegate that owns the pointer grab.
        if (holdingEntry) { deferredDays = rows; return }
        deferredDays = null
        const expected = weekly ? stamp : stamp.slice(0,8) + "01"
        if (rows.length !== (weekly ? 7 : 42) || !rows.some(d => d.date === expected))
            Qt.callLater(load)
        else days = rows
    }
    onHoldingEntryChanged: if (!holdingEntry && deferredDays) Qt.callLater(function() {
        if (board.deferredDays) board.acceptDays(board.deferredDays)
    })
    function title(): string {
        const locale = Qt.locale(host.language)
        if (!weekly || days.length !== 7) return current.toLocaleDateString(locale, "MMMM yyyy")
        const first = new Date(days[0].date + "T12:00:00")
        const last = new Date(days[6].date.length === 10 ? days[6].date + "T12:00:00" : "9999-12-31T12:00:00")
        return first.toLocaleDateString(locale, first.getMonth() === last.getMonth() ? "d" : "d MMM")
            + " - " + last.toLocaleDateString(locale, "d MMM yyyy")
    }
    function step(direction: int): void {
        const d = new Date(current)
        if (weekly) d.setDate(d.getDate() + 7 * direction)
        else {
            const day = d.getDate()
            d.setDate(1)
            d.setMonth(d.getMonth() + direction)
            d.setDate(Math.min(day, new Date(d.getFullYear(), d.getMonth() + 1, 0).getDate()))
        }
        if (d.getFullYear() >= 1900 && d.getFullYear() <= 9999) { current = d; load() }
    }
    onOpened: load()
    Shortcut { sequence: "Ctrl+W"; enabled: board.visible && !board.editing
        onActivated: { board.weekly = !board.weekly; board.load() } }
    Shortcut { sequence: "Ctrl+Alt+N"; enabled: board.visible && !board.editing
        onActivated: form.edit({date: board.stamp}) }
    Shortcut { sequence: "Ctrl+Alt+V"; enabled: board.visible && !board.editing && board.calendars.length > 0
        onActivated: board.selectCalendar(board.filters[(board.filterIndex + 1) % board.filters.length].name) }
    Connections {
        target: board.adapter
        function onCalendarReady(days) { board.acceptDays(days) }
        function onChanged() { if (board.pendingDrop && !board.adapter.busy) Qt.callLater(board.sendDrop) }
        function onWorkspaceUpdated(op) {
            if (op === "event" && form.visible) {
                if (board.visible && board.filterName !== null)
                    board.filterName = board.calendarFor(calendar.text)?.name || ""
                if (form.original.date !== date.text || !form.original.id)
                    board.current = new Date(date.text + "T12:00:00")
                form.close()
            }
            if (op === "move" && board.moveDate) {
                board.current = new Date(board.moveDate + "T12:00:00")
                board.moveDate = ""
            }
            if (op === "exception") {
                if (occurrence.target) board.current = new Date(occurrence.target + "T12:00:00")
                occurrence.close()
                form.close()
            }
            if (op === "occurrence" || op === "unschedule" || op === "trash") form.close()
            if (op === "task" || op === "check") task.close()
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
            LabelText { Layout.fillWidth: true; font.family: board.host.displayFace; font.pixelSize: board.width < 890 ? 19 : 25
                text: board.title() }
            ButtonItem { glyph: board.host.rtl ? "right" : "left"; hint: qsTr("Previous"); onClicked: board.step(-1) }
            ButtonItem { glyph: board.host.rtl ? "left" : "right"; hint: qsTr("Next"); onClicked: board.step(1) }
            ButtonItem { text: qsTr("Today"); onClicked: { board.current = new Date(); board.load() } }
            ButtonItem { text: qsTr("Month"); fill: board.weekly ? "transparent" : board.host.chosen
                onClicked: { board.weekly = false; board.load() } }
            ButtonItem { text: qsTr("Week"); fill: board.weekly ? board.host.chosen : "transparent"
                onClicked: { board.weekly = true; board.load() } }
            ButtonItem { visible: board.weekly; text: "24 h"; hint: qsTr("Show all hours")
                ink: board.fullDay ? board.host.mint : board.host.muted
                fill: board.fullDay ? board.host.chosen : "transparent"
                objectName: "fullDay"; onClicked: { board.fullDay = !board.fullDay; timetable.forceActiveFocus() } }
            ButtonItem { text: board.width < 935 ? "" : qsTr("New event"); hint: qsTr("New event") + "   Ctrl+Alt+N"
                glyph: "plus"; ink: board.host.mint
                onClicked: form.edit({date: board.stamp}) }
            ButtonItem { glyph: "close"; hint: qsTr("Close panel"); onClicked: board.close() }
        }
        LabelText { visible: !!board.adapter.error; text: board.adapter.error; color: board.host.gold; Layout.fillWidth: true }
        ListView {
            id: strip
            visible: board.calendars.length > 0
            Layout.fillWidth: true; Layout.preferredHeight: 32
            orientation: ListView.Horizontal; spacing: 7; clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: board.filters
            currentIndex: board.filterIndex
            highlightMoveDuration: 0
            ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }
            delegate: Basic.AbstractButton {
                id: option
                required property var modelData
                objectName: modelData.name === null ? "allCalendars" : "filter:" + modelData.name
                readonly property bool selected: board.filterName === modelData.name
                text: modelData.label || modelData.name
                width: Math.min(230, label.implicitWidth + (modelData.colour ? 42 : 26)); height: 30
                hoverEnabled: true
                Accessible.name: text
                Accessible.checked: selected
                ToolTip.visible: hovered
                ToolTip.text: text + "   Ctrl+Alt+V"
                onClicked: board.selectCalendar(modelData.name)
                background: Rectangle {
                    radius: board.host.rounding
                    color: option.selected || option.hovered ? board.host.chosen : board.host.panel
                    border.color: option.visualFocus ? board.host.ink : option.selected ? board.host.mint : board.host.edge
                }
                contentItem: RowLayout {
                    spacing: 7
                    Item { Layout.preferredWidth: 2 }
                    Rectangle {
                        visible: !!option.modelData.colour
                        implicitWidth: 9; implicitHeight: 9; radius: 5
                        color: board.colours[option.modelData.colour] || board.host.mint
                    }
                    LabelText {
                        id: label
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: option.text; color: option.selected ? board.host.mint : board.host.ink
                    }
                    Item { Layout.preferredWidth: 2 }
                }
            }
        }
        WeekGrid {
            id: timetable
            planner: board
            visible: board.weekly
            Layout.fillWidth: true; Layout.fillHeight: true
        }
        GridLayout {
            id: grid
            visible: !board.weekly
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
                model: !board.weekly && board.days.length === 42 ? board.days : []
                Rectangle {
                    id: day
                    required property var modelData
                    objectName: "day:" + modelData.date
                    enabled: modelData.date.length === 10
                    opacity: enabled ? 1 : 0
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
                            if (!item || day.modelData.date === item.date) return
                            board.moveTo(day.modelData.date, item.time)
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
                                day.modelData.date.slice(0,7) === board.stamp.slice(0,7) ? board.host.ink : board.host.muted
                        }
                    }
                    ListView {
                        keyNavigationEnabled: false
                        anchors { top: dateButton.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; margins: 3 }
                        clip: true; spacing: 3; model: day.modelData.events
                        ScrollBar.vertical: ScrollBar {}
                        delegate: CalendarEntry {
                            required property var modelData
                            planner: board; entry: modelData
                            width: ListView.view.width; height: 24
                        }
                    }
                }
            }
        }
    }
    Rectangle {
        id: ghost
        parent: board.contentItem
        visible: !!board.moving; color: board.host.mint; width: 24; height: 24; radius: 12; z: 100
        Drag.keys: ["appointment"]; Drag.hotSpot.x: 12; Drag.hotSpot.y: 12
    }
    component Input: Basic.TextField {
        Layout.fillWidth: true; Layout.preferredWidth: 180
        color: board.host.ink; placeholderTextColor: board.host.muted; padding: 9
        background: Rectangle { color: board.host.paper; radius: 5; border.color: parent.activeFocus ? board.host.mint : board.host.edge }
    }
    component SmallForm: Popup {
        parent: board.host.contentItem
        anchors.centerIn: Overlay.overlay; modal: true; focus: true; width: 520; padding: 18
        Overlay.modal: Rectangle { color: "#aa020812" }
        background: Rectangle { color: board.host.panel; radius: board.host.rounding; border.color: board.host.edge }
    }
    SmallForm {
        id: task
        objectName: "taskForm"
        property var row: ({})
        function edit(data): void {
            row = data
            taskDate.text = data.date || board.adapter.state.today
            open()
        }
        function submit(op: string, day: string): void {
            board.adapter.command(op, {id: row.id, revision: row.revision, block: row.block, date: day})
        }
        onOpened: taskDate.forceActiveFocus()
        contentItem: ColumnLayout {
            LayoutMirroring.enabled: board.host.rtl; LayoutMirroring.childrenInherit: true
            spacing: 12
            LabelText { text: qsTr("Schedule task"); font.pixelSize: 20 }
            LabelText { Layout.fillWidth: true; text: task.row.title || "" }
            Input { id: taskDate; objectName: "taskDate"; placeholderText: "YYYY-MM-DD"; Accessible.name: qsTr("Date") }
            LabelText { Layout.fillWidth: true; visible: !!text; color: board.host.gold; text: board.adapter.error }
            RowLayout {
                enabled: !board.adapter.busy
                ButtonItem { text: qsTr("Cancel"); onClicked: task.close() }
                ButtonItem { text: qsTr("Clear date"); visible: !!task.row.date; onClicked: task.submit("task", "") }
                Item { Layout.fillWidth: true }
                ButtonItem { text: task.row.done ? qsTr("Reopen") : qsTr("Done"); objectName: "taskDone"
                    onClicked: task.submit("check", "") }
                ButtonItem { text: qsTr("Save"); objectName: "taskSave"; ink: board.host.mint; fill: board.host.chosen
                    enabled: !board.adapter.schedulePreview(taskDate.text, "", "", "", "").invalid
                    onClicked: task.submit("task", taskDate.text) }
            }
        }
    }
    SmallForm {
        id: occurrence
        objectName: "occurrenceForm"
        property string target: ""
        readonly property var row: form.original
        function start(): void {
            newDay.text = row.occurrence
            newTime.text = row.time
            target = ""
            open()
        }
        function submit(action: string, original: string): void {
            target = action === "restore" ? original : action === "move" ? newDay.text : ""
            const data = {id: row.id, revision: row.revision, original: original, action: action}
            if (action === "move") { data.date = newDay.text; data.time = newTime.text }
            board.adapter.command("exception", data)
        }
        contentItem: ColumnLayout {
            LayoutMirroring.enabled: board.host.rtl; LayoutMirroring.childrenInherit: true
            spacing: 10
            LabelText { text: qsTr("This occurrence") + "   " + (occurrence.row.occurrence || ""); font.pixelSize: 19 }
            LabelText { Layout.fillWidth: true; text: occurrence.row.title || ""; color: board.host.muted }
            RowLayout {
                Input { id: newDay; objectName: "moveDate"; placeholderText: "YYYY-MM-DD"; Accessible.name: qsTr("Date") }
                Input { id: newTime; objectName: "moveTime"; visible: !!occurrence.row.time
                    placeholderText: "HH:MM"; Accessible.name: qsTr("Time") }
            }
            LabelText { Layout.fillWidth: true; visible: !!text; color: board.host.gold; wrapMode: Text.Wrap
                text: board.adapter.error ? qsTr("Check the series dates, conflicts and revision.") : "" }
            RowLayout {
                enabled: !board.adapter.busy
                ButtonItem { text: qsTr("Cancel"); onClicked: occurrence.close() }
                Item { Layout.fillWidth: true }
                ButtonItem { text: qsTr("Skip"); objectName: "skipDate"; ink: board.host.gold
                    enabled: !occurrence.row.done && !occurrence.row.due
                    onClicked: occurrence.submit("skip", occurrence.row.originalDate) }
                ButtonItem { text: qsTr("Move"); objectName: "moveDateSave"; ink: board.host.mint; fill: board.host.chosen
                    enabled: !occurrence.row.done && !occurrence.row.due && (!newTime.visible || !!newTime.text)
                        && (newDay.text !== occurrence.row.occurrence || newTime.text !== occurrence.row.time)
                        && !board.adapter.schedulePreview(newDay.text, newTime.text, "", "", "").invalid
                    onClicked: occurrence.submit("move", occurrence.row.originalDate) }
            }
            ListView {
                keyNavigationEnabled: false
                Layout.fillWidth: true; Layout.preferredHeight: Math.min(144, count * 36)
                visible: count > 0; clip: true; model: occurrence.row.exceptions || []
                ScrollBar.vertical: ScrollBar {}
                delegate: RowLayout {
                    required property var modelData
                    width: ListView.view.width; height: 36
                    LabelText { Layout.fillWidth: true; text: modelData[0] + "   /   " + (modelData[1] === "-" ? qsTr("Skipped") : modelData[1]) }
                    ButtonItem { text: qsTr("Restore"); enabled: !board.adapter.busy
                        objectName: "restore:" + parent.modelData[0]
                        onClicked: occurrence.submit("restore", parent.modelData[0]) }
                }
            }
        }
    }
    Popup {
        id: form
        // An action opened from Follow-ups has no visible calendar parent.
        parent: board.host.contentItem
        property var original: ({})
        property string colour: "mint"
        readonly property var existing: board.calendarFor(calendar.text)
        readonly property string effectiveColour: existing?.colour || colour
        readonly property var preview: board.adapter.schedulePreview(date.text, time.text, duration.text, lead.text, deadline.text)
        readonly property string problem: {
            if (repeat.currentIndex && until.text && board.adapter.schedulePreview(date.text, "", "", "", until.text).invalid)
                return qsTr("Check the last date of the series.")
            switch (preview.invalid) {
            case "date": return qsTr("Enter a valid date from 1900 onwards.")
            case "time": return qsTr("Use a 24-hour time such as 09:15.")
            case "deadline": return qsTr("Enter a deadline on or after the start date.")
            case "duration": return qsTr("Use a start time and a valid duration in minutes.")
            case "lead": return qsTr("Enter 0 to 10080 minutes before the start.")
            default: return ""
            }
        }
        objectName: "appointment"
        anchors.centerIn: Overlay.overlay; modal: true; focus: true; width: 568; padding: 16
        Overlay.modal: Rectangle { color: "#aa020812" }
        background: Rectangle { color: board.host.panel; radius: board.host.rounding; border.color: board.host.edge }
        function edit(row): void {
            original = row
            name.text = row.title || ""
            date.text = row.date
            time.text = row.seriesTime || row.time || ""
            until.text = row.until || ""
            duration.text = row.duration || ""
            lead.text = row.lead || ""
            deadline.text = row.deadline || ""
            calendar.text = row.id ? row.calendar || "" : board.filterName || ""
            colour = row.colour || "mint"
            repeat.currentIndex = Math.max(0, repeat.values.indexOf(row.repeat))
            open()
        }
        onOpened: name.forceActiveFocus()
        Shortcut { sequence: "Ctrl+Alt+R"; enabled: form.opened && !!form.original.repeat && done.enabled && !occurrence.visible
            onActivated: occurrence.start() }
        contentItem: ColumnLayout {
            LayoutMirroring.enabled: board.host.rtl; LayoutMirroring.childrenInherit: true
            spacing: board.host.height < 560 ? 4 : 8
            RowLayout {
                LabelText { Layout.fillWidth: true; font.pixelSize: 20; text: form.original.repeat ? qsTr("Edit series")
                    : form.original.unscheduled ? qsTr("Schedule note") : form.original.id ? qsTr("Edit event") : qsTr("New event") }
                ButtonItem { objectName: "trashEvent"; glyph: "trash"; hint: qsTr("Delete note")
                    visible: done.visible; enabled: done.enabled && board.host.canSwitch
                    onClicked: board.trashNote(form.original) }
                ButtonItem { text: qsTr("This occurrence"); objectName: "editOccurrence"; ink: board.host.mint
                    visible: !!form.original.repeat; enabled: done.enabled; onClicked: occurrence.start() }
            }
            Input { id: name; objectName: "eventTitle"; placeholderText: qsTr("Title"); Accessible.name: qsTr("Title") }
            GridLayout {
                columns: 2; rowSpacing: board.host.height < 560 ? 2 : 5; columnSpacing: 12
                LabelText { text: qsTr("Date") }
                LabelText { text: qsTr("Time") }
                Input { id: date; objectName: "eventDate"; placeholderText: "YYYY-MM-DD"; Accessible.name: qsTr("Date") }
                Input { id: time; objectName: "eventTime"; placeholderText: "HH:MM"; Accessible.name: qsTr("Time") }
                LabelText { text: qsTr("Duration (minutes)") }
                LabelText { text: qsTr("Reminder (minutes before)") }
                Input { id: duration; objectName: "eventDuration"; placeholderText: qsTr("No end time"); Accessible.name: qsTr("Duration (minutes)") }
                Input { id: lead; objectName: "eventLead"; placeholderText: qsTr("No reminder"); Accessible.name: qsTr("Reminder (minutes before)") }
            }
            GridLayout {
                Layout.fillWidth: true; columns: 3; rowSpacing: 2; columnSpacing: 12
                LabelText { text: qsTr("Deadline") }
                LabelText { text: qsTr("Repeat") }
                LabelText { text: qsTr("Repeat through") }
                Input { id: deadline; objectName: "eventDeadline"; placeholderText: "YYYY-MM-DD"; Accessible.name: qsTr("Deadline") }
                ComboBox { id: repeat; objectName: "eventRepeat"; Layout.fillWidth: true; Layout.preferredWidth: 160
                    Accessible.name: qsTr("Repeat")
                    readonly property var values: ["", "daily", "weekly", "monthly", "yearly"]
                    model: [qsTr("Once"), qsTr("Daily"), qsTr("Weekly"), qsTr("Monthly"), qsTr("Yearly")] }
                Input { id: until; objectName: "eventUntil"; placeholderText: "YYYY-MM-DD"; Accessible.name: qsTr("Repeat through")
                    enabled: repeat.currentIndex > 0; opacity: enabled ? 1 : 0.45 }
            }
            RowLayout {
                Input { id: calendar; objectName: "eventCalendar"; placeholderText: qsTr("Calendar"); Accessible.name: qsTr("Calendar") }
                Repeater {
                    model: Object.keys(board.colours)
                    Basic.AbstractButton {
                        id: swatch
                        required property string modelData
                        implicitHeight: 26; implicitWidth: 26
                        Accessible.name: modelData
                        enabled: !form.existing && !!calendar.text.trim()
                        opacity: enabled || (form.existing && form.effectiveColour === modelData) ? 1 : 0.35
                        background: Rectangle { radius: 13; color: board.colours[swatch.modelData]
                            border.width: calendar.text.trim() && form.effectiveColour === swatch.modelData ? 3 : 0; border.color: board.host.ink }
                        onClicked: form.colour = modelData
                    }
                }
            }
            LabelText {
                objectName: "eventPreview"
                Layout.fillWidth: true; wrapMode: Text.Wrap
                color: form.problem || board.adapter.error ? board.host.gold : board.host.mint
                text: form.problem || board.adapter.error ||
                    [(form.preview.end ? qsTr("Ends %1").arg(form.preview.end)
                                       : time.text ? qsTr("No end time") : qsTr("All day")),
                     (form.preview.alarm ? qsTr("First reminder: %1").arg(form.preview.alarm)
                                         : qsTr("No reminder"))].join("   /   ")
            }
            RowLayout {
                ButtonItem { text: qsTr("Cancel"); onClicked: form.close() }
                ButtonItem { text: qsTr("Clear date"); visible: done.visible; enabled: done.enabled
                    onClicked: board.adapter.command("unschedule", {id: form.original.id, revision: form.original.revision}) }
                Item { Layout.fillWidth: true }
                ButtonItem {
                    id: done
                    objectName: "toggleOccurrence"
                    visible: !!form.original.id && !form.original.unscheduled
                    text: (form.original.done ? qsTr("Reopen") : qsTr("Done")) + "  " + (form.original.occurrence || "")
                    ink: board.host.mint
                    enabled: !board.adapter.busy && name.text === form.original.title && date.text === form.original.date
                        && time.text === form.original.seriesTime && duration.text === form.original.duration
                        && until.text === form.original.until
                        && lead.text === form.original.lead && deadline.text === form.original.deadline
                        && repeat.values[repeat.currentIndex] === form.original.repeat
                        && calendar.text === form.original.calendar && form.colour === form.original.colour
                    onClicked: board.adapter.command("occurrence", {id: form.original.id, revision: form.original.revision,
                        occurrence: form.original.occurrence})
                }
                ButtonItem { text: qsTr("Save"); ink: board.host.mint; fill: board.host.chosen
                    objectName: "saveEvent"
                    enabled: !board.adapter.busy && !!name.text.trim() && !form.problem
                    onClicked: board.adapter.command("event", {id: form.original.id || 0, revision: form.original.revision || 0,
                        title: name.text, date: date.text, time: time.text, duration: duration.text, lead: lead.text,
                        deadline: deadline.text, repeat: repeat.values[repeat.currentIndex], until: repeat.currentIndex ? until.text : "",
                        calendar: calendar.text.trim(), colour: form.effectiveColour}) }
            }
        }
    }
}
