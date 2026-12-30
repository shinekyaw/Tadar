import SwiftUI

final class PulseState: ObservableObject {
    @Published var phase: CGFloat = 0
    @Published var rotation: Double = 0
}

/// Replicates Outline's iconic 3-concentric-circle connection indicator
/// (`client/web/views/servers_view/server_connection_indicator/index.ts`).
struct ConnectionIndicatorView: View {
    let state: ConnectionState
    var size: CGFloat = 56
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var pulse = PulseState()

    private var isConnected: Bool {
        state == .connected || state == .reconnecting
    }

    private var isAnimating: Bool {
        state == .connecting || state == .reconnecting || state == .disconnecting
    }

    private var outerColor: Color {
        if isConnected {
            return OutlineTheme.primaryLight.opacity(colorScheme == .dark ? 0.25 : 0.95)
        }
        return colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07)
    }

    private var middleColor: Color {
        if isConnected {
            return OutlineTheme.primaryMedium.opacity(colorScheme == .dark ? 0.45 : 0.85)
        }
        return colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.12)
    }

    private var innerColor: Color {
        if isConnected {
            return OutlineTheme.primary
        }
        if state == .error {
            return OutlineTheme.error(colorScheme).opacity(0.85)
        }
        return colorScheme == .dark ? Color.white.opacity(0.28) : Color.black.opacity(0.26)
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(outerColor)
                .frame(width: size, height: size)
                .scaleEffect(isAnimating ? 0.82 + 0.18 * pulse.phase : 1.0)
                .opacity(isAnimating ? 0.55 + 0.45 * pulse.phase : 1.0)

            Circle()
                .fill(middleColor)
                .frame(width: size * 0.66, height: size * 0.66)
                .scaleEffect(isAnimating ? 0.88 + 0.12 * (1 - pulse.phase) : 1.0)

            Circle()
                .fill(innerColor)
                .frame(width: size * 0.34, height: size * 0.34)
                .shadow(color: isConnected ? OutlineTheme.primary.opacity(0.35) : .clear, radius: size * 0.08)

            if isAnimating {
                Circle()
                    .trim(from: 0, to: 0.32)
                    .stroke(
                        OutlineTheme.primary,
                        style: StrokeStyle(lineWidth: max(2.2, size * 0.055), lineCap: .round)
                    )
                    .frame(width: size * 0.92, height: size * 0.92)
                    .rotationEffect(.degrees(pulse.rotation))
            }
        }
        .frame(width: size, height: size)
        .onAppear { updateAnimation() }
        .onChange(of: state) { _, _ in updateAnimation() }
        .animation(.easeOut(duration: 0.45), value: state)
        .accessibilityLabel(state.displayLabel)
    }

    private func updateAnimation() {
        if isAnimating {
            pulse.phase = 0
            pulse.rotation = 0
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                pulse.phase = 1
            }
            withAnimation(.linear(duration: 1.05).repeatForever(autoreverses: false)) {
                pulse.rotation = 360
            }
        } else {
            withAnimation(.easeOut(duration: 0.25)) {
                pulse.phase = 0
                pulse.rotation = 0
            }
        }
    }
}

/// Minimalist concentric half-circle brand mark inspired by Outline's drawer header logo.
struct OutlineLogoMark: View {
    var size: CGFloat = 58

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.28), lineWidth: size * 0.09)
                .frame(width: size, height: size)
            Circle()
                .trim(from: 0.5, to: 1.0)
                .fill(OutlineTheme.primary)
                .rotationEffect(.degrees(-90))
                .frame(width: size * 0.68, height: size * 0.68)
            Circle()
                .fill(Color.white)
                .frame(width: size * 0.24, height: size * 0.24)
        }
    }
}
