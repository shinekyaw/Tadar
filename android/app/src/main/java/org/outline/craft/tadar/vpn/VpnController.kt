package org.outline.craft.tadar.vpn

import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.outline.craft.tadar.model.ConnectionState
import org.outline.craft.tadar.model.LogEntry
import org.outline.craft.tadar.model.TunnelStatusSnapshot
import java.lang.ref.WeakReference

/**
 * Shared in-process state bus between [TadarVpnService] and the Compose UI.
 */
object VpnController {
    private const val MAX_LOGS = 250

    private val _status = MutableStateFlow(TunnelStatusSnapshot())
    val status: StateFlow<TunnelStatusSnapshot> = _status.asStateFlow()

    private val _activeServerId = MutableStateFlow<String?>(null)
    val activeServerId: StateFlow<String?> = _activeServerId.asStateFlow()

    private val _connectionStage = MutableStateFlow("")
    val connectionStage: StateFlow<String> = _connectionStage.asStateFlow()

    private val _connectionProgress = MutableStateFlow(0f)
    val connectionProgress: StateFlow<Float> = _connectionProgress.asStateFlow()

    private val _logs = MutableStateFlow<List<LogEntry>>(emptyList())
    val logs: StateFlow<List<LogEntry>> = _logs.asStateFlow()

    @Volatile
    private var serviceRef: WeakReference<TadarVpnService>? = null

    fun attachService(service: TadarVpnService) {
        serviceRef = WeakReference(service)
    }

    fun detachService(service: TadarVpnService) {
        if (serviceRef?.get() === service) {
            serviceRef = null
        }
    }

    fun startTunnel(
        context: Context,
        serverId: String,
        serverName: String,
        accessKey: String,
        domainsJson: String
    ) {
        _activeServerId.value = serverId
        updateProgress(0.15f, "Starting VPN service...")
        updateState(ConnectionState.CONNECTING, null)

        val intent = Intent(context, TadarVpnService::class.java).apply {
            action = TadarVpnService.ACTION_CONNECT
            putExtra(TadarVpnService.EXTRA_SERVER_ID, serverId)
            putExtra(TadarVpnService.EXTRA_SERVER_NAME, serverName)
            putExtra(TadarVpnService.EXTRA_ACCESS_KEY, accessKey)
            putExtra(TadarVpnService.EXTRA_DOMAINS_JSON, domainsJson)
        }
        ContextCompat.startForegroundService(context, intent)
    }

    fun stopTunnel(context: Context) {
        val service = serviceRef?.get()
        if (service != null) {
            service.requestDisconnect()
        } else {
            val intent = Intent(context, TadarVpnService::class.java).apply {
                action = TadarVpnService.ACTION_DISCONNECT
            }
            context.startService(intent)
            updateState(ConnectionState.DISCONNECTED, null)
            _activeServerId.value = null
            updateProgress(0f, "")
        }
    }

    fun reloadDomains(domainsJson: String) {
        serviceRef?.get()?.reloadDomains(domainsJson)
    }

    fun resolveDomainJson(domain: String): Result<String> {
        val service = serviceRef?.get()
            ?: return Result.failure(IllegalStateException("Not connected to an Outline server."))
        return service.resolveDomainJson(domain)
    }

    fun updateState(state: ConnectionState, errorMessage: String?) {
        _status.value = _status.value.copy(
            state = state,
            errorMessage = errorMessage
        )
        if (state == ConnectionState.CONNECTED) {
            _connectionProgress.value = 1f
            _connectionStage.value = "Connected"
        } else if (state == ConnectionState.DISCONNECTED) {
            _connectionProgress.value = 0f
            _connectionStage.value = ""
        }
    }

    fun updateProgress(progress: Float, stage: String) {
        _connectionProgress.value = progress.coerceIn(0f, 1f)
        _connectionStage.value = stage
    }

    fun updateSnapshot(snapshot: TunnelStatusSnapshot) {
        _status.value = snapshot
    }

    fun setActiveServerId(serverId: String?) {
        _activeServerId.value = serverId
    }

    fun addLog(level: String, message: String) {
        val current = _logs.value
        val next = ArrayList<LogEntry>(minOf(current.size + 1, MAX_LOGS))
        next.add(LogEntry(level = level, message = message))
        val keep = minOf(current.size, MAX_LOGS - 1)
        for (i in 0 until keep) next.add(current[i])
        _logs.value = next
    }

    fun clearLogs() {
        _logs.value = emptyList()
    }
}
