package org.outline.craft.tadar

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.runtime.SideEffect
import androidx.compose.ui.platform.LocalView
import androidx.core.view.WindowCompat
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.core.content.ContextCompat
import org.outline.craft.tadar.model.AppRoute
import org.outline.craft.tadar.model.ServerConfig
import org.outline.craft.tadar.state.AppViewModel
import org.outline.craft.tadar.ui.components.AddServerSheet
import org.outline.craft.tadar.ui.components.ErrorAlertDialog
import org.outline.craft.tadar.ui.components.RenameServerDialog
import org.outline.craft.tadar.ui.components.ServerInfoDialog
import org.outline.craft.tadar.ui.screens.AboutScreen
import org.outline.craft.tadar.ui.screens.DiagnosticsScreen
import org.outline.craft.tadar.ui.screens.DomainsScreen
import org.outline.craft.tadar.ui.screens.ServersScreen
import org.outline.craft.tadar.ui.screens.SettingsScreen
import org.outline.craft.tadar.ui.components.TadarBottomBar
import org.outline.craft.tadar.ui.theme.LocalTadarColors
import org.outline.craft.tadar.ui.theme.TadarTheme

class MainActivity : ComponentActivity() {
    private val viewModel: AppViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        handleIntent(intent)

        setContent {
            val appearance by viewModel.appearance.collectAsState()
            TadarTheme(appearance = appearance) {
                TadarAppRoot(
                    activity = this,
                    viewModel = viewModel
                )
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIntent(intent)
    }

    private fun handleIntent(intent: Intent?) {
        val data = intent?.dataString ?: return
        viewModel.handleIncomingDeepLink(data)
    }
}

@Composable
private fun TadarAppRoot(
    activity: ComponentActivity,
    viewModel: AppViewModel
) {
    val route by viewModel.route.collectAsState()
    val servers by viewModel.servers.collectAsState()
    val domains by viewModel.domains.collectAsState()
    val appearance by viewModel.appearance.collectAsState()
    val status by viewModel.status.collectAsState()
    val activeServerId by viewModel.activeServerId.collectAsState()
    val lastServerId by viewModel.lastServerId.collectAsState()
    val serverErrors by viewModel.serverErrors.collectAsState()
    val connectionProgress by viewModel.connectionProgress.collectAsState()
    val connectionStage by viewModel.connectionStage.collectAsState()
    val logs by viewModel.logs.collectAsState()

    val showAddServer by viewModel.showAddServerDialog.collectAsState()
    val prefilledKey by viewModel.prefilledAccessKey.collectAsState()
    val serverToRename by viewModel.serverToRename.collectAsState()
    val serverToInspect by viewModel.serverToInspect.collectAsState()
    val errorAlert by viewModel.errorAlert.collectAsState()

    var pendingConnectServer by remember { mutableStateOf<ServerConfig?>(null) }

    val vpnPermissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { result ->
        val server = pendingConnectServer
        pendingConnectServer = null
        if (result.resultCode == android.app.Activity.RESULT_OK && server != null) {
            viewModel.connect(server)
        } else if (server != null) {
            viewModel.presentError(
                title = "VPN Permission Required",
                message = "Allow Tadar to create a VPN connection so split-tunnel routing can run.",
                serverId = server.id
            )
        }
    }

    val notificationPermissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { /* Notification is optional; VPN still runs. */ }

    LaunchedEffect(Unit) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                activity,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                notificationPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
            }
        }
    }

    fun requestConnect(server: ServerConfig) {
        val prepareIntent = VpnService.prepare(activity)
        if (prepareIntent != null) {
            pendingConnectServer = server
            vpnPermissionLauncher.launch(prepareIntent)
        } else {
            viewModel.connect(server)
        }
    }

    val isSubScreen = route == AppRoute.DIAGNOSTICS || route == AppRoute.ABOUT
    BackHandler(enabled = route != AppRoute.SERVERS) {
        viewModel.navigate(if (isSubScreen) AppRoute.SETTINGS else AppRoute.SERVERS)
    }

    // Status bar icons: light over the navy server header, dark over light screens.
    val dark = LocalTadarColors.current.isDark
    val view = LocalView.current
    SideEffect {
        WindowCompat.getInsetsController(activity.window, view).apply {
            isAppearanceLightStatusBars = !dark && route != AppRoute.SERVERS
            isAppearanceLightNavigationBars = !dark
        }
    }

    val enabledDomainCount = domains.count { it.enabled }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(LocalTadarColors.current.background)
    ) {
        Box(modifier = Modifier.weight(1f)) {
            when (route) {
                AppRoute.SERVERS -> ServersScreen(
                    servers = servers,
                    activeServerId = activeServerId,
                    lastServerId = lastServerId,
                    status = status,
                    serverErrors = serverErrors,
                    connectionProgress = connectionProgress,
                    connectionStage = connectionStage,
                    enabledDomainCount = enabledDomainCount,
                    onAddKeyClick = { viewModel.openAddServer() },
                    onConnectClick = { requestConnect(it) },
                    onDisconnectClick = { viewModel.disconnect() },
                    onRenameClick = { viewModel.setServerToRename(it) },
                    onInspectClick = { viewModel.setServerToInspect(it) },
                    onRemoveClick = { viewModel.removeServer(it) },
                    onManageDomainsClick = { viewModel.navigate(AppRoute.DOMAINS) },
                    onShowError = { srv, err ->
                        viewModel.presentError(
                            title = "Connection Error",
                            message = "${srv.name} (${srv.addressDisplay})\n\n$err",
                            serverId = srv.id
                        )
                    }
                )

                AppRoute.DOMAINS -> DomainsScreen(
                    domains = domains,
                    connectionState = status.state,
                    onAddDomain = { raw, note -> viewModel.addDomain(raw, note) },
                    onToggleDomain = { viewModel.toggleDomain(it) },
                    onUpdateDomain = { rule, pattern, note -> viewModel.updateDomain(rule, pattern, note) },
                    onRemoveDomain = { viewModel.removeDomain(it) },
                    onClearAll = { viewModel.clearAllDomains() },
                    onApplyPreset = { viewModel.applyPresetPack(it) },
                    onSetPresetEnabled = { pack, enabled -> viewModel.setPresetPackEnabled(pack, enabled) },
                    onRemovePreset = { viewModel.removePresetPack(it) },
                    onResetDefaults = { viewModel.resetToDefaultDomains() },
                    onTestRoute = { viewModel.testDomainRoute(it) },
                    onResolveRemoteDns = { viewModel.resolveViaTunnel(it) }
                )

                AppRoute.SETTINGS -> SettingsScreen(
                    appearance = appearance,
                    connectionLabel = status.state.displayLabel,
                    onSelectAppearance = { viewModel.setAppearance(it) },
                    onOpenDiagnostics = { viewModel.navigate(AppRoute.DIAGNOSTICS) },
                    onOpenAbout = { viewModel.navigate(AppRoute.ABOUT) }
                )

                AppRoute.DIAGNOSTICS -> DiagnosticsScreen(
                    status = status,
                    enabledDomainCount = enabledDomainCount,
                    logs = logs,
                    onClearLogs = { viewModel.clearLogs() },
                    onBack = { viewModel.navigate(AppRoute.SETTINGS) }
                )

                AppRoute.ABOUT -> AboutScreen(onBack = { viewModel.navigate(AppRoute.SETTINGS) })
            }
        }
        if (!isSubScreen) TadarBottomBar(route, onSelect = { viewModel.navigate(it) })
    }

    if (showAddServer) {
        AddServerSheet(
            initialKey = prefilledKey,
            onDismiss = { viewModel.dismissAddServer() },
            onAdd = { rawKey, name -> viewModel.addServer(rawKey, name) }
        )
    }

    serverToRename?.let { srv ->
        RenameServerDialog(
            server = srv,
            onDismiss = { viewModel.setServerToRename(null) },
            onConfirm = { newName -> viewModel.renameServer(srv, newName) }
        )
    }

    serverToInspect?.let { srv ->
        ServerInfoDialog(
            server = srv,
            onDismiss = { viewModel.setServerToInspect(null) }
        )
    }

    errorAlert?.let { alert ->
        ErrorAlertDialog(
            alert = alert,
            onDismiss = { viewModel.dismissError() }
        )
    }
}
