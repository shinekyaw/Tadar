import Foundation

/// Abstraction over the underlying Outline VPN transport backend.
/// Currently implemented by `OutlineBridgeClient` (official Go Outline SDK + go-tun2socks).
/// Ready to be paired with a `NetworkExtensionBackend` (`NEPacketTunnelProvider`) once
/// compiled with Xcode and a signed Apple Developer Network Extension entitlement.
@MainActor
protocol VPNBackend: AnyObject {
    var onStatusUpdate: ((BridgeStatusSnapshot) -> Void)? { get set }
    var onLog: ((LogEntry) -> Void)? { get set }

    func parseAccessKey(_ rawKey: String) async throws -> (ParsedKeyInfo, String)
    func connect(accessKey: String, domains: [DomainRule], mode: EngineMode, applySystemProxy: Bool) async throws -> BridgeStatusSnapshot
    func disconnect() async
    func updateDomains(_ domains: [DomainRule]) async throws
    func testDomain(_ domain: String) async throws -> DomainTestResult
    func resolveDomain(_ domain: String) async throws -> RemoteDNSResult
    func shutdown() async
}
