import Foundation
import NetworkExtension
import SystemExtensions

/// `VPNBackend` implementation backed by Apple's native `NEPacketTunnelProvider`
/// System Extension (`org.tadar.macos.VpnExtension`).
///
/// Using this backend is what registers **Tadar** directly in
/// **macOS System Settings → VPN** (just like official Outline and V2BOX).
///
/// Prerequisites for runtime activation (enforced by macOS):
///   - App built & signed in full Xcode with a paid Apple Developer Program account
///   - `com.apple.developer.networking.networkextension` = `["packet-tunnel-provider-systemextension"]`
///   - `com.apple.developer.system-extension.install` = `true`
///   - Embedded `Contents/Library/SystemExtensions/org.tadar.macos.VpnExtension.systemextension`
@MainActor
final class NetworkExtensionBackend: NSObject, VPNBackend {
    static let extensionBundleID = "org.tadar.macos.VpnExtension"
    static let vpnDisplayName = "Tadar"

    /// Returns true only when the compiled `.systemextension` is embedded inside this `.app` bundle.
    static var isSystemExtensionBundled: Bool {
        let extURL = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/SystemExtensions/\(extensionBundleID).systemextension")
        return FileManager.default.fileExists(atPath: extURL.path)
    }

    var onStatusUpdate: ((BridgeStatusSnapshot) -> Void)?
    var onLog: ((LogEntry) -> Void)?

    private let helperClient = OutlineBridgeClient()
    private var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?
    private var statsTask: Task<Void, Never>?
    private var activationContinuation: CheckedContinuation<Void, Error>?
    private var activeDomainCount = 0

    override init() {
        super.init()
        helperClient.onLog = { [weak self] entry in
            self?.onLog?(entry)
        }
    }

    // MARK: - VPNBackend

    func parseAccessKey(_ rawKey: String) async throws -> (ParsedKeyInfo, String) {
        try await helperClient.parseAccessKey(rawKey)
    }

    func testDomain(_ domain: String) async throws -> DomainTestResult {
        try await helperClient.testDomain(domain)
    }

    func connect(accessKey: String, domains: [DomainRule], mode: EngineMode, applySystemProxy: Bool) async throws -> BridgeStatusSnapshot {
        guard Self.isSystemExtensionBundled else {
            throw NEBackendError.extensionNotBundled
        }

        activeDomainCount = domains.filter(\.enabled).count
        emitLog("info", "Activating Tadar Network Extension...")
        try await activateSystemExtension()

        let mgr = try await loadOrCreateManager()
        let proto = (mgr.protocolConfiguration as? NETunnelProviderProtocol) ?? NETunnelProviderProtocol()
        proto.providerBundleIdentifier = Self.extensionBundleID
        proto.serverAddress = "Outline Split Tunnel"

        let domainsJSON = encodeDomainsJSON(domains)
        proto.providerConfiguration = [
            "accessKey": accessKey,
            "domainsJSON": domainsJSON,
            "domains": domains.filter(\.enabled).map(\.pattern)
        ]

        mgr.protocolConfiguration = proto
        mgr.localizedDescription = Self.vpnDisplayName
        mgr.isEnabled = true

        // Saving preferences registers Tadar in macOS System Settings -> VPN.
        try await mgr.saveToPreferences()
        try await mgr.loadFromPreferences()

        self.manager = mgr
        observeStatusChanges(for: mgr)

        emitLog("info", "Starting macOS Packet Tunnel (registered in System Settings → VPN)...")
        guard let session = mgr.connection as? NETunnelProviderSession else {
            throw NEBackendError.invalidSession
        }
        try session.startTunnel(options: nil)

        // Wait briefly for the tunnel to report connected/invalid.
        let snap = await waitForConnectedStatus(session: session, timeoutSeconds: 18)
        if snap.state == .connected {
            startStatsPolling(session: session)
        }
        return snap
    }

    func disconnect() async {
        statsTask?.cancel()
        statsTask = nil
        manager?.connection.stopVPNTunnel()
        onStatusUpdate?(.empty)
    }

    func updateDomains(_ domains: [DomainRule]) async throws {
        activeDomainCount = domains.filter(\.enabled).count
        guard let session = manager?.connection as? NETunnelProviderSession,
              session.status == .connected else {
            return
        }
        let domainsJSON = encodeDomainsJSON(domains)
        _ = try await sendMessage(["action": "update_domains", "domainsJSON": domainsJSON], to: session)
    }

    func resolveDomain(_ domain: String) async throws -> RemoteDNSResult {
        guard let session = manager?.connection as? NETunnelProviderSession,
              session.status == .connected else {
            throw NEBackendError.notConnected
        }
        let data = try await sendMessage(["action": "resolve_domain", "domain": domain], to: session)
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw NEBackendError.invalidResponse
        }
        if let ok = obj["ok"] as? Bool, !ok {
            throw NEBackendError.remoteError((obj["error"] as? String) ?? "Remote DNS lookup failed")
        }
        return RemoteDNSResult(
            domain: (obj["domain"] as? String) ?? domain,
            ipv4: (obj["ipv4"] as? [String]) ?? [],
            ipv6: (obj["ipv6"] as? [String]) ?? []
        )
    }

    func shutdown() async {
        statsTask?.cancel()
        statsTask = nil
        if let statusObserver {
            NotificationCenter.default.removeObserver(statusObserver)
            self.statusObserver = nil
        }
        await helperClient.shutdown()
    }

    // MARK: - System Extension Activation

    private func activateSystemExtension() async throws {
        let request = OSSystemExtensionRequest.activationRequest(
            forExtensionWithIdentifier: Self.extensionBundleID,
            queue: .main
        )
        request.delegate = self

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            activationContinuation = cont
            OSSystemExtensionManager.shared.submitRequest(request)
        }
    }

    // MARK: - NETunnelProviderManager Helpers

    private func loadOrCreateManager() async throws -> NETunnelProviderManager {
        let existing = try await NETunnelProviderManager.loadAllFromPreferences()
        if let match = existing.first(where: {
            ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == Self.extensionBundleID
        }) {
            return match
        }
        return NETunnelProviderManager()
    }

    private func observeStatusChanges(for mgr: NETunnelProviderManager) {
        if let statusObserver {
            NotificationCenter.default.removeObserver(statusObserver)
        }
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: mgr.connection,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let current = self.manager else { return }
                let snap = self.snapshot(for: current.connection.status)
                self.onStatusUpdate?(snap)
            }
        }
    }

    private func waitForConnectedStatus(session: NETunnelProviderSession, timeoutSeconds: Int) async -> BridgeStatusSnapshot {
        for _ in 0..<(timeoutSeconds * 4) {
            let status = session.status
            if status == .connected || status == .invalid || status == .disconnected {
                return snapshot(for: status)
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return snapshot(for: session.status)
    }

    private func startStatsPolling(session: NETunnelProviderSession) {
        statsTask?.cancel()
        statsTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled, let self, session.status == .connected else { break }
                if let data = try? await self.sendMessage(["action": "get_stats"], to: session),
                   let snap = try? JSONDecoder().decode(BridgeStatusSnapshot.self, from: data) {
                    self.onStatusUpdate?(snap)
                }
            }
        }
    }

    private func sendMessage(_ payload: [String: Any], to session: NETunnelProviderSession) async throws -> Data {
        let raw = try JSONSerialization.data(withJSONObject: payload)
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            do {
                try session.sendProviderMessage(raw) { response in
                    if let response {
                        cont.resume(returning: response)
                    } else {
                        cont.resume(returning: Data("{}".utf8))
                    }
                }
            } catch {
                cont.resume(throwing: error)
            }
        }
    }

    private func snapshot(for status: NEVPNStatus) -> BridgeStatusSnapshot {
        var snap = BridgeStatusSnapshot.empty
        snap.mode = .utun
        snap.activeDomains = activeDomainCount
        switch status {
        case .connected:
            snap.state = .connected
            snap.connectivityOk = true
        case .connecting:
            snap.state = .connecting
        case .reasserting:
            snap.state = .reconnecting
        case .disconnecting:
            snap.state = .disconnecting
        case .disconnected:
            snap.state = .disconnected
        case .invalid:
            snap.state = .error
            snap.errorMessage = "VPN configuration is invalid or missing Network Extension entitlement."
        @unknown default:
            snap.state = .disconnected
        }
        return snap
    }

    private func encodeDomainsJSON(_ domains: [DomainRule]) -> String {
        struct Payload: Encodable {
            let id: String
            let pattern: String
            let enabled: Bool
        }
        let items = domains.map { Payload(id: $0.id, pattern: $0.pattern, enabled: $0.enabled) }
        guard let data = try? JSONEncoder().encode(items),
              let str = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return str
    }

    private func emitLog(_ level: String, _ message: String) {
        onLog?(LogEntry(timestamp: Date(), level: level, message: message))
    }

    enum NEBackendError: LocalizedError {
        case extensionNotBundled
        case invalidSession
        case notConnected
        case invalidResponse
        case remoteError(String)

        var errorDescription: String? {
            switch self {
            case .extensionNotBundled:
                return "Network Extension is not embedded in this build. Compile in Xcode with Apple Developer entitlements to register in System Settings → VPN."
            case .invalidSession:
                return "Could not acquire NETunnelProviderSession."
            case .notConnected:
                return "Connect to a VPN server first."
            case .invalidResponse:
                return "Invalid response from Network Extension."
            case .remoteError(let msg):
                return msg
            }
        }
    }
}

// MARK: - OSSystemExtensionRequestDelegate

extension NetworkExtensionBackend: OSSystemExtensionRequestDelegate {
    nonisolated func request(
        _ request: OSSystemExtensionRequest,
        actionForReplacingExtension existing: OSSystemExtensionProperties,
        withExtension ext: OSSystemExtensionProperties
    ) -> OSSystemExtensionRequest.ReplacementAction {
        .replace
    }

    nonisolated func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        Task { @MainActor [weak self] in
            self?.emitLog("warn", "Approve Tadar in System Settings → General → Login Items & Extensions → Network Extensions.")
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.emitLog("info", "System extension activation finished (result=\(result.rawValue)).")
            let cont = self.activationContinuation
            self.activationContinuation = nil
            cont?.resume()
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let cont = self.activationContinuation
            self.activationContinuation = nil
            cont?.resume(throwing: error)
        }
    }
}
