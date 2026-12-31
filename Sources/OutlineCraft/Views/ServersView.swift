import SwiftUI

@MainActor
private final class ServersViewState: ObservableObject {
    @Published var pickedID: UUID?
}

/// Main Servers view matching the Tadar Android redesign:
/// rounded-bottom navy hero header with the bridge illustration, server cards, and domains summary.
struct ServersView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var ui = ServersViewState()

    private var isBusy: Bool {
        switch store.connectionState {
        case .connected, .connecting, .reconnecting, .disconnecting:
            return true
        case .disconnected, .error:
            return false
        }
    }

    /// While a tunnel is active the hero header belongs to it; otherwise to the picked server.
    private var currentServer: ServerConfig? {
        if isBusy, let active = store.activeServer {
            return active
        }
        if let pickedID = ui.pickedID, let found = store.servers.first(where: { $0.id == pickedID }) {
            return found
        }
        if let last = store.lastServerID, let found = store.servers.first(where: { $0.id == last }) {
            return found
        }
        return store.servers.first
    }

    private var heroState: ConnectionState {
        guard let server = currentServer else { return .disconnected }
        if isBusy && server.id == store.activeServerID {
            return store.connectionState
        }
        if store.serverErrors[server.id] != nil {
            return .error
        }
        return .disconnected
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                heroHeader

                if let current = currentServer {
                    VStack(spacing: 12) {
                        ForEach(store.servers) { server in
                            ServerCardView(
                                server: server,
                                isSelected: store.servers.count > 1 && server.id == current.id,
                                onSelect: (store.servers.count > 1 && !isBusy) ? { ui.pickedID = server.id } : nil,
                                onConnect: server.id != current.id ? {
                                    ui.pickedID = server.id
                                    Task { await store.connect(to: server) }
                                } : nil
                            )
                        }

                        DomainsSummaryCard(
                            enabledDomainCount: store.enabledDomainCount,
                            modeLabel: store.engineMode.shortLabel
                        ) {
                            store.navigate(to: .domains)
                        }
                    }
                    .padding(.horizontal, OutlineTheme.gutter)
                    .padding(.vertical, 20)
                } else {
                    noServerHelp
                }
            }
        }
        .background(OutlineTheme.background(colorScheme))
    }

    // MARK: - Navy Hero Header

    private var heroHeader: some View {
        let server = currentServer
        let state = heroState
        let errorMsg = server.flatMap { store.serverErrors[$0.id] }
        let bridgeState: BridgeState = {
            if server == nil { return .empty }
            return state == .connected ? .linked : .open
        }()

        return VStack(spacing: 0) {
            // Top bar inside navy header
            HStack(spacing: 10) {
                OutlineLogoMark(size: 32)
                Text("Tadar")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    store.prefilledAccessKey = ""
                    store.showAddServerSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Add access key")
            }
            .padding(.leading, 20)
            .padding(.trailing, 10)
            .frame(height: 54)

            // Animated suspension bridge
            BridgeIllustrationView(state: bridgeState)

            // Endpoints caption row
            HStack {
                Text("This Mac")
                    .font(.system(size: 13))
                    .foregroundStyle(OutlineTheme.onHeaderMuted)
                Spacer(minLength: 16)
                Text(server?.name ?? "No server yet")
                    .font(.system(size: 13))
                    .foregroundStyle(OutlineTheme.onHeaderMuted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)

            // Status headline, subtitle, live stats, and primary CTA
            VStack(alignment: .leading, spacing: 6) {
                Text(server == nil ? "Add a server to get started" : state.displayLabel)
                    .font(.system(size: 27, weight: .bold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)

                statusSubtitle(server: server, state: state, error: errorMsg)

                if state == .connected {
                    sessionStatsRow
                }

                if state == .connected, let warning = store.status.proxyWarning, !warning.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(OutlineTheme.orangeWarning)
                            .padding(.top, 1)
                        Text(warning)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(OutlineTheme.orangeWarning.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.top, 4)
                }

                if state == .connecting || state == .reconnecting || state == .disconnecting {
                    ProgressView(value: min(max(store.connectionProgress, 0.08), 1.0), total: 1.0)
                        .progressViewStyle(.linear)
                        .tint(OutlineTheme.cable)
                        .padding(.top, 6)
                }

                Spacer().frame(height: 8)

                heroActionButton(server: server, state: state)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 24)
        }
        .background(
            OutlineTheme.header(colorScheme),
            in: UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: OutlineTheme.headerRadius,
                bottomTrailingRadius: OutlineTheme.headerRadius,
                topTrailingRadius: 0,
                style: .continuous
            )
        )
    }

    @ViewBuilder
    private func statusSubtitle(server: ServerConfig?, state: ConnectionState, error: String?) -> some View {
        let domainWord = store.enabledDomainCount == 1 ? "domain goes" : "domains go"
        let text: String = {
            guard let server else {
                return "Paste an Outline access key (ss:// or ssconf://)"
            }
            switch state {
            case .connected:
                return "\(store.enabledDomainCount) \(domainWord) through \(server.name)"
            case .error:
                return error ?? "The connection failed."
            case .disconnected:
                return "\(server.name) is ready to connect"
            case .connecting, .reconnecting, .disconnecting:
                return store.connectionStageLabel.isEmpty ? state.displayLabel : store.connectionStageLabel
            }
        }()

        if state == .error, let server, let error {
            Button {
                store.presentError(
                    title: "Connection Error",
                    message: "\(server.name) (\(server.addressDisplay))\n\n\(error)",
                    serverID: server.id
                )
            } label: {
                Text(text)
                    .font(.system(size: 14.5))
                    .foregroundStyle(OutlineTheme.onHeader)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            .help("Click to view full error details")
        } else {
            Text(text)
                .font(.system(size: 14.5))
                .foregroundStyle(OutlineTheme.onHeader)
                .lineLimit(2)
        }
    }

    private var sessionStatsRow: some View {
        let since = store.connectedAtDate ?? Date()
        return TimelineView(.periodic(from: since, by: 1.0)) { context in
            let elapsed = DurationFormatter.format(seconds: max(0, Int(context.date.timeIntervalSince(since))))
            let down = "↓ \(ByteFormatter.format(store.status.stats.bytesDown))"
            let up = "↑ \(ByteFormatter.format(store.status.stats.bytesUp))"
            let parts: [String] = {
                var list = [elapsed, down, up]
                if let ms = store.status.latencyMs, ms > 0 {
                    list.append("\(ms) ms")
                }
                return list
            }()
            Text(parts.joined(separator: "  ·  "))
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(OutlineTheme.onHeaderMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }

    @ViewBuilder
    private func heroActionButton(server: ServerConfig?, state: ConnectionState) -> some View {
        if let server {
            switch state {
            case .connected, .reconnecting:
                TadarSecondaryButton(
                    title: "Disconnect",
                    contentColor: .white,
                    borderColor: OutlineTheme.onHeaderBorder
                ) {
                    Task { await store.disconnect() }
                }
            case .connecting:
                TadarSecondaryButton(
                    title: "Cancel",
                    contentColor: .white,
                    borderColor: OutlineTheme.onHeaderBorder
                ) {
                    Task { await store.disconnect() }
                }
            case .disconnecting:
                TadarSecondaryButton(
                    title: "Disconnecting",
                    enabled: false,
                    contentColor: OutlineTheme.onHeaderMuted,
                    borderColor: OutlineTheme.onHeaderBorder
                ) {}
            case .disconnected, .error:
                TadarPrimaryButton(title: "Connect") {
                    Task { await store.connect(to: server) }
                }
            }
        } else {
            TadarPrimaryButton(title: "Add access key") {
                store.prefilledAccessKey = ""
                store.showAddServerSheet = true
            }
        }
    }

    // MARK: - Empty Help Footer

    private var noServerHelp: some View {
        VStack(spacing: 8) {
            Text("Need a server?")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
            Text("Visit [getoutline.org](https://getoutline.org/) to learn how to get started.")
                .font(.system(size: 14.5))
                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                .tint(OutlineTheme.accent(colorScheme))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 52)
    }
}

// MARK: - Server Card

struct ServerCardView: View {
    let server: ServerConfig
    let isSelected: Bool
    let onSelect: (() -> Void)?
    let onConnect: (() -> Void)?
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    private var tagsText: String {
        var parts = [server.method]
        if server.hasPrefix { parts.append("Prefix") }
        if server.isDynamic { parts.append("Dynamic") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        TadarCard(
            borderColor: isSelected ? OutlineTheme.accent(colorScheme) : nil,
            onClick: onSelect
        ) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(server.name)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                        .lineLimit(2)

                    Text(server.addressDisplay)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                        .lineLimit(1)

                    Text(tagsText)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                ServerMenu(server: server, onConnect: onConnect)
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .padding(.vertical, 14)
        }
    }
}

/// Overflow menu for a server card.
struct ServerMenu: View {
    let server: ServerConfig
    var onConnect: (() -> Void)? = nil
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Menu {
            if let onConnect {
                Button("Connect", action: onConnect)
            }
            Button("Rename") {
                store.serverToRename = server
            }
            Button("Server info") {
                store.serverToInspect = server
            }
            Divider()
            Button("Forget server", role: .destructive) {
                Task { await store.removeServer(server) }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                .frame(width: 30, height: 30)
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 30)
        .help("\(server.name) server options")
    }
}

// MARK: - Domains Summary Card

private struct DomainsSummaryCard: View {
    let enabledDomainCount: Int
    let modeLabel: String
    let onClick: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private var title: String {
        switch enabledDomainCount {
        case 0:  return "No VPN domains configured"
        case 1:  return "1 domain routed through VPN"
        default: return "\(enabledDomainCount) domains routed through VPN"
        }
    }

    var body: some View {
        TadarCard(onClick: onClick) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 16.5, weight: .medium))
                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                    Text("\(modeLabel). Other traffic connects directly.")
                        .font(.system(size: 13.5))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                        .lineSpacing(2)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
    }
}
