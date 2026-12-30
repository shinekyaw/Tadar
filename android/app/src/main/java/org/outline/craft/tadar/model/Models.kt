package org.outline.craft.tadar.model

import java.util.UUID

enum class ConnectionState(val rawValue: String, val displayLabel: String) {
    DISCONNECTED("disconnected", "Disconnected"),
    CONNECTING("connecting", "Connecting..."),
    CONNECTED("connected", "Connected"),
    RECONNECTING("reconnecting", "Reconnecting..."),
    DISCONNECTING("disconnecting", "Disconnecting..."),
    ERROR("error", "Connection failed");

    companion object {
        fun fromRaw(value: String?): ConnectionState =
            entries.firstOrNull { it.rawValue.equals(value, ignoreCase = true) } ?: DISCONNECTED
    }
}

enum class AppearancePreference(val rawValue: String, val title: String) {
    SYSTEM("system", "System"),
    LIGHT("light", "Light"),
    DARK("dark", "Dark");

    companion object {
        fun fromRaw(value: String?): AppearancePreference =
            entries.firstOrNull { it.rawValue.equals(value, ignoreCase = true) } ?: SYSTEM
    }
}

enum class AppRoute(val title: String) {
    SERVERS("Tadar"),
    DOMAINS("Domains"),
    APPEARANCE("Appearance"),
    DIAGNOSTICS("Diagnostics"),
    ABOUT("About")
}

/**
 * Non-sensitive server metadata persisted in SharedPreferences.
 * Raw access keys (ss://, ssconf://, secrets) are stored ONLY in Android Keystore-backed
 * EncryptedSharedPreferences.
 */
data class ServerConfig(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val host: String,
    val port: Int,
    val method: String,
    val hasPrefix: Boolean = false,
    val isDynamic: Boolean = false,
    val redactedKey: String = "",
    val addedAtMs: Long = System.currentTimeMillis(),
    val lastConnectedAtMs: Long? = null
) {
    val addressDisplay: String
        get() = when {
            host.isEmpty() -> "Outline SDK Transport"
            port > 0 -> "$host:$port"
            else -> host
        }
}

/** A validated domain routing rule. */
data class DomainRule(
    val id: String = UUID.randomUUID().toString(),
    val pattern: String,
    val enabled: Boolean = true,
    val note: String? = null,
    val category: String? = null,
    val addedAtMs: Long = System.currentTimeMillis()
) {
    val isWildcard: Boolean get() = pattern.startsWith("*.")
    val baseDomain: String get() = if (isWildcard) pattern.drop(2) else pattern
    val scopeBadge: String
        get() = when {
            !enabled -> "Bypassed"
            isWildcard -> "Wildcard"
            else -> "Exact"
        }
    val displayCategory: String
        get() = if (category.isNullOrBlank()) "custom" else category
}

data class TrafficStats(
    val bytesUp: Long = 0L,
    val bytesDown: Long = 0L,
    val activeConns: Long = 0L,
    val totalConns: Long = 0L
)

data class TunnelStatusSnapshot(
    val state: ConnectionState = ConnectionState.DISCONNECTED,
    val activeDomains: Int = 0,
    val fakeIpMappings: Int = 0,
    val stats: TrafficStats = TrafficStats(),
    val connectedAtEpochSec: Long? = null,
    val latencyMs: Long? = null,
    val errorMessage: String? = null,
    val upstreamDns: String? = null
)

data class ParsedKeyInfo(
    val name: String,
    val host: String,
    val port: Int,
    val method: String,
    val hasPrefix: Boolean,
    val isDynamic: Boolean,
    val isOutlineSdkUrl: Boolean,
    val transportDesc: String,
    val rawKeyRedacted: String
)

data class LogEntry(
    val id: String = UUID.randomUUID().toString(),
    val timestampMs: Long = System.currentTimeMillis(),
    val level: String,
    val message: String
)

data class DomainTestResult(
    val domain: String,
    val matched: Boolean,
    val matchedRule: String,
    val route: String
)

data class RemoteDnsResult(
    val domain: String,
    val ipv4: List<String>,
    val ipv6: List<String>
)

data class AppErrorAlert(
    val title: String,
    val message: String,
    val serverId: String? = null
)

object ByteFormatter {
    private val units = arrayOf("B", "KB", "MB", "GB", "TB")

    fun format(bytes: Long): String {
        val safe = bytes.coerceAtLeast(0L)
        var value = safe.toDouble()
        var idx = 0
        while (value >= 1024.0 && idx < units.lastIndex) {
            value /= 1024.0
            idx++
        }
        return if (idx == 0) "$safe B" else String.format("%.1f %s", value, units[idx])
    }
}

object DurationFormatter {
    fun formatSeconds(seconds: Long): String {
        val total = seconds.coerceAtLeast(0L)
        val hours = total / 3600
        val minutes = (total % 3600) / 60
        val secs = total % 60
        return if (hours > 0) {
            String.format("%02d:%02d:%02d", hours, minutes, secs)
        } else {
            String.format("%02d:%02d", minutes, secs)
        }
    }
}
