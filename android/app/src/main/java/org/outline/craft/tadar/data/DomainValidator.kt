package org.outline.craft.tadar.data

import org.outline.craft.tadar.model.DomainRule
import org.outline.craft.tadar.model.DomainTestResult

/**
 * Client-side domain validator & matcher mirroring `bridge/internal/config/config.go`
 * and macOS `DomainValidator.swift`.
 */
object DomainValidator {
    private val labelRegex = Regex("^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$")

    fun normalize(raw: String): String {
        var s = raw.trim().lowercase()
        if (s.isEmpty()) return ""

        val schemeIdx = s.indexOf("://")
        if (schemeIdx >= 0) {
            s = s.substring(schemeIdx + 3)
        }
        for (sep in charArrayOf('/', '?', '#')) {
            val idx = s.indexOf(sep)
            if (idx >= 0) s = s.substring(0, idx)
        }
        val colonIdx = s.lastIndexOf(':')
        if (colonIdx >= 0 && !s.contains(']')) {
            val portPart = s.substring(colonIdx + 1)
            if (portPart.isNotEmpty() && portPart.all { it.isDigit() }) {
                s = s.substring(0, colonIdx)
            }
        }
        while (s.endsWith(".")) {
            s = s.dropLast(1)
        }
        return s
    }

    fun validate(raw: String): Result<String> {
        val norm = normalize(raw)
        if (norm.isEmpty()) {
            return Result.failure(IllegalArgumentException("Domain cannot be empty."))
        }
        if (norm.length > 253) {
            return Result.failure(IllegalArgumentException("Domain exceeds 253 characters."))
        }
        if (norm.any { it.isWhitespace() }) {
            return Result.failure(IllegalArgumentException("Domain cannot contain spaces."))
        }

        // Reject bare IPv4/IPv6 addresses.
        val ipv4Parts = norm.split('.')
        if (ipv4Parts.size == 4 && ipv4Parts.all { part ->
                val n = part.toIntOrNull()
                n != null && n in 0..255 && n.toString() == part
            }
        ) {
            return Result.failure(IllegalArgumentException("Enter a domain name rather than an IP address."))
        }
        if (norm.contains(':')) {
            return Result.failure(IllegalArgumentException("Enter a domain name rather than an IPv6 address."))
        }

        val isWildcard = norm.startsWith("*.")
        val base = if (isWildcard) norm.drop(2) else norm

        if (!isWildcard && norm.contains('*')) {
            return Result.failure(IllegalArgumentException("Wildcards are only supported at the start (e.g. *.example.com)."))
        }
        if (base.contains('*')) {
            return Result.failure(IllegalArgumentException("Only a single leading wildcard ('*.') is supported."))
        }
        if (base.startsWith('.') || base.endsWith('.') || base.contains("..")) {
            return Result.failure(IllegalArgumentException("Domain contains an empty label."))
        }

        val labels = base.split('.')
        if (labels.size < 2) {
            return Result.failure(IllegalArgumentException("Enter a valid domain with a TLD (e.g. example.com)."))
        }
        for (label in labels) {
            if (!labelRegex.matches(label)) {
                return Result.failure(IllegalArgumentException("Invalid domain label '$label'."))
            }
        }
        if (labels.last().all { it.isDigit() }) {
            return Result.failure(IllegalArgumentException("Top-level domain cannot be all numeric."))
        }

        return Result.success(if (isWildcard) "*.$base" else base)
    }

    fun matches(host: String, pattern: String): Boolean {
        val h = normalize(host)
        val p = normalize(pattern)
        if (h.isEmpty() || p.isEmpty()) return false
        return if (p.startsWith("*.")) {
            val base = p.drop(2)
            h.endsWith(".$base")
        } else {
            h == p
        }
    }

    fun match(host: String, rules: List<DomainRule>): DomainTestResult {
        val h = normalize(host)
        for (rule in rules) {
            if (rule.enabled && matches(h, rule.pattern)) {
                return DomainTestResult(
                    domain = h,
                    matched = true,
                    matchedRule = rule.pattern,
                    route = "VPN"
                )
            }
        }
        return DomainTestResult(
            domain = h,
            matched = false,
            matchedRule = "",
            route = "DIRECT"
        )
    }
}
