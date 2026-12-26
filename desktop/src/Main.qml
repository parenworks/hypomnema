pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

ApplicationWindow {
    id: frame
    property bool capture: false
    property var mailInput: ({})
    property bool startToday: false
    property bool startDashboard: false
    property int appearance: 0
    property int writingFace: 0
    property int writingSize: 18
    property int writingWidth: 830
    property int leading: 120
    property int startingMode: 0
    property bool typewriter: false
    property bool emphasis: false
    readonly property bool light: appearance === 0 ? theme.light : appearance === 1
    readonly property Workspace current: workspace.item as Workspace
    readonly property bool focused: current?.focused ?? false
    readonly property bool dirty: current?.dirty ?? false
    readonly property string writingMode: current?.writingMode ?? "source"
    readonly property int highlightedBlock: current?.highlightedBlock ?? 0
    width: capture ? 740 : 1360; height: capture ? 510 : 850
    minimumWidth: 740; minimumHeight: 480
    visible: true
    title: (backend.notebookName || qsTr("Notebook")) + " | Hypomnema"
    font.family: "Manrope ExtraLight"
    font.weight: Font.Medium
    font.pixelSize: 15
    color: current?.paper ?? "#08111e"
    Material.theme: light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: color
    Material.foreground: current?.ink ?? "#eff6fc"
    onClosing: event => current?.closing(event)

    // Keep the native surface, geometry and writing preferences alive.
    // Only notebook-local controls, models and shortcuts are replaced.
    Loader {
        id: workspace
        anchors.fill: parent
        focus: true
        enabled: !backend.switching
        sourceComponent: Workspace {
            shell: frame
            startToday: frame.startToday
            startDashboard: frame.startDashboard
        }
    }
    Connections {
        target: backend
        function onLeavingNotebook() {
            frame.current.rememberLayout()
            workspace.active = false
            frame.startToday = false
            frame.startDashboard = false
        }
        function onNotebookOpened(id, block, target) {
            workspace.active = true
            frame.current.planNote = id
            frame.current.planBlock = block
            frame.current.planTarget = target
            workspace.forceActiveFocus()
        }
    }
    Rectangle {
        visible: backend.switching
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        height: 2; color: frame.current?.mint ?? "transparent"
    }
}
