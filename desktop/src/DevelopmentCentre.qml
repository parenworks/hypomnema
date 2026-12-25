pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic

ColumnLayout {
    id: desk
    objectName: "devCentre"
    required property var host
    required property var adapter
    required property var editor
    required property var cards
    required property real panelHeight
    signal noteRequested(int key)
    property var history: ({})
    property int selected: 0
    property string sortField: "priority"
    property int direction: 1
    property string queue: ""
    property int tab: 0
    readonly property var repos: cards.filter(c => c.kind === "repository")
    readonly property var filters: [
        {label: qsTr("All records"), key: ""},
        {label: qsTr("Needs attention"), key: "attention"},
        {label: qsTr("Rebuild"), key: "rebuild"},
        {label: qsTr("Retest"), key: "retest"},
        {label: qsTr("Paused"), key: "resume"}
    ]
    readonly property var rows: {
        const q = search.text.trim().toLowerCase()
        return repos.filter(c => (!queue || c[queue]) && (!q ||
            [c.title, c.summary, c.action, c.buildStatus, c.testStatus, c.git, "#" + c.id]
            .concat(c.details).join(" ").toLowerCase().includes(q)))
            .sort((a, b) => direction * ((sortField === "priority" ? a.priority - b.priority
                : String(a[sortField] || "").localeCompare(String(b[sortField] || ""))) ||
                a.title.localeCompare(b.title)))
    }
    readonly property var current: rows.find(c => c.id === selected) || rows[0] || null
    readonly property var columns: [
        {key: "title", label: qsTr("Repository"), share: 0.2},
        {key: "branch", label: qsTr("Branch"), share: 0.17},
        {key: "git", label: qsTr("Git"), share: 0.16},
        {key: "buildStatus", label: qsTr("Build"), share: 0.12},
        {key: "testStatus", label: qsTr("Tests"), share: 0.12},
        {key: "priority", label: qsTr("Next action"), share: 0.23}
    ]
    function cell(row, key: string): string {
        if (key === "priority") return row.action
        if (key === "git" && (row.ahead || row.behind))
            return row.git + "  +" + row.ahead + " / -" + row.behind
        return row[key] || "?"
    }
    function tone(value: string): color {
        if (["Even", "Pass"].includes(value)) return host.mint
        if (["Failed", "Dirty", "Stale", "Diverged", "Behind", "Check inputs"].includes(value)) return host.gold
        return value === "Unknown" ? host.muted : host.ink
    }
    function focusTable(): void { table.forceActiveFocus() }
    function jump(key: int): void {
        search.clear()
        queue = ""
        selected = key
        focusTable()
    }
    function showTab(index: int): void {
        tab = index
        if (index === 2 && current)
            adapter.command("dev-runs", {record: current.id, basis: current.revision})
    }
    onCurrentChanged: {
        tab = 0
        checkout.clear()
        scroll.contentY = 0
    }
    onVisibleChanged: if (!visible) { search.clear(); queue = ""; selected = 0; history = ({}) }
    spacing: 8
    component Label: Text {
        textFormat: Text.PlainText; color: desk.host.ink; font.family: desk.host.font.family
        font.pixelSize: 14; wrapMode: Text.Wrap; Layout.fillWidth: true
    }
    component Button: ActionButton {
        font: desk.host.font; ink: desk.host.mint; enabled: !desk.adapter.busy
        implicitWidth: contentItem.implicitWidth + 20
    }
    component Link: Button {
        id: link
        required property string label
        TextMetrics { id: labelSize; text: link.label; font: link.font }
        hint: label; implicitWidth: Math.min(labelSize.advanceWidth + 26, desk.width * 0.28)
        Layout.minimumWidth: implicitWidth
        Layout.maximumWidth: Math.floor(desk.width * 0.28)
        contentItem: Text { text: link.label; font: link.font; textFormat: Text.PlainText
            color: link.ink; maximumLineCount: 1; elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
    }
    component Field: Basic.TextField {
        Layout.fillWidth: true; padding: 8; font: desk.host.font
        color: desk.host.ink; placeholderTextColor: desk.host.muted; Accessible.name: placeholderText
        background: Rectangle { radius: 5; color: desk.host.panel; border.color: parent.activeFocus ? desk.host.mint : desk.host.edge }
    }
    RowLayout {
        Repeater {
            model: desk.filters
            delegate: Button {
                required property var modelData
                objectName: "devFilter:" + modelData.key
                text: modelData.label + "  " + desk.repos.filter(r => !modelData.key || r[modelData.key]).length
                fill: desk.queue === modelData.key ? desk.host.chosen : "transparent"
                onClicked: { desk.queue = modelData.key; desk.focusTable() }
            }
        }
        Field { id: search; objectName: "devSearch"; placeholderText: qsTr("Filter")
            Layout.minimumWidth: 68; onAccepted: desk.focusTable() }
    }
    Rectangle {
        radius: 7; color: desk.host.panel; border.color: desk.host.edge
        Layout.fillWidth: true; Layout.preferredHeight: Math.min(48 + Math.max(2, table.count) * 38, desk.panelHeight * 0.43)
        ColumnLayout {
            anchors.fill: parent; anchors.margins: 5; spacing: 2
            Row {
                Layout.fillWidth: true
                Repeater {
                    model: desk.columns
                    delegate: Button {
                        required property var modelData
                        objectName: "devSort:" + modelData.key
                        width: table.width * modelData.share; height: 33
                        text: modelData.label + (desk.sortField === modelData.key ? (desk.direction > 0 ? " +" : " -") : "")
                        ink: desk.sortField === modelData.key ? desk.host.mint : desk.host.muted
                        font.pixelSize: 13
                        onClicked: {
                            desk.direction = desk.sortField === modelData.key ? -desk.direction : 1
                            desk.sortField = modelData.key
                            desk.focusTable()
                        }
                    }
                }
            }
            ListView {
                id: table
                objectName: "devRows"; model: desk.rows; clip: true
                Layout.fillWidth: true; Layout.fillHeight: true
                currentIndex: desk.current ? desk.rows.indexOf(desk.current) : -1
                keyNavigationEnabled: false
                Keys.onDownPressed: if (currentIndex + 1 < count) desk.selected = desk.rows[currentIndex + 1].id
                Keys.onUpPressed: if (currentIndex > 0) desk.selected = desk.rows[currentIndex - 1].id
                Keys.onReturnPressed: if (desk.current && !desk.adapter.busy) desk.editor.showRecord(desk.current.id)
                Controls.ScrollBar.vertical: Controls.ScrollBar {}
                Label { anchors.centerIn: parent; visible: !table.count; color: desk.host.muted; text: qsTr("No records") }
                delegate: Basic.AbstractButton {
                    id: row
                    required property var modelData
                    objectName: "devRow:" + modelData.id
                    width: table.width; height: 38; hoverEnabled: true
                    Accessible.name: modelData.title + " / " + modelData.action
                    onClicked: { desk.selected = modelData.id; desk.focusTable() }
                    background: Rectangle {
                        radius: 4
                        color: row.ListView.isCurrentItem ? desk.host.chosen : row.hovered ? desk.host.paper : "transparent"
                        Rectangle { width: 3; height: 22; y: 8; radius: 1
                            x: desk.host.rtl ? parent.width - 4 : 1
                            color: row.modelData.priority < 4 ? desk.host.gold : desk.host.mint }
                    }
                    contentItem: Row {
                        Repeater {
                            model: desk.columns
                            delegate: Label {
                                required property var modelData
                                width: table.width * modelData.share; height: row.height; leftPadding: 9; rightPadding: 9
                                text: desk.cell(row.modelData, modelData.key); maximumLineCount: 1; elide: Text.ElideRight
                                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                font.bold: modelData.key === "title"; font.pixelSize: table.width < 900 ? 13 : 14
                                color: modelData.key === "priority" && row.modelData.priority < 4
                                    ? desk.host.gold : desk.tone(row.modelData[modelData.key] || "")
                            }
                        }
                    }
                }
            }
        }
    }
    RowLayout {
        visible: !!desk.current
        Label { text: desk.current?.title || ""; font.family: desk.host.displayFace; font.pixelSize: 19
            maximumLineCount: 1; elide: Text.ElideRight }
        Repeater {
            model: [qsTr("Handover"), qsTr("Dependencies"), qsTr("Run history"), qsTr("Check Git")]
            delegate: Button {
                required property string modelData
                required property int index
                objectName: "devTab:" + index
                text: modelData; fill: desk.tab === index ? desk.host.chosen : "transparent"
                onClicked: desk.showTab(index)
            }
        }
        Button { text: qsTr("Edit"); onClicked: desk.editor.showRecord(desk.current.id) }
    }
    Flickable {
        id: scroll
        Layout.fillHeight: true; Layout.fillWidth: true; clip: true
        contentHeight: detail.implicitHeight; contentWidth: width; boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar {}
        ColumnLayout {
            id: detail
            width: scroll.width - 14; spacing: 8
            visible: !!desk.current
            Label { text: desk.current?.summary || ""; color: desk.host.muted }
            ColumnLayout {
                visible: desk.tab === 0; Layout.fillWidth: true
                Repeater {
                    model: desk.current?.sessions || []
                    delegate: RowLayout {
                        id: session
                        required property var modelData
                        Link { label: session.modelData.title
                            onClicked: desk.editor.showRecord(session.modelData.id) }
                        Field { id: next; placeholderText: qsTr("Next action")
                            objectName: "devNext:" + session.modelData.id
                            text: session.modelData.next || ""; readOnly: session.modelData.state !== "open" }
                        Button { text: session.modelData.state === "open" ? qsTr("Pause") : qsTr("Resume")
                            objectName: "devPause:" + session.modelData.id
                            enabled: !desk.adapter.busy && (session.modelData.state !== "open" || !!next.text.trim())
                            onClicked: {
                                const s = session.modelData
                                if (s.state === "open")
                                    desk.adapter.command("dev-pause", {record: s.id, basis: s.revision, next: next.text.trim()})
                                else desk.adapter.command("record-set", {record: s.id, basis: s.revision, field: "state", value: "open"})
                            }
                        }
                    }
                }
                Flow {
                    Layout.fillWidth: true; spacing: 5
                    Repeater {
                        model: desk.current?.notes || []
                        delegate: Link {
                            required property var modelData
                            label: modelData.title; fill: desk.host.chosen; width: Math.min(implicitWidth, desk.width - 30)
                            onClicked: desk.noteRequested(modelData.id)
                        }
                    }
                }
                Repeater {
                    model: desk.current?.details || []
                    delegate: Label { required property string modelData; text: modelData }
                }
            }
            RowLayout {
                visible: desk.tab === 1; Layout.fillWidth: true
                Repeater {
                    model: [{label: qsTr("Requires"), ids: desk.current?.requires || []},
                            {label: qsTr("Repository"), ids: desk.current ? [desk.current.id] : []},
                            {label: qsTr("Used by"), ids: desk.current?.consumers || []}]
                    delegate: ColumnLayout {
                        id: group
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop
                        Label { text: group.modelData.label; color: desk.host.muted
                            horizontalAlignment: Text.AlignHCenter }
                        Repeater {
                            model: group.modelData.ids
                            delegate: Link {
                                required property int modelData
                                readonly property var target: desk.repos.find(c => c.id === modelData)
                                objectName: (group.index === 1 ? "devSelected:" : "devLink:") + modelData
                                Layout.alignment: Qt.AlignHCenter
                                label: (target?.title || "") + "  #" + modelData
                                fill: group.index === 1 ? desk.host.chosen : desk.host.panel
                                onClicked: target && group.index !== 1 ? desk.jump(modelData) : desk.editor.showRecord(modelData)
                            }
                        }
                        Label { visible: !group.modelData.ids.length; text: qsTr("No records"); color: desk.host.muted
                            horizontalAlignment: Text.AlignHCenter }
                    }
                }
            }
            Repeater {
                model: desk.tab === 1 ? (desk.current?.systems || []) : []
                delegate: Label { required property var modelData
                    text: modelData[0] + (modelData[1].length ? "   :   " + modelData[1].join(", ") : "") }
            }
            ColumnLayout {
                visible: desk.tab === 2
                Label { visible: !desk.history.runs?.length && !desk.adapter.busy; text: qsTr("No records") }
                Repeater {
                    model: desk.history.repository === desk.current?.id && desk.history.basis === desk.current?.revision
                        ? (desk.history.runs || []) : []
                    delegate: Label {
                        required property var modelData
                        text: "b" + modelData.basis + "    " + modelData.day + "    " + modelData.kind + "   " +
                              modelData.result + "    " + modelData.ms + " ms    /    " +
                              modelData.inputs.map(pair => "#" + pair[0] + " " + pair[1].slice(0, 12)).join(", ") +
                              (modelData.artifact ? "    SHA256 " + modelData.artifact : "")
                        color: modelData.exit ? desk.host.gold : desk.host.mint
                    }
                }
            }
            ColumnLayout {
                visible: desk.tab === 3
                Label { text: qsTr("Choose a trusted local checkout. No fetch. The path is not saved.") }
                RowLayout {
                    Field { id: checkout; placeholderText: qsTr("Absolute checkout path") }
                    Repeater {
                        model: [qsTr("Record status"), qsTr("Scan ASDF")]
                        delegate: Button {
                            required property string modelData
                            required property int index
                            text: modelData; enabled: checkout.text.startsWith("/") && !desk.adapter.busy
                            onClicked: desk.adapter.command("module-git", {record: desk.current.id,
                                basis: desk.current.revision, checkout: checkout.text, systems: index})
                        }
                    }
                }
            }
        }
    }
}
