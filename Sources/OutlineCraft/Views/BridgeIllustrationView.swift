import SwiftUI

enum BridgeState: Equatable {
    /// No server yet: the far tower is only sketched.
    case empty
    /// Server saved but not connected: the deck has a gap.
    case open
    /// Connected: lit, with animated traffic on the deck.
    case linked
}

/// Faithful SwiftUI Canvas port of Android's `BridgeIllustration` (`Bridge.kt`).
struct BridgeIllustrationView: View {
    let state: BridgeState

    // Design's 390x190 coordinate space.
    private static let W: CGFloat = 390
    private static let H: CGFloat = 190
    private static let deckY: CGFloat = 140

    // Side cable heights, every 6 units from x = -2 to the tower at x = 118.
    private static let sideHeights: [CGFloat] = [
        134, 133.6, 132.1, 130.1, 127.5, 124.4, 120.9, 117, 112.7, 108.1, 103.2,
        97.9, 92.4, 86.5, 80.4, 74, 67.3, 60.3, 53.1, 45.7, 38
    ]

    // Main span heights, every 7.7 units from a tower to mid-span.
    private static let spanHeights: [CGFloat] = [
        38, 52.1, 64.6, 75.7, 85.4, 93.5, 100.2, 105.3, 109, 111.3, 112
    ]

    private static let muted     = Color(red: 0x5C/255, green: 0x72/255, blue: 0x96/255) // #5C7296
    private static let faint     = Color(red: 0x42/255, green: 0x52/255, blue: 0x6E/255) // #42526E
    private static let ghost     = Color(red: 0x7F/255, green: 0x8F/255, blue: 0xAA/255) // #7F8FAA
    private static let litHanger = Color(red: 0x6E/255, green: 0x9B/255, blue: 0xE0/255) // #6E9BE0

    private var accessibilityText: String {
        switch state {
        case .empty:  return "A bridge with its far tower missing"
        case .open:   return "A bridge with a gap in the middle"
        case .linked: return "A complete bridge carrying traffic"
        }
    }

    var body: some View {
        // Only the connected bridge animates, so empty/open cost no frames.
        Group {
            if state == .linked {
                TimelineView(.animation) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                        .truncatingRemainder(dividingBy: 1.1) / 1.1
                    let phase = CGFloat((1.0 - t) * 39.0)
                    canvas(phase: phase)
                }
            } else {
                canvas(phase: 0)
            }
        }
        .aspectRatio(Self.W / Self.H, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(accessibilityText)
    }

    private func canvas(phase: CGFloat) -> some View {
        Canvas { context, size in
            let s = size.width / Self.W
            context.scaleBy(x: s, y: s)
            drawBridge(in: &context, state: state, phase: phase)
        }
    }

    private func drawBridge(in context: inout GraphicsContext, state: BridgeState, phase: CGFloat) {
        let linked = state == .linked
        let empty = state == .empty
        let hanger = linked ? Self.litHanger : Self.faint
        let cable = linked ? OutlineTheme.cable : Self.muted
        let cableStyle = StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
        let sketchStyle = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [3, 7])

        // Vertical hangers
        for i in 0...8 {
            let x = 10 + CGFloat(i) * 12
            let y = Self.sideHeights[2 + i * 2]
            strokeLine(&context, hanger, x, y, x, 136, width: 1.5)
            if !empty {
                strokeLine(&context, hanger, Self.W - x, y, Self.W - x, 136, width: 1.5)
            }
        }
        if !empty {
            for i in 0...11 {
                let x = 129 + CGFloat(i) * 12
                let overGap = x > 156 && x < 234
                if linked || !overGap {
                    strokeLine(&context, hanger, x, Self.spanHeight(at: x), x, 136, width: 1.5)
                }
            }
        }

        // Cables
        context.stroke(Self.sidePath(mirrored: false), with: .color(cable), style: cableStyle)
        context.stroke(Self.spanPath(), with: .color(cable), style: empty ? sketchStyle : cableStyle)
        context.stroke(Self.sidePath(mirrored: true), with: .color(cable), style: empty ? sketchStyle : cableStyle)

        // Towers
        strokeLine(&context, .white, 118, 20, 118, 168, width: 9)
        if empty {
            strokeLine(&context, Self.ghost, 267.5, 20, 267.5, 168, width: 1.5, dashed: true)
            strokeLine(&context, Self.ghost, 276.5, 20, 276.5, 168, width: 1.5, dashed: true)
            strokeLine(&context, Self.ghost, 267.5, 20, 276.5, 20, width: 1.5, dashed: true)
        } else {
            strokeLine(&context, .white, 272, 20, 272, 168, width: 9)
        }

        // Deck, traffic, and lamps
        switch state {
        case .empty:
            strokeLine(&context, .white, 0, Self.deckY, 150, Self.deckY, width: 9)
            strokeLine(&context, Self.ghost, 158, Self.deckY, Self.W, Self.deckY, width: 1.5, dashed: true)
        case .open:
            strokeLine(&context, .white, 0, Self.deckY, 164, Self.deckY, width: 9)
            strokeLine(&context, .white, 226, Self.deckY, Self.W, Self.deckY, width: 9)
            strokeLine(&context, Self.ghost, 172, Self.deckY, 220, Self.deckY, width: 1.5, dashed: true)
        case .linked:
            strokeLine(&context, .white, 0, Self.deckY, Self.W, Self.deckY, width: 9)

            var traffic = Path()
            traffic.move(to: CGPoint(x: 0, y: Self.deckY))
            traffic.addLine(to: CGPoint(x: Self.W, y: Self.deckY))
            context.stroke(
                traffic,
                with: .color(OutlineTheme.primary),
                style: StrokeStyle(lineWidth: 3, dash: [14, 25], dashPhase: -phase)
            )

            fillCircle(&context, OutlineTheme.lamp, center: CGPoint(x: 118, y: 16), radius: 5)
            fillCircle(&context, OutlineTheme.lamp, center: CGPoint(x: 272, y: 16), radius: 5)
            for i in 0...12 {
                fillCircle(&context, OutlineTheme.lamp, center: CGPoint(x: 21 + CGFloat(i) * 29, y: 129), radius: 2.5)
            }
        }

        // Water ripples under towers
        let water = linked ? OutlineTheme.lamp.opacity(0.55) : Self.faint
        let towers: [CGFloat] = empty ? [118] : [118, 272]
        for x in towers {
            strokeLine(&context, water, x - 14, 176, x + 14, 176, width: 2, cap: .round)
            strokeLine(&context, water, x - 8, 184, x + 8, 184, width: 2, cap: .round)
        }
    }

    private func strokeLine(
        _ context: inout GraphicsContext,
        _ color: Color,
        _ x1: CGFloat,
        _ y1: CGFloat,
        _ x2: CGFloat,
        _ y2: CGFloat,
        width: CGFloat,
        dashed: Bool = false,
        cap: CGLineCap = .butt
    ) {
        var path = Path()
        path.move(to: CGPoint(x: x1, y: y1))
        path.addLine(to: CGPoint(x: x2, y: y2))
        let style = dashed
            ? StrokeStyle(lineWidth: width, lineCap: cap, dash: [4, 5])
            : StrokeStyle(lineWidth: width, lineCap: cap)
        context.stroke(path, with: .color(color), style: style)
    }

    private func fillCircle(
        _ context: inout GraphicsContext,
        _ color: Color,
        center: CGPoint,
        radius: CGFloat
    ) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: rect), with: .color(color))
    }

    private static func sidePath(mirrored: Bool) -> Path {
        var path = Path()
        for (i, y) in sideHeights.enumerated() {
            let x = -2 + CGFloat(i) * 6
            let px = mirrored ? W - x : x
            if i == 0 {
                path.move(to: CGPoint(x: px, y: y))
            } else {
                path.addLine(to: CGPoint(x: px, y: y))
            }
        }
        return path
    }

    private static func spanPath() -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 118, y: spanHeights[0]))
        for i in 1..<spanHeights.count {
            path.addLine(to: CGPoint(x: 118 + CGFloat(i) * 7.7, y: spanHeights[i]))
        }
        for i in stride(from: spanHeights.count - 2, through: 0, by: -1) {
            path.addLine(to: CGPoint(x: 272 - CGFloat(i) * 7.7, y: spanHeights[i]))
        }
        return path
    }

    private static func spanHeight(at x: CGFloat) -> CGFloat {
        let t = (77 - abs(x - 195)) / 7.7
        let i = min(max(Int(t), 0), spanHeights.count - 2)
        return spanHeights[i] + (spanHeights[i + 1] - spanHeights[i]) * (t - CGFloat(i))
    }
}
