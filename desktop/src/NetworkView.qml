pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Basic

Item {
    id: view
    required property var host
    required property var graph
    required property var paths
    signal chosen(int key)
    signal resetCards()
    objectName: "networkView"
    clip: true
    property real zoom: 1
    property real panX: 0
    property real panY: 0
    property int highlighted: 0
    readonly property int cardWidth: Math.max(132, Math.min(184, (width - 36) / (graph.depth + 1) - 42))
    readonly property var nodes: {
        if (!visible || !graph.connections.paths) return []
        // Filtering a destination must not remove the route that explains it.
        const included = new Set()
        for (const row of paths) {
            for (const step of row.steps) included.add(step.id)
            included.add(row.id)
        }
        const columns = [[{id: graph.connections.id, title: host.note.title}], [], [], []]
        for (const row of graph.connections.paths)
            if (included.has(row.id)) columns[row.steps.length].push(row)
        const result = []
        for (let col = 0; col < columns.length; ++col) {
            const rows = columns[col]
            rows.forEach((row, i) => result.push({key: row.id, title: row.title, topic: !!row.topic,
                level: col, offset: i - (rows.length - 1) / 2}))
        }
        return result
    }
    function reset(): void {
        zoom = 1
        panX = panY = 0
        resetCards()
    }
    function magnify(scale: real, x: real, y: real): void {
        const next = Math.max(0.35, Math.min(2.5, zoom * scale))
        panX += (x - width / 2 - panX) * (1 - next / zoom)
        panY += (y - height / 2 - panY) * (1 - next / zoom)
        zoom = next
    }
    onNodesChanged: { highlighted = 0; reset(); wires.requestPaint() }
    onHighlightedChanged: wires.requestPaint()
    onPanXChanged: wires.requestPaint()
    onPanYChanged: wires.requestPaint()
    onZoomChanged: wires.requestPaint()
    onWidthChanged: wires.requestPaint()
    onHeightChanged: wires.requestPaint()
    WheelHandler {
        onWheel: event => view.magnify(Math.pow(1.18, event.angleDelta.y / 120), event.x, event.y)
    }
    MouseArea {
        anchors.fill: parent
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        property point start
        onPressed: mouse => start = Qt.point(mouse.x - view.panX, mouse.y - view.panY)
        onPositionChanged: mouse => {
            view.panX = mouse.x - start.x
            view.panY = mouse.y - start.y
        }
    }
    Canvas {
        id: wires
        anchors.fill: parent
        readonly property color ink: view.host.mint
        onInkChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const points = new Map()
            for (let i = 0; i < cards.count; ++i) {
                const c = cards.itemAt(i)
                if (c) points.set(view.nodes[i].key, c.mapToItem(wires, c.width / 2, c.height / 2))
            }
            ctx.strokeStyle = ink
            ctx.lineWidth = 1.5
            for (const [from, to] of view.graph.connections.edges || []) {
                const a = points.get(from), b = points.get(to)
                if (!a || !b) continue
                ctx.globalAlpha = !view.highlighted ? 0.64 :
                    view.highlighted === from || view.highlighted === to ? 1 : 0.12
                const dx = b.x - a.x, dy = b.y - a.y
                const len = Math.hypot(dx, dy)
                if (len < 1) continue
                const u = dx / len, v = dy / len
                const gap = view.zoom * Math.min(view.cardWidth / 2 / Math.abs(u), 26 / Math.abs(v)) + 7
                const x = b.x - u * gap, y = b.y - v * gap
                ctx.beginPath()
                ctx.moveTo(a.x, a.y); ctx.lineTo(b.x, b.y)
                ctx.moveTo(x - 4*u - 5*v, y - 4*v + 5*u)
                ctx.lineTo(x + 4*u, y + 4*v)
                ctx.lineTo(x - 4*u + 5*v, y - 4*v - 5*u)
                ctx.stroke()
            }
        }
    }
    Item {
        id: plane
        x: view.width / 2 + view.panX
        y: view.height / 2 + view.panY
        scale: view.zoom
        Repeater {
            id: cards
            model: view.nodes
            onItemAdded: wires.requestPaint()
            delegate: Rectangle {
                id: card
                required property var modelData
                objectName: "node" + modelData.key
                property real dx: 0
                property real dy: 0
                Connections {
                    target: view
                    function onResetCards() { card.dx = card.dy = 0 }
                }
                readonly property bool root: modelData.level === 0
                readonly property bool active: drag.containsMouse || activeFocus
                width: view.cardWidth; height: 52; radius: view.host.rounding
                x: dx - width / 2 + (view.host.rtl ? -1 : 1) *
                    (modelData.level - view.graph.depth / 2) * (width + 44)
                y: dy - height / 2 + modelData.offset * 66
                z: active ? 1 : 0
                onXChanged: wires.requestPaint()
                onYChanged: wires.requestPaint()
                color: root || active ? view.host.chosen : view.host.panel
                border.color: active || root ? view.host.mint : modelData.topic ? view.host.gold : view.host.edge
                activeFocusOnTab: !root
                Accessible.role: Accessible.Button
                Accessible.name: modelData.title
                Accessible.onPressAction: if (!root) view.chosen(modelData.key)
                Keys.onReturnPressed: if (!root) view.chosen(modelData.key)
                Basic.ToolTip.visible: drag.containsMouse && label.truncated
                Basic.ToolTip.text: modelData.title
                Text {
                    id: label
                    anchors.centerIn: parent; width: parent.width - 18
                    text: card.modelData.title; textFormat: Text.PlainText
                    font.family: view.host.font.family; font.pixelSize: 14; font.bold: card.root
                    wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                    color: card.root ? view.host.mint : card.modelData.topic ? view.host.gold : view.host.ink
                }
                MouseArea {
                    id: drag
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    property point start
                    property bool moved
                    onEntered: view.highlighted = card.modelData.key
                    onExited: view.highlighted = 0
                    onPressed: mouse => { start = Qt.point(mouse.x, mouse.y); moved = false }
                    onPositionChanged: mouse => {
                        if (!pressed) return
                        const x = mouse.x - start.x, y = mouse.y - start.y
                        if (!moved && Math.hypot(x, y) < 5) return
                        moved = true
                        card.dx += x
                        card.dy += y
                    }
                    onClicked: if (!moved && !card.root) view.chosen(card.modelData.key)
                }
            }
        }
    }
    Row {
        anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
        spacing: 4
        ActionButton { text: "-"; hint: qsTr("Zoom out"); ink: view.host.mint; fill: view.host.panel
            onClicked: view.magnify(0.8, view.width / 2, view.height / 2) }
        ActionButton { objectName: "resetNetwork"; text: Math.round(view.zoom * 100) + "%"; hint: qsTr("Reset layout")
            ink: view.host.ink; fill: view.host.panel; onClicked: view.reset() }
        ActionButton { objectName: "zoomNetwork"; text: "+"; hint: qsTr("Zoom in"); ink: view.host.mint; fill: view.host.panel
            onClicked: view.magnify(1.25, view.width / 2, view.height / 2) }
    }
}
