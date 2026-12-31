import SwiftUI
import Combine
import Network
import AppKit

@MainActor
final class AppStore: ObservableObject {
    // Persisted configuration
    @Published var servers: [ServerConfig] = []
    @Published var domains: [DomainRule] = []
    @Published var engineMode: EngineMode = .pac
    @Published var appearance: AppearancePreference = .system
    @Published var applySystemProxy: Bool = true
    @Published var lastServerID: UUID?
    private var hasSeededDefaultDomains: Bool = false

    // Runtime state
    @Published var route: AppRoute = .servers
    @Published var showAddServerSheet: Bool = false
    @Published var prefilledAccessKey: String = ""

    @Published var activeServerID: UUID?
    @Published var connectionState: ConnectionState = .disconnected
    @Published var connectionProgress: Double = 0
    @Published var connectionStageLabel: String = ""
    @Published var connectionStartedAt: Date?
    @Published var connectedAtDate: Date?
    @Published var serverErrors: [UUID: String] = [:]
    @Published var status: BridgeStatusSnapshot = .empty
    @Published var logs: [LogEntry] = []

    private var connectionAttemptID: UUID?
    private var reconnectTask: Task<Void, Never>?
    private var reconnectAttempt = 0
    private let maxReconnectAttempts = 5
    private var userInitiatedDisconnect = true
    private var lastConnectedServerID: UUID?
    private var wasConnectedBeforeDrop = false
    private var pathMonitor: NWPathMonitor?
    private let pathMonitorQueue = DispatchQueue(label: "org.tadar.network-monitor")
    private var lastNetworkStatus: NWPath.Status?

    // UI dialogs
    @Published var serverToRename: ServerConfig?
    @Published var serverToInspect: ServerConfig?
    @Published var domainToEdit: DomainRule?
    @Published var globalBannerError: String?
    @Published var errorAlert: AppErrorAlert?

    private let backend: VPNBackend
    private let persistence = PersistenceService.shared
    private let keychain = KeychainService.shared

    var enabledDomainCount: Int {
        domains.filter(\.enabled).count
    }

    var preferredColorScheme: ColorScheme? {
        switch appearance {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }

    var activeServer: ServerConfig? {
        guard let id = activeServerID else { return nil }
        return servers.first { $0.id == id }
    }

    init(backend: VPNBackend? = nil) {
        if let backend {
            self.backend = backend
        } else if NetworkExtensionBackend.isSystemExtensionBundled {
            self.backend = NetworkExtensionBackend()
        } else {
            self.backend = OutlineBridgeClient()
        }
        loadPersistedState()
        wireBackendCallbacks()
        startNetworkMonitor()
    }

    private func startNetworkMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let status = path.status
            Task { @MainActor [weak self] in
                self?.handleNetworkPathChange(status)
            }
        }
        monitor.start(queue: pathMonitorQueue)
        pathMonitor = monitor
    }

    private func handleNetworkPathChange(_ newStatus: NWPath.Status) {
        let previous = lastNetworkStatus
        lastNetworkStatus = newStatus
        guard previous != nil, previous != newStatus else { return }

        if newStatus == .unsatisfied {
            guard !userInitiatedDisconnect,
                  activeServerID != nil,
                  (connectionState == .connected || connectionState == .connecting || connectionState == .reconnecting) else {
                return
            }
            wasConnectedBeforeDrop = true
            connectedAtDate = nil
            connectionState = .reconnecting
            connectionProgress = 0.2
            connectionStageLabel = "Network lost — waiting to reconnect..."
            appendLocalLog("warn", "Network connection lost. Waiting for connectivity to return...")
        } else if newStatus == .satisfied {
            guard !userInitiatedDisconnect,
                  wasConnectedBeforeDrop,
                  let targetID = lastConnectedServerID,
                  let server = servers.first(where: { $0.id == targetID }) else {
                return
            }
            wasConnectedBeforeDrop = false
            appendLocalLog("info", "Network restored. Reconnecting to '\(server.name)'...")
            scheduleAutoReconnect(for: server, reason: "network restored")
        }
    }

    private func wireBackendCallbacks() {
        backend.onStatusUpdate = { [weak self] snap in
            guard let self else { return }
            // The helper clears any old session before connecting and reports it as
            // "disconnected". Mid-attempt that must not forget which server we are on.
            if self.connectionAttemptID != nil && (snap.state == .disconnecting || snap.state == .disconnected) {
                return
            }
            self.status = snap
            self.connectionState = snap.state
            switch snap.state {
            case .connected:
                self.connectionProgress = 1.0
                self.connectionStageLabel = "Connected"
                self.reconnectAttempt = 0
                self.wasConnectedBeforeDrop = false
                if let epoch = snap.connectedAt, epoch > 0 {
                    self.connectedAtDate = Date(timeIntervalSince1970: TimeInterval(epoch))
                } else if self.connectedAtDate == nil {
                    self.connectedAtDate = Date()
                }
            case .reconnecting:
                self.connectedAtDate = nil
                if self.connectionStageLabel.isEmpty {
                    self.connectionStageLabel = "Reconnecting..."
                }
            case .disconnecting:
                self.connectedAtDate = nil
                self.connectionStageLabel = "Restoring network settings..."
            case .disconnected:
                let shouldReconnect = !self.userInitiatedDisconnect
                    && self.engineMode == .pac
                    && self.connectionAttemptID == nil
                    && self.reconnectTask == nil
                    && !self.wasConnectedBeforeDrop
                let prevID = self.lastConnectedServerID
                self.connectedAtDate = nil
                self.connectionProgress = 0
                self.connectionStageLabel = ""
                self.connectionStartedAt = nil
                if shouldReconnect, let prevID, let server = self.servers.first(where: { $0.id == prevID }) {
                    self.scheduleAutoReconnect(for: server, reason: "connection interrupted")
                } else if !self.wasConnectedBeforeDrop {
                    self.activeServerID = nil
                }
            case .error:
                self.connectedAtDate = nil
                self.connectionProgress = 0
                self.connectionStageLabel = ""
                self.connectionStartedAt = nil
                if let msg = snap.errorMessage, !msg.isEmpty {
                    let targetID = self.activeServerID
                    if let targetID {
                        self.serverErrors[targetID] = msg
                    }
                    // Avoid duplicate alerts if connect() is currently handling the thrown RPC error.
                    if self.connectionAttemptID == nil {
                        self.presentError(title: "VPN Error", message: msg, serverID: targetID)
                    }
                }
            default:
                break
            }
        }
        backend.onLog = { [weak self] entry in
            guard let self else { return }
            self.logs.append(entry)
            if self.logs.count > 250 {
                self.logs.removeFirst(self.logs.count - 250)
            }
            if self.connectionState == .connecting || self.connectionState == .reconnecting {
                self.updateConnectionStage(fromLog: entry.message)
            }
        }
    }

    // MARK: - Persistence

    private func loadPersistedState() {
        let saved = persistence.load()
        servers = saved.servers
        domains = saved.domains
        engineMode = saved.engineMode
        appearance = saved.appearance
        applySystemProxy = saved.applySystemProxy
        lastServerID = saved.lastServerId
        hasSeededDefaultDomains = saved.hasSeededDefaultDomains ?? false

        // Seed default Dev & AI and Social & Messaging presets once on first launch (or empty legacy state).
        if !hasSeededDefaultDomains && domains.isEmpty {
            domains = DomainPresets.defaultRules()
            hasSeededDefaultDomains = true
            saveState()
        }
    }

    private func saveState() {
        let snapshot = PersistedAppState(
            servers: servers,
            domains: domains,
            engineMode: engineMode,
            appearance: appearance,
            applySystemProxy: applySystemProxy,
            lastServerId: lastServerID,
            hasSeededDefaultDomains: hasSeededDefaultDomains
        )
        persistence.save(snapshot)
    }

    // MARK: - Navigation & Preferences

    func navigate(to target: AppRoute) {
        route = target
    }

    func setAppearance(_ pref: AppearancePreference) {
        appearance = pref
        saveState()
    }

    func setEngineMode(_ mode: EngineMode) {
        engineMode = mode
        saveState()
        appendLocalLog("info", "Split-tunnel engine mode set to \(mode.title)")
    }

    func setApplySystemProxy(_ enabled: Bool) {
        applySystemProxy = enabled
        saveState()
    }

    // MARK: - Server Management

    func handleIncomingURL(_ url: URL) {
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "ss" || scheme == "ssconf" else { return }
        prefilledAccessKey = url.absoluteString
        showAddServerSheet = true
    }

    func addServer(rawKey: String, customName: String? = nil) async throws -> ServerConfig {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let (info, redacted) = try await backend.parseAccessKey(trimmed)
        let cleanedCustomName = customName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedName: String
        if !cleanedCustomName.isEmpty {
            resolvedName = cleanedCustomName
        } else if !info.name.isEmpty {
            resolvedName = info.name
        } else if !info.host.isEmpty {
            resolvedName = info.host
        } else {
            resolvedName = "Outline Server"
        }
        let server = ServerConfig(
            id: UUID(),
            name: resolvedName,
            host: info.host,
            port: info.port,
            method: info.method,
            hasPrefix: info.hasPrefix,
            isDynamic: info.isDynamic,
            redactedKey: redacted,
            addedAt: Date(),
            lastConnectedAt: nil
        )
        try keychain.saveKey(trimmed, for: server.id)
        servers.append(server)
        lastServerID = server.id
        saveState()
        appendLocalLog("info", "Added server '\(server.name)' (\(server.addressDisplay))")
        return server
    }

    func renameServer(_ server: ServerConfig, to newName: String) {
        let cleaned = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let idx = servers.firstIndex(where: { $0.id == server.id }) else { return }
        servers[idx].name = cleaned
        saveState()
    }

    func removeServer(_ server: ServerConfig) async {
        if activeServerID == server.id {
            await disconnect()
        }
        keychain.deleteKey(for: server.id)
        servers.removeAll { $0.id == server.id }
        serverErrors.removeValue(forKey: server.id)
        if lastServerID == server.id {
            lastServerID = servers.first?.id
        }
        saveState()
        appendLocalLog("info", "Removed server '\(server.name)'")
    }

    // MARK: - Connection Lifecycle

    func state(for server: ServerConfig) -> ConnectionState {
        if activeServerID == server.id {
            return connectionState
        }
        if serverErrors[server.id] != nil {
            return .error
        }
        return .disconnected
    }

    func toggleConnection(for server: ServerConfig) async {
        if activeServerID == server.id && (connectionState == .connected || connectionState == .connecting || connectionState == .reconnecting) {
            await disconnect()
        } else {
            await connect(to: server)
        }
    }

    func connect(to server: ServerConfig, isAutoReconnect: Bool = false) async {
        if !isAutoReconnect {
            reconnectTask?.cancel()
            reconnectTask = nil
            reconnectAttempt = 0
        }

        // Switching servers cleanly tears down any active or in-flight session first.
        if let currentID = activeServerID, currentID != server.id {
            appendLocalLog("info", "Switching VPN server to '\(server.name)'...")
            connectionAttemptID = nil
            connectedAtDate = nil
            connectionState = .disconnecting
            connectionStageLabel = "Switching servers..."
            await backend.disconnect()
            activeServerID = nil
            status = .empty
        } else if !isAutoReconnect && (connectionState == .connected || connectionState == .connecting) {
            connectionAttemptID = nil
            connectedAtDate = nil
            await backend.disconnect()
        }

        serverErrors.removeValue(forKey: server.id)
        globalBannerError = nil
        if !isAutoReconnect {
            errorAlert = nil
        }

        let storedKey: String
        do {
            guard let loaded = try keychain.loadKey(for: server.id), !loaded.isEmpty else {
                let msg = "Access key not found in macOS Keychain. Remove and re-add this server."
                serverErrors[server.id] = msg
                userInitiatedDisconnect = true
                presentError(title: "Unable to Connect", message: msg, serverID: server.id)
                return
            }
            storedKey = loaded
        } catch {
            serverErrors[server.id] = error.localizedDescription
            userInitiatedDisconnect = true
            presentError(title: "Keychain Error", message: error.localizedDescription, serverID: server.id)
            return
        }

        let attemptID = UUID()
        connectionAttemptID = attemptID
        userInitiatedDisconnect = false
        lastConnectedServerID = server.id
        activeServerID = server.id
        connectionState = isAutoReconnect ? .reconnecting : .connecting
        connectionProgress = 0.12
        connectionStageLabel = isAutoReconnect
            ? "Reconnecting (attempt \(reconnectAttempt)/\(maxReconnectAttempts))..."
            : (engineMode == .utun
                ? "Requesting administrator authorization..."
                : "Starting Outline engine...")
        connectionStartedAt = Date()
        connectedAtDate = nil
        lastServerID = server.id
        saveState()

        do {
            let snap = try await backend.connect(
                accessKey: storedKey,
                domains: domains,
                mode: engineMode,
                applySystemProxy: applySystemProxy
            )
            // Ignore stale result if user cancelled or switched servers while connect was in flight.
            guard connectionAttemptID == attemptID else { return }
            status = snap
            connectionState = snap.state
            if snap.state == .connected {
                connectionProgress = 1.0
                connectionStageLabel = "Connected"
                reconnectAttempt = 0
                wasConnectedBeforeDrop = false
                if let epoch = snap.connectedAt, epoch > 0 {
                    connectedAtDate = Date(timeIntervalSince1970: TimeInterval(epoch))
                } else {
                    connectedAtDate = Date()
                }
            } else if snap.state == .error {
                let msg = (snap.errorMessage?.isEmpty == false)
                    ? snap.errorMessage!
                    : "The VPN connection failed."
                connectedAtDate = nil
                connectionProgress = 0
                connectionStageLabel = ""
                connectionStartedAt = nil
                serverErrors[server.id] = msg
                connectionAttemptID = nil
                presentError(title: "Connection Failed", message: "\(server.name) (\(server.addressDisplay))\n\n\(msg)", serverID: server.id)
                return
            }
            if let idx = servers.firstIndex(where: { $0.id == server.id }) {
                servers[idx].lastConnectedAt = Date()
                saveState()
            }
            connectionAttemptID = nil
        } catch {
            guard connectionAttemptID == attemptID else { return }
            connectionAttemptID = nil
            let msg = error.localizedDescription
            connectedAtDate = nil
            connectionProgress = 0
            connectionStageLabel = ""
            connectionStartedAt = nil

            if isAutoReconnect && !userInitiatedDisconnect && engineMode == .pac && reconnectAttempt < maxReconnectAttempts {
                appendLocalLog("warn", "Reconnect attempt \(reconnectAttempt) failed: \(msg)")
                scheduleAutoReconnect(for: server, reason: "retrying")
            } else {
                serverErrors[server.id] = msg
                connectionState = .error
                appendLocalLog("error", "Connection to \(server.addressDisplay) failed: \(msg)")
                presentError(title: "Connection Failed", message: "\(server.name) (\(server.addressDisplay))\n\n\(msg)", serverID: server.id)
            }
        }
    }

    private func scheduleAutoReconnect(for server: ServerConfig, reason: String) {
        guard !userInitiatedDisconnect, engineMode == .pac else { return }
        guard reconnectAttempt < maxReconnectAttempts else {
            let msg = "Connection lost. Automatic reconnection failed after \(maxReconnectAttempts) attempts."
            connectionState = .error
            connectionStageLabel = ""
            connectionProgress = 0
            connectionStartedAt = nil
            serverErrors[server.id] = msg
            appendLocalLog("error", "Automatic reconnection stopped after \(maxReconnectAttempts) attempts.")
            presentError(title: "Connection Lost", message: "\(server.name) (\(server.addressDisplay))\n\n\(msg)", serverID: server.id)
            return
        }

        reconnectTask?.cancel()
        reconnectAttempt += 1
        let attempt = reconnectAttempt
        let delaySeconds = min(30, Int(pow(2.0, Double(attempt - 1))) * 2) // 2s, 4s, 8s, 16s, 30s
        activeServerID = server.id
        connectionState = .reconnecting
        connectionProgress = 0.10
        connectionStageLabel = "Reconnecting in \(delaySeconds)s (\(attempt)/\(maxReconnectAttempts))..."
        connectionStartedAt = Date()
        appendLocalLog("info", "Scheduling reconnect to '\(server.name)' in \(delaySeconds)s (\(reason), attempt \(attempt)/\(maxReconnectAttempts))")

        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delaySeconds) * 1_000_000_000)
            guard !Task.isCancelled, let self, !self.userInitiatedDisconnect else { return }
            self.reconnectTask = nil
            await self.connect(to: server, isAutoReconnect: true)
        }
    }

    func disconnect() async {
        userInitiatedDisconnect = true
        wasConnectedBeforeDrop = false
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnectAttempt = 0
        lastConnectedServerID = nil
        connectionAttemptID = nil
        connectedAtDate = nil
        if connectionState == .connected || connectionState == .connecting || connectionState == .reconnecting {
            connectionState = .disconnecting
            connectionStageLabel = "Disconnecting..."
        }
        await backend.disconnect()
        activeServerID = nil
        connectionState = .disconnected
        connectionProgress = 0
        connectionStageLabel = ""
        connectionStartedAt = nil
        status = .empty
    }

    private func updateConnectionStage(fromLog message: String) {
        let lower = message.lowercased()
        if lower.contains("requesting administrator") {
            setProgress(0.16, "Waiting for administrator approval...")
        } else if lower.contains("activating outline craft network extension") {
            setProgress(0.22, "Activating Network Extension...")
        } else if lower.contains("connected to privileged utun helper") || lower.contains("started outline sdk bridge") {
            setProgress(0.28, "Initializing Outline SDK bridge...")
        } else if lower.contains("parsing access key") {
            setProgress(0.40, "Validating access key...")
        } else if lower.contains("configured server") {
            setProgress(0.58, "Verifying tunnel via remote DNS...")
        } else if lower.contains("starting macos packet tunnel") {
            setProgress(0.68, "Starting macOS Packet Tunnel...")
        } else if lower.contains("connectivity verified") {
            setProgress(0.80, "Starting local proxies & split-tunnel rules...")
        } else if lower.contains("applied split-tunnel pac") || lower.contains("utun interface") {
            setProgress(0.94, "Finalizing routes...")
        }
    }

    private func setProgress(_ value: Double, _ label: String) {
        if value >= connectionProgress {
            connectionProgress = value
        }
        connectionStageLabel = label
    }

    func shutdown() async {
        userInitiatedDisconnect = true
        reconnectTask?.cancel()
        reconnectTask = nil
        pathMonitor?.cancel()
        pathMonitor = nil
        await backend.shutdown()
    }

    // MARK: - Domain Management

    func addDomain(_ raw: String, note: String? = nil) async -> String? {
        switch DomainValidator.validate(raw) {
        case .failure(let err):
            return err.localizedDescription
        case .success(let normalized):
            if domains.contains(where: { $0.pattern == normalized }) {
                return "'\(normalized)' is already in your domain list."
            }
            let rule = DomainRule(
                id: UUID().uuidString,
                pattern: normalized,
                enabled: true,
                note: note?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true ? nil : note,
                category: "custom",
                addedAt: Date()
            )
            domains.insert(rule, at: 0)
            saveState()
            await syncDomainsToEngine()
            appendLocalLog("info", "Added VPN domain rule: \(normalized)")
            return nil
        }
    }

    /// Adds all missing rules from a preset pack, or enables them if already present.
    func applyPresetPack(_ pack: DomainPresetPack) async {
        var added = 0
        var existingPatterns = Set(domains.map(\.pattern))
        let now = Date()
        for entry in pack.entries {
            guard case .success(let normalized) = DomainValidator.validate(entry.pattern) else { continue }
            if existingPatterns.contains(normalized) {
                if let idx = domains.firstIndex(where: { $0.pattern == normalized && !$0.enabled }) {
                    domains[idx].enabled = true
                }
                continue
            }
            existingPatterns.insert(normalized)
            domains.append(
                DomainRule(
                    id: "preset-\(pack.id)-\(normalized)",
                    pattern: normalized,
                    enabled: true,
                    note: entry.note,
                    category: pack.id,
                    addedAt: now
                )
            )
            added += 1
        }
        hasSeededDefaultDomains = true
        saveState()
        await syncDomainsToEngine()
        appendLocalLog("info", "Applied preset pack '\(pack.title)' (+\(added) domains)")
    }

    /// Enables or disables every domain belonging to a preset pack.
    func setPresetPackEnabled(_ pack: DomainPresetPack, enabled: Bool) async {
        let packPatterns = Set(pack.entries.compactMap { entry -> String? in
            if case .success(let norm) = DomainValidator.validate(entry.pattern) { return norm }
            return nil
        })
        var changed = false
        for idx in domains.indices where packPatterns.contains(domains[idx].pattern) {
            if domains[idx].enabled != enabled {
                domains[idx].enabled = enabled
                changed = true
            }
        }
        if changed {
            saveState()
            await syncDomainsToEngine()
            appendLocalLog("info", "\(enabled ? "Enabled" : "Disabled") preset pack '\(pack.title)'")
        }
    }

    /// Removes all domains matching a preset pack.
    func removePresetPack(_ pack: DomainPresetPack) async {
        let packPatterns = Set(pack.entries.compactMap { entry -> String? in
            if case .success(let norm) = DomainValidator.validate(entry.pattern) { return norm }
            return nil
        })
        let before = domains.count
        domains.removeAll { packPatterns.contains($0.pattern) }
        if domains.count != before {
            saveState()
            await syncDomainsToEngine()
            appendLocalLog("info", "Removed preset pack '\(pack.title)' (\(before - domains.count) domains)")
        }
    }

    /// Restores the default Dev & AI and Social & Messaging preset packs.
    func resetToDefaultDomains() async {
        domains = DomainPresets.defaultRules()
        hasSeededDefaultDomains = true
        saveState()
        await syncDomainsToEngine()
        appendLocalLog("info", "Restored default domain presets (\(domains.count) rules)")
    }

    /// Removes all configured domain rules.
    func clearAllDomains() async {
        domains.removeAll()
        hasSeededDefaultDomains = true
        saveState()
        await syncDomainsToEngine()
        appendLocalLog("info", "Cleared all domain rules")
    }

    func updateDomain(_ rule: DomainRule, newPattern: String, note: String?) async -> String? {
        switch DomainValidator.validate(newPattern) {
        case .failure(let err):
            return err.localizedDescription
        case .success(let normalized):
            if domains.contains(where: { $0.id != rule.id && $0.pattern == normalized }) {
                return "'\(normalized)' is already in your domain list."
            }
            guard let idx = domains.firstIndex(where: { $0.id == rule.id }) else { return nil }
            domains[idx].pattern = normalized
            domains[idx].note = note?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true ? nil : note
            saveState()
            await syncDomainsToEngine()
            return nil
        }
    }

    func toggleDomain(_ rule: DomainRule) async {
        guard let idx = domains.firstIndex(where: { $0.id == rule.id }) else { return }
        domains[idx].enabled.toggle()
        saveState()
        await syncDomainsToEngine()
    }

    func removeDomain(_ rule: DomainRule) async {
        domains.removeAll { $0.id == rule.id }
        saveState()
        await syncDomainsToEngine()
        appendLocalLog("info", "Removed domain rule: \(rule.pattern)")
    }

    private func syncDomainsToEngine() async {
        guard connectionState == .connected else { return }
        do {
            try await backend.updateDomains(domains)
        } catch {
            appendLocalLog("warn", "Failed to hot-reload domain rules: \(error.localizedDescription)")
            presentError(
                title: "Domain Update Failed",
                message: "Could not apply updated domain rules to the active VPN session.\n\n\(error.localizedDescription)"
            )
        }
    }

    func testDomainRoute(_ input: String) -> DomainTestResult {
        DomainValidator.match(host: input, rules: domains)
    }

    func resolveViaTunnel(_ domain: String) async throws -> RemoteDNSResult {
        try await backend.resolveDomain(domain)
    }

    func clearLogs() {
        logs.removeAll()
    }

    func presentError(title: String, message: String, serverID: UUID? = nil) {
        errorAlert = AppErrorAlert(title: title, message: message, serverID: serverID)
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first {
            window.makeKeyAndOrderFront(nil)
        }
    }

    func appendLocalLog(_ level: String, _ message: String) {
        logs.append(LogEntry(timestamp: Date(), level: level, message: message))
        if logs.count > 250 {
            logs.removeFirst(logs.count - 250)
        }
    }
}
