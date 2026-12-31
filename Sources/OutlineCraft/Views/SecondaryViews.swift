import SwiftUI
import AppKit

private var appVersion: String {
    Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
}

/// Settings screen matching the Tadar Android redesign, plus macOS split-tunnel engine controls.
struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    private var isEngineLocked: Bool {
        store.connectionState == .connected || store.connectionState == .connecting
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Settings")
                    .font(.system(size: 27, weight: .bold))
                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                    .padding(.horizontal, 4)
                    .padding(.top, 16)

                // Appearance theme picker cards
                VStack(alignment: .leading, spacing: 12) {
                    Text("Appearance")
                        .font(.system(size: 16.5, weight: .medium))
                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                        .padding(.horizontal, 4)

                    HStack(spacing: 10) {
                        ForEach(AppearancePreference.allCases) { option in
                            ThemeOptionCard(
                                option: option,
                                selected: store.appearance == option
                            ) {
                                store.setAppearance(option)
                            }
                        }
                    }
                }

                // macOS Split-tunnel engine section
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Split-tunnel engine")
                            .font(.system(size: 16.5, weight: .medium))
                            .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                        Spacer()
                        if isEngineLocked {
                            Text("Reconnect to switch")
                                .font(.system(size: 12))
                                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                        }
                    }
                    .padding(.horizontal, 4)

                    TadarCard {
                        ForEach(Array(EngineMode.allCases.enumerated()), id: \.element.id) { index, mode in
                            if index > 0 {
                                Rectangle()
                                    .fill(OutlineTheme.hairline(colorScheme))
                                    .frame(height: 1)
                            }
                            engineModeRow(mode)
                        }

                        if store.engineMode == .pac {
                            Rectangle()
                                .fill(OutlineTheme.hairline(colorScheme))
                                .frame(height: 1)

                            HStack(spacing: 12) {
                                Text("Auto-apply macOS System Proxy (PAC)")
                                    .font(.system(size: 14))
                                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                                Spacer()
                                TadarSwitch(
                                    checked: store.applySystemProxy,
                                    label: "Auto-apply macOS System Proxy"
                                ) {
                                    store.setApplySystemProxy(!store.applySystemProxy)
                                }
                            }
                            .padding(.leading, 16)
                            .padding(.trailing, 8)
                            .padding(.vertical, 10)
                        }
                    }
                }

                // Diagnostics & About links card
                TadarCard {
                    settingsRow(
                        icon: "waveform.path.ecg",
                        title: "Diagnostics",
                        value: store.connectionState.displayLabel
                    ) {
                        store.navigate(to: .diagnostics)
                    }
                    Rectangle()
                        .fill(OutlineTheme.hairline(colorScheme))
                        .frame(height: 1)
                    settingsRow(
                        icon: "info.circle",
                        title: "About",
                        value: "Version \(appVersion)"
                    ) {
                        store.navigate(to: .about)
                    }
                }
            }
            .padding(.horizontal, OutlineTheme.gutter)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(OutlineTheme.background(colorScheme))
    }

    private func engineModeRow(_ mode: EngineMode) -> some View {
        let selected = store.engineMode == mode
        return Button {
            store.setEngineMode(mode)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 17))
                    .foregroundStyle(selected ? OutlineTheme.accent(colorScheme) : OutlineTheme.textSecondary(colorScheme))
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    Text(mode.title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                    Text(mode.description)
                        .font(.system(size: 12.5))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isEngineLocked)
        .opacity(isEngineLocked && !selected ? 0.55 : 1.0)
    }

    private func settingsRow(icon: String, title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(OutlineTheme.accent(colorScheme))
                    .frame(width: 22)
                Text(title)
                    .font(.system(size: 16))
                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                Spacer()
                Text(value)
                    .font(.system(size: 14))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
            }
            .padding(.leading, 16)
            .padding(.trailing, 14)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct ThemeOptionCard: View {
    let option: AppearancePreference
    let selected: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: OutlineTheme.cardRadius, style: .continuous)
        let previewShape = RoundedRectangle(cornerRadius: 12, style: .continuous)

        Button(action: action) {
            VStack(spacing: 10) {
                ZStack {
                    ThemePreviewMockup(dark: option == .dark)
                    if option == .system {
                        ThemePreviewMockup(dark: true)
                            .clipShape(LowerRightTriangle())
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 86)
                .clipShape(previewShape)

                Text(option.title)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(selected ? OutlineTheme.accent(colorScheme) : OutlineTheme.textPrimary(colorScheme))
            }
            .padding(.horizontal, 6)
            .padding(.top, 6)
            .padding(.bottom, 10)
            .background(OutlineTheme.cardBackground(colorScheme), in: shape)
            .overlay(
                shape.stroke(selected ? OutlineTheme.accent(colorScheme) : OutlineTheme.hairline(colorScheme), lineWidth: 2)
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}

private struct LowerRightTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct ThemePreviewMockup: View {
    let dark: Bool

    var body: some View {
        let bg = dark ? OutlineTheme.darkBg : OutlineTheme.lightBg
        let hdr = dark ? OutlineTheme.headerDark : OutlineTheme.headerLight
        let card = dark ? OutlineTheme.darkCard : OutlineTheme.lightCard

        VStack(spacing: 8) {
            Rectangle()
                .fill(hdr)
                .frame(height: 36)
            ForEach(0..<2, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(card)
                    .frame(height: 20)
                    .padding(.horizontal, 10)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(bg)
    }
}

/// Live diagnostics and dark navy redacted log console matching Android's `DiagnosticsScreen`.
struct DiagnosticsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 0) {
            BackHeader(title: "Diagnostics") {
                store.navigate(to: .settings)
            }

            ScrollView {
                VStack(spacing: 16) {
                    // Runtime status card
                    TadarCard {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Runtime status")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                            Text(store.connectionState.displayLabel)
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                                .padding(.top, 4)
                                .padding(.bottom, 14)

                            diagRow("Engine", store.status.mode.title)
                            diagRow("Active domains", "\(store.enabledDomainCount) configured")
                            diagRow(
                                "Upload / Download",
                                "\(ByteFormatter.format(store.status.stats.bytesUp)) / \(ByteFormatter.format(store.status.stats.bytesDown))"
                            )
                            diagRow(
                                "Connections",
                                "\(store.status.stats.activeConns) active (total \(store.status.stats.totalConns))"
                            )
                            if let sp = store.status.socksPort { diagRow("SOCKS5 proxy", "127.0.0.1:\(sp)") }
                            if let hp = store.status.httpPort { diagRow("HTTP proxy", "127.0.0.1:\(hp)") }
                            if let url = store.status.pacUrl { diagRow("PAC endpoint", url) }
                            if let dp = store.status.dnsPort { diagRow("Split DNS", "127.0.0.1:\(dp)") }
                            if let iface = store.status.utunInterface, !iface.isEmpty { diagRow("utun interface", iface) }
                            diagRow("Fake-IP entries", "\(store.status.fakeIpMappings)")
                            if let ms = store.status.latencyMs, ms > 0 { diagRow("Tunnel latency", "\(ms) ms") }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 16)
                        .padding(.bottom, 4)
                    }

                    // Dark navy connection log card
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Connection log")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(.white)
                                Text("Redacted")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(OutlineTheme.onHeaderMuted)
                            }
                            Spacer()
                            Button("Copy") {
                                let text = store.logs.map { "[\($0.level.uppercased())] \($0.message)" }.joined(separator: "\n")
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(text, forType: .string)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(OutlineTheme.darkAccent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)

                            Button("Clear") {
                                store.clearLogs()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                        }

                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                if store.logs.isEmpty {
                                    Text("No log events yet.")
                                        .font(.system(size: 12.5, design: .monospaced))
                                        .foregroundStyle(OutlineTheme.onHeaderMuted)
                                        .padding(.top, 6)
                                } else {
                                    ForEach(store.logs) { entry in
                                        HStack(alignment: .top, spacing: 8) {
                                            Text(entry.level.uppercased())
                                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                                .foregroundStyle(levelColor(entry.level))
                                                .frame(width: 44, alignment: .leading)
                                            Text(entry.message)
                                                .font(.system(size: 12, design: .monospaced))
                                                .foregroundStyle(.white)
                                                .textSelection(.enabled)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(minHeight: 220, maxHeight: 360)
                    }
                    .padding(16)
                    .background(
                        OutlineTheme.header(colorScheme),
                        in: RoundedRectangle(cornerRadius: OutlineTheme.cardRadius, style: .continuous)
                    )
                }
                .padding(.horizontal, OutlineTheme.gutter)
                .padding(.top, 6)
                .padding(.bottom, 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(OutlineTheme.background(colorScheme))
    }

    private func diagRow(_ label: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(OutlineTheme.hairline(colorScheme))
                .frame(height: 1)
            HStack(alignment: .center, spacing: 12) {
                Text(label)
                    .font(.system(size: 13.5))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                Spacer(minLength: 8)
                Text(value)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }
            .padding(.vertical, 12)
        }
    }

    private func levelColor(_ level: String) -> Color {
        switch level.lowercased() {
        case "error": return OutlineTheme.darkError
        case "warn":  return OutlineTheme.orangeWarning
        default:      return OutlineTheme.darkAccent
        }
    }
}

/// About screen matching Android's `AboutScreen`.
struct AboutView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    private let notes = [
        "Raw access keys are encrypted at rest in the macOS Keychain.",
        "Default split tunneling runs via System Auto-Proxy (PAC) and local Outline HTTP/SOCKS5 proxies without admin privileges.",
        "Kernel-level utun mode routes only synthetic Fake-IP ranges (198.18.0.0/15, fd00:198:18::/64) using /etc/resolver to avoid shared-CDN IP collisions and DNS leaks.",
        "Non-matching domains bypass the tunnel and connect directly via your network's upstream DNS."
    ]

    var body: some View {
        VStack(spacing: 0) {
            BackHeader(title: "About") {
                store.navigate(to: .settings)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 16) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(OutlineTheme.headerLight)
                                .frame(width: 72, height: 72)
                            OutlineLogoMark(size: 46)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Tadar")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                            Text("Version \(appVersion) for macOS")
                                .font(.system(size: 14))
                                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                        }
                    }

                    Text("A native macOS Outline VPN client with domain-based split tunneling, powered by the official Outline SDK (golang.getoutline.org/sdk) and go-tun2socks.")
                        .font(.system(size: 15))
                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)

                    TadarCard {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Security & Architecture")
                                .font(.system(size: 16.5, weight: .medium))
                                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                                .padding(.bottom, 12)

                            ForEach(notes, id: \.self) { line in
                                Rectangle()
                                    .fill(OutlineTheme.hairline(colorScheme))
                                    .frame(height: 1)
                                Text(line)
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                                    .lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.vertical, 12)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 16)
                        .padding(.bottom, 4)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(OutlineTheme.background(colorScheme))
    }
}
