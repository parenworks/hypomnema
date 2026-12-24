pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Basic

Rectangle {
    id: card
    required property var planner
    required property var entry
    property bool timed: false
    readonly property var host: planner.host
    readonly property color accent: entry.due ? host.gold : planner.colours[entry.colour] || host.mint
    readonly property string clock: entry.due ? qsTr("Deadline") : timed ? entry.range : entry.time
    readonly property string summary: [entry.occurrence, clock, entry.title, entry.calendar,
        entry.done ? qsTr("Done") : ""].filter(Boolean).join("  ")
    objectName: entry.block ? "task:" + entry.block : "event:" + entry.id
    radius: 5; clip: true
    opacity: entry.done ? 0.62 : 1
    color: Qt.tint(host.panel, Qt.alpha(accent, pointer.containsMouse ? 0.35 : host.light ? 0.27 : 0.16))
    border.color: activeFocus || pointer.containsMouse ? host.mint : "transparent"
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: summary
    Accessible.onPressAction: planner.edit(entry)
    Keys.onReturnPressed: planner.edit(entry)
    Keys.onSpacePressed: planner.edit(entry)
    Basic.ToolTip.visible: pointer.containsMouse && !planner.moving
    Basic.ToolTip.delay: 400
    Basic.ToolTip.text: summary
    Rectangle {
        anchors.left: parent.left; width: 3; height: parent.height
        color: card.accent
    }
    component Line: Text {
        width: Math.max(0, card.width - 12)
        textFormat: Text.PlainText
        elide: Text.ElideRight; maximumLineCount: 1
        font.family: card.host.font.family; font.pixelSize: 12
        color: card.host.muted
    }
    Column {
        anchors.left: parent.left; anchors.leftMargin: 8
        y: card.timed && card.height >= 40 ? 4 : (card.height - height) / 2
        Line {
            font.weight: Font.Bold; font.strikeout: !!card.entry.done
            font.pixelSize: card.timed && card.width > 95 ? 14 : 12
            color: card.host.ink
            text: (!card.timed && card.clock ? card.clock + "  " : "") + card.entry.title
        }
        Line {
            visible: card.timed && card.height >= 40
            text: card.width < 90 ? card.entry.time : card.clock
            color: card.host.light ? card.host.ink : card.accent
        }
        Line {
            visible: card.timed && card.height >= 60
            text: card.entry.calendar
        }
    }
    MouseArea {
        id: pointer
        anchors.fill: parent; hoverEnabled: true; preventStealing: true
        cursorShape: card.planner.moving ? Qt.ClosedHandCursor : Qt.PointingHandCursor
        property point start
        property bool dragged
        onPressed: mouse => {
            card.planner.holdingEntry = true
            start = Qt.point(mouse.x, mouse.y)
            dragged = false
        }
        onPositionChanged: mouse => {
            if (!pressed) return
            if (!dragged && Math.hypot(mouse.x - start.x, mouse.y - start.y) < 8) return
            dragged = true
            if (card.entry.block || card.entry.done || card.entry.repeat || card.entry.due) return
            card.planner.dragEntry(card.entry, mapToItem(card.planner.contentItem, mouse.x, mouse.y))
        }
        onReleased: {
            if (card.planner.moving) card.planner.finishDrag(false)
            else if (!dragged) card.planner.edit(card.entry)
            card.planner.holdingEntry = false
        }
        onCanceled: {
            if (card.planner.moving) card.planner.finishDrag(true)
            card.planner.holdingEntry = false
        }
    }
}
