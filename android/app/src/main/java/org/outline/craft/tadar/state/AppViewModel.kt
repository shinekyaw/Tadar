package org.outline.craft.tadar.state

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import mobile.Mobile
import org.json.JSONArray
import org.json.JSONObject
import org.outline.craft.tadar.data.AppPreferences
import org.outline.craft.tadar.data.DomainPresetPack
import org.outline.craft.tadar.data.DomainPresets
import org.outline.craft.tadar.data.DomainValidator
import org.outline.craft.tadar.data.KeystoreStorage
import org.outline.craft.tadar.data.PersistedState
import org.outline.craft.tadar.model.AppErrorAlert
import org.outline.craft.tadar.model.AppRoute
import org.outline.craft.tadar.model.AppearancePreference
import org.outline.craft.tadar.model.ConnectionState
import org.outline.craft.tadar.model.DomainRule
import org.outline.craft.tadar.model.DomainTestResult
import org.outline.craft.tadar.model.LogEntry
import org.outline.craft.tadar.model.RemoteDnsResult
import org.outline.craft.tadar.model.ServerConfig
import org.outline.craft.tadar.model.TunnelStatusSnapshot
import org.outline.craft.tadar.vpn.VpnController
import java.util.UUID

class AppViewModel(application: Application) : AndroidViewModel(application) {
    private val prefs = AppPreferences(application)
    private val keystore = KeystoreStorage(application)

    private val _route = MutableStateFlow(AppRoute.SERVERS)
    val route: StateFlow<AppRoute> = _route.asStateFlow()

    private val _servers = MutableStateFlow<List<ServerConfig>>(emptyList())
    val servers: StateFlow<List<ServerConfig>> = _servers.asStateFlow()

    private val _domains = MutableStateFlow<List<DomainRule>>(emptyList())
    val domains: StateFlow<List<DomainRule>> = _domains.asStateFlow()

    private val _appearance = MutableStateFlow(AppearancePreference.SYSTEM)
    val appearance: StateFlow<AppearancePreference> = _appearance.asStateFlow()

    private val _lastServerId = MutableStateFlow<String?>(null)

    private val _showAddServerDialog = MutableStateFlow(false)
    val showAddServerDialog: StateFlow<Boolean> = _showAddServerDialog.asStateFlow()

    private val _prefilledAccessKey = MutableStateFlow("")
    val prefilledAccessKey: StateFlow<String> = _prefilledAccessKey.asStateFlow()

    private val _serverToRename = MutableStateFlow<ServerConfig?>(null)
    val serverToRename: StateFlow<ServerConfig?> = _serverToRename.asStateFlow()

    private val _serverToInspect = MutableStateFlow<ServerConfig?>(null)
    val serverToInspect: StateFlow<ServerConfig?> = _serverToInspect.asStateFlow()

    private val _domainToEdit = MutableStateFlow<DomainRule?>(null)
    val domainToEdit: StateFlow<DomainRule?> = _domainToEdit.asStateFlow()

    private val _errorAlert = MutableStateFlow<AppErrorAlert?>(null)
    val errorAlert: StateFlow<AppErrorAlert?> = _errorAlert.asStateFlow()

    private val _serverErrors = MutableStateFlow<Map<String, String>>(emptyMap())
    val serverErrors: StateFlow<Map<String, String>> = _serverErrors.asStateFlow()

    val status: StateFlow<TunnelStatusSnapshot> = VpnController.status
    val activeServerId: StateFlow<String?> = VpnController.activeServerId
    val connectionStage: StateFlow<String> = VpnController.connectionStage
    val connectionProgress: StateFlow<Float> = VpnController.connectionProgress
    val logs: StateFlow<List<LogEntry>> = VpnController.logs

    init {
        val loaded = prefs.load()
        _servers.value = loaded.servers
        _domains.value = loaded.domains
        _appearance.value = loaded.appearance
        _lastServerId.value = loaded.lastServerId

        viewModelScope.launch {
            VpnController.status.collect { snap ->
                val activeId = VpnController.activeServerId.value
                if (snap.state == ConnectionState.ERROR && activeId != null && !snap.errorMessage.isNullOrBlank()) {
                    _serverErrors.value = _serverErrors.value + (activeId to snap.errorMessage)
                } else if (snap.state == ConnectionState.CONNECTED && activeId != null) {
                    _serverErrors.value = _serverErrors.value - activeId
                    _servers.value = _servers.value.map {
                        if (it.id == activeId) it.copy(lastConnectedAtMs = System.currentTimeMillis()) else it
                    }
                    persist()
                }
            }
        }
    }

    fun navigate(route: AppRoute) {
        _route.value = route
    }

    fun openAddServer(prefill: String = "") {
        _prefilledAccessKey.value = prefill
        _showAddServerDialog.value = true
    }

    fun dismissAddServer() {
        _showAddServerDialog.value = false
        _prefilledAccessKey.value = ""
    }

    fun setServerToRename(server: ServerConfig?) {
        _serverToRename.value = server
    }

    fun setServerToInspect(server: ServerConfig?) {
        _serverToInspect.value = server
    }

    fun setDomainToEdit(rule: DomainRule?) {
        _domainToEdit.value = rule
    }

    fun dismissError() {
        _errorAlert.value = null
    }

    fun presentError(title: String, message: String, serverId: String? = null) {
        _errorAlert.value = AppErrorAlert(title = title, message = message, serverId = serverId)
    }

    fun stateFor(server: ServerConfig): ConnectionState {
        return when {
            activeServerId.value == server.id -> status.value.state
            _serverErrors.value.containsKey(server.id) -> ConnectionState.ERROR
            else -> ConnectionState.DISCONNECTED
        }
    }

    fun setAppearance(pref: AppearancePreference) {
        _appearance.value = pref
        persist()
    }

    fun clearLogs() {
        VpnController.clearLogs()
    }

    suspend fun addServer(rawKey: String, customName: String = ""): String? {
        val trimmed = rawKey.trim()
        if (trimmed.isEmpty()) return "Paste an Outline access key (ss:// or ssconf://)."

        val parsed = withContext(Dispatchers.IO) {
            runCatching { Mobile.parseAccessKeyJSON(trimmed) }
        }
        val jsonText = parsed.getOrElse { err ->
            return err.message ?: "Invalid Outline access key."
        }

        return try {
            val root = JSONObject(jsonText)
            val info = root.getJSONObject("info")
            val redacted = root.optString("rawKeyRedacted", "")
            val serverId = UUID.randomUUID().toString()
            val resolvedName = customName.trim().ifEmpty {
                info.optString("name", "").ifEmpty {
                    info.optString("host", "Outline Server")
                }
            }
            val server = ServerConfig(
                id = serverId,
                name = resolvedName,
                host = info.optString("host", ""),
                port = info.optInt("port", 0),
                method = info.optString("method", "Shadowsocks"),
                hasPrefix = info.optBoolean("hasPrefix", false),
                isDynamic = info.optBoolean("isDynamic", false),
                redactedKey = redacted,
                addedAtMs = System.currentTimeMillis()
            )
            keystore.saveAccessKey(serverId, trimmed)
            _servers.value = _servers.value + server
            persist()
            VpnController.addLog("info", "Added server ${server.name} (${server.addressDisplay})")
            null
        } catch (e: Exception) {
            e.message ?: "Could not parse server metadata."
        }
    }

    fun renameServer(server: ServerConfig, newName: String) {
        val clean = newName.trim()
        if (clean.isEmpty()) return
        _servers.value = _servers.value.map { if (it.id == server.id) it.copy(name = clean) else it }
        persist()
    }

    fun removeServer(server: ServerConfig) {
        if (activeServerId.value == server.id && status.value.state != ConnectionState.DISCONNECTED) {
            VpnController.stopTunnel(getApplication())
        }
        keystore.deleteAccessKey(server.id)
        _servers.value = _servers.value.filterNot { it.id == server.id }
        _serverErrors.value = _serverErrors.value - server.id
        if (_lastServerId.value == server.id) _lastServerId.value = null
        persist()
        VpnController.addLog("info", "Removed server ${server.name}")
    }

    fun connect(server: ServerConfig) {
        val rawKey = keystore.loadAccessKey(server.id)
        if (rawKey.isNullOrBlank()) {
            val msg = "Stored access key for ${server.name} is missing. Remove and re-add this server."
            _serverErrors.value = _serverErrors.value + (server.id to msg)
            presentError("Key Missing", msg, server.id)
            return
        }
        _serverErrors.value = _serverErrors.value - server.id
        _lastServerId.value = server.id
        persist()
        val domainsJson = AppPreferences.serializeDomainsToJson(_domains.value)
        VpnController.startTunnel(
            context = getApplication(),
            serverId = server.id,
            serverName = server.name,
            accessKey = rawKey,
            domainsJson = domainsJson
        )
    }

    fun disconnect() {
        VpnController.stopTunnel(getApplication())
    }

    fun handleIncomingDeepLink(url: String) {
        val lower = url.lowercase()
        if (lower.startsWith("ss://") || lower.startsWith("ssconf://")) {
            _route.value = AppRoute.SERVERS
            openAddServer(url)
        }
    }

    // --- Domain Rule Management ---

    fun addDomain(raw: String, note: String): String? {
        val validated = DomainValidator.validate(raw).getOrElse { return it.message }
        if (_domains.value.any { it.pattern == validated }) {
            return "'$validated' is already in your domain list."
        }
        val rule = DomainRule(
            pattern = validated,
            enabled = true,
            note = note.trim().takeIf { it.isNotEmpty() },
            category = "custom"
        )
        _domains.value = listOf(rule) + _domains.value
        persistAndReloadDomains()
        return null
    }

    fun updateDomain(rule: DomainRule, rawPattern: String, note: String): String? {
        val validated = DomainValidator.validate(rawPattern).getOrElse { return it.message }
        if (_domains.value.any { it.id != rule.id && it.pattern == validated }) {
            return "'$validated' already exists."
        }
        _domains.value = _domains.value.map {
            if (it.id == rule.id) {
                it.copy(pattern = validated, note = note.trim().takeIf { n -> n.isNotEmpty() })
            } else it
        }
        persistAndReloadDomains()
        return null
    }

    fun toggleDomain(rule: DomainRule) {
        _domains.value = _domains.value.map {
            if (it.id == rule.id) it.copy(enabled = !it.enabled) else it
        }
        persistAndReloadDomains()
    }

    fun removeDomain(rule: DomainRule) {
        _domains.value = _domains.value.filterNot { it.id == rule.id }
        persistAndReloadDomains()
    }

    fun clearAllDomains() {
        _domains.value = emptyList()
        persistAndReloadDomains()
    }

    fun applyPresetPack(pack: DomainPresetPack) {
        val current = _domains.value.toMutableList()
        val byPattern = current.associateByTo(mutableMapOf()) { it.pattern }
        for (entry in pack.entries) {
            val norm = DomainValidator.validate(entry.pattern).getOrNull() ?: continue
            val existing = byPattern[norm]
            if (existing != null) {
                val idx = current.indexOfFirst { it.id == existing.id }
                if (idx >= 0) current[idx] = existing.copy(enabled = true)
            } else {
                val added = DomainRule(
                    id = "preset-${pack.id}-$norm",
                    pattern = norm,
                    enabled = true,
                    note = entry.note,
                    category = pack.id
                )
                current.add(added)
                byPattern[norm] = added
            }
        }
        _domains.value = current
        persistAndReloadDomains()
    }

    fun setPresetPackEnabled(pack: DomainPresetPack, enabled: Boolean) {
        val patterns = pack.entries.mapNotNull { DomainValidator.validate(it.pattern).getOrNull() }.toSet()
        _domains.value = _domains.value.map {
            if (patterns.contains(it.pattern)) it.copy(enabled = enabled) else it
        }
        persistAndReloadDomains()
    }

    fun removePresetPack(pack: DomainPresetPack) {
        val patterns = pack.entries.mapNotNull { DomainValidator.validate(it.pattern).getOrNull() }.toSet()
        _domains.value = _domains.value.filterNot { patterns.contains(it.pattern) }
        persistAndReloadDomains()
    }

    fun resetToDefaultDomains() {
        _domains.value = DomainPresets.defaultRules()
        persistAndReloadDomains()
    }

    fun testDomainRoute(host: String): DomainTestResult =
        DomainValidator.match(host, _domains.value)

    suspend fun resolveViaTunnel(domain: String): Result<RemoteDnsResult> =
        withContext(Dispatchers.IO) {
            val raw = VpnController.resolveDomainJson(domain).getOrElse { return@withContext Result.failure(it) }
            runCatching {
                val obj = JSONObject(raw)
                RemoteDnsResult(
                    domain = obj.optString("domain", domain),
                    ipv4 = obj.optJSONArray("ipv4").toStringList(),
                    ipv6 = obj.optJSONArray("ipv6").toStringList()
                )
            }
        }

    private fun JSONArray?.toStringList(): List<String> {
        if (this == null) return emptyList()
        return buildList {
            for (i in 0 until length()) {
                val v = optString(i)
                if (v.isNotEmpty()) add(v)
            }
        }
    }

    private fun persistAndReloadDomains() {
        persist()
        if (status.value.state == ConnectionState.CONNECTED) {
            VpnController.reloadDomains(AppPreferences.serializeDomainsToJson(_domains.value))
        }
    }

    private fun persist() {
        prefs.save(
            PersistedState(
                servers = _servers.value,
                domains = _domains.value,
                appearance = _appearance.value,
                lastServerId = _lastServerId.value,
                hasSeededDefaultDomains = true
            )
        )
    }
}
