import Foundation

/// Client-side domain validator & matcher mirroring `bridge/internal/config/config.go`.
enum DomainValidator {
    static func normalize(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.isEmpty { return "" }

        if let range = s.range(of: "://") {
            s = String(s[range.upperBound...])
        }
        for sep in ["/", "?", "#"] {
            if let idx = s.firstIndex(of: Character(sep)) {
                s = String(s[..<idx])
            }
        }
        if let colon = s.lastIndex(of: ":"), !s.contains("]") {
            let portPart = s[s.index(after: colon)...]
            if !portPart.isEmpty && portPart.allSatisfy(\.isNumber) {
                s = String(s[..<colon])
            }
        }
        while s.hasSuffix(".") {
            s.removeLast()
        }
        return s
    }

    static func validate(_ raw: String) -> Result<String, ValidationError> {
        let norm = normalize(raw)
        if norm.isEmpty {
            return .failure(.message("Domain cannot be empty."))
        }
        if norm.count > 253 {
            return .failure(.message("Domain exceeds 253 characters."))
        }
        if norm.contains(where: { $0.isWhitespace }) {
            return .failure(.message("Domain cannot contain spaces."))
        }

        // Reject bare IPv4/IPv6 addresses.
        let ipv4Parts = norm.split(separator: ".")
        if ipv4Parts.count == 4 && ipv4Parts.allSatisfy({ part in
            if let n = Int(part), (0...255).contains(n), String(n) == part { return true }
            return false
        }) {
            return .failure(.message("Enter a domain name rather than an IP address."))
        }
        if norm.contains(":") {
            return .failure(.message("Enter a domain name rather than an IPv6 address."))
        }

        let isWildcard = norm.hasPrefix("*.")
        let base = isWildcard ? String(norm.dropFirst(2)) : norm

        if !isWildcard && norm.contains("*") {
            return .failure(.message("Wildcards are only supported at the start (e.g. *.example.com)."))
        }
        if base.contains("*") {
            return .failure(.message("Only a single leading wildcard ('*.') is supported."))
        }
        if base.hasPrefix(".") || base.hasSuffix(".") || base.contains("..") {
            return .failure(.message("Domain contains an empty label."))
        }

        let labels = base.split(separator: ".", omittingEmptySubsequences: false)
        if labels.count < 2 {
            return .failure(.message("Enter a valid domain with a TLD (e.g. example.com)."))
        }

        let labelRegex = try! NSRegularExpression(pattern: "^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$")
        for label in labels {
            let str = String(label)
            let range = NSRange(location: 0, length: str.utf16.count)
            if labelRegex.firstMatch(in: str, range: range) == nil {
                return .failure(.message("Invalid domain label '\(str)'."))
            }
        }
        if let tld = labels.last, tld.allSatisfy(\.isNumber) {
            return .failure(.message("Top-level domain cannot be all numeric."))
        }

        return .success(isWildcard ? "*.\(base)" : base)
    }

    static func matches(host: String, pattern: String) -> Bool {
        let h = normalize(host)
        let p = normalize(pattern)
        guard !h.isEmpty, !p.isEmpty else { return false }
        if p.hasPrefix("*.") {
            let base = String(p.dropFirst(2))
            return h.hasSuffix(".\(base)")
        }
        return h == p
    }

    static func match(host: String, rules: [DomainRule]) -> DomainTestResult {
        let h = normalize(host)
        for rule in rules where rule.enabled {
            if matches(host: h, pattern: rule.pattern) {
                return DomainTestResult(domain: h, matched: true, matchedRule: rule.pattern, route: "VPN")
            }
        }
        return DomainTestResult(domain: h, matched: false, matchedRule: "", route: "DIRECT")
    }

    enum ValidationError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            switch self {
            case .message(let m): return m
            }
        }
    }
}
