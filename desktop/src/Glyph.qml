import QtQuick
import QtQuick.Shapes

Item {
    id: glyph
    required property string name
    property color ink: "white"
    property int size: 19
    implicitWidth: size
    implicitHeight: size
    readonly property var paths: ({
        dashboard: "M3 3H10V13H3Z M14 3H21V8H14Z M3 17H10V21H3Z M14 12H21V21H14Z",
        more: "M4 11H6V13H4Z M11 11H13V13H11Z M18 11H20V13H18Z",
        copy: "M8 8H20V21H8Z M5 16H3V3H15V5",
        clip: "M20 12L12 20A6 6 0 0 1 4 12L13 3A4 4 0 0 1 19 9L10 18A2 2 0 0 1 7 15L15 7",
        trash: "M3 6H21 M9 6V3H15V6 M5 6L6 21H18L19 6 M10 10V17 M14 10V17",
        apps: "M3 3H10V10H3Z M14 3H21V10H14Z M3 14H10V21H3Z M14 14H21V21H14Z",
        books: "M3 4H7V20H3Z M9 4H13V20H9Z M15 5L19 4L22 19L18 20Z",
        contacts: "M15 8A3 3 0 1 1 9 8A3 3 0 1 1 15 8M5 20A7 7 0 0 1 19 20",
        pipeline: "M3 7H21V20H3Z M8 7V4H16V7 M3 12L12 14L21 12 M12 13V16",
        "follow-ups": "M4 13A8 8 0 1 0 6 6L3 9 M3 4V9H8 M12 8V13L15 15",
        calendar: "M3 5H21V21H3Z M3 10H21 M7 3V7 M17 3V7 M8 13V18 M16 13V18 M4 15H20",
        link: "M10 14L14 10 M8 10L5 13A4.3 4.3 0 0 0 11 19L14 16 M10 8L13 5A4.3 4.3 0 0 1 19 11L16 14",
        down: "M6 9L12 15L18 9",
        right: "M9 6L15 12L9 18",
        left: "M15 6L9 12L15 18",
        all: "M5 3H19V21H5Z M9 3V21 M12 8H16 M12 12H15",
        today: "M16 12A4 4 0 1 1 8 12A4 4 0 1 1 16 12 M12 2V4 M12 20V22 M2 12H4 M20 12H22 M5 5L6 6 M18 18L19 19 M5 19L6 18 M18 6L19 5",
        moon: "M20 15A9 9 0 0 1 9 4A9 9 0 1 0 20 15Z",
        agenda: "M3 5H21V21H3Z M3 10H21 M7 3V7 M17 3V7 M7 14H9 M12 14H14 M7 17H9",
        lists: "M3 6L5 8L8 4 M11 6H21 M3 13L5 15L8 11 M11 13H21 M4 20H6 M11 20H21",
        favorites: "M12 2L15 8.5L22 9.5L17 14.5L18 22L12 18L6 22L7 14.5L2 9.5L9 8.5Z",
        journal: "M12 6Q7 3 2 5V19Q7 17 12 20Q17 17 22 19V5Q17 3 12 6V20",
        folder: "M3 5H10L13 8H21V20H3Z",
        pin: "M9 3H18L16 11L20 15H5L9 11Z M12 15V22",
        plus: "M5 12H19 M12 5V19",
        search: "M17 10A7 7 0 1 1 3 10A7 7 0 1 1 17 10 M15 15L21 21",
        edit: "M4 16L17 3L21 7L8 20L4 21Z M14 6L18 10",
        check: "M4 12L10 18L20 6",
        panel: "M3 4H21V20H3Z M10 4V20",
        split: "M3 4H21V20H3Z M12 4V20 M15 9H18 M15 13H18",
        lock: "M5 10H19V21H5Z M8 10V7A4 4 0 0 1 16 7V10",
        help: "M22 12A10 10 0 1 1 2 12A10 10 0 1 1 22 12 M9 9A3 3 0 1 1 14 11L12 13V14 M12 17V17.5",
        refresh: "M20 10A8 8 0 1 0 19 16 M20 4V10H14",
        close: "M6 6L18 18 M6 18L18 6"
    })
    Shape {
        width: 24; height: 24
        scale: glyph.size / 24
        transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: glyph.ink
            fillColor: "transparent"
            strokeWidth: 1.7
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: glyph.paths[glyph.name] || "" }
        }
    }
}
