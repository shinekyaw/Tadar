import SwiftUI

/// The connected state: one prominent panel answering "am I protected, through
/// which server, for how long", with disconnect as the obvious action.
/// Takes plain values so it can be rendered without a live session.
struct ConnectedPanel<MenuContent: View>: View {
    let serverName: String
    let serverAddress: String
    let connectedAt: Date
    let downloaded: String
    let uploaded: String
    let latencyMs: Int64?
    let warning: String?
    let onDisconnect: () -> Void
    @ViewBuilder let menu: () -> MenuContent
    @Environment(\.colorScheme) private var colorScheme

    private var accent: Color {
        warning == nil ? OutlineTheme.primary : .orange
    }

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(serverName)
                        .font(OutlineTheme.bodyFont(size: 15, weight: .semibold))
                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                        .lineLimit(1)
                    Text(serverAddress)
                        .font(OutlineTheme.bodyFont(size: 12))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                        .lineLimit(1)
                }
                Spacer()
                menu()
            }

            VStack(spacing: 12) {
                if warning == nil {
                    ConnectionIndicatorView(state: .connected, size: 132)
                } else {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(accent)
                        .frame(width: 132, height: 132)
                        .background(Circle().fill(accent.opacity(0.14)))
                        .accessibilityHidden(true)
                }

                Text(warning == nil ? "Connected" : "Connected, but not in use")
                    .font(OutlineTheme.bodyFont(size: 22, weight: .semibold))
                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))

                TimelineView(.periodic(from: connectedAt, by: 1.0)) { context in
                    Text(DurationFormatter.format(seconds: max(0, Int(context.date.timeIntervalSince(connectedAt)))))
                        .font(.system(size: 14, weight: .medium, design: .monospaced))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                }

                if let warning {
                    Text(warning)
                        .font(OutlineTheme.bodyFont(size: 12.5))
                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius))
                }
            }

            HStack(spacing: 8) {
                stat("Download", icon: "arrow.down", value: downloaded)
                stat("Upload", icon: "arrow.up", value: uploaded)
                stat("Latency", icon: "gauge.medium", value: latencyMs.map { "\($0) ms" } ?? "–")
            }

            Button(action: onDisconnect) {
                Text("Disconnect")
                    .font(OutlineTheme.bodyFont(size: 14, weight: .semibold))
                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .overlay(
                        RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius)
                            .stroke(OutlineTheme.textSecondary(colorScheme).opacity(0.6), lineWidth: 1)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .background(OutlineTheme.cardBackground(colorScheme))
        .clipShape(RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius)
                .stroke(accent.opacity(0.55), lineWidth: 1.5)
        )
    }

    private func stat(_ title: String, icon: String, value: String) -> some View {
        VStack(spacing: 4) {
            Label(title, systemImage: icon)
                .font(OutlineTheme.bodyFont(size: 11))
                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(OutlineTheme.textSecondary(colorScheme).opacity(0.10), in: RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius))
    }
}
