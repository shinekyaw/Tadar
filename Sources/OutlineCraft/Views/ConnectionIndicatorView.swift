import SwiftUI

/// The Tadar suspension-bridge logo mark for use on navy headers and dark tiles.
/// Geometry mirrors `design/logo-kit/svg/tadar-symbol-small-reversed.svg`.
struct OutlineLogoMark: View {
    var size: CGFloat = 34

    var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 256.0
            context.scaleBy(x: scale, y: scale)

            // White towers
            context.fill(Path(CGRect(x: 48, y: 32, width: 32, height: 184)), with: .color(.white))
            context.fill(Path(CGRect(x: 176, y: 32, width: 32, height: 184)), with: .color(.white))

            // Electric blue cable (only blue part per design guidelines)
            var cable = Path()
            cable.move(to: CGPoint(x: 28, y: 173))
            cable.addQuadCurve(to: CGPoint(x: 64, y: 80), control: CGPoint(x: 50, y: 143))
            cable.addQuadCurve(to: CGPoint(x: 192, y: 80), control: CGPoint(x: 128, y: 180))
            cable.addQuadCurve(to: CGPoint(x: 228, y: 173), control: CGPoint(x: 206, y: 143))
            context.stroke(
                cable,
                with: .color(OutlineTheme.brandBlue),
                style: StrokeStyle(lineWidth: 28, lineJoin: .round)
            )

            // White deck
            context.fill(Path(CGRect(x: 16, y: 160, width: 224, height: 32)), with: .color(.white))
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Tadar logo")
    }
}
