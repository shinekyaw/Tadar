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
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.DrawerValue
import androidx.compose.material3.ModalNavigationDrawer
import androidx.compose.material3.rememberDrawerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.core.content.ContextCompat
import kotlinx.coroutines.launch
import org.outline.craft.tadar.model.AppRoute
import org.outline.craft.tadar.model.ServerConfig
import org.outline.craft.tadar.state.AppViewModel
import org.outline.craft.tadar.ui.components.AddServerDialog
import org.outline.craft.tadar.ui.components.EditDomainDialog
import org.outline.craft.tadar.ui.components.ErrorAlertDialog
import org.outline.craft.tadar.ui.components.RenameServerDialog
import org.outline.craft.tadar.ui.components.ServerInfoDialog
import org.outline.craft.tadar.ui.components.TadarDrawerContent
import org.outline.craft.tadar.ui.components.TadarTopBar
import org.outline.craft.tadar.ui.screens.AboutScreen
import org.outline.craft.tadar.ui.screens.AppearanceScreen
import org.outline.craft.tadar.ui.screens.DiagnosticsScreen
import org.outline.craft.tadar.ui.screens.DomainsScreen
import org.outline.craft.tadar.ui.screens.ServersScreen
import org.outline.craft.tadar.ui.theme.TadarTheme

class MainActivity : ComponentActivity() {
    private val viewModel: AppViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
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
    val serverErrors by viewModel.serverErrors.collectAsState()
    val connectionProgress by viewModel.connectionProgress.collectAsState()
    val connectionStage by viewModel.connectionStage.collectAsState()
    val logs by viewModel.logs.collectAsState()

    val showAddServer by viewModel.showAddServerDialog.collectAsState()
    val prefilledKey by viewModel.prefilledAccessKey.collectAsState()
    val serverToRename by viewModel.serverToRename.collectAsState()
    val serverToInspect by viewModel.serverToInspect.collectAsState()
    val domainToEdit by viewModel.domainToEdit.collectAsState()
    val errorAlert by viewModel.errorAlert.collectAsState()

    val drawerState = rememberDrawerState(DrawerValue.Closed)
    val scope = rememberCoroutineScope()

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

    BackHandler(enabled = drawerState.isOpen || route != AppRoute.SERVERS) {
        if (drawerState.isOpen) {
            scope.launch { drawerState.close() }
        } else {
            viewModel.navigate(AppRoute.SERVERS)
        }
    }

    val enabledDomainCount = domains.count { it.enabled }

    ModalNavigationDrawer(
        drawerState = drawerState,
        gesturesEnabled = route == AppRoute.SERVERS,
        drawerContent = {
            TadarDrawerContent(
                currentRoute = route,
                enabledDomainCount = enabledDomainCount,
                onNavigate = { target ->
                    scope.launch { drawerState.close() }
                    viewModel.navigate(target)
                }
            )
        }
    ) {
        Column(modifier = Modifier.fillMaxSize()) {
            TadarTopBar(
                route = route,
                onMenuClick = { scope.launch { drawerState.open() } },
                onBackClick = { viewModel.navigate(AppRoute.SERVERS) },
                onAddClick = { viewModel.openAddServer() }
            )

            Box(modifier = Modifier.weight(1f)) {
                when (route) {
                    AppRoute.SERVERS -> ServersScreen(
                        servers = servers,
                        activeServerId = activeServerId,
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
                        onEditDomain = { viewModel.setDomainToEdit(it) },
                        onRemoveDomain = { viewModel.removeDomain(it) },
                        onClearAll = { viewModel.clearAllDomains() },
                        onApplyPreset = { viewModel.applyPresetPack(it) },
                        onSetPresetEnabled = { pack, enabled -> viewModel.setPresetPackEnabled(pack, enabled) },
                        onRemovePreset = { viewModel.removePresetPack(it) },
                        onResetDefaults = { viewModel.resetToDefaultDomains() },
                        onTestRoute = { viewModel.testDomainRoute(it) },
                        onResolveRemoteDns = { viewModel.resolveViaTunnel(it) }
                    )

                    AppRoute.APPEARANCE -> AppearanceScreen(
                        current = appearance,
                        onSelect = { viewModel.setAppearance(it) }
                    )

                    AppRoute.DIAGNOSTICS -> DiagnosticsScreen(
                        status = status,
                        enabledDomainCount = enabledDomainCount,
                        logs = logs,
                        onClearLogs = { viewModel.clearLogs() }
                    )

                    AppRoute.ABOUT -> AboutScreen()
                }
            }
        }
    }

    if (showAddServer) {
        AddServerDialog(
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

    domainToEdit?.let { rule ->
        EditDomainDialog(
            rule = rule,
            onDismiss = { viewModel.setDomainToEdit(null) },
            onSave = { pattern, note -> viewModel.updateDomain(rule, pattern, note) }
        )
    }

    errorAlert?.let { alert ->
        ErrorAlertDialog(
            alert = alert,
            onDismiss = { viewModel.dismissError() }
        )
    }
}
