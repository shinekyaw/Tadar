package org.outline.craft.tadar.ui.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Public
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Sync
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.outlined.Shield
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import org.outline.craft.tadar.model.ByteFormatter
import org.outline.craft.tadar.model.ConnectionState
import org.outline.craft.tadar.model.DurationFormatter
import org.outline.craft.tadar.model.ServerConfig
import org.outline.craft.tadar.model.TunnelStatusSnapshot
import org.outline.craft.tadar.ui.components.ConnectionIndicator
import org.outline.craft.tadar.ui.theme.LocalTadarColors
import org.outline.craft.tadar.ui.theme.OutlinePalette

@Composable
fun ServersScreen(
    servers: List<ServerConfig>,
    activeServerId: String?,
    status: TunnelStatusSnapshot,
    serverErrors: Map<String, String>,
    connectionProgress: Float,
    connectionStage: String,
    enabledDomainCount: Int,
    onAddKeyClick: () -> Unit,
    onConnectClick: (ServerConfig) -> Unit,
    onDisconnectClick: () -> Unit,
    onRenameClick: (ServerConfig) -> Unit,
    onInspectClick: (ServerConfig) -> Unit,
    onRemoveClick: (ServerConfig) -> Unit,
    onManageDomainsClick: () -> Unit,
    onShowError: (ServerConfig, String) -> Unit
) {
    val colors = LocalTadarColors.current

    if (servers.isEmpty()) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .background(colors.background),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Spacer(Modifier.weight(1f))

            Column(
                modifier = Modifier.padding(horizontal = 24.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Box(
                    modifier = Modifier
                        .clip(CircleShape)
                        .clickable(onClick = onAddKeyClick)
                ) {
                    ConnectionIndicator(state = ConnectionState.DISCONNECTED, size = 168.dp)
                }

                Spacer(Modifier.height(28.dp))

                Text(
                    text = "Add a server to get started",
                    color = colors.textPrimary,
                    fontSize = 20.sp,
                    textAlign = TextAlign.Center
                )
                Spacer(Modifier.height(8.dp))
                Text(
                    text = "Paste an Outline access key (ss:// or ssconf://)",
                    color = colors.textSecondary,
                    fontSize = 13.sp,
                    textAlign = TextAlign.Center
                )

                Spacer(Modifier.height(24.dp))

                Button(
                    onClick = onAddKeyClick,
                    colors = ButtonDefaults.buttonColors(containerColor = OutlinePalette.Primary),
                    shape = RoundedCornerShape(6.dp),
                    contentPadding = PaddingValues(horizontal = 24.dp, vertical = 12.dp)
                ) {
                    Text(
                        text = "ADD ACCESS KEY",
                        color = Color.White,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }

            Spacer(Modifier.weight(1f))

            HorizontalDivider(color = colors.hairline)
            Text(
                text = "Need a server? Visit getoutline.org to learn how to get started.",
                color = colors.textSecondary,
                fontSize = 13.sp,
                textAlign = TextAlign.Center,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 16.dp)
            )
        }
        return
    }

    val connectedServer = if (status.state == ConnectionState.CONNECTED) {
        servers.firstOrNull { it.id == activeServerId }
    } else null

    val otherServers = servers.filter { it.id != connectedServer?.id }

    LazyColumn(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.background),
        contentPadding = PaddingValues(16.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        if (connectedServer != null) {
            item(key = "connected-${connectedServer.id}") {
                ConnectedPanelCard(
                    server = connectedServer,
                    status = status,
                    onDisconnect = onDisconnectClick,
                    onRename = { onRenameClick(connectedServer) },
                    onInspect = { onInspectClick(connectedServer) },
                    onRemove = { onRemoveClick(connectedServer) }
                )
            }
        }

        items(otherServers, key = { it.id }) { server ->
            val cardState = when {
                activeServerId == server.id -> status.state
                serverErrors.containsKey(server.id) -> ConnectionState.ERROR
                else -> ConnectionState.DISCONNECTED
            }
            val isActive = activeServerId == server.id
            ServerCard(
                server = server,
                state = cardState,
                isActive = isActive,
                progress = connectionProgress,
                stage = connectionStage,
                errorMessage = serverErrors[server.id],
                onActionClick = {
                    if (isActive && (status.state == ConnectionState.CONNECTED ||
                            status.state == ConnectionState.CONNECTING ||
                            status.state == ConnectionState.RECONNECTING)
                    ) {
                        onDisconnectClick()
                    } else {
                        onConnectClick(server)
                    }
                },
                onRename = { onRenameClick(server) },
                onInspect = { onInspectClick(server) },
                onRemove = { onRemoveClick(server) },
                onErrorClick = { err -> onShowError(server, err) }
            )
        }

        item(key = "domains-summary") {
            Card(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(onClick = onManageDomainsClick),
                shape = RoundedCornerShape(8.dp),
                colors = CardDefaults.cardColors(containerColor = colors.cardBackground),
                border = BorderStroke(1.dp, colors.hairline)
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        imageVector = Icons.Filled.Public,
                        contentDescription = null,
                        tint = OutlinePalette.Primary,
                        modifier = Modifier.size(20.dp)
                    )
                    Spacer(Modifier.width(12.dp))
                    Column(modifier = Modifier.weight(1f)) {
                        val title = when (enabledDomainCount) {
                            0 -> "No VPN domains configured"
                            1 -> "1 domain routed through VPN"
                            else -> "$enabledDomainCount domains routed through VPN"
                        }
                        Text(
                            text = title,
                            color = colors.textPrimary,
                            fontSize = 13.5.sp,
                            fontWeight = FontWeight.Medium
                        )
                        Text(
                            text = "Fake-IP Split Tunnel • Other traffic connects directly",
                            color = colors.textSecondary,
                            fontSize = 11.5.sp
                        )
                    }
                    Text(
                        text = "MANAGE",
                        color = OutlinePalette.Primary,
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }
        }
    }
}

@Composable
private fun ConnectedPanelCard(
    server: ServerConfig,
    status: TunnelStatusSnapshot,
    onDisconnect: () -> Unit,
    onRename: () -> Unit,
    onInspect: () -> Unit,
    onRemove: () -> Unit
) {
    val colors = LocalTadarColors.current
    val connectedAtSec = status.connectedAtEpochSec ?: (System.currentTimeMillis() / 1000L)
    var nowSec by remember { mutableLongStateOf(System.currentTimeMillis() / 1000L) }

    LaunchedEffect(connectedAtSec) {
        while (true) {
            nowSec = System.currentTimeMillis() / 1000L
            delay(1000L)
        }
    }

    Card(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(8.dp),
        colors = CardDefaults.cardColors(containerColor = colors.cardBackground),
        border = BorderStroke(1.5.dp, OutlinePalette.Primary.copy(alpha = 0.55f))
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(18.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = server.name,
                        color = colors.textPrimary,
                        fontSize = 16.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        text = server.addressDisplay,
                        color = colors.textSecondary,
                        fontSize = 12.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                ServerOverflowMenu(onRename, onInspect, onRemove)
            }

            Spacer(Modifier.height(14.dp))
            ConnectionIndicator(state = ConnectionState.CONNECTED, size = 126.dp)
            Spacer(Modifier.height(12.dp))

            Text(
                text = "Connected",
                color = colors.textPrimary,
                fontSize = 22.sp,
                fontWeight = FontWeight.SemiBold
            )
            Spacer(Modifier.height(4.dp))
            Text(
                text = DurationFormatter.formatSeconds((nowSec - connectedAtSec).coerceAtLeast(0L)),
                color = colors.textSecondary,
                fontSize = 14.sp,
                fontWeight = FontWeight.Medium,
                fontFamily = FontFamily.Monospace
            )

            Spacer(Modifier.height(16.dp))

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                StatTile(
                    label = "Download",
                    icon = Icons.Filled.ArrowDownward,
                    value = ByteFormatter.format(status.stats.bytesDown),
                    modifier = Modifier.weight(1f)
                )
                StatTile(
                    label = "Upload",
                    icon = Icons.Filled.ArrowUpward,
                    value = ByteFormatter.format(status.stats.bytesUp),
                    modifier = Modifier.weight(1f)
                )
                StatTile(
                    label = "Latency",
                    icon = Icons.Filled.Speed,
                    value = status.latencyMs?.let { "$it ms" } ?: "–",
                    modifier = Modifier.weight(1f)
                )
            }

            Spacer(Modifier.height(16.dp))

            OutlinedButton(
                onClick = onDisconnect,
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(8.dp),
                border = BorderStroke(1.dp, colors.textSecondary.copy(alpha = 0.6f))
            ) {
                Text(
                    text = "Disconnect",
                    color = colors.textPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.padding(vertical = 4.dp)
                )
            }
        }
    }
}

@Composable
private fun StatTile(
    label: String,
    icon: ImageVector,
    value: String,
    modifier: Modifier = Modifier
) {
    val colors = LocalTadarColors.current
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(8.dp))
            .background(colors.textSecondary.copy(alpha = 0.10f))
            .padding(vertical = 10.dp, horizontal = 6.dp),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = colors.textSecondary,
                modifier = Modifier.size(13.dp)
            )
            Spacer(Modifier.width(3.dp))
            Text(label, color = colors.textSecondary, fontSize = 11.sp)
        }
        Spacer(Modifier.height(4.dp))
        Text(
            text = value,
            color = colors.textPrimary,
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold,
            fontFamily = FontFamily.Monospace,
            maxLines = 1
        )
    }
}

@Composable
private fun ServerCard(
    server: ServerConfig,
    state: ConnectionState,
    isActive: Boolean,
    progress: Float,
    stage: String,
    errorMessage: String?,
    onActionClick: () -> Unit,
    onRename: () -> Unit,
    onInspect: () -> Unit,
    onRemove: () -> Unit,
    onErrorClick: (String) -> Unit
) {
    val colors = LocalTadarColors.current
    val buttonLabel = if (isActive) {
        when (state) {
            ConnectionState.CONNECTED -> "DISCONNECT"
            ConnectionState.CONNECTING -> "CANCEL"
            ConnectionState.DISCONNECTING -> "DISCONNECTING"
            ConnectionState.RECONNECTING -> "DISCONNECT"
            else -> "CONNECT"
        }
    } else {
        "CONNECT"
    }

    Card(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(8.dp),
        colors = CardDefaults.cardColors(containerColor = colors.cardBackground),
        border = BorderStroke(
            width = if (state == ConnectionState.CONNECTED) 1.5.dp else 1.dp,
            color = if (state == ConnectionState.CONNECTED) OutlinePalette.Primary.copy(alpha = 0.45f) else colors.hairline
        )
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(16.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                ConnectionIndicator(state = state, size = 54.dp)
                Spacer(Modifier.width(14.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = server.name,
                        color = if (state == ConnectionState.CONNECTED) OutlinePalette.Primary else colors.textPrimary,
                        fontSize = 17.sp,
                        fontWeight = FontWeight.Medium,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        text = server.addressDisplay,
                        color = colors.textSecondary,
                        fontSize = 12.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Spacer(Modifier.height(6.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        PillTag(server.method)
                        if (server.hasPrefix) PillTag("Prefix", Icons.Outlined.Shield)
                        if (server.isDynamic) PillTag("Dynamic", Icons.Filled.Sync)
                    }
                }
                ServerOverflowMenu(onRename, onInspect, onRemove)
            }

            if (isActive && (state == ConnectionState.CONNECTING ||
                    state == ConnectionState.RECONNECTING ||
                    state == ConnectionState.DISCONNECTING)
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp)
                        .padding(bottom = 10.dp)
                ) {
                    LinearProgressIndicator(
                        progress = { progress.coerceIn(0.08f, 1f) },
                        modifier = Modifier.fillMaxWidth(),
                        color = OutlinePalette.Primary,
                        trackColor = colors.hairline
                    )
                    Spacer(Modifier.height(6.dp))
                    Text(
                        text = stage.ifBlank { state.displayLabel },
                        color = colors.textPrimary,
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.Medium
                    )
                }
            }

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(colors.cardFooter)
                    .padding(horizontal = 16.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                if (!errorMessage.isNullOrBlank()) {
                    Row(
                        modifier = Modifier
                            .weight(1f)
                            .clickable { onErrorClick(errorMessage) },
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Icon(
                            imageVector = Icons.Filled.Warning,
                            contentDescription = null,
                            tint = colors.error,
                            modifier = Modifier.size(14.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text(
                            text = errorMessage,
                            color = colors.error,
                            fontSize = 11.5.sp,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                } else {
                    Text(
                        text = state.displayLabel,
                        color = colors.textSecondary,
                        fontSize = 12.sp,
                        modifier = Modifier.weight(1f)
                    )
                }

                TextButton(
                    onClick = onActionClick,
                    enabled = !(isActive && state == ConnectionState.DISCONNECTING)
                ) {
                    Text(
                        text = buttonLabel,
                        color = if (isActive && state != ConnectionState.ERROR) colors.textPrimary else OutlinePalette.Primary,
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }
        }
    }
}

@Composable
private fun PillTag(label: String, icon: ImageVector? = null) {
    val colors = LocalTadarColors.current
    Row(
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .background(colors.textSecondary.copy(alpha = 0.12f))
            .padding(horizontal = 8.dp, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (icon != null) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = colors.textSecondary,
                modifier = Modifier.size(11.dp)
            )
            Spacer(Modifier.width(3.dp))
        }
        Text(
            text = label,
            color = colors.textSecondary,
            fontSize = 10.5.sp,
            fontWeight = FontWeight.Medium
        )
    }
}

@Composable
private fun ServerOverflowMenu(
    onRename: () -> Unit,
    onInspect: () -> Unit,
    onRemove: () -> Unit
) {
    val colors = LocalTadarColors.current
    var expanded by remember { mutableStateOf(false) }

    Box {
        IconButton(onClick = { expanded = true }) {
            Icon(
                imageVector = Icons.Filled.MoreVert,
                contentDescription = "Server options",
                tint = colors.textSecondary
            )
        }
        DropdownMenu(
            expanded = expanded,
            onDismissRequest = { expanded = false },
            containerColor = colors.cardBackground
        ) {
            DropdownMenuItem(
                text = { Text("Rename", color = colors.textPrimary) },
                onClick = {
                    expanded = false
                    onRename()
                }
            )
            DropdownMenuItem(
                text = { Text("Server info", color = colors.textPrimary) },
                onClick = {
                    expanded = false
                    onInspect()
                }
            )
            HorizontalDivider(color = colors.hairline)
            DropdownMenuItem(
                text = { Text("Forget server", color = colors.error) },
                onClick = {
                    expanded = false
                    onRemove()
                }
            )
        }
    }
}
