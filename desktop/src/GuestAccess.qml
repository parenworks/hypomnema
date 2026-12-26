pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

Basic.Popup {
    id: panel
    objectName: "guestAccess"
    required property var host
    required property var adapter
    property var guests: []
    property var people: []
    property var original: ({})
    property int selected: 0
    property string mode: ""
    property var target: null
    readonly property var guest: guests.find(g => g.id === selected)
    readonly property var labels: ({
        reader: qsTr("Reader"), reviewer: qsTr("Reviewer"), active: qsTr("Active"),
        expired: qsTr("Expired"), revoked: qsTr("Revoked"), withdrawn: qsTr("Withdrawn"),
        suspended: qsTr("Suspended"), accept: qsTr("Accepted"), changes: qsTr("Changes requested")
    })
    readonly property bool shareable: guest?.status === "active" && !!original.id &&
        !guest.releases.some(r => r.note === original.id && r.status === "active")
    readonly property bool dated: mode === "grant" || mode === "share"
    readonly property bool valid: !dated || (end.acceptableInput && end.text >= adapter.state.today &&
        (mode === "grant" ? !!people[person.currentIndex] : end.text <= guest.through))
    anchors.centerIn: Basic.Overlay.overlay
    modal: true; focus: true; padding: 18
    width: Math.min(host.width - 32, 1020); height: Math.min(host.height - 32, 680)
    Basic.Overlay.modal: Rectangle { color: "#aa020812" }
    background: Rectangle { color: panel.host.paper; radius: panel.host.rounding; border.color: panel.host.edge }
    function receive(data) {
        guests = data.guests
        people = data.people
        selected = data.updated || guest?.id || guests[0]?.id || 0
        target = null
        mode = ""
    }
    function load() {
        original = host.note || {}
        adapter.command("guest-list", {})
    }
    function start(action, row) {
        target = row || null
        mode = action
        end.text = action === "share" ? guest.through : adapter.state.today
        if (action === "grant") { role.currentIndex = 0; person.currentIndex = 0; person.forceActiveFocus() }
        else if (action === "share") end.forceActiveFocus()
        else cancel.forceActiveFocus()
    }
    function confirm() {
        const fields = mode === "grant" ? Object.assign({}, people[person.currentIndex],
            {role: role.currentIndex === 1 ? "reviewer" : "reader", through: end.text})
            : {guest: selected, release: target?.id || 0, id: original.id, revision: original.revision, through: end.text}
        adapter.command("guest-" + mode, fields)
    }
    onOpened: { load(); add.forceActiveFocus() }
    onClosed: { mode = ""; target = null; original = ({}) }
    Shortcut { sequence: "Ctrl+N"; enabled: panel.visible && !panel.mode && add.enabled
        onActivated: panel.start("grant") }
    component Label: Text {
        Layout.fillWidth: true; color: panel.host.ink; textFormat: Text.PlainText
        font.family: panel.host.font.family; font.pixelSize: 14; wrapMode: Text.Wrap
    }
    component Button: ActionButton { font: panel.host.font; ink: panel.host.mint; enabled: !panel.adapter.busy }
    component Picker: Controls.ComboBox {
        id: box
        Layout.fillWidth: true; Layout.preferredWidth: 200; Layout.preferredHeight: 40
        contentItem: Label { text: box.displayText; maximumLineCount: 1; elide: Text.ElideRight; verticalAlignment: Text.AlignVCenter }
        background: Rectangle { radius: 5; color: panel.host.panel; border.color: box.activeFocus ? panel.host.mint : panel.host.edge }
    }
    contentItem: ColumnLayout {
        LayoutMirroring.enabled: panel.host.rtl
        LayoutMirroring.childrenInherit: true
        spacing: 12
        RowLayout {
            Label { text: qsTr("Guest access"); font.family: panel.host.displayFace; font.pixelSize: 25 }
            Button { visible: !panel.mode; text: qsTr("Refresh"); onClicked: panel.load() }
            Button { id: add; objectName: "addGuest"; visible: !panel.mode; text: qsTr("New guest")
                enabled: !panel.adapter.busy && panel.people.length > 0; fill: panel.host.chosen
                onClicked: panel.start("grant") }
            Button { glyph: "close"; hint: qsTr("Close panel"); onClicked: panel.close() }
        }
        Label { text: panel.adapter.error; visible: !!text; color: panel.host.gold }
        Label { visible: !panel.people.length && !panel.mode; color: panel.host.gold
            text: qsTr("Link a person to an organisation in Contacts first.") }
        Label { visible: !panel.guests.length && !panel.mode; Layout.fillHeight: true
            text: qsTr("No guests. Nothing is shared by default."); horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter; color: panel.host.muted }
        RowLayout {
            visible: !!panel.guest && !panel.mode; spacing: 16
            ListView {
                id: peopleList
                keyNavigationEnabled: false
                Layout.preferredWidth: Math.min(285, panel.width * .29); Layout.fillHeight: true
                clip: true; spacing: 6; model: panel.guests
                Controls.ScrollBar.vertical: Controls.ScrollBar {}
                delegate: Basic.AbstractButton {
                    id: member
                    required property var modelData
                    width: peopleList.width - 10; padding: 10; Accessible.name: modelData.name
                    enabled: !panel.adapter.busy
                    onClicked: panel.selected = modelData.id
                    background: Rectangle { radius: 6
                        color: member.modelData.id === panel.selected ? panel.host.chosen : panel.host.panel
                        border.color: member.visualFocus ? panel.host.mint : panel.host.edge }
                    contentItem: ColumnLayout {
                        Label { text: member.modelData.name + "  #" + member.modelData.id; font.bold: true }
                        Label { text: member.modelData.company; color: panel.host.muted }
                        Label { text: panel.labels[member.modelData.role] + " / " + panel.labels[member.modelData.status]
                            color: member.modelData.status === "active" ? panel.host.mint : panel.host.gold; font.pixelSize: 12 }
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 8
                Label { text: panel.guest ? panel.guest.name + " / " + panel.guest.company : ""; font.pixelSize: 19; font.bold: true }
                Label { text: panel.guest ? qsTr("Access through %1").arg(panel.guest.through) : ""; color: panel.host.muted }
                Label { visible: panel.guest?.status === "active"; color: panel.host.mint
                    text: qsTr("Start a local session: %1").arg("hypo portal " + panel.selected) }
                Label { visible: !panel.guest?.releases.length; text: qsTr("No shared revisions."); color: panel.host.muted }
                ListView {
                    id: releases
                    keyNavigationEnabled: false
                    Layout.fillWidth: true; Layout.fillHeight: true; spacing: 6; clip: true
                    model: panel.guest?.releases || []
                    Controls.ScrollBar.vertical: Controls.ScrollBar {}
                    delegate: Rectangle {
                        id: row
                        required property var modelData
                        width: releases.width - 12; implicitHeight: info.implicitHeight + 24
                        radius: 7; color: panel.host.panel; border.color: panel.host.edge
                        ColumnLayout {
                            id: info
                            x: 12; y: 12; width: row.width - 24
                            RowLayout {
                                Label { text: row.modelData.title + "   b" + row.modelData.revision; font.bold: true }
                                Button { text: qsTr("Withdraw"); objectName: "withdraw:" + row.modelData.id
                                    visible: row.modelData.status === "active"; ink: panel.host.gold
                                    onClicked: panel.start("withdraw", row.modelData) }
                            }
                            Label { color: panel.host.muted; font.pixelSize: 13
                                text: "#" + row.modelData.id + "   /   " + panel.labels[row.modelData.status] + "   /   " + row.modelData.through }
                            Label { visible: !!row.modelData.review; color: panel.host.mint
                                text: row.modelData.review ? panel.labels[row.modelData.review.decision] + "   " + row.modelData.review.day : "" }
                            Label { text: row.modelData.review?.comment || ""; visible: !!text }
                        }
                    }
                }
                RowLayout {
                    Button { text: qsTr("Revoke access"); objectName: "revokeGuest"; ink: panel.host.gold
                        visible: !!panel.guest && !panel.guest.revoked; onClicked: panel.start("revoke") }
                    Item { Layout.fillWidth: true }
                    Button { text: qsTr("Share current note"); objectName: "shareNote"; fill: panel.host.chosen
                        enabled: panel.shareable && !panel.adapter.busy; onClicked: panel.start("share") }
                }
            }
        }
        ColumnLayout {
            visible: !!panel.mode; Layout.fillHeight: true; Layout.fillWidth: true; spacing: 12
            Label { font.pixelSize: 18; font.bold: true
                text: panel.mode === "grant" ? qsTr("New guest") : panel.guest ? panel.guest.name + " / " + panel.guest.company : "" }
            RowLayout {
                visible: panel.mode === "grant"
                Picker { id: person; model: panel.people; textRole: "label"; Accessible.name: qsTr("Contact"); Layout.preferredWidth: 400 }
                Picker { id: role; objectName: "guestRole"; model: [qsTr("Reader"), qsTr("Reviewer")]; Accessible.name: qsTr("Role") }
            }
            Label { color: panel.host.gold; visible: !!text
                text: panel.mode === "share" ? qsTr("The full title and text below will be visible, including literal links.")
                    : panel.mode === "grant" ? qsTr("Readers can view. Reviewers can also respond once per release.")
                    : panel.mode === "withdraw" ? qsTr("Withdraw this revision? The review history stays in your notebook.")
                    : panel.mode === "revoke" ? qsTr("Revoke all access for this guest? The history will be retained.") : "" }
            Label { visible: panel.mode === "share" || panel.mode === "withdraw"; font.bold: true
                text: panel.mode === "share" ? panel.original.title + "   b" + panel.original.revision
                      : panel.target ? panel.target.title + "   b" + panel.target.revision : "" }
            Controls.ScrollView {
                id: preview
                visible: panel.mode === "share"; clip: true; contentWidth: availableWidth
                Layout.fillHeight: true; Layout.fillWidth: true
                Label { width: preview.availableWidth - 12; text: preview.visible ? panel.original.source || "" : "" }
            }
            RowLayout {
                visible: panel.dated
                Label { text: qsTr("Last day of access") }
                Basic.TextField {
                    id: end; objectName: "guestThrough"; padding: 10; color: panel.host.ink; font: panel.host.font
                    Accessible.name: qsTr("Last day of access"); placeholderText: "YYYY-MM-DD"
                    validator: RegularExpressionValidator { regularExpression: /[0-9]{4}-[0-9]{2}-[0-9]{2}/ }
                    background: Rectangle { radius: 5; color: panel.host.panel; border.color: end.activeFocus ? panel.host.mint : panel.host.edge }
                }
            }
            Item { visible: panel.mode !== "share"; Layout.fillHeight: true }
            RowLayout {
                Button { id: cancel; text: qsTr("Cancel"); onClicked: panel.mode = "" }
                Item { Layout.fillWidth: true }
                Button { objectName: "confirmGuest"; fill: panel.host.chosen; enabled: panel.valid && !panel.adapter.busy
                    text: panel.mode === "grant" ? qsTr("Grant access") : panel.mode === "share" ? qsTr("Approve and share")
                        : panel.mode === "withdraw" ? qsTr("Withdraw") : qsTr("Revoke access")
                    onClicked: panel.confirm() }
            }
        }
    }
}
