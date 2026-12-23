pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts

ColumnLayout {
    id: root
    required property var host
    required property string sourceText
    property var rows: []
    signal replaced(string text)
    signal renamed(string text)
    signal reordered(int first, int middle, int last)
    readonly property var entries: rows.map((b, i) => ({at: i, depth: b.depth, text: b.text})).filter(h => h.depth)
    readonly property var lines: sourceText.split("\n")
    function focusHeading(): void { name.forceActiveFocus() }
    function endOf(i: int): int {
        let j = i + 1
        while (j < entries.length && entries[j].depth > entries[i].depth) ++j
        return j
    }
    function sibling(i: int, direction: int): int {
        if (!entries[i]) return -1
        let j = i + direction
        while (j >= 0 && j < entries.length && entries[j].depth > entries[i].depth) j += direction
        return entries[j]?.depth === entries[i].depth ? j : -1
    }
    function apply(i: int, op: string, text: string): void {
        const lines = root.lines.slice()
        const start = entries[i].at, stop = endOf(i)
        const end = entries[stop]?.at ?? lines.length
        if (op === "rename") {
            lines[start] = "*".repeat(entries[i].depth) + " " + text
            root.renamed(lines.join("\n"))
            return
        }
        else if (op === "up" || op === "down") {
            const j = sibling(i, op === "up" ? -1 : 1)
            if (j < 0) return
            const from = Math.min(entries[j].at, start)
            const middle = Math.max(entries[j].at, start)
            let last = op === "up" ? end : (entries[endOf(j)]?.at ?? lines.length)
            if (last === lines.length && lines[last-1] === "") last -= 1
            root.reordered(from, middle, last)
            root.replaced(lines.slice(0, from).concat(lines.slice(middle, last),
                          lines.slice(from, middle), lines.slice(last)).join("\n"))
            return
        } else {
            for (let j = i; j < stop; ++j) {
                const at = entries[j].at
                lines[at] = op === "indent" ? "*" + lines[at] : lines[at].slice(1)
            }
        }
        root.replaced(lines.join("\n"))
    }
    RowLayout {
        Basic.TextField {
            id: name
            objectName: "newHeading"
            Layout.fillWidth: true; placeholderText: qsTr("New heading"); placeholderTextColor: root.host.muted
            font: root.host.font; color: root.host.ink; padding: 10
            background: Rectangle { color: root.host.panel; radius: root.host.rounding }
            onAccepted: add.clicked()
        }
        ActionButton {
            id: add
            text: qsTr("Add"); glyph: "plus"; ink: root.host.mint; enabled: !!name.text.trim()
            onClicked: {
                if (!enabled) return
                root.replaced(root.sourceText + (root.sourceText && !root.sourceText.endsWith("\n") ? "\n" : "") + "* " + name.text)
                name.clear()
            }
        }
    }
    ListView {
        Layout.fillHeight: true; Layout.fillWidth: true; clip: true
        model: root.entries
        reuseItems: false
        ScrollBar.vertical: ScrollBar {}
        delegate: RowLayout {
            id: row
            required property var modelData
            required property int index
            width: ListView.view.width; height: 50; spacing: 1
            Basic.TextField {
                objectName: "outlineHeading"
                Layout.leftMargin: Math.min(68, (row.modelData.depth - 1) * 18)
                Layout.fillWidth: true; color: root.host.ink
                font.family: root.host.displayFace; font.pixelSize: row.modelData.depth === 1 ? 20 : 16
                background: Rectangle { color: activeFocus ? root.host.panel : "transparent" }
                onTextEdited: root.apply(row.index, "rename", text)
                Component.onCompleted: text = (root.lines[row.modelData.at] || "").slice(row.modelData.depth + 1)
            }
            Repeater {
                model: [qsTr("Move up"), qsTr("Move down"), qsTr("Promote"), qsTr("Demote")]
                ActionButton {
                    id: move
                    required property int index
                    required property string modelData
                    implicitWidth: 30; glyph: "right"; hint: modelData; ink: root.host.muted
                    objectName: "move" + row.index + ":" + index
                    contentItem: Item {
                        Glyph { anchors.centerIn: parent; name: "right"; ink: root.host.muted; rotation: [-90,90,180,0][move.index] }
                    }
                    enabled: index < 2 ? root.sibling(row.index, index ? 1 : -1) >= 0
                                       : index === 2 ? row.modelData.depth > 1 : root.sibling(row.index, -1) >= 0
                    onClicked: root.apply(row.index, ["up","down","outdent","indent"][index], "")
                }
            }
        }
    }
}
