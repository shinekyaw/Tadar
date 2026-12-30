import Foundation
import NetworkExtension
import Darwin

#if canImport(OutlineCraftBridge)
import OutlineCraftBridge
#endif

/// macOS Packet Tunnel System Extension (`org.tadar.macos.VpnExtension`).
///
/// NOTE: Compiling, signing, and activating this target requires:
///   1. Full Xcode (not only Command Line Tools)
///   2. Apple Developer Program membership with Network Extensions + System Extension capabilities
///   3. Entitlement `com.apple.developer.networking.networkextension` =
///      `["packet-tunnel-provider-systemextension"]`
///   4. Developer ID Application certificate + matching Provisioning Profile
///   5. Hardened Runtime + Apple notarization (for DMG distribution outside the App Store)
///   6. `dist/frameworks/OutlineCraftBridge.xcframework` built via `./scripts/build-xcframework.sh macos`
///
/// Routing Strategy (Domain-Based Split Tunneling):
///   - Assigns virtual tunnel addresses on `198.18.0.2/15` (IPv4) and `fd00:198:18::2/64` (IPv6).
///   - Adds ONLY `198.18.0.0/15` and `fd00:198:18::/64` to `includedRoutes`, so all
///     unrelated internet traffic bypasses the tunnel at the kernel level.
///   - Configures `NEDNSSettings.matchDomains` so macOS sends ONLY matching DNS queries
///     to `198.18.0.1` / `fd00:198:18::1` inside the tunnel, where `bridge/mobile`
///     answers them in-process with Fake-IP records and maps Fake-IP -> real domain.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let fakeIPv4Subnet = "198.18.0.0"
    private let fakeIPv4Mask   = "255.254.0.0"
    private let fakeIPv4Local  = "198.18.0.2"
    private let fakeIPv4DNS    = "198.18.0.1"
    private let fakeIPv6Subnet = "fd00:198:18::"
    private let fakeIPv6Local  = "fd00:198:18::2"
    private let fakeIPv6DNS    = "fd00:198:18::1"

    #if canImport(OutlineCraftBridge)
    private var session: MobileTunnelSession?
    #endif
    private var isStopping = false

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        isStopping = false

        guard let providerConfig = (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration,
              let accessKey = providerConfig["accessKey"] as? String,
              !accessKey.isEmpty else {
            completionHandler(makeError(1001, "Missing Outline access key in tunnel configuration."))
            return
        }

        let domainsJSON = (providerConfig["domainsJSON"] as? String) ?? "[]"
        let matchDomains = Self.extractMatchDomains(from: domainsJSON, fallback: (providerConfig["domains"] as? [String]) ?? [])

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "192.0.2.1")
        settings.mtu = 1500

        // IPv4: route ONLY the RFC 2544 Fake-IP subnet into the tunnel.
        let ipv4 = NEIPv4Settings(addresses: [fakeIPv4Local], subnetMasks: [fakeIPv4Mask])
        ipv4.includedRoutes = [NEIPv4Route(destinationAddress: fakeIPv4Subnet, subnetMask: fakeIPv4Mask)]
        settings.ipv4Settings = ipv4

        // IPv6: route ONLY the Fake-IP ULA subnet into the tunnel.
        let ipv6 = NEIPv6Settings(addresses: [fakeIPv6Local], networkPrefixLengths: [64])
        ipv6.includedRoutes = [NEIPv6Route(destinationAddress: fakeIPv6Subnet, networkPrefixLength: 64)]
        settings.ipv6Settings = ipv6

        // Split DNS: intercept ONLY configured domains (exact and subdomains).
        let dnsSettings = NEDNSSettings(servers: [fakeIPv4DNS, fakeIPv6DNS])
        dnsSettings.matchDomains = matchDomains
        dnsSettings.matchDomainsNoSearch = true
        settings.dnsSettings = dnsSettings

        setTunnelNetworkSettings(settings) { [weak self] error in
            guard let self else { return }
            if let error {
                completionHandler(error)
                return
            }

            #if canImport(OutlineCraftBridge)
            let bridgeWriter = PacketFlowWriter(packetFlow: self.packetFlow)
            let bridgeListener = TunnelEventBridge()
            guard let sess = MobileNewTunnelSession(bridgeWriter, bridgeListener) else {
                completionHandler(self.makeError(1002, "Failed to create Outline Go tunnel session."))
                return
            }
            var startError: NSError?
            let ok = sess.start(accessKey, domainsJSON: domainsJSON, error: &startError)
            if !ok {
                completionHandler(startError ?? self.makeError(1003, "Failed to start Outline tunnel."))
                return
            }
            self.session = sess
            self.pumpOutgoingPackets()
            completionHandler(nil)
            #else
            completionHandler(self.makeError(
                1000,
                "OutlineCraftBridge.xcframework is not linked. Build it with ./scripts/build-xcframework.sh macos and add it to the VpnExtension target in Xcode."
            ))
            #endif
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        isStopping = true
        #if canImport(OutlineCraftBridge)
        session?.stop()
        session = nil
        #endif
        completionHandler()
    }

    /// Handles live IPC messages from the host app via `NETunnelProviderSession.sendProviderMessage`.
    /// Supported JSON actions:
    ///   - `{ "action": "update_domains", "domainsJSON": "[...]" }`
    ///   - `{ "action": "get_stats" }`
    ///   - `{ "action": "resolve_domain", "domain": "example.com" }`
    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        guard let obj = (try? JSONSerialization.jsonObject(with: messageData)) as? [String: Any],
              let action = obj["action"] as? String else {
            completionHandler?(encodeJSON(["ok": false, "error": "Invalid IPC message"]))
            return
        }

        #if canImport(OutlineCraftBridge)
        guard let session else {
            completionHandler?(encodeJSON(["ok": false, "error": "Tunnel session is not active"]))
            return
        }

        switch action {
        case "update_domains":
            let domainsJSON = (obj["domainsJSON"] as? String) ?? "[]"
            var err: NSError?
            if session.updateDomainsJSON(domainsJSON, error: &err) {
                // Reapply NEDNSSettings.matchDomains if needed when domain list grows/shrinks.
                reapplyDNSMatchDomains(from: domainsJSON)
                completionHandler?(encodeJSON(["ok": true]))
            } else {
                completionHandler?(encodeJSON(["ok": false, "error": err?.localizedDescription ?? "Failed to update domains"]))
            }

        case "get_stats":
            completionHandler?(session.statsJSON().data(using: .utf8))

        case "resolve_domain":
            guard let domain = obj["domain"] as? String, !domain.isEmpty else {
                completionHandler?(encodeJSON(["ok": false, "error": "Missing domain"]))
                return
            }
            var err: NSError?
            if let resultJSON = session.resolveDomainJSON(domain, error: &err),
               let resultData = resultJSON.data(using: .utf8) {
                completionHandler?(resultData)
            } else {
                completionHandler?(encodeJSON(["ok": false, "error": err?.localizedDescription ?? "DNS lookup failed"]))
            }

        default:
            completionHandler?(encodeJSON(["ok": false, "error": "Unknown action: \(action)"]))
        }
        #else
        completionHandler?(encodeJSON(["ok": false, "error": "OutlineCraftBridge.xcframework not linked (\(action))"]))
        #endif
    }

    private func reapplyDNSMatchDomains(from domainsJSON: String) {
        let matchDomains = Self.extractMatchDomains(from: domainsJSON, fallback: [])
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "192.0.2.1")
        settings.mtu = 1500
        let ipv4 = NEIPv4Settings(addresses: [fakeIPv4Local], subnetMasks: [fakeIPv4Mask])
        ipv4.includedRoutes = [NEIPv4Route(destinationAddress: fakeIPv4Subnet, subnetMask: fakeIPv4Mask)]
        settings.ipv4Settings = ipv4
        let ipv6 = NEIPv6Settings(addresses: [fakeIPv6Local], networkPrefixLengths: [64])
        ipv6.includedRoutes = [NEIPv6Route(destinationAddress: fakeIPv6Subnet, networkPrefixLength: 64)]
        settings.ipv6Settings = ipv6
        let dnsSettings = NEDNSSettings(servers: [fakeIPv4DNS, fakeIPv6DNS])
        dnsSettings.matchDomains = matchDomains
        dnsSettings.matchDomainsNoSearch = true
        settings.dnsSettings = dnsSettings
        setTunnelNetworkSettings(settings, completionHandler: nil)
    }

    private func pumpOutgoingPackets() {
        packetFlow.readPacketObjects { [weak self] packets in
            guard let self, !self.isStopping else { return }
            #if canImport(OutlineCraftBridge)
            if let session = self.session {
                for packet in packets {
                    var err: NSError?
                    session.writePacket(packet.data, error: &err)
                }
            }
            #endif
            self.pumpOutgoingPackets()
        }
    }

    private static func extractMatchDomains(from domainsJSON: String, fallback: [String]) -> [String] {
        struct RulePayload: Decodable {
            let pattern: String
            let enabled: Bool
        }
        let patterns: [String]
        if let data = domainsJSON.data(using: .utf8),
           let rules = try? JSONDecoder().decode([RulePayload].self, from: data) {
            patterns = rules.filter(\.enabled).map(\.pattern)
        } else {
            patterns = fallback
        }
        var unique = Set<String>()
        for raw in patterns {
            let base = raw.hasPrefix("*.") ? String(raw.dropFirst(2)) : raw
            let lower = base.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !lower.isEmpty {
                unique.insert(lower)
            }
        }
        return unique.sorted()
    }

    private func makeError(_ code: Int, _ description: String) -> NSError {
        NSError(
            domain: "org.tadar.vpn",
            code: code,
            userInfo: [NSLocalizedDescriptionKey: description]
        )
    }

    private func encodeJSON(_ dict: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: dict)
    }
}

#if canImport(OutlineCraftBridge)
private final class PacketFlowWriter: NSObject, MobilePacketWriterProtocol {
    private let packetFlow: NEPacketTunnelFlow

    init(packetFlow: NEPacketTunnelFlow) {
        self.packetFlow = packetFlow
    }

    func writePacket(_ packet: Data?) throws {
        guard let packet, !packet.isEmpty else { return }
        let version = packet[0] >> 4
        let proto: NSNumber = (version == 6) ? NSNumber(value: AF_INET6) : NSNumber(value: AF_INET)
        packetFlow.writePacketObjects([NEPacket(data: packet, protocolFamily: proto.int32Value)])
    }
}

private final class TunnelEventBridge: NSObject, MobileEventListenerProtocol {
    func onStateChange(_ state: String?, message: String?) {
        NSLog("[OutlineCraftVPN] state=%@ %@", state ?? "", message ?? "")
    }

    func onLog(_ level: String?, message: String?) {
        NSLog("[OutlineCraftVPN][%@] %@", (level ?? "info").uppercased(), message ?? "")
    }
}
#endif
