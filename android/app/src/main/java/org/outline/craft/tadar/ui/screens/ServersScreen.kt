package org.outline.craft.tadar.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.withLink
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
import org.outline.craft.tadar.ui.components.BridgeIllustration
import org.outline.craft.tadar.ui.components.BridgeState
import org.outline.craft.tadar.ui.components.OutlineLogoMark
import org.outline.craft.tadar.ui.components.PrimaryButton
import org.outline.craft.tadar.ui.components.SecondaryButton
import org.outline.craft.tadar.ui.components.TadarCard
import org.outline.craft.tadar.ui.theme.LocalTadarColors
import org.outline.craft.tadar.ui.theme.OutlinePalette

@Composable
fun ServersScreen(
    servers: List<ServerConfig>,
    activeServerId: String?,
    lastServerId: String?,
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
    var pickedId by rememberSaveable { mutableStateOf<String?>(null) }

    val busy = status.state == ConnectionState.CONNECTED ||
        status.state == ConnectionState.CONNECTING ||
        status.state == ConnectionState.RECONNECTING ||
        status.state == ConnectionState.DISCONNECTING
    // While a tunnel is up the header belongs to it; otherwise to the server the user picked.
    val current = servers.firstOrNull { busy && it.id == activeServerId }
        ?: servers.firstOrNull { it.id == pickedId }
        ?: servers.firstOrNull { it.id == lastServerId }
        ?: servers.firstOrNull()

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.background)
            .verticalScroll(rememberScrollState())
    ) {
        Header(
            server = current,
            state = when {
                current == null -> ConnectionState.DISCONNECTED
                busy && current.id == activeServerId -> status.state
                serverErrors.containsKey(current.id) -> ConnectionState.ERROR
                else -> ConnectionState.DISCONNECTED
            },
            status = status,
            error = current?.let { serverErrors[it.id] },
            progress = connectionProgress,
            stage = connectionStage,
            enabledDomainCount = enabledDomainCount,
            onAdd = onAddKeyClick,
            onConnect = { current?.let(onConnectClick) },
            onDisconnect = onDisconnectClick,
            onShowError = { err -> current?.let { onShowError(it, err) } }
        )

        if (current == null) {
            NoServerHelp()
            return@Column
        }

        Column(
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 20.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            for (server in servers) {
                ServerCard(
                    server = server,
                    selected = servers.size > 1 && server.id == current.id,
                    onSelect = if (servers.size > 1 && !busy) ({ pickedId = server.id }) else null,
                    onConnect = if (server.id != current.id) ({ pickedId = server.id; onConnectClick(server) }) else null,
                    onRename = { onRenameClick(server) },
                    onInspect = { onInspectClick(server) },
                    onRemove = { onRemoveClick(server) }
                )
            }
            DomainsSummaryCard(enabledDomainCount, onManageDomainsClick)
        }
    }
}

@Composable
private fun Header(
    server: ServerConfig?,
    state: ConnectionState,
    status: TunnelStatusSnapshot,
    error: String?,
    progress: Float,
    stage: String,
    enabledDomainCount: Int,
    onAdd: () -> Unit,
    onConnect: () -> Unit,
    onDisconnect: () -> Unit,
    onShowError: (String) -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(LocalTadarColors.current.header, RoundedCornerShape(bottomStart = 28.dp, bottomEnd = 28.dp))
            .statusBarsPadding()
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(56.dp)
                .padding(start = 20.dp, end = 8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            OutlineLogoMark(size = 34.dp)
            Spacer(Modifier.width(10.dp))
            Text("Tadar", color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
            IconButton(onClick = onAdd) {
                Icon(Icons.Filled.Add, contentDescription = "Add access key", tint = Color.White)
            }
        }

        BridgeIllustration(
            when {
                server == null -> BridgeState.EMPTY
                state == ConnectionState.CONNECTED -> BridgeState.LINKED
                else -> BridgeState.OPEN
            }
        )

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 20.dp, end = 20.dp, top = 4.dp),
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Text("This phone", color = OutlinePalette.OnHeaderMuted, fontSize = 13.sp)
            Text(
                text = server?.name ?: "No server yet",
                color = OutlinePalette.OnHeaderMuted,
                fontSize = 13.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.End,
                modifier = Modifier.weight(1f).padding(start = 16.dp)
            )
        }

        Column(
            modifier = Modifier.padding(start = 20.dp, end = 20.dp, top = 18.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            val domainWord = if (enabledDomainCount == 1) "domain goes" else "domains go"
            Text(
                text = if (server == null) "Add a server to get started" else state.displayLabel,
                color = Color.White,
                fontSize = 28.sp,
                lineHeight = 34.sp,
                fontWeight = FontWeight.Bold
            )
            Text(
                text = when {
                    server == null -> "Paste an Outline access key (ss:// or ssconf://)"
                    state == ConnectionState.CONNECTED -> "$enabledDomainCount $domainWord through ${server.name}"
                    state == ConnectionState.ERROR -> error.orEmpty()
                    state == ConnectionState.DISCONNECTED -> "${server.name} is ready to connect"
                    else -> stage.ifBlank { state.displayLabel }
                },
                color = OutlinePalette.OnHeader,
                fontSize = 15.sp,
                lineHeight = 21.sp,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = if (state == ConnectionState.ERROR && error != null) {
                    Modifier.clickable(onClickLabel = "Show error") { onShowError(error) }
                } else {
                    Modifier
                }
            )
            if (state == ConnectionState.CONNECTED) SessionStats(status)
            if (state == ConnectionState.CONNECTING || state == ConnectionState.RECONNECTING ||
                state == ConnectionState.DISCONNECTING
            ) {
                LinearProgressIndicator(
                    progress = { progress.coerceIn(0.08f, 1f) },
                    color = OutlinePalette.Cable,
                    trackColor = Color.White.copy(alpha = 0.14f),
                    modifier = Modifier.fillMaxWidth().padding(top = 6.dp)
                )
            }

            Spacer(Modifier.height(8.dp))
            val wide = Modifier.fillMaxWidth()
            val onHeaderBorder = Color(0xFF8FA0BD)
            when {
                server == null -> PrimaryButton("Add access key", onAdd, wide)
                state == ConnectionState.CONNECTED || state == ConnectionState.RECONNECTING ->
                    SecondaryButton("Disconnect", onDisconnect, wide, contentColor = Color.White, borderColor = onHeaderBorder)
                state == ConnectionState.CONNECTING ->
                    SecondaryButton("Cancel", onDisconnect, wide, contentColor = Color.White, borderColor = onHeaderBorder)
                state == ConnectionState.DISCONNECTING ->
                    SecondaryButton("Disconnecting", {}, wide, enabled = false, contentColor = OutlinePalette.OnHeaderMuted, borderColor = onHeaderBorder)
                else -> PrimaryButton("Connect", onConnect, wide)
            }
        }
    }
}

@Composable
private fun SessionStats(status: TunnelStatusSnapshot) {
    val since = status.connectedAtEpochSec ?: remember { System.currentTimeMillis() / 1000L }
    var now by remember { mutableLongStateOf(System.currentTimeMillis() / 1000L) }
    LaunchedEffect(since) {
        while (true) {
            now = System.currentTimeMillis() / 1000L
            delay(1000L)
        }
    }
    val parts = listOfNotNull(
        DurationFormatter.formatSeconds((now - since).coerceAtLeast(0L)),
        "↓ ${ByteFormatter.format(status.stats.bytesDown)}",
        "↑ ${ByteFormatter.format(status.stats.bytesUp)}",
        status.latencyMs?.let { "$it ms" }
    )
    Text(
        text = parts.joinToString("  ·  "),
        color = OutlinePalette.OnHeaderMuted,
        fontSize = 13.sp,
        fontFamily = FontFamily.Monospace
    )
}

@Composable
private fun NoServerHelp() {
    val colors = LocalTadarColors.current
    val text = buildAnnotatedString {
        append("Visit ")
        withLink(
            LinkAnnotation.Url(
                "https://getoutline.org",
                TextLinkStyles(SpanStyle(color = colors.accent, fontWeight = FontWeight.Medium))
            )
        ) { append("getoutline.org") }
        append(" to learn how to get started.")
    }
    Column(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 32.dp, vertical = 48.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Text("Need a server?", color = colors.textPrimary, fontSize = 16.sp, fontWeight = FontWeight.Medium)
        Text(text, color = colors.textSecondary, fontSize = 15.sp, lineHeight = 22.sp, textAlign = TextAlign.Center)
    }
}

@Composable
private fun ServerCard(
    server: ServerConfig,
    selected: Boolean,
    onSelect: (() -> Unit)?,
    onConnect: (() -> Unit)?,
    onRename: () -> Unit,
    onInspect: () -> Unit,
    onRemove: () -> Unit
) {
    val colors = LocalTadarColors.current
    var menuOpen by remember { mutableStateOf(false) }
    val tags = listOfNotNull(
        server.method,
        "Prefix".takeIf { server.hasPrefix },
        "Dynamic".takeIf { server.isDynamic }
    ).joinToString(" · ")

    TadarCard(onClick = onSelect, borderColor = if (selected) colors.accent else null) {
        Row(
            modifier = Modifier.padding(start = 16.dp, top = 14.dp, bottom = 14.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(server.name, color = colors.textPrimary, fontSize = 17.sp, fontWeight = FontWeight.Medium, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(server.addressDisplay, color = colors.textSecondary, fontSize = 13.sp, fontFamily = FontFamily.Monospace, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(tags, color = colors.textSecondary, fontSize = 13.sp, fontFamily = FontFamily.Monospace, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            Box {
                IconButton(onClick = { menuOpen = true }) {
                    Icon(Icons.Filled.MoreVert, contentDescription = "${server.name} server options", tint = colors.textSecondary)
                }
                DropdownMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }) {
                    fun pick(action: () -> Unit) {
                        menuOpen = false
                        action()
                    }
                    if (onConnect != null) {
                        DropdownMenuItem(text = { Text("Connect") }, onClick = { pick(onConnect) })
                    }
                    DropdownMenuItem(text = { Text("Rename") }, onClick = { pick(onRename) })
                    DropdownMenuItem(text = { Text("Server info") }, onClick = { pick(onInspect) })
                    HorizontalDivider(color = colors.hairline)
                    DropdownMenuItem(text = { Text("Forget server", color = colors.error) }, onClick = { pick(onRemove) })
                }
            }
        }
    }
}

@Composable
private fun DomainsSummaryCard(enabledDomainCount: Int, onClick: () -> Unit) {
    val colors = LocalTadarColors.current
    TadarCard(onClick = onClick) {
        Row(
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(
                    text = when (enabledDomainCount) {
                        0 -> "No VPN domains configured"
                        1 -> "1 domain routed through VPN"
                        else -> "$enabledDomainCount domains routed through VPN"
                    },
                    color = colors.textPrimary,
                    fontSize = 17.sp,
                    fontWeight = FontWeight.Medium
                )
                Text("Fake-IP split tunnel. Other traffic connects directly.", color = colors.textSecondary, fontSize = 14.sp, lineHeight = 20.sp)
            }
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = colors.textSecondary)
        }
    }
}
