import Foundation

enum ConnectionState: String, Codable, Sendable {
    case disconnected
    case connecting
    case connected
    case reconnecting
    case disconnecting
    case error

    var displayLabel: String {
        switch self {
        case .disconnected:  return "Disconnected"
        case .connecting:    return "Connecting..."
        case .connected:     return "Connected"
        case .reconnecting:  return "Reconnecting..."
        case .disconnecting: return "Disconnecting..."
        case .error:         return "Connection failed"
        }
    }
}

enum EngineMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case pac  = "pac"
    case utun = "utun"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pac:  return "System Proxy (PAC)"
        case .utun: return "Kernel Tunnel (utun)"
        }
    }

    var shortLabel: String {
        switch self {
        case .pac:  return "PAC Split Tunnel"
        case .utun: return "utun Split Tunnel"
        }
    }

    var description: String {
        switch self {
        case .pac:
            return "Runs immediately without admin rights. Routes matching domains in browsers and proxy-aware apps through Outline's local HTTP/SOCKS5 proxy while other sites connect directly."
        case .utun:
            return "System-wide TCP/UDP split tunneling for all apps (including CLI tools and SSH). Uses macOS /etc/resolver and Fake-IP routing via Outline go-tun2socks. Prompts for admin password on connect."
        }
    }
}

enum AppearancePreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "System"
        case .light:  return "Light"
        case .dark:   return "Dark"
        }
    }
}

enum AppRoute: Equatable, Hashable {
    case servers
    case domains
    case settings
    case diagnostics
    case about

    var title: String {
        switch self {
        case .servers:     return "Servers"
        case .domains:     return "Domains"
        case .settings:    return "Settings"
        case .diagnostics: return "Diagnostics"
        case .about:       return "About"
        }
    }
}

/// Non-sensitive server metadata persisted to disk.
/// Raw access keys (ss://, ssconf://, secrets) are stored ONLY in the macOS Keychain.
struct ServerConfig: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var name: String
    var host: String
    var port: Int
    var method: String
    var hasPrefix: Bool
    var isDynamic: Bool
    var redactedKey: String
    var addedAt: Date
    var lastConnectedAt: Date?

    var addressDisplay: String {
        if host.isEmpty { return "Outline SDK Transport" }
        return port > 0 ? "\(host):\(port)" : host
    }
}

/// A validated domain routing rule.
struct DomainRule: Identifiable, Codable, Equatable, Sendable {
    let id: String
    var pattern: String
    var enabled: Bool
    var note: String?
    var category: String?
    var addedAt: Date

    var isWildcard: Bool {
        pattern.hasPrefix("*.")
    }

    var baseDomain: String {
        isWildcard ? String(pattern.dropFirst(2)) : pattern
    }

    var scopeBadge: String {
        if !enabled { return "Bypassed" }
        return isWildcard ? "Wildcard" : "Exact"
    }

    var displayCategory: String {
        guard let category, !category.isEmpty else { return "custom" }
        return category
    }
}

struct TrafficStats: Codable, Equatable, Sendable {
    var bytesUp: UInt64 = 0
    var bytesDown: UInt64 = 0
    var activeConns: Int64 = 0
    var totalConns: UInt64 = 0
}

struct BridgeStatusSnapshot: Codable, Equatable, Sendable {
    var state: ConnectionState
    var mode: EngineMode
    var socksPort: Int?
    var httpPort: Int?
    var pacPort: Int?
    var pacUrl: String?
    var dnsPort: Int?
    var utunInterface: String?
    var appliedServices: [String]?
    var activeDomains: Int
    var fakeIpMappings: Int
    var stats: TrafficStats
    var connectedAt: Int64?
    var errorMessage: String?
    var isRoot: Bool
    var connectivityOk: Bool
    var latencyMs: Int64?
    var proxyWarning: String? = nil

    static let empty = BridgeStatusSnapshot(
        state: .disconnected,
        mode: .pac,
        socksPort: nil,
        httpPort: nil,
        pacPort: nil,
        pacUrl: nil,
        dnsPort: nil,
        utunInterface: nil,
        appliedServices: nil,
        activeDomains: 0,
        fakeIpMappings: 0,
        stats: TrafficStats(),
        connectedAt: nil,
        errorMessage: nil,
        isRoot: false,
        connectivityOk: false,
        latencyMs: nil
    )
}

struct ParsedKeyInfo: Codable, Sendable {
    var name: String
    var host: String
    var port: Int
    var method: String
    var hasPrefix: Bool
    var isDynamic: Bool
    var isOutlineSdkUrl: Bool
    var transportDesc: String
}

struct AppErrorAlert: Identifiable, Equatable, Sendable {
    let id = UUID()
    let title: String
    let message: String
    let serverID: UUID?
}

struct LogEntry: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let level: String
    let message: String
}

struct DomainTestResult: Equatable, Sendable {
    let domain: String
    let matched: Bool
    let matchedRule: String
    let route: String
}

struct RemoteDNSResult: Equatable, Sendable {
    let domain: String
    let ipv4: [String]
    let ipv6: [String]
}

struct PersistedAppState: Codable {
    var servers: [ServerConfig] = []
    var domains: [DomainRule] = []
    var engineMode: EngineMode = .pac
    var appearance: AppearancePreference = .system
    var applySystemProxy: Bool = true
    var lastServerId: UUID? = nil
    var hasSeededDefaultDomains: Bool? = nil
    var version: Int = 1
}

enum ByteFormatter {
    static func format(_ bytes: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(bytes)
        var idx = 0
        while value >= 1024 && idx < units.count - 1 {
            value /= 1024
            idx += 1
        }
        return idx == 0 ? "\(bytes) B" : String(format: "%.1f %@", value, units[idx])
    }
}

enum DurationFormatter {
    static func format(seconds: Int) -> String {
        let total = max(0, seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}
