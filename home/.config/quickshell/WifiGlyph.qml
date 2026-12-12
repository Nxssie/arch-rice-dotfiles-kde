import QtQuick
import QtQuick.Shapes

// Wi-Fi fan that shows signal strength: a dot plus three arcs, as many lit as
// the signal earns and the rest ghosted, so it reads as a meter. Offline is
// the ghosted fan with a red slash (top right to bottom left, like the mute
// strike). Drawn on a 24-unit grid and scaled to `size`.
Item {
    id: glyph
    property int signal: 0
    property bool online: true
    property real size: 13
    property color color: Theme.accent
    readonly property int bars: !online ? 0 : signal >= 67 ? 3 : signal >= 34 ? 2 : signal > 0 ? 1 : 0
    readonly property color ghost: Theme.alpha(online ? color : Theme.textFaint, 0.28)
    implicitWidth: size
    implicitHeight: size

    Shape {
        width: 24; height: 24
        scale: glyph.size / 24
        transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer

        // Dot
        ShapePath {
            strokeColor: "transparent"
            fillColor: glyph.online ? glyph.color : glyph.ghost
            PathAngleArc { centerX: 12; centerY: 19; radiusX: 1.9; radiusY: 1.9; startAngle: 0; sweepAngle: 360 }
        }
        ShapePath {
            fillColor: "transparent"
            strokeWidth: 2.5; capStyle: ShapePath.RoundCap
            strokeColor: glyph.bars >= 1 ? glyph.color : glyph.ghost
            PathAngleArc { centerX: 12; centerY: 19; radiusX: 5.5; radiusY: 5.5; startAngle: 228; sweepAngle: 84 }
        }
        ShapePath {
            fillColor: "transparent"
            strokeWidth: 2.5; capStyle: ShapePath.RoundCap
            strokeColor: glyph.bars >= 2 ? glyph.color : glyph.ghost
            PathAngleArc { centerX: 12; centerY: 19; radiusX: 10; radiusY: 10; startAngle: 228; sweepAngle: 84 }
        }
        ShapePath {
            fillColor: "transparent"
            strokeWidth: 2.5; capStyle: ShapePath.RoundCap
            strokeColor: glyph.bars >= 3 ? glyph.color : glyph.ghost
            PathAngleArc { centerX: 12; centerY: 19; radiusX: 14.5; radiusY: 14.5; startAngle: 228; sweepAngle: 84 }
        }
        // Offline slash
        ShapePath {
            fillColor: "transparent"
            strokeWidth: 2.5; capStyle: ShapePath.RoundCap
            strokeColor: glyph.online ? "transparent" : Theme.critical
            startX: 20; startY: 3
            PathLine { x: 4; y: 21 }
        }
    }
}
