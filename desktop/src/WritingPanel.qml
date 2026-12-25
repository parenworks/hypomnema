pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: panel
    required property var host
    anchors.centerIn: Overlay.overlay
    modal: true; focus: true; padding: 20
    width: Math.min(500, host.width - 40)
    background: Rectangle { color: panel.host.panel; border.color: panel.host.edge; radius: panel.host.rounding }
    Overlay.modal: Rectangle { color: Qt.alpha("#020b16", 0.54) }

    component LabelText: Text {
        font: panel.host.font; color: panel.host.ink
        Layout.fillWidth: true; elide: Text.ElideRight
    }
    component Button: ActionButton {
        ink: panel.host.ink; rounding: panel.host.rounding
        font: panel.host.font
        implicitHeight: 32
        implicitWidth: Math.max(32, contentItem.implicitWidth + 18)
    }
    component Step: RowLayout {
        id: step
        required property string label
        required property string key
        required property int minimum
        required property int maximum
        required property int delta
        property string unit: " px"
        readonly property int value: panel.host[key]
        Layout.fillWidth: true
        LabelText { text: step.label }
        Button {
            text: "-"; hint: qsTr("Decrease %1").arg(step.label)
            enabled: step.value > step.minimum
            onClicked: panel.host.shell[step.key] = Math.max(step.minimum, step.value - step.delta)
        }
        LabelText {
            Layout.fillWidth: false; Layout.preferredWidth: 86
            horizontalAlignment: Text.AlignHCenter; font.family: panel.host.mono
            text: step.value.toLocaleString(Qt.locale(panel.host.language), "f", 0) + step.unit
            color: panel.host.mint
        }
        Button {
            objectName: step.key + "More"
            text: "+"; hint: qsTr("Increase %1").arg(step.label)
            enabled: step.value < step.maximum
            onClicked: panel.host.shell[step.key] = Math.min(step.maximum, step.value + step.delta)
        }
    }
    component Toggle: Button {
        required property string key
        Layout.fillWidth: true
        objectName: key + "Toggle"
        checked: panel.host[key]
        Accessible.role: Accessible.CheckBox
        Accessible.checked: checked
        glyph: checked ? "check" : ""
        ink: checked ? panel.host.mint : panel.host.muted
        fill: checked ? panel.host.chosen : panel.host.paper
        onClicked: panel.host.shell[key] = !panel.host[key]
    }
    contentItem: ColumnLayout {
        LayoutMirroring.enabled: panel.host.rtl; LayoutMirroring.childrenInherit: true
        spacing: 9
        RowLayout {
            LabelText {
                text: qsTr("Writing preferences")
                font.family: panel.host.displayFace; font.pixelSize: 23; font.weight: Font.DemiBold
            }
            Button { glyph: "close"; hint: qsTr("Close panel"); onClicked: panel.close() }
        }
        RowLayout {
            LabelText { text: qsTr("Writing font") }
            Button {
                objectName: "writingFont"
                text: ["Manrope", qsTr("Serif"), "Space Grotesk", "IBM Plex Mono"][panel.host.writingFace]
                font.family: panel.host.proseFace; font.pixelSize: 17
                glyph: "right"; ink: panel.host.mint; fill: panel.host.paper
                onClicked: panel.host.shell.writingFace = (panel.host.writingFace + 1) % 4
            }
        }
        Step { label: qsTr("Font size"); key: "writingSize"; minimum: 13; maximum: 30; delta: 1 }
        Step { label: qsTr("Line spacing"); key: "leading"; minimum: 100; maximum: 180; delta: 10; unit: "%" }
        Step { label: qsTr("Document width"); key: "writingWidth"; minimum: 480; maximum: 1200; delta: 50 }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: panel.host.edge }
        LabelText { text: qsTr("Open drafts in") }
        RowLayout {
            Repeater {
                model: [qsTr("Source"), qsTr("Rich text"), qsTr("Outline")]
                Button {
                    required property int index
                    required property string modelData
                    objectName: "startMode" + index
                    Layout.fillWidth: true
                    text: modelData
                    ink: panel.host.startingMode === index ? panel.host.mint : panel.host.muted
                    fill: panel.host.startingMode === index ? panel.host.chosen : panel.host.paper
                    onClicked: panel.host.shell.startingMode = index
                }
            }
        }
        RowLayout {
            Toggle { text: qsTr("Typewriter scrolling"); key: "typewriter" }
            Toggle { text: qsTr("Highlight paragraph"); key: "emphasis" }
        }
        RowLayout {
            Button {
                text: qsTr("Reset defaults"); ink: panel.host.muted
                onClicked: {
                    panel.host.shell.writingFace = 0
                    panel.host.shell.writingSize = 18
                    panel.host.shell.leading = 120
                    panel.host.shell.writingWidth = 830
                    panel.host.shell.startingMode = 0
                    panel.host.shell.typewriter = false
                    panel.host.shell.emphasis = false
                }
            }
            Item { Layout.fillWidth: true }
            Button { text: qsTr("Done"); fill: panel.host.mint; ink: panel.host.paper; onClicked: panel.close() }
        }
    }
}
