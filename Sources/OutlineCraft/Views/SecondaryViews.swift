import SwiftUI
import AppKit

/// Appearance settings view matching Outline's `appearance_view` (System / Light / Dark).
struct AppearanceView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(AppearancePreference.allCases.enumerated()), id: \.element.id) { idx, option in
                    Button {
                        store.setAppearance(option)
                    } label: {
                        HStack {
                            Text(option.title)
                                .font(OutlineTheme.bodyFont(size: 14, weight: .medium))
                                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                            Spacer()
                            if store.appearance == option {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(OutlineTheme.primary)
                                    .font(.system(size: 14, weight: .semibold))
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if idx < AppearancePreference.allCases.count - 1 {
                        Divider()
                            .background(OutlineTheme.hairline(colorScheme))
                            .padding(.leading, 18)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius)
                    .fill(OutlineTheme.cardBackground(colorScheme))
                    .overlay(
                        RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius)
                            .stroke(OutlineTheme.hairline(colorScheme), lineWidth: 1)
                    )
            )
            .padding(OutlineTheme.gutter)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(OutlineTheme.background(colorScheme))
    }
}

/// Live diagnostics, active ports/interfaces, traffic counters, and sanitized logs.
struct DiagnosticsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 14) {
            // Runtime summary card
            VStack(alignment: .leading, spacing: 8) {
                Text("Runtime status")
                    .font(OutlineTheme.bodyFont(size: 14, weight: .semibold))
                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))

                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    diagRow("State", store.connectionState.displayLabel)
                    diagRow("Engine mode", store.status.mode.title)
                    diagRow("Active domains", "\(store.enabledDomainCount) configured")
                    diagRow("Upload / Download", "\(ByteFormatter.format(store.status.stats.bytesUp)) / \(ByteFormatter.format(store.status.stats.bytesDown))")
                    diagRow("Active connections", "\(store.status.stats.activeConns) (total \(store.status.stats.totalConns))")
                    if let sp = store.status.socksPort { diagRow("SOCKS5 proxy", "127.0.0.1:\(sp)") }
                    if let hp = store.status.httpPort { diagRow("HTTP proxy", "127.0.0.1:\(hp)") }
                    if let url = store.status.pacUrl { diagRow("PAC endpoint", url) }
                    if let dp = store.status.dnsPort { diagRow("Split DNS", "127.0.0.1:\(dp)") }
                    if let iface = store.status.utunInterface, !iface.isEmpty { diagRow("utun interface", iface) }
                    diagRow("Fake-IP entries", "\(store.status.fakeIpMappings)")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius)
                    .fill(OutlineTheme.cardBackground(colorScheme))
                    .overlay(
                        RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius)
                            .stroke(OutlineTheme.hairline(colorScheme), lineWidth: 1)
                    )
            )

            // Log console card
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Connection log (credentials redacted)")
                        .font(OutlineTheme.bodyFont(size: 13.5, weight: .semibold))
                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                    Spacer()
                    Button("Copy") {
                        let text = store.logs.map { "[\($0.level.uppercased())] \($0.message)" }.joined(separator: "\n")
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    }
                    .buttonStyle(.link)
                    .tint(OutlineTheme.primary)

                    Button("Clear") {
                        store.clearLogs()
                    }
                    .buttonStyle(.link)
                    .tint(OutlineTheme.textSecondary(colorScheme))
                }

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        if store.logs.isEmpty {
                            Text("No log events yet.")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                                .padding(.vertical, 8)
                        } else {
                            ForEach(store.logs) { entry in
                                HStack(alignment: .top, spacing: 8) {
                                    Text(entry.level.uppercased())
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .foregroundStyle(levelColor(entry.level))
                                        .frame(width: 40, alignment: .leading)
                                    Text(entry.message)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(OutlineTheme.inputBackground(colorScheme))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(OutlineTheme.hairline(colorScheme), lineWidth: 1)
                        )
                )
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius)
                    .fill(OutlineTheme.cardBackground(colorScheme))
                    .overlay(
                        RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius)
                            .stroke(OutlineTheme.hairline(colorScheme), lineWidth: 1)
                    )
            )
        }
        .padding(OutlineTheme.gutter)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(OutlineTheme.background(colorScheme))
    }

    private func diagRow(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
            Text(value)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                .textSelection(.enabled)
        }
    }

    private func levelColor(_ level: String) -> Color {
        switch level.lowercased() {
        case "error": return OutlineTheme.error(colorScheme)
        case "warn":  return .orange
        default:      return OutlineTheme.primary
        }
    }
}

/// About view inspired by Outline's `about_view`.
struct AboutView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(OutlineTheme.headerBackground)
                            .frame(width: 52, height: 52)
                        OutlineLogoMark(size: 34)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tadar")
                            .font(OutlineTheme.brandFont(size: 20, weight: .semibold))
                            .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                        Text("Version 1.0.0 • Native macOS")
                            .font(OutlineTheme.bodyFont(size: 12.5))
                            .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                    }
                }

                Text("A native macOS Outline VPN client replicating the minimal Outline experience while adding domain-based split tunneling powered by the official Outline SDK (`golang.getoutline.org/sdk`) and `go-tun2socks`.")
                    .font(OutlineTheme.bodyFont(size: 13.5))
                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Architecture & Distribution Notes")
                        .font(OutlineTheme.bodyFont(size: 13, weight: .semibold))
                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                    Text("• Credentials are encrypted in the macOS Keychain.\n• Default split tunneling runs via System Auto-Proxy (PAC) and local Outline HTTP/SOCKS5 proxies without admin privileges.\n• Kernel-level utun mode routes only Fake-IP ranges (198.18.0.0/15, fd00:198:18::/64) using /etc/resolver to avoid shared-CDN collisions and DNS leaks.\n• An NEPacketTunnelProvider System Extension blueprint is included under NetworkExtension/ for Developer ID signing when Xcode and Apple Developer entitlements are available.")
                        .font(OutlineTheme.bodyFont(size: 12))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(3)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius)
                        .fill(OutlineTheme.cardBackground(colorScheme))
                        .overlay(
                            RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius)
                                .stroke(OutlineTheme.hairline(colorScheme), lineWidth: 1)
                        )
                )
            }
            .padding(20)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(OutlineTheme.background(colorScheme))
    }
}
