pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic

ColumnLayout {
    id: desk
    objectName: "financeDesk"
    required property var host
    required property var adapter
    required property var editor
    required property bool installed
    required property bool upgraded
    signal change(string action)
    property var result: null
    property int selected: 0
    property int page: 0
    property int horizon: 0
    readonly property var cases: result?.scenarios || []
    readonly property var current: cases.find(c => c.id === selected) || cases[0]
    readonly property var plan: current?.plan
    readonly property var ledger: plan?.ledger || []
    readonly property bool historical: !!point.text
    readonly property bool valid: lag.acceptableInput && term.acceptableInput && point.acceptableInput
    readonly property real peak: Math.max(0, ...ledger.map(m => parseFloat(m.closing)))
    readonly property real trough: Math.min(0, ...ledger.map(m => parseFloat(m.closing)))
    readonly property real span: Math.max(1, peak - trough)
    function load(): void {
        if (!visible || !installed || editor.visible || adapter.busy || !valid) return
        const fields = {at: point.text, delay: Number(lag.text), actualNow: historical ? 1 : 0}
        if (term.text) fields.stop = Number(term.text)
        if (horizon) fields.horizon = horizon
        result = null
        adapter.command("finance", fields)
    }
    function moveTo(index: int): void {
        page = index
        scroll.contentY = 0
    }
    onVisibleChanged: if (!visible) {
        selected = 0; result = null; horizon = 0; moveTo(0)
        lag.clear(); term.clear(); point.clear()
    }
    onResultChanged: scroll.contentY = 0
    Shortcut { sequence: "Alt+6"; enabled: desk.visible && !desk.editor.visible; onActivated: desk.moveTo(0) }
    Shortcut { sequence: "Alt+7"; enabled: desk.visible && !desk.editor.visible; onActivated: desk.moveTo(1) }
    Shortcut { sequence: "Alt+8"; enabled: desk.visible && !desk.editor.visible; onActivated: desk.moveTo(2) }
    Shortcut { sequence: "Alt+9"; enabled: desk.visible && !desk.editor.visible; onActivated: desk.moveTo(3) }
    component Label: Text {
        Layout.fillWidth: true; color: desk.host.ink; textFormat: Text.PlainText
        font.family: desk.host.font.family; font.pixelSize: 14; wrapMode: Text.Wrap
    }
    component Button: ActionButton {
        font: desk.host.font; ink: desk.host.mint; enabled: !desk.adapter.busy
        implicitWidth: contentItem.implicitWidth + 16
    }
    component Field: Basic.TextField {
        Layout.fillWidth: true; Layout.preferredWidth: 100; Layout.minimumWidth: 56
        color: desk.host.ink; font: desk.host.font; padding: 8
        placeholderTextColor: desk.host.muted; Accessible.name: placeholderText
        background: Rectangle { color: desk.host.panel; radius: 5
            border.color: parent.activeFocus ? desk.host.mint : desk.host.edge }
        onTextEdited: desk.result = null
        onAccepted: desk.load()
    }
    component Stat: Rectangle {
        id: stat
        required property string caption
        required property string value
        property color tone: desk.host.ink
        Layout.fillWidth: true; implicitHeight: numbers.implicitHeight + 20; radius: 6; color: desk.host.panel
        ColumnLayout {
            id: numbers
            width: stat.width - 20; x: 10; y: 10
            Label { text: stat.caption; color: desk.host.muted; font.pixelSize: 13 }
            Label { text: stat.value; color: stat.tone; font.family: desk.host.displayFace
                font.pixelSize: desk.width < 900 ? 16 : 20; font.bold: true }
        }
    }
    component Header: Label {
        font.bold: true; font.pixelSize: 16; color: desk.host.mint; topPadding: 5
    }
    spacing: 9
    ColumnLayout {
        visible: !desk.installed || !desk.upgraded
        Label { text: desk.installed ? qsTr("Upgrade Finance to link income, budgets and availability.") :
            qsTr("Enable Finance in this notebook to compare household and business plans.") }
        Button { text: desk.installed ? qsTr("Upgrade Finance") : qsTr("Enable")
            objectName: "financeEnable"; fill: desk.host.chosen
            onClicked: desk.change(desk.installed ? "upgrade" : "enable") }
    }
    RowLayout {
        visible: desk.installed; enabled: !desk.adapter.busy
        Label { text: qsTr("Months"); Layout.fillWidth: false }
        Repeater {
            model: [0, 3, 6, 12, 24]
            delegate: Button {
                required property int modelData
                objectName: "months:" + modelData
                text: modelData ? String(modelData) : qsTr("Saved")
                fill: desk.horizon === modelData ? desk.host.chosen : "transparent"
                onClicked: { desk.horizon = modelData; desk.load() }
            }
        }
        Item { Layout.fillWidth: true }
        Label { Layout.fillWidth: false; color: desk.host.muted
            text: desk.result ? "b" + desk.result.basis + "   /   " + desk.result.day : "" }
        Button { visible: !desk.historical; text: qsTr("New scenario"); fill: desk.host.chosen
            onClicked: desk.editor.createKind("cash-scenario") }
    }
    RowLayout {
        visible: desk.installed; enabled: !desk.adapter.busy
        Label { Layout.fillWidth: false; text: qsTr("Extra delay (days)") }
        Field { id: lag; objectName: "financeDelay"; placeholderText: "0"
            validator: RegularExpressionValidator { regularExpression: /([0-9]{1,2}|[12][0-9]{2}|3[0-5][0-9]|36[0-5])?/ } }
        Label { Layout.fillWidth: false; text: qsTr("Bill months") }
        Field { id: term; objectName: "financeTerm"; placeholderText: qsTr("Saved")
            validator: RegularExpressionValidator { regularExpression: /([0-9]{1,2}|1[01][0-9]|120)?/ } }
        Label { Layout.fillWidth: false; text: qsTr("As of") }
        Field { id: point; objectName: "financeBasis"; placeholderText: "b42"; validator: RegularExpressionValidator { regularExpression: /(b[1-9][0-9]*)?/ } }
        Button { text: qsTr("Preview"); objectName: "financePreview"; enabled: desk.valid && !desk.adapter.busy
            fill: desk.host.chosen; onClicked: desk.load() }
    }
    RowLayout {
        visible: !!desk.result
        Repeater {
            model: [qsTr("Compare"), qsTr("Monthly"), qsTr("Assumptions"), qsTr("Consultancy")]
            delegate: Button {
                required property int index
                required property string modelData
                objectName: "financeTab:" + index
                text: modelData; fill: desk.page === index ? desk.host.chosen : "transparent"
                onClicked: desk.moveTo(index)
            }
        }
        Item { Layout.fillWidth: true }
        Button { visible: !desk.historical && !!desk.current && desk.page !== 3
            text: qsTr("Edit"); onClicked: desk.editor.showRecord(desk.current.id) }
    }
    Flickable {
        id: scroll
        Layout.fillWidth: true; Layout.fillHeight: true; clip: true
        contentWidth: width; contentHeight: body.implicitHeight; boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar {}
        ColumnLayout {
            id: body
            width: scroll.width - 12; spacing: 9
            Label { visible: desk.installed && !desk.result
                text: qsTr("Preview only. Delays and early termination affect the main contract.") }
            Label { visible: !!desk.result && !desk.cases.length && desk.page !== 3
                text: qsTr("Create a scenario with a start date, months, reserves and monthly living costs.") }
            Label { visible: !!desk.result && desk.historical; color: desk.host.gold
                text: qsTr("Historical plan. Actual transactions from b%1.").arg(desk.result?.actualBasis || 0) }
            ColumnLayout {
                visible: !!desk.current && desk.page === 0
                Layout.fillWidth: true
                RowLayout {
                    Label { text: qsTr("Scenario"); Layout.preferredWidth: 215; color: desk.host.muted }
                    Label { text: qsTr("At horizon"); Layout.preferredWidth: 120; color: desk.host.muted }
                    Label { text: qsTr("Lowest cash"); Layout.preferredWidth: 120; color: desk.host.muted }
                    Label { text: qsTr("Minimum rate"); Layout.preferredWidth: 120; color: desk.host.muted }
                    Label { text: qsTr("Days short"); Layout.preferredWidth: 76; color: desk.host.muted }
                }
                Repeater {
                    model: desk.cases
                    delegate: Basic.AbstractButton {
                        id: choice
                        required property var modelData
                        readonly property var projection: modelData.plan
                        objectName: "financeCase:" + modelData.id
                        Layout.fillWidth: true; verticalPadding: 10; hoverEnabled: true
                        onClicked: desk.selected = modelData.id
                        background: Rectangle { radius: 6
                            color: desk.current?.id === choice.modelData.id ? desk.host.chosen : desk.host.panel
                            border.color: choice.hovered || choice.visualFocus ? desk.host.mint : "transparent" }
                        contentItem: RowLayout {
                            Label { text: choice.modelData.title; leftPadding: 8; font.bold: true; Layout.preferredWidth: 215 }
                            Label { text: choice.projection?.horizon || "?"; Layout.preferredWidth: 120 }
                            Label { text: choice.projection?.low || "?"; Layout.preferredWidth: 120
                                color: choice.projection?.gap ? desk.host.gold : desk.host.ink }
                            Label { text: choice.projection?.minimum || "/"; Layout.preferredWidth: 120 }
                            Label { text: choice.projection?.person ? String(choice.projection.short) : "/"; Layout.preferredWidth: 76
                                color: choice.projection?.short ? desk.host.gold : desk.host.ink }
                        }
                    }
                }
            }
            Header { visible: !!desk.current && desk.page !== 3; objectName: "financeTitle"
                text: desk.current ? desk.current.title + "   #" + desk.current.id +
                    (desk.plan ? "    /    " + desk.plan.start + "    /    " + desk.plan.months + " " + qsTr("Months") : "") : "" }
            Label { visible: !!desk.current && !desk.plan && desk.page !== 3
                color: desk.host.gold; text: desk.current?.summary || "" }
            RowLayout {
                visible: !!desk.plan && desk.page === 0; Layout.fillWidth: true; uniformCellSizes: true
                Stat { caption: qsTr("Opening"); value: desk.plan?.opening || "" }
                Stat { caption: qsTr("Reserve floor"); value: desk.plan?.buffer || "" }
                Stat { caption: qsTr("Funding gap"); value: desk.plan?.funding || ""; tone: desk.plan?.gap ? desk.host.gold : desk.host.mint }
                Stat { caption: qsTr("After collection"); value: desk.plan?.closing || ""; objectName: "financeClosing" }
            }
            RowLayout {
                visible: !!desk.plan && desk.page === 0; Layout.fillWidth: true; spacing: 3
                Repeater {
                    model: desk.ledger
                    delegate: Basic.AbstractButton {
                        id: bar
                        required property var modelData
                        Layout.fillWidth: true; Layout.minimumWidth: 1; Layout.preferredWidth: 1; Layout.preferredHeight: 74
                        hoverEnabled: true
                        Accessible.name: modelData.month + "   " + modelData.closing
                        Controls.ToolTip.text: Accessible.name; Controls.ToolTip.visible: hovered || visualFocus
                        onClicked: desk.moveTo(1)
                        background: Rectangle {
                            radius: 3; color: desk.host.panel
                            Rectangle { width: parent.width; radius: 3
                                readonly property real amount: parseFloat(bar.modelData.closing)
                                height: parent.height * Math.abs(amount) / desk.span
                                y: parent.height * (desk.peak - Math.max(0, amount)) / desk.span
                                color: Qt.alpha(bar.modelData.below ? desk.host.gold : desk.host.mint, bar.hovered ? 1 : 0.65) }
                            border.color: bar.visualFocus ? desk.host.ink : "transparent"
                        }
                    }
                }
            }
            Label { visible: !!desk.plan && desk.page === 0; color: desk.host.muted
                text: qsTr("Month-end cash. Gold is below the reserve floor. Without income: %1 full months covered in this window.")
                    .arg(desk.plan?.runway || 0) }
            Label { visible: !!desk.plan?.person && desk.page !== 3
                text: !desk.plan ? "" : desk.plan.person + "   /   " + qsTr("%1 days free before plan, %2 required. %3 min left, %4 min already over.")
                    .arg(desk.plan.available).arg(desk.plan.required).arg(desk.plan.free).arg(desk.plan.over) }
            Repeater {
                model: desk.page === 1 ? desk.ledger : []
                delegate: Rectangle {
                    id: month
                    required property var modelData
                    Layout.fillWidth: true; implicitHeight: detail.implicitHeight + 18; radius: 6; color: desk.host.panel
                    ColumnLayout {
                        id: detail
                        width: month.width - 22; x: 11; y: 9
                        Label { text: month.modelData.month + "    /    " + qsTr("Closing: %1").arg(month.modelData.closing)
                            font.bold: true; color: month.modelData.below ? desk.host.gold : desk.host.mint }
                        Label { text: qsTr("Earned %1   /   Received %2   /   Set aside %3   /   Net change %4")
                            .arg(month.modelData.earned).arg(month.modelData.receipts).arg(month.modelData.provision).arg(month.modelData.net) }
                        Label { text: qsTr("Personal %1   /   Business %2").arg(month.modelData.personal).arg(month.modelData.business)
                            + (month.modelData.available == null ? "" : "   /   " +
                               qsTr("%1 days needed, %2 available").arg(month.modelData.required).arg(month.modelData.available)) }
                        Label { visible: !!month.modelData.actual; text: qsTr("Actual net %1   /   Variance %2")
                            .arg(month.modelData.actual || "").arg(month.modelData.variance || "") }
                    }
                }
            }
            ColumnLayout {
                visible: desk.page === 2 && !!desk.current; Layout.fillWidth: true
                Label { visible: !!desk.plan; text: !desk.plan ? "" :
                    qsTr("Gross %1   /   Set aside %2   /   After provision %3   /   Surplus %4")
                        .arg(desk.plan.gross).arg(desk.plan.reserved).arg(desk.plan.net).arg(desk.plan.surplus) }
                Label { visible: !!desk.plan; text: !desk.plan ? "" :
                    qsTr("Personal %1   /   Business %2").arg(desk.plan.personal).arg(desk.plan.business) + "   /   " +
                    qsTr("%1 billable days at %2, paid after %3 days").arg(desk.plan.billable).arg(desk.plan.rate).arg(desk.plan.lag) }
                Label { visible: desk.plan?.utilisation != null
                    text: qsTr("Billable utilisation: %1%").arg(desk.plan?.utilisation || 0) }
                Label { color: desk.host.muted
                    text: qsTr("Link income, budgets, savings, a person and posted transactions in Edit. A provision is not a tax calculation.") }
                RowLayout {
                    visible: !desk.historical
                    Repeater {
                        model: ["income-stream", "budget", "account", "transaction"]
                        delegate: Button {
                            required property string modelData
                            required property int index
                            visible: index > 0 || desk.upgraded
                            text: [qsTr("New income"), qsTr("New budget"), qsTr("New account"), qsTr("New transaction")][index]
                            onClicked: desk.editor.createKind(modelData)
                        }
                    }
                }
                Repeater {
                    model: desk.current?.related || []
                    delegate: Basic.AbstractButton {
                        id: linked
                        required property var modelData
                        Layout.fillWidth: true; padding: 7
                        enabled: !desk.historical && !desk.adapter.busy
                        contentItem: Label { text: linked.modelData.label; color: desk.host.mint }
                        background: Rectangle { color: linked.visualFocus || linked.hovered ? desk.host.chosen : desk.host.panel; radius: 5 }
                        onClicked: desk.editor.showRecord(modelData.id)
                    }
                }
            }
            ColumnLayout {
                visible: desk.page === 3 && !!desk.result; Layout.fillWidth: true
                Header { text: qsTr("Outside the cash forecast") }
                Label { text: desk.result?.commercial ? qsTr("Amounts to check or missing probabilities: %1").arg(desk.result.commercial.issues) :
                    qsTr("Enable Consultancy to see open quotes and unpaid invoices.") }
                Repeater {
                    model: desk.result?.commercial?.currencies || []
                    delegate: GridLayout {
                        id: currency
                        required property var modelData
                        columns: desk.width < 900 ? 2 : 5; uniformCellWidths: true; Layout.fillWidth: true
                        Stat { caption: qsTr("Open quotes"); value: currency.modelData.pipeline }
                        Stat { caption: qsTr("Weighted"); value: currency.modelData.weighted }
                        Stat { caption: qsTr("Fixed engagements"); value: currency.modelData.fixed }
                        Stat { caption: qsTr("Outstanding"); value: currency.modelData.outstanding }
                        Stat { caption: qsTr("Overdue"); value: currency.modelData.overdue; tone: desk.host.gold }
                    }
                }
            }
        }
    }
}
