pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Basic

Basic.Popup {
    id: desk
    objectName: "dashboard"
    required property var host
    required property var adapter
    property string metric: "all"
    property string area: ""
    readonly property bool compact: width < 910 || height < 620
    readonly property var metrics: [
        ["all", qsTr("All items")], ["attention", qsTr("Needs attention")],
        ["overdue", qsTr("Overdue")], ["today", qsTr("Today")], ["soon", qsTr("Next 7 days")]
    ]
    readonly property var areas: [
        ["", qsTr("All areas"), "dashboard"], ["agenda", qsTr("Agenda"), "calendar"],
        ["projects", qsTr("Projects"), "folder"], ["requests", qsTr("Requests"), "check"],
        ["pipeline", qsTr("Pipeline"), "pipeline"], ["development", qsTr("Development"), "link"],
        ["consultancy", qsTr("Consultancy"), "contacts"], ["finance", qsTr("Financial planning"), "agenda"],
        ["research", qsTr("Research centre"), "books"]
    ]
    readonly property var reasons: ({
        task: qsTr("Task"), event: qsTr("Event"), deadline: qsTr("Deadline"), "follow-up": qsTr("Follow-up"),
        ready: qsTr("Ready"), doing: qsTr("In progress"), blocked: qsTr("Blocked"), approval: qsTr("Pending approval"),
        opportunity: qsTr("Opportunity"), "no-action": qsTr("No open follow-up"), review: qsTr("Review"),
        "build-failed": qsTr("Build failed"), "tests-failed": qsTr("Tests failed"), current: qsTr("Current"),
        Observe: qsTr("Check repository"), Refresh: qsTr("Refresh checkout"), Dirty: qsTr("Uncommitted changes"),
        Behind: qsTr("Behind upstream"), Ahead: qsTr("Ahead of upstream"), Diverged: qsTr("Diverged"),
        "No upstream": qsTr("No upstream"), funding: qsTr("Funding gap"), capacity: qsTr("Capacity gap"),
        rebuild: qsTr("Rebuild"), retest: qsTr("Retest"), resume: qsTr("Paused"),
        incomplete: qsTr("Complete scenario"), projection: qsTr("Cash projection"),
        proposal: qsTr("Open proposal"), invoice: qsTr("Awaiting payment"),
        question: qsTr("Question"), claim: qsTr("Claim"), experiment: qsTr("Experiment"),
        publication: qsTr("Publication"), book: qsTr("Book"), manuscript: qsTr("Manuscript"),
        chapter: qsTr("Chapter"), submission: qsTr("Submission")
    })
    readonly property var rows: {
        const result = []
        if (!visible) return result
        for (const book of adapter.notebooks) {
            const snapshot = adapter.dashboards[book.path]
            if (!book.included || !snapshot) continue
            for (const row of snapshot.items)
                result.push(Object.assign({}, row, {book: book}))
        }
        return result.sort((a, b) => a.rank - b.rank || a.date.localeCompare(b.date)
            || a.time.localeCompare(b.time) || a.title.localeCompare(b.title))
    }
    readonly property var scoped: metric === "all" ? rows : rows.filter(r => r[metric])
    readonly property var matches: {
        const text = query.text.trim().toLowerCase()
        return scoped.filter(r => (!area || r.area === area) && (!text ||
            [r.title, r.detail, r.book.name, r.date, reasons[r.reason]].join(" ").toLowerCase().includes(text)))
    }
    function description(row): string {
        let detail = row.detail
        if (detail && row.area === "development") detail = qsTr("Checked %1").arg(detail)
        if (detail && row.area === "finance")
            detail = qsTr("Projected closing: %1").arg(detail) + "  /  " + qsTr("Runway: %1 months").arg(row.runway)
        const section = areas.find(a => a[0] === row.area)
        return [section?.[1], reasons[row.reason] || qsTr("Review"), detail].filter(Boolean).join("  /  ")
    }
    function visit(row): void {
        if (!row || !host.canSwitch) return
        if (row.book.active) {
            close()
            host.openSource(row.id, row.block, row.target)
        } else if (adapter.visitPlan(row.book.path, row.id, row.block, row.target)) adapter.activateNotebook()
    }
    function reload(): void {
        if (adapter.busy || adapter.loadingPlans) return
        adapter.refresh()
        adapter.refreshPlans()
    }
    function toggle(index: int): void {
        const book = adapter.notebooks[index]
        if (book && !book.active && !adapter.switching) adapter.includePlan(book.path, !book.included)
    }
    anchors.centerIn: Basic.Overlay.overlay
    width: Math.min(host.width - 32, 1110); height: Math.min(host.height - 32, 790)
    modal: true; focus: true; padding: compact ? 14 : 23
    Basic.Overlay.modal: Rectangle { color: "#aa020812" }
    background: Rectangle { color: desk.host.paper; border.color: desk.host.edge; radius: desk.host.rounding }
    onOpened: {
        adapter.reloadNotebooks()
        adapter.openDashboard()
        queue.forceActiveFocus()
    }
    onClosed: {
        adapter.closePlans()
        query.clear()
        area = ""
        metric = "all"
    }
    Timer { interval: 60000; repeat: true; running: desk.opened; onTriggered: desk.reload() }
    Shortcut { sequence: "Alt+1"; enabled: desk.opened; onActivated: desk.toggle(0) }
    Shortcut { sequence: "Alt+2"; enabled: desk.opened; onActivated: desk.toggle(1) }
    Shortcut { sequence: "Alt+3"; enabled: desk.opened; onActivated: desk.toggle(2) }
    Shortcut { sequence: "Ctrl+F"; enabled: desk.opened; onActivated: { query.forceActiveFocus(); query.selectAll() } }
    component Label: Text {
        color: desk.host.ink; textFormat: Text.PlainText; elide: Text.ElideRight
        font.family: desk.host.font.family; font.pixelSize: 14
    }
    component Tool: ActionButton { ink: desk.host.mint; font: desk.host.font }
    contentItem: ColumnLayout {
        spacing: desk.compact ? 8 : 15
        LayoutMirroring.enabled: desk.host.rtl; LayoutMirroring.childrenInherit: true
        RowLayout {
            spacing: 12
            Glyph { name: "dashboard"; ink: desk.host.mint; size: 25 }
            Label {
                Layout.fillWidth: true; font.family: desk.host.displayFace; font.weight: Font.DemiBold
                text: qsTr("Management dashboard"); font.pixelSize: desk.compact ? 23 : 29
            }
            Label { color: desk.host.muted; text: desk.adapter.loadingPlans ? qsTr("Working") : desk.adapter.state.today || ""
                font.family: desk.host.mono }
            Tool { glyph: "refresh"; hint: qsTr("Refresh") + "   Ctrl+R"; objectName: "refreshDashboard"
                enabled: !desk.adapter.loadingPlans && !desk.adapter.busy; onClicked: desk.reload() }
            Tool { glyph: "close"; hint: qsTr("Close panel"); onClicked: desk.close() }
        }
        RowLayout {
            ListView {
                id: books
                orientation: ListView.Horizontal; clip: true; spacing: 8
                Layout.fillWidth: true; Layout.preferredHeight: 42
                model: desk.adapter.notebooks
                Basic.ScrollBar.horizontal: Basic.ScrollBar {}
                delegate: Tool {
                    required property var modelData
                    required property int index
                    readonly property var snapshot: desk.adapter.dashboards[modelData.path]
                    objectName: "dashboardSource:" + index
                    text: modelData.name + (snapshot ? "   b" + snapshot.basis : "")
                    glyph: modelData.included ? "check" : "plus"
                    ink: modelData.included ? desk.host.mint : desk.host.muted
                    edge: modelData.active ? desk.host.mint : desk.host.edge
                    fill: modelData.included ? desk.host.chosen : "transparent"
                    Accessible.role: Accessible.CheckBox; Accessible.checked: modelData.included
                    hint: text + (modelData.active ? "   " + qsTr("Current notebook") : index < 3 ? "   Alt+" + (index + 1) : "")
                    onClicked: desk.toggle(index)
                }
            }
            Tool { text: qsTr("Current only"); objectName: "dashboardCurrent"
                visible: desk.adapter.notebooks.some(b => b.included && !b.active) || desk.adapter.unavailablePlans.length > 0
                onClicked: desk.adapter.onlyCurrentPlan() }
        }
        Label {
            Layout.fillWidth: true; color: desk.host.gold; visible: !!text; wrapMode: Text.Wrap
            text: desk.adapter.unavailablePlans.length ? qsTr("Unavailable: %1").arg(desk.adapter.unavailablePlans.join(", "))
                  : desk.adapter.notebookError || desk.adapter.error
        }
        RowLayout {
            spacing: desk.compact ? 6 : 12
            Repeater {
                model: desk.metrics
                delegate: Basic.AbstractButton {
                    id: metric
                    required property var modelData
                    readonly property string key: modelData[0]
                    readonly property bool selected: desk.metric === key
                    readonly property int total: key === "all" ? desk.rows.length : desk.rows.filter(r => r[key]).length
                    objectName: "metric:" + key
                    Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: desk.compact ? 74 : 95
                    padding: desk.compact ? 8 : 13; hoverEnabled: true
                    Accessible.name: modelData[1] + ": " + total
                    onClicked: { desk.metric = key; desk.area = ""; queue.forceActiveFocus() }
                    background: Rectangle {
                        radius: 8; color: metric.selected ? desk.host.chosen : desk.host.panel
                        border.color: metric.selected || metric.visualFocus || metric.hovered ? desk.host.mint : desk.host.edge
                    }
                    contentItem: ColumnLayout {
                        spacing: 0
                        Label { Layout.fillWidth: true; color: metric.selected ? desk.host.mint : desk.host.muted
                            text: metric.modelData[1]; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 11 }
                        Label { Layout.fillWidth: true; font.family: desk.host.displayFace; font.weight: Font.DemiBold
                            font.pixelSize: desk.compact ? 25 : 35; text: metric.total
                            color: metric.key === "overdue" && metric.total ? desk.host.gold : desk.host.ink }
                        Rectangle {
                            Layout.fillWidth: true; implicitHeight: 3; radius: 2; color: desk.host.edge
                            Rectangle { height: 3; radius: 2; anchors.left: parent.left
                                width: parent.width * metric.total / Math.max(1, desk.rows.length)
                                color: metric.key === "overdue" ? desk.host.gold : desk.host.mint }
                        }
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true; Layout.fillHeight: true; spacing: desk.compact ? 10 : 20
            ListView {
                id: groups
                keyNavigationEnabled: false
                Layout.preferredWidth: desk.compact ? 178 : 220; Layout.fillHeight: true
                clip: true; model: desk.areas; spacing: 3
                Basic.ScrollBar.vertical: Basic.ScrollBar {}
                delegate: Basic.AbstractButton {
                    id: group
                    required property var modelData
                    readonly property string key: modelData[0]
                    readonly property bool selected: desk.area === key
                    objectName: "dashboardArea:" + key
                    width: groups.width - 6; height: desk.compact ? 36 : 42; hoverEnabled: true; padding: 8
                    Accessible.name: modelData[1]
                    onClicked: { desk.area = key; queue.forceActiveFocus() }
                    background: Rectangle {
                        radius: 6; color: group.selected ? desk.host.chosen : group.hovered ? desk.host.panel : "transparent"
                        border.color: group.visualFocus ? desk.host.mint : "transparent"
                    }
                    contentItem: RowLayout {
                        spacing: 8
                        Glyph { name: group.modelData[2]; size: 17; ink: group.selected ? desk.host.mint : desk.host.muted }
                        Label { Layout.fillWidth: true; text: group.modelData[1]; color: group.selected ? desk.host.mint : desk.host.ink
                            fontSizeMode: Text.HorizontalFit; minimumPixelSize: 11 }
                        Label { font.family: desk.host.mono; font.pixelSize: 12; color: desk.host.muted
                            text: group.key ? desk.scoped.filter(r => r.area === group.key).length : desk.scoped.length }
                    }
                }
            }
            Rectangle { Layout.fillHeight: true; implicitWidth: 1; color: desk.host.edge }
            ColumnLayout {
                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 8
                RowLayout {
                    Label { Layout.fillWidth: true; font.bold: true; font.pixelSize: desk.compact ? 16 : 19
                        text: desk.metrics.find(m => m[0] === desk.metric)[1] + "  /  " + desk.matches.length }
                    Basic.TextField {
                        id: query
                        objectName: "dashboardFilter"
                        Layout.preferredWidth: desk.compact ? 170 : 250; padding: 9; font: desk.host.font
                        placeholderText: qsTr("Filter") + "   Ctrl+F"; Accessible.name: qsTr("Filter")
                        color: desk.host.ink; placeholderTextColor: desk.host.muted
                        background: Rectangle { radius: 6; color: desk.host.panel
                            border.color: query.activeFocus ? desk.host.mint : desk.host.edge }
                        onAccepted: desk.visit(desk.matches[0])
                        Keys.onDownPressed: queue.forceActiveFocus()
                    }
                }
                ListView {
                    id: queue
                    objectName: "dashboardQueue"
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                    model: desk.matches; spacing: 3
                    onModelChanged: currentIndex = count ? 0 : -1
                    Keys.onReturnPressed: desk.visit(desk.matches[currentIndex])
                    Keys.onEnterPressed: desk.visit(desk.matches[currentIndex])
                    Basic.ScrollBar.vertical: Basic.ScrollBar {}
                    Label {
                        anchors.centerIn: parent; color: desk.host.muted; visible: !queue.count
                        text: desk.adapter.loadingPlans ? qsTr("Working") : desk.adapter.unavailablePlans.length || desk.rows.length
                            ? qsTr("No matches") : qsTr("Nothing to review")
                    }
                    delegate: Basic.AbstractButton {
                        id: entry
                        required property var modelData
                        readonly property var row: modelData
                        objectName: "dashboardItem:" + row.book.name + ":" + row.id + ":" + row.block
                        width: queue.width - 9; height: desk.compact ? 58 : 66
                        hoverEnabled: true; padding: 9
                        Accessible.name: [row.title, desk.description(row), row.book.name, row.date].join(" / ")
                        Basic.ToolTip {
                            visible: entry.hovered && (entryTitle.truncated || summary.truncated)
                            delay: 450
                            width: Math.min(queue.width, 500)
                            background: Rectangle { radius: 6; color: desk.host.panel; border.color: desk.host.edge }
                            contentItem: Label { text: entry.Accessible.name; wrapMode: Text.Wrap }
                        }
                        onClicked: desk.visit(row)
                        background: Rectangle {
                            radius: 6; color: entry.hovered || entry.visualFocus ||
                                (entry.ListView.isCurrentItem && queue.activeFocus) ? desk.host.chosen : desk.host.panel
                        }
                        contentItem: RowLayout {
                            spacing: desk.compact ? 7 : 12
                            Rectangle { implicitWidth: 3; implicitHeight: 32; radius: 2
                                color: entry.row.attention ? desk.host.gold : entry.row.today ? desk.host.mint : desk.host.edge }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 3
                                Label { id: entryTitle; Layout.fillWidth: true; font.bold: true; text: entry.row.title }
                                Label { id: summary; Layout.fillWidth: true; color: desk.host.muted; font.pixelSize: 13
                                    text: desk.description(entry.row) }
                            }
                            ColumnLayout {
                                spacing: 3; Layout.maximumWidth: desk.compact ? 148 : 220
                                Label { Layout.alignment: Qt.AlignRight; color: entry.row.overdue ? desk.host.gold : desk.host.ink
                                    font.family: desk.host.mono; font.pixelSize: 12; visible: !!text
                                    text: [entry.row.today ? qsTr("Today") : entry.row.date, entry.row.time].filter(Boolean).join(" ") }
                                Label { Layout.alignment: Qt.AlignRight; Layout.maximumWidth: desk.compact ? 138 : 206
                                    text: entry.row.book.name; color: desk.host.mint; font.pixelSize: 13 }
                            }
                            Glyph { name: desk.host.rtl ? "left" : "right"; size: 15; ink: desk.host.muted }
                        }
                    }
                }
            }
        }
    }
}
