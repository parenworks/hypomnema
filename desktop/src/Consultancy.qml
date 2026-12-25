pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic

ColumnLayout {
    id: desk
    required property var host
    required property var adapter
    required property var editor
    required property var review
    required property var items
    required property var series
    signal advance(var row, string stage)
    required property bool upgraded
    readonly property var cards: review?.cards || []
    readonly property var groups: [
        {key: "proposal", label: qsTr("Proposals")},
        {key: "engagement", label: qsTr("Engagements")},
        {key: "invoice", label: qsTr("Invoices")},
        {key: "payment", label: qsTr("Payments")},
        {key: "rate-card", label: qsTr("Rate cards")}
    ]
    property string kind: "proposal"
    property int selected: 0
    readonly property var rows: {
        const q = filter.text.trim().toLowerCase()
        return cards.filter(c => c.kind === kind && (!q || [c.title, c.summary, c.status, c.state, c.client, c.reference, c.number]
            .concat(c.details, c.related.map(r => r.label)).join(" ").toLowerCase().includes(q)))
    }
    readonly property var current: rows.find(c => c.id === selected) || rows[0] || null
    readonly property string recordKey: current ? current.id + ":" + current.revision : ""
    readonly property string edition: current?.edition || ""
    readonly property bool frozen: ["review", "approved"].includes(edition) || (kind === "invoice" && edition === "issued")
    readonly property string nextNumber: current?.reference || series[kind] || ""
    readonly property bool editableCharges: !frozen && edition !== "issued" && !current?.allocated &&
        ((kind === "invoice" && current?.state === "draft") ||
         (kind === "proposal" && ["drafted", "discovery"].includes(current?.state) &&
          (!current?.billing || current?.billing === "fixed") && !current?.rate))
    property bool confirming: false
    property bool pricing: false
    ListModel { id: prices }
    function editPrices(): void {
        prices.clear()
        for (const line of current?.charges?.lines || [])
            prices.append({description: line[0], quantity: line[1], price: line[2]})
        if (!prices.count) prices.append({description: "", quantity: "1", price: ""})
        discount.text = current?.charges?.discount || "0"
        tax.text = current?.charges?.tax || "0"
        pricing = true
    }
    function savePrices(): void {
        const lines = []
        for (let i = 0; i < prices.count; i++) {
            const row = prices.get(i)
            lines.push({description: row.description.trim(), quantity: row.quantity.trim(), price: row.price.trim()})
        }
        submit("consult-items", {items: lines, discount: discount.text.trim(), tax: tax.text.trim()})
    }
    onRecordKeyChanged: {
        confirming = false
        pricing = false
        recipient.clear()
    }
    readonly property var workflow: items.find(r => r.id === current?.id)
    function selectRecord(key: int): void {
        const card = cards.find(c => c.id === key)
        if (card) {
            filter.clear()
            kind = card.kind
            selected = key
        } else editor.showRecord(key)
    }
    function submit(op: string, fields: var): void {
        fields.record = current.id
        fields.basis = current.revision
        adapter.command(op, fields)
    }
    onCurrentChanged: {
        client.text = current?.client || ""
        subject.clear()
        units.text = "1"
        detail.contentY = 0
    }
    onVisibleChanged: if (!visible) {
        selected = 0; kind = "proposal"; filter.clear(); confirming = false; pricing = false; recipient.clear()
    }
    component Label: Text {
        Layout.fillWidth: true; color: desk.host.ink; textFormat: Text.PlainText
        font.family: desk.host.font.family; font.pixelSize: 14; wrapMode: Text.Wrap
    }
    component Button: ActionButton {
        font: desk.host.font; ink: desk.host.mint; enabled: !desk.adapter.busy
        implicitWidth: contentItem.implicitWidth + 18
    }
    component Field: Basic.TextField {
        Layout.fillWidth: true; color: desk.host.ink; font: desk.host.font; padding: 9
        placeholderTextColor: desk.host.muted; Accessible.name: placeholderText
        background: Rectangle { color: desk.host.paper; radius: 5; border.color: parent.activeFocus ? desk.host.mint : desk.host.edge }
    }
    spacing: 10
    RowLayout {
        Repeater {
            model: desk.groups
            delegate: Button {
                required property var modelData
                objectName: "practice:" + modelData.key
                visible: desk.upgraded || modelData.key !== "rate-card"
                text: modelData.label + "  " + desk.cards.filter(c => c.kind === modelData.key).length
                fill: desk.kind === modelData.key ? desk.host.chosen : "transparent"
                onClicked: { desk.kind = modelData.key; desk.selected = 0; filter.clear() }
            }
        }
        Item { Layout.fillWidth: true }
    }
    Label { visible: !!text; text: (desk.review?.pipeline || []).join("     /     ")
        color: desk.host.mint; font.pixelSize: 16; font.bold: true }
    RowLayout {
        Layout.fillHeight: true; spacing: 16
        ColumnLayout {
            Layout.preferredWidth: Math.min(350, desk.width * 0.36); Layout.maximumWidth: Layout.preferredWidth
            Layout.fillHeight: true
            RowLayout {
                Field { id: filter; placeholderText: qsTr("Filter"); objectName: "practiceFilter" }
                Button { text: qsTr("New record"); onClicked: desk.editor.createKind(desk.kind) }
            }
            ListView {
                id: list
                objectName: "practiceRows"
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 6
                model: desk.rows
                currentIndex: desk.current ? desk.rows.indexOf(desk.current) : -1
                keyNavigationEnabled: false
                Keys.onDownPressed: if (currentIndex + 1 < count) desk.selected = desk.rows[currentIndex + 1].id
                Keys.onUpPressed: if (currentIndex > 0) desk.selected = desk.rows[currentIndex - 1].id
                Controls.ScrollBar.vertical: Controls.ScrollBar {}
                Label { anchors.centerIn: parent; visible: !list.count; text: qsTr("No records"); color: desk.host.muted }
                delegate: Basic.AbstractButton {
                    id: item
                    required property var modelData
                    width: list.width - 12; padding: 12
                    Accessible.name: modelData.title
                    onClicked: { desk.selected = modelData.id; list.forceActiveFocus() }
                    background: Rectangle { radius: 7; color: item.ListView.isCurrentItem ? desk.host.chosen : desk.host.panel
                        border.color: item.visualFocus ? desk.host.mint : desk.host.edge }
                    contentItem: ColumnLayout {
                        Label { text: item.modelData.title; font.bold: true; maximumLineCount: 2; elide: Text.ElideRight }
                        Label { text: [item.modelData.client, item.modelData.amount || item.modelData.fee || item.modelData.rate]
                            .filter(Boolean).join("   /   "); visible: !!text; color: desk.host.muted }
                        Label { text: item.modelData.state + "   /   " + item.modelData.status; font.pixelSize: 12
                            color: item.modelData.attention ? desk.host.gold : desk.host.mint }
                    }
                }
            }
        }
        Rectangle { implicitWidth: 1; Layout.fillHeight: true; color: desk.host.edge }
        Flickable {
            id: detail
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true
            contentHeight: sheet.implicitHeight; contentWidth: width; boundsBehavior: Flickable.StopAtBounds
            Controls.ScrollBar.vertical: Controls.ScrollBar {}
            ColumnLayout {
                id: sheet
                visible: !!desk.current; width: detail.width - 14; spacing: 12
                RowLayout {
                    Label { text: desk.current?.title || ""; font.family: desk.host.displayFace; font.pixelSize: 21 }
                    Button { text: qsTr("Edit"); visible: !desk.frozen; onClicked: desk.editor.showRecord(desk.current.id) }
                }
                Label { text: desk.current?.summary || ""; color: desk.host.mint; font.pixelSize: 17 }
                RowLayout {
                    visible: !!desk.workflow
                    Label { text: desk.current?.state || ""; color: desk.host.muted }
                    Button { text: qsTr("Previous") + ": " + (desk.workflow?.previous || "")
                        visible: !!desk.workflow?.previous && !desk.frozen && !(desk.kind === "invoice" && desk.current?.number)
                        onClicked: desk.advance(desk.current, desk.workflow.previous) }
                    Button { text: qsTr("Next") + ": " + (desk.workflow?.next || "")
                        visible: !!desk.workflow?.next && !["review", "approved"].includes(desk.edition) &&
                                 !(desk.kind === "invoice" && desk.current?.number && desk.current.state === "draft")
                        objectName: "practiceNext"
                        enabled: !!desk.workflow?.ready && !desk.adapter.busy
                        onClicked: desk.advance(desk.current, desk.workflow.next) }
                }
                Repeater {
                    model: desk.current?.details || []
                    delegate: Label { required property string modelData; text: modelData }
                }
                Label {
                    visible: !!desk.current?.number
                    text: [desk.current?.number, desk.edition].filter(Boolean).join("   /   ")
                    color: desk.host.mint; font.bold: true
                }
                Repeater {
                    model: desk.pricing ? [] : (desk.current?.charges?.lines || [])
                    delegate: Label { required property var modelData
                        text: modelData[0] + "   " + modelData[1] + " x " + modelData[2] + "   " + modelData[3] }
                }
                Repeater {
                    model: desk.pricing ? [] : (desk.current?.charges?.summary || [])
                    delegate: Label { required property var modelData
                        text: modelData.join("   "); color: desk.host.muted }
                }
                Label { visible: !desk.pricing && !!desk.current?.charges
                    text: desk.current?.charges?.total || ""; color: desk.host.mint; font.bold: true }
                ColumnLayout {
                    visible: desk.pricing
                    Layout.fillWidth: true
                    Repeater {
                        model: prices
                        delegate: ColumnLayout {
                            id: charge
                            required property int index
                            required property string description
                            required property string quantity
                            required property string price
                            Layout.fillWidth: true
                            Field { objectName: "chargeName" + charge.index; placeholderText: qsTr("Description")
                                text: charge.description; onTextEdited: prices.setProperty(charge.index, "description", text) }
                            RowLayout {
                                Field { Layout.preferredWidth: 70; placeholderText: qsTr("Qty")
                                    text: charge.quantity; onTextEdited: prices.setProperty(charge.index, "quantity", text) }
                                Field { objectName: "chargePrice" + charge.index; placeholderText: qsTr("Price and currency")
                                    text: charge.price; onTextEdited: prices.setProperty(charge.index, "price", text) }
                                Button { text: qsTr("Remove"); enabled: prices.count > 1
                                    onClicked: prices.remove(charge.index) }
                            }
                        }
                    }
                    RowLayout {
                        Button { text: qsTr("Add"); onClicked: prices.append({description: "", quantity: "1", price: ""}) }
                        Label { Layout.fillWidth: false; text: qsTr("Discount %") }
                        Field { id: discount; Layout.preferredWidth: 50 }
                        Label { Layout.fillWidth: false; text: qsTr("Tax %") }
                        Field { id: tax; Layout.preferredWidth: 50 }
                    }
                    RowLayout {
                        Button { objectName: "saveCharges"; text: qsTr("Update total"); fill: desk.host.chosen
                            onClicked: desk.savePrices() }
                        Button { text: qsTr("Cancel"); onClicked: desk.pricing = false }
                    }
                }
                ColumnLayout {
                    visible: desk.kind === "rate-card" && desk.current?.status === "Available"
                    Field { id: client; objectName: "quoteClient"; placeholderText: qsTr("Client"); readOnly: !!desk.current?.client }
                    Field { id: subject; objectName: "quoteTitle"; placeholderText: qsTr("Proposal title") }
                    RowLayout {
                        Label { text: qsTr("Units") }
                        Field { id: units; objectName: "quoteUnits"; placeholderText: qsTr("Units")
                            readOnly: desk.current?.billing === "fixed"; validator: IntValidator { bottom: 1; top: 1000000 } }
                        Button { objectName: "quoteCreate"; text: qsTr("Create proposal"); fill: desk.host.chosen
                            enabled: !desk.adapter.busy && !!client.text.trim() && !!subject.text.trim() &&
                                     units.acceptableInput && /^[1-9][0-9]*$/.test(units.text)
                            onClicked: desk.submit("consult-quote", {client: client.text.trim(),
                                title: subject.text.trim(), units: Number(units.text)}) }
                    }
                }
                Flow {
                    Layout.fillWidth: true; spacing: 6; visible: !desk.pricing
                    Button { objectName: "practiceStart"; visible: desk.upgraded && !!desk.current?.canStart
                        text: qsTr("Start engagement"); fill: desk.host.chosen
                        onClicked: desk.submit("consult-start", {}) }
                    Button { id: draftButton; objectName: "practiceDraft"; visible: ["proposal", "engagement", "invoice"].includes(desk.kind)
                        text: desk.kind === "proposal" ? qsTr("Draft proposal") :
                              desk.kind === "engagement" ? qsTr("Draft statement of work") : qsTr("Draft invoice")
                        fill: desk.host.chosen; onClicked: desk.submit("consult-draft", {}) }
                    Button { objectName: "practicePdf"; visible: draftButton.visible
                        text: qsTr("Export draft PDF")
                        onClicked: desk.adapter.chooseConsultPdf(desk.current.id, desk.current.revision) }
                    Button { objectName: "editCharges"; visible: desk.editableCharges
                        text: qsTr("Edit charges"); onClicked: desk.editPrices() }
                    Button { objectName: "reserveNumber"
                        visible: draftButton.visible && !desk.current?.number && !!desk.nextNumber &&
                                 (desk.kind !== "invoice" || desk.current?.state === "draft")
                        text: qsTr("Reserve %1").arg(desk.nextNumber)
                        onClicked: desk.submit("consult-number", {number: desk.nextNumber}) }
                    Button { objectName: "editionReview"; visible: !!desk.current?.number &&
                            ["", "withdrawn", "superseded"].includes(desk.edition)
                        text: qsTr("Prepare client copy")
                        onClicked: desk.submit("consult-edition", {action: "review"}) }
                    Button { visible: !!desk.edition; text: qsTr("Save retained PDF")
                        onClicked: desk.adapter.chooseEdition(desk.current.id, desk.current.revision, "") }
                    Button { objectName: "editionApprove"; visible: desk.edition === "review"
                        text: qsTr("Approve"); onClicked: desk.submit("consult-edition", {action: "approve"}) }
                    Button { visible: ["review", "approved"].includes(desk.edition) && !desk.confirming
                        text: qsTr("Withdraw"); onClicked: desk.submit("consult-edition", {action: "withdraw"}) }
                    Button { objectName: "editionIssue"; visible: desk.edition === "approved" && !desk.confirming
                        text: qsTr("Issue"); onClicked: desk.confirming = true }
                    Button { visible: desk.edition === "issued" && desk.kind !== "invoice"
                        text: qsTr("Supersede"); onClicked: desk.submit("consult-edition", {action: "supersede"}) }
                }
                Label { visible: desk.confirming
                    text: qsTr("Record %1 as issued? This does not send email.").arg(desk.current?.number || "") }
                RowLayout {
                    visible: desk.confirming
                    Button { objectName: "confirmIssue"; text: qsTr("Confirm issue"); fill: desk.host.chosen
                        onClicked: desk.submit("consult-edition", {action: "issue"}) }
                    Button { text: qsTr("Cancel"); onClicked: desk.confirming = false }
                }
                RowLayout {
                    visible: desk.edition === "issued" && !desk.pricing
                    Field { id: recipient; objectName: "mailRecipient"; placeholderText: qsTr("Recipient email") }
                    Button { objectName: "saveMail"; text: qsTr("Save unsent email")
                        enabled: !desk.adapter.busy && !!recipient.text.trim()
                        onClicked: desk.adapter.chooseEdition(desk.current.id, desk.current.revision, recipient.text.trim()) }
                }
                Repeater {
                    model: desk.current?.related || []
                    delegate: Basic.AbstractButton {
                        id: target
                        required property var modelData
                        Layout.fillWidth: true; padding: 10; Accessible.name: modelData.label
                        background: Rectangle { color: desk.host.panel; radius: 6; border.color: target.visualFocus ? desk.host.mint : desk.host.edge }
                        contentItem: Label { text: target.modelData.label; color: desk.host.mint }
                        onClicked: desk.selectRecord(modelData.id)
                    }
                }
            }
        }
    }
}
