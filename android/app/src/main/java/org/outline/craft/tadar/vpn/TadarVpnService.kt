package org.outline.craft.tadar.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.system.OsConstants
import androidx.core.app.NotificationCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import mobile.EventListener
import mobile.Mobile
import mobile.PacketWriter
import mobile.TunnelSession
import org.json.JSONObject
import org.outline.craft.tadar.MainActivity
import org.outline.craft.tadar.R
import org.outline.craft.tadar.model.ConnectionState
import org.outline.craft.tadar.model.TrafficStats
import org.outline.craft.tadar.model.TunnelStatusSnapshot
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.Inet4Address
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Android VpnService executing the real Go Outline SDK + Fake-IP + go-tun2socks
 * engine (`bridge/mobile` compiled to `outlinecraftbridge.aar`).
 *
 * Routing design:
 *  - Only synthetic Fake-IP ranges (198.18.0.0/15 & fd00:198:18::/64) enter the TUN interface.
 *  - Device DNS is directed to 198.18.0.1 (inside 198.18.0.0/15); matching domains receive
 *    Fake-IP A/AAAA answers and are dialed remotely through the encrypted Outline server, while
 *    non-matching domains forward directly to the active network's upstream DNS resolver.
 *  - Our own app package is excluded via [VpnService.Builder.addDisallowedApplication] so the
 *    Shadowsocks connection and direct upstream DNS queries never loop into the TUN interface.
 */
class TadarVpnService : VpnService() {

    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val isStopping = AtomicBoolean(false)

    @Volatile
    private var tunInterface: ParcelFileDescriptor? = null
    @Volatile
    private var tunOutputStream: FileOutputStream? = null
    @Volatile
    private var session: TunnelSession? = null
    @Volatile
    private var currentServerName: String = "Tadar"
    @Volatile
    private var currentUpstreamDns: String = "1.1.1.1:53"

    private var readerJob: Job? = null
    private var statsJob: Job? = null
    private var connectJob: Job? = null

    override fun onCreate() {
        super.onCreate()
        VpnController.attachService(this)
        ensureNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_CONNECT -> {
                val serverId = intent.getStringExtra(EXTRA_SERVER_ID) ?: return START_NOT_STICKY
                val serverName = intent.getStringExtra(EXTRA_SERVER_NAME) ?: "Outline Server"
                val accessKey = intent.getStringExtra(EXTRA_ACCESS_KEY) ?: ""
                val domainsJson = intent.getStringExtra(EXTRA_DOMAINS_JSON) ?: "[]"
                startForegroundCompat(buildNotification("Connecting to $serverName..."))
                beginConnect(serverId, serverName, accessKey, domainsJson)
            }

            ACTION_DISCONNECT -> {
                requestDisconnect()
            }
        }
        return START_NOT_STICKY
    }

    override fun onRevoke() {
        VpnController.addLog("warn", "VPN permission revoked by system")
        requestDisconnect()
        super.onRevoke()
    }

    override fun onDestroy() {
        teardownTunnel(emitDisconnected = true)
        VpnController.detachService(this)
        serviceScope.cancel()
        super.onDestroy()
    }

    fun requestDisconnect() {
        if (!isStopping.compareAndSet(false, true)) return
        VpnController.updateState(ConnectionState.DISCONNECTING, null)
        VpnController.updateProgress(0.5f, "Disconnecting...")
        serviceScope.launch {
            teardownTunnel(emitDisconnected = true)
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            isStopping.set(false)
        }
    }

    fun reloadDomains(domainsJson: String) {
        val active = session ?: return
        serviceScope.launch {
            try {
                active.updateDomainsJSON(domainsJson)
            } catch (e: Exception) {
                VpnController.addLog("warn", "Domain hot-reload failed: ${e.message}")
            }
        }
    }

    fun resolveDomainJson(domain: String): Result<String> {
        val active = session ?: return Result.failure(IllegalStateException("Not connected to an Outline server."))
        return try {
            Result.success(active.resolveDomainJSON(domain))
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    private fun beginConnect(
        serverId: String,
        serverName: String,
        accessKey: String,
        domainsJson: String
    ) {
        connectJob?.cancel()
        isStopping.set(false)
        currentServerName = serverName
        VpnController.setActiveServerId(serverId)

        connectJob = serviceScope.launch {
            teardownTunnel(emitDisconnected = false)

            VpnController.updateState(ConnectionState.CONNECTING, null)
            VpnController.updateProgress(0.2f, "Detecting upstream DNS...")
            val upstreamDns = detectUpstreamDns()
            currentUpstreamDns = upstreamDns
            VpnController.addLog("info", "Upstream DNS for direct domains: $upstreamDns")

            VpnController.updateProgress(0.4f, "Initializing Outline SDK & verifying tunnel...")
            val newSession = Mobile.newTunnelSession(
                object : PacketWriter {
                    override fun writePacket(packet: ByteArray?) {
                        if (packet == null || packet.isEmpty()) return
                        val out = tunOutputStream ?: return
                        try {
                            synchronized(out) {
                                out.write(packet)
                            }
                        } catch (_: Exception) {
                            // Interface closing during shutdown.
                        }
                    }
                },
                object : EventListener {
                    override fun onStateChange(state: String?, message: String?) {
                        val mapped = ConnectionState.fromRaw(state)
                        if (mapped == ConnectionState.ERROR && !message.isNullOrBlank()) {
                            VpnController.addLog("error", message)
                            VpnController.updateState(ConnectionState.ERROR, message)
                        }
                    }

                    override fun onLog(level: String?, message: String?) {
                        if (!message.isNullOrBlank()) {
                            VpnController.addLog(level ?: "info", message)
                        }
                    }
                }
            )
            newSession.setUpstreamDNS(upstreamDns)

            try {
                newSession.start(accessKey, domainsJson)
            } catch (e: Exception) {
                val msg = e.message ?: "Failed to connect to Outline server"
                VpnController.addLog("error", msg)
                VpnController.updateState(ConnectionState.ERROR, msg)
                VpnController.updateProgress(0f, "")
                newSession.stop()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return@launch
            }

            VpnController.updateProgress(0.8f, "Configuring split-tunnel interface...")
            val pfd = establishTun(serverName)
            if (pfd == null) {
                val msg = "Android failed to establish VPN TUN interface (permission denied or revoked)."
                VpnController.addLog("error", msg)
                VpnController.updateState(ConnectionState.ERROR, msg)
                newSession.stop()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return@launch
            }

            session = newSession
            tunInterface = pfd
            tunOutputStream = FileOutputStream(pfd.fileDescriptor)

            startPacketLoop(pfd, newSession)
            startStatsLoop(newSession)

            updateNotification("Connected to $serverName")
            pushSnapshot(newSession)
            VpnController.updateState(ConnectionState.CONNECTED, null)
            VpnController.updateProgress(1f, "Connected")
            VpnController.addLog("info", "Split-tunnel VPN active for $serverName")
        }
    }

    private fun establishTun(serverName: String): ParcelFileDescriptor? {
        return try {
            val builder = Builder()
                .setSession("Tadar - $serverName")
                .setMtu(TUN_MTU)
                .addAddress(Mobile.fakeIPv4Client(), 15)
                .addRoute(Mobile.fakeIPv4Subnet(), 15)
                .addDnsServer(Mobile.fakeIPv4Gateway())
                .addAddress(Mobile.fakeIPv6Client(), Mobile.fakeIPv6Prefix().toInt())
                .addRoute(Mobile.fakeIPv6Subnet(), Mobile.fakeIPv6Prefix().toInt())
                .allowFamily(OsConstants.AF_INET)
                .allowFamily(OsConstants.AF_INET6)
                .setBlocking(true)

            try {
                // Exclude our own app so Outline transport & direct upstream DNS never loop.
                builder.addDisallowedApplication(packageName)
            } catch (e: Exception) {
                VpnController.addLog("warn", "Could not exclude self package from VPN: ${e.message}")
            }

            val launchIntent = Intent(this, MainActivity::class.java)
            val pi = PendingIntent.getActivity(
                this,
                0,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            builder.setConfigureIntent(pi)

            builder.establish()
        } catch (e: Exception) {
            VpnController.addLog("error", "TUN establish error: ${e.message}")
            null
        }
    }

    private fun startPacketLoop(pfd: ParcelFileDescriptor, activeSession: TunnelSession) {
        readerJob?.cancel()
        readerJob = serviceScope.launch {
            val input = FileInputStream(pfd.fileDescriptor)
            val buffer = ByteBuffer.allocate(MAX_PACKET_SIZE)
            while (isActive) {
                val read = try {
                    input.channel.read(buffer)
                } catch (_: Exception) {
                    break
                }
                if (read > 0) {
                    val packet = ByteArray(read)
                    buffer.flip()
                    buffer.get(packet, 0, read)
                    buffer.clear()
                    try {
                        activeSession.writePacket(packet)
                    } catch (_: Exception) {
                        // Drop packet if lwIP is shutting down.
                    }
                } else if (read < 0) {
                    break
                }
            }
        }
    }

    private fun startStatsLoop(activeSession: TunnelSession) {
        statsJob?.cancel()
        statsJob = serviceScope.launch {
            while (isActive) {
                pushSnapshot(activeSession)
                delay(1000L)
            }
        }
    }

    private fun pushSnapshot(activeSession: TunnelSession) {
        try {
            val raw = activeSession.statsJSON()
            val obj = JSONObject(raw)
            val statsObj = obj.optJSONObject("stats")
            val stats = if (statsObj != null) {
                TrafficStats(
                    bytesUp = statsObj.optLong("bytesUp", 0L),
                    bytesDown = statsObj.optLong("bytesDown", 0L),
                    activeConns = statsObj.optLong("activeConns", 0L),
                    totalConns = statsObj.optLong("totalConns", 0L)
                )
            } else {
                TrafficStats()
            }
            val connectedAt = obj.optLong("connectedAt", 0L).takeIf { it > 0L }
            val latencyMs = obj.optLong("latencyMs", 0L).takeIf { it > 0L }
            VpnController.updateSnapshot(
                TunnelStatusSnapshot(
                    state = ConnectionState.fromRaw(obj.optString("state", "connected")),
                    activeDomains = obj.optInt("activeDomains", 0),
                    fakeIpMappings = obj.optInt("fakeIpMappings", 0),
                    stats = stats,
                    connectedAtEpochSec = connectedAt,
                    latencyMs = latencyMs,
                    upstreamDns = currentUpstreamDns
                )
            )
        } catch (_: Exception) {
            // Ignore transient JSON errors during shutdown.
        }
    }

    private fun teardownTunnel(emitDisconnected: Boolean) {
        readerJob?.cancel()
        readerJob = null
        statsJob?.cancel()
        statsJob = null

        val active = session
        session = null
        if (active != null) {
            try {
                active.stop()
            } catch (_: Exception) {
            }
        }

        tunOutputStream = null
        val pfd = tunInterface
        tunInterface = null
        if (pfd != null) {
            try {
                pfd.close()
            } catch (_: Exception) {
            }
        }

        if (emitDisconnected) {
            VpnController.updateSnapshot(TunnelStatusSnapshot(state = ConnectionState.DISCONNECTED))
            VpnController.setActiveServerId(null)
            VpnController.updateProgress(0f, "")
            VpnController.addLog("info", "Disconnected")
        }
    }

    private fun detectUpstreamDns(): String {
        return try {
            val cm = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
            val network = cm.activeNetwork
            val linkProps = if (network != null) cm.getLinkProperties(network) else null
            val dnsList = linkProps?.dnsServers.orEmpty()
            val candidate = dnsList.firstOrNull { addr ->
                val host = addr.hostAddress ?: return@firstOrNull false
                addr is Inet4Address && host != Mobile.fakeIPv4Gateway() && !addr.isLoopbackAddress
            } ?: dnsList.firstOrNull { addr ->
                val host = addr.hostAddress ?: return@firstOrNull false
                host != Mobile.fakeIPv4Gateway() && host != Mobile.fakeIPv6Gateway() && !addr.isLoopbackAddress
            }
            val host = candidate?.hostAddress
            if (host.isNullOrBlank()) {
                "1.1.1.1:53"
            } else if (host.contains(':')) {
                "[$host]:53"
            } else {
                "$host:53"
            }
        } catch (_: Exception) {
            "1.1.1.1:53"
        }
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                getString(R.string.vpn_notification_channel_name),
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = getString(R.string.vpn_notification_channel_desc)
                setShowBadge(false)
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    private fun buildNotification(text: String): Notification {
        val openIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val disconnectIntent = PendingIntent.getService(
            this,
            1,
            Intent(this, TadarVpnService::class.java).apply { action = ACTION_DISCONNECT },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_vpn_status)
            .setColor(0xFF2B7FFF.toInt())
            .setContentTitle("Tadar")
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openIntent)
            .addAction(0, "Disconnect", disconnectIntent)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }

    private fun updateNotification(text: String) {
        val nm = getSystemService(NotificationManager::class.java)
        nm.notify(NOTIFICATION_ID, buildNotification(text))
    }

    private fun startForegroundCompat(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    companion object {
        const val ACTION_CONNECT = "org.outline.craft.tadar.action.CONNECT"
        const val ACTION_DISCONNECT = "org.outline.craft.tadar.action.DISCONNECT"
        const val EXTRA_SERVER_ID = "server_id"
        const val EXTRA_SERVER_NAME = "server_name"
        const val EXTRA_ACCESS_KEY = "access_key"
        const val EXTRA_DOMAINS_JSON = "domains_json"

        private const val CHANNEL_ID = "tadar_vpn_status"
        private const val NOTIFICATION_ID = 1001
        private const val TUN_MTU = 1500
        private const val MAX_PACKET_SIZE = 32767
    }
}
