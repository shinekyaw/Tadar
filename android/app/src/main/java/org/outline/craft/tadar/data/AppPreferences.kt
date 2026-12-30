package org.outline.craft.tadar.data

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import org.outline.craft.tadar.model.AppearancePreference
import org.outline.craft.tadar.model.DomainRule
import org.outline.craft.tadar.model.ServerConfig

data class PersistedState(
    val servers: List<ServerConfig>,
    val domains: List<DomainRule>,
    val appearance: AppearancePreference,
    val lastServerId: String?,
    val hasSeededDefaultDomains: Boolean
)

/**
 * Non-sensitive persistence for server metadata, domain rules, and appearance.
 * Raw access keys are NEVER stored here — they live in [KeystoreStorage].
 */
class AppPreferences(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun load(): PersistedState {
        val raw = prefs.getString(KEY_STATE, null)
        if (raw.isNullOrBlank()) {
            return PersistedState(
                servers = emptyList(),
                domains = DomainPresets.defaultRules(),
                appearance = AppearancePreference.SYSTEM,
                lastServerId = null,
                hasSeededDefaultDomains = true
            ).also { save(it) }
        }

        return try {
            val obj = JSONObject(raw)
            val servers = parseServers(obj.optJSONArray("servers"))
            val hasSeeded = obj.optBoolean("hasSeededDefaultDomains", false)
            val loadedDomains = parseDomains(obj.optJSONArray("domains"))
            val domains = if (!hasSeeded && loadedDomains.isEmpty()) {
                DomainPresets.defaultRules()
            } else {
                loadedDomains
            }
            PersistedState(
                servers = servers,
                domains = domains,
                appearance = AppearancePreference.fromRaw(obj.optString("appearance", "system")),
                lastServerId = obj.optString("lastServerId", "").takeIf { it.isNotEmpty() },
                hasSeededDefaultDomains = true
            )
        } catch (_: Exception) {
            PersistedState(
                servers = emptyList(),
                domains = DomainPresets.defaultRules(),
                appearance = AppearancePreference.SYSTEM,
                lastServerId = null,
                hasSeededDefaultDomains = true
            )
        }
    }

    fun save(state: PersistedState) {
        val root = JSONObject().apply {
            put("version", 1)
            put("appearance", state.appearance.rawValue)
            put("lastServerId", state.lastServerId ?: "")
            put("hasSeededDefaultDomains", state.hasSeededDefaultDomains)
            put("servers", serializeServers(state.servers))
            put("domains", serializeDomains(state.domains))
        }
        prefs.edit().putString(KEY_STATE, root.toString()).apply()
    }

    companion object {
        private const val PREFS_NAME = "tadar_app_state"
        private const val KEY_STATE = "state_json"

        fun serializeDomainsToJson(domains: List<DomainRule>): String =
            serializeDomains(domains).toString()

        private fun serializeServers(servers: List<ServerConfig>): JSONArray {
            val arr = JSONArray()
            for (s in servers) {
                arr.put(JSONObject().apply {
                    put("id", s.id)
                    put("name", s.name)
                    put("host", s.host)
                    put("port", s.port)
                    put("method", s.method)
                    put("hasPrefix", s.hasPrefix)
                    put("isDynamic", s.isDynamic)
                    put("redactedKey", s.redactedKey)
                    put("addedAtMs", s.addedAtMs)
                    if (s.lastConnectedAtMs != null) put("lastConnectedAtMs", s.lastConnectedAtMs)
                })
            }
            return arr
        }

        private fun parseServers(arr: JSONArray?): List<ServerConfig> {
            if (arr == null) return emptyList()
            val out = mutableListOf<ServerConfig>()
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                out += ServerConfig(
                    id = o.optString("id"),
                    name = o.optString("name", "Outline Server"),
                    host = o.optString("host", ""),
                    port = o.optInt("port", 0),
                    method = o.optString("method", "Shadowsocks"),
                    hasPrefix = o.optBoolean("hasPrefix", false),
                    isDynamic = o.optBoolean("isDynamic", false),
                    redactedKey = o.optString("redactedKey", ""),
                    addedAtMs = o.optLong("addedAtMs", System.currentTimeMillis()),
                    lastConnectedAtMs = if (o.has("lastConnectedAtMs")) o.optLong("lastConnectedAtMs") else null
                )
            }
            return out
        }

        private fun serializeDomains(domains: List<DomainRule>): JSONArray {
            val arr = JSONArray()
            for (d in domains) {
                arr.put(JSONObject().apply {
                    put("id", d.id)
                    put("pattern", d.pattern)
                    put("enabled", d.enabled)
                    if (!d.note.isNullOrBlank()) put("note", d.note)
                    if (!d.category.isNullOrBlank()) put("category", d.category)
                    put("addedAtMs", d.addedAtMs)
                })
            }
            return arr
        }

        private fun parseDomains(arr: JSONArray?): List<DomainRule> {
            if (arr == null) return emptyList()
            val out = mutableListOf<DomainRule>()
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val pattern = o.optString("pattern", "")
                if (pattern.isEmpty()) continue
                out += DomainRule(
                    id = o.optString("id", pattern),
                    pattern = pattern,
                    enabled = o.optBoolean("enabled", true),
                    note = o.optString("note", "").takeIf { it.isNotEmpty() },
                    category = o.optString("category", "").takeIf { it.isNotEmpty() },
                    addedAtMs = o.optLong("addedAtMs", System.currentTimeMillis())
                )
            }
            return out
        }
    }
}
