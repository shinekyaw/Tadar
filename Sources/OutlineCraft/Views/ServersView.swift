import SwiftUI

/// Replicates Outline's main Servers view: zero-state onboarding or stacked server cards.
struct ServersView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if store.servers.isEmpty {
                zeroStateView
            } else {
                serverListView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(OutlineTheme.background(colorScheme))
    }

    // MARK: - Zero State (exact Outline onboarding pattern)

    private var zeroStateView: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 28) {
                Button {
                    store.prefilledAccessKey = ""
                    store.showAddServerSheet = true
                } label: {
                    ConnectionIndicatorView(state: .disconnected, size: 176)
                }
                .buttonStyle(.plain)

                VStack(spacing: 8) {
                    Text("Add a server to get started")
                        .font(OutlineTheme.bodyFont(size: 20, weight: .regular))
                        .foregroundStyle(OutlineTheme.textPrimary(colorScheme))

                    Text("Paste an Outline access key (ss:// or ssconf://)")
                        .font(OutlineTheme.bodyFont(size: 13))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                }

                Button {
                    store.prefilledAccessKey = ""
                    store.showAddServerSheet = true
                } label: {
                    Text("ADD ACCESS KEY")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 6).fill(OutlineTheme.primary))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)

            Spacer()

            // Bottom hairline footer matching Outline's zero-state footer.
            VStack(spacing: 8) {
                Divider()
                    .background(OutlineTheme.hairline(colorScheme))
                Text("Need a server? Visit [getoutline.org](https://getoutline.org/) to learn how to get started.")
                    .font(OutlineTheme.bodyFont(size: 13))
                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                    .tint(OutlineTheme.primary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
            }
        }
    }

    // MARK: - Configured Servers List

    private var serverListView: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let server = connectedServer {
                    ConnectedPanel(
                        serverName: server.name,
                        serverAddress: server.addressDisplay,
                        connectedAt: store.connectedAtDate ?? Date(),
                        downloaded: ByteFormatter.format(store.status.stats.bytesDown),
                        uploaded: ByteFormatter.format(store.status.stats.bytesUp),
                        latencyMs: store.status.latencyMs.flatMap { $0 > 0 ? $0 : nil },
                        warning: store.status.proxyWarning,
                        onDisconnect: { Task { await store.disconnect() } },
                        menu: { ServerMenu(server: server) }
                    )
                }

                ForEach(store.servers.filter { $0.id != connectedServer?.id }) { server in
                    ServerCardView(server: server)
                }

                // Minimal split-tunneling summary strip linking cleanly to Domains view.
                Button {
                    store.navigate(to: .domains)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "globe")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(OutlineTheme.primary)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(splitTunnelSummaryTitle)
                                .font(OutlineTheme.bodyFont(size: 13, weight: .medium))
                                .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                            Text("\(store.engineMode.shortLabel) • Other traffic connects directly")
                                .font(OutlineTheme.bodyFont(size: 11.5))
                                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                        }

                        Spacer()

                        Text("MANAGE")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(OutlineTheme.primary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius)
                            .fill(OutlineTheme.cardBackground(colorScheme))
                            .overlay(
                                RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius)
                                    .stroke(OutlineTheme.hairline(colorScheme), lineWidth: 1)
                            )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(OutlineTheme.gutter)
            .frame(maxWidth: 540)
            .frame(maxWidth: .infinity)
        }
    }

    private var connectedServer: ServerConfig? {
        store.connectionState == .connected ? store.activeServer : nil
    }

    private var splitTunnelSummaryTitle: String {
        let count = store.enabledDomainCount
        if count == 0 {
            return "No VPN domains configured"
        } else if count == 1 {
            return "1 domain routed through VPN"
        }
        return "\(count) domains routed through VPN"
    }
}

/// Overflow menu shared by the server card and the connected panel.
struct ServerMenu: View {
    let server: ServerConfig
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Menu {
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
                .rotationEffect(.degrees(90))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 28)
        .help("Server options")
    }
}

/// Exact replica of Outline's `server-card` component.
struct ServerCardView: View {
    let server: ServerConfig
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    private var state: ConnectionState {
        store.state(for: server)
    }

    private var errorMessage: String? {
        store.serverErrors[server.id]
    }

    private var isConnectedOrConnecting: Bool {
        store.activeServerID == server.id && (store.connectionState == .connected || store.connectionState == .connecting || store.connectionState == .reconnecting)
    }

    private var actionButtonTitle: String {
        if store.activeServerID == server.id {
            switch store.connectionState {
            case .connected:     return "DISCONNECT"
            case .connecting:    return "CANCEL"
            case .disconnecting: return "DISCONNECTING"
            case .reconnecting:  return "DISCONNECT"
            default:             return "CONNECT"
            }
        }
        return "CONNECT"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Main card row: indicator | metadata | overflow menu
            HStack(alignment: .center, spacing: 14) {
                ConnectionIndicatorView(state: state, size: 54)

                VStack(alignment: .leading, spacing: 4) {
                    Text(server.name)
                        .font(OutlineTheme.bodyFont(size: 18, weight: .medium))
                        .foregroundStyle(state == .connected ? OutlineTheme.primary : OutlineTheme.textPrimary(colorScheme))
                        .lineLimit(2)

                    Text(server.addressDisplay)
                        .font(OutlineTheme.bodyFont(size: 12))
                        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        statusPill
                        if server.hasPrefix {
                            tagPill("Prefix", icon: "shield.lefthalf.filled")
                        }
                        if server.isDynamic {
                            tagPill("Dynamic", icon: "arrow.triangle.2.circlepath")
                        }
                    }
                    .padding(.top, 2)
                }

                Spacer(minLength: 4)

                ServerMenu(server: server)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)

            // Real-time progress strip while connecting / reconnecting / disconnecting
            if store.activeServerID == server.id && (state == .connecting || state == .reconnecting || state == .disconnecting) {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: state == .disconnecting ? 0.5 : min(max(store.connectionProgress, 0.08), 1.0), total: 1.0)
                        .progressViewStyle(.linear)
                        .tint(OutlineTheme.primary)
                        .scaleEffect(x: 1, y: 0.85, anchor: .center)
                        .animation(.easeInOut(duration: 0.35), value: store.connectionProgress)

                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(OutlineTheme.primary)

                        Text(store.connectionStageLabel.isEmpty ? state.displayLabel : store.connectionStageLabel)
                            .font(OutlineTheme.bodyFont(size: 11.5, weight: .medium))
                            .foregroundStyle(OutlineTheme.textPrimary(colorScheme))
                            .lineLimit(1)

                        Spacer()

                        if let started = store.connectionStartedAt, state != .disconnecting {
                            TimelineView(.periodic(from: started, by: 1.0)) { context in
                                let elapsed = max(0, Int(context.date.timeIntervalSince(started)))
                                Text("\(elapsed)s • \(Int((store.connectionProgress * 100).rounded()))%")
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }

            // Card footer strip (`#F2F2F2` light / `#253237` dark)
            HStack(spacing: 10) {
                if let err = errorMessage {
                    Button {
                        store.presentError(
                            title: "Connection Error",
                            message: "\(server.name) (\(server.addressDisplay))\n\n\(err)",
                            serverID: server.id
                        )
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(OutlineTheme.error(colorScheme))
                            Text(err)
                                .font(OutlineTheme.bodyFont(size: 11.5))
                                .foregroundStyle(OutlineTheme.error(colorScheme))
                                .lineLimit(2)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Click to view full error details")
                } else {
                    Text(footerStatusText)
                        .font(OutlineTheme.bodyFont(size: 12))
                        .foregroundStyle(state == .connected ? OutlineTheme.primary : OutlineTheme.textSecondary(colorScheme))
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    Task { await store.toggleConnection(for: server) }
                } label: {
                    Text(actionButtonTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isConnectedOrConnecting ? OutlineTheme.textPrimary(colorScheme) : OutlineTheme.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(store.activeServerID == server.id && store.connectionState == .disconnecting)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(OutlineTheme.cardFooter(colorScheme))
        }
        .background(OutlineTheme.cardBackground(colorScheme))
        .clipShape(RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: OutlineTheme.cornerRadius)
                .stroke(
                    state == .connected
                        ? OutlineTheme.primary.opacity(0.45)
                        : OutlineTheme.hairline(colorScheme),
                    lineWidth: state == .connected ? 1.5 : 1
                )
        )
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.08),
            radius: 6,
            x: 0,
            y: 2
        )
    }

    private var footerStatusText: String {
        if store.activeServerID == server.id {
            switch state {
            case .connecting:
                return "Connecting to \(server.addressDisplay)..."
            case .reconnecting:
                return "Reconnecting to \(server.addressDisplay)..."
            default:
                break
            }
        }
        return state.displayLabel
    }

    private var statusPill: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(state == .connected ? OutlineTheme.primary : OutlineTheme.textSecondary(colorScheme).opacity(0.5))
                .frame(width: 6, height: 6)
            Text(state == .connected ? store.status.mode.shortLabel : server.method)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            Capsule().fill(
                state == .connected
                    ? OutlineTheme.primary.opacity(0.14)
                    : OutlineTheme.textSecondary(colorScheme).opacity(0.10)
            )
        )
    }

    private func tagPill(_ text: String, icon: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 9.5))
            Text(text)
                .font(.system(size: 10.5, weight: .medium))
        }
        .foregroundStyle(OutlineTheme.textSecondary(colorScheme))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(OutlineTheme.textSecondary(colorScheme).opacity(0.10)))
    }
}
