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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.outline.craft.tadar.BuildConfig
import org.outline.craft.tadar.model.AppearancePreference
import org.outline.craft.tadar.model.ByteFormatter
import org.outline.craft.tadar.model.LogEntry
import org.outline.craft.tadar.model.TunnelStatusSnapshot
import org.outline.craft.tadar.ui.components.OutlineLogoMark
import org.outline.craft.tadar.ui.theme.LocalTadarColors
import org.outline.craft.tadar.ui.theme.OutlinePalette

@Composable
fun AppearanceScreen(
    current: AppearancePreference,
    onSelect: (AppearancePreference) -> Unit
) {
    val colors = LocalTadarColors.current
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.background)
            .padding(16.dp)
    ) {
        Card(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(8.dp),
            colors = CardDefaults.cardColors(containerColor = colors.cardBackground),
            border = BorderStroke(1.dp, colors.hairline)
        ) {
            Column {
                AppearancePreference.entries.forEachIndexed { idx, option ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { onSelect(option) }
                            .padding(horizontal = 18.dp, vertical = 16.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = option.title,
                            color = colors.textPrimary,
                            fontSize = 15.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier.weight(1f)
                        )
                        if (option == current) {
                            Icon(
                                imageVector = Icons.Filled.Check,
                                contentDescription = "Selected",
                                tint = OutlinePalette.Primary
                            )
                        }
                    }
                    if (idx < AppearancePreference.entries.lastIndex) {
                        HorizontalDivider(
                            color = colors.hairline,
                            modifier = Modifier.padding(start = 18.dp)
                        )
                    }
                }
            }
        }
    }
}

@Composable
fun DiagnosticsScreen(
    status: TunnelStatusSnapshot,
    enabledDomainCount: Int,
    logs: List<LogEntry>,
    onClearLogs: () -> Unit
) {
    val colors = LocalTadarColors.current
    val clipboard = LocalClipboardManager.current

    LazyColumn(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.background),
        contentPadding = PaddingValues(16.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        item(key = "runtime") {
            TadarCard {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        text = "Runtime status",
                        color = colors.textPrimary,
                        fontSize = 14.5.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                    DiagRow("State", status.state.displayLabel)
                    DiagRow("Engine", "Android VpnService + Outline SDK")
                    DiagRow("Active domains", "$enabledDomainCount configured")
                    DiagRow(
                        "Upload / Download",
                        "${ByteFormatter.format(status.stats.bytesUp)} / ${ByteFormatter.format(status.stats.bytesDown)}"
                    )
                    DiagRow(
                        "Connections",
                        "${status.stats.activeConns} active (total ${status.stats.totalConns})"
                    )
                    DiagRow("Fake-IP entries", "${status.fakeIpMappings}")
                    status.upstreamDns?.let { DiagRow("Upstream DNS", it) }
                    status.latencyMs?.let { DiagRow("Tunnel latency", "$it ms") }
                }
            }
        }

        item(key = "logs-header") {
            Card(
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(topStart = 8.dp, topEnd = 8.dp),
                colors = CardDefaults.cardColors(containerColor = colors.cardBackground),
                border = BorderStroke(1.dp, colors.hairline)
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = "Connection log (redacted)",
                        color = colors.textPrimary,
                        fontSize = 13.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.weight(1f)
                    )
                    TextButton(
                        onClick = {
                            val text = logs.joinToString("\n") { "[${it.level.uppercase()}] ${it.message}" }
                            clipboard.setText(AnnotatedString(text))
                        }
                    ) {
                        Text("Copy", color = OutlinePalette.Primary, fontSize = 12.sp)
                    }
                    TextButton(onClick = onClearLogs) {
                        Text("Clear", color = colors.textSecondary, fontSize = 12.sp)
                    }
                }
            }
        }

        if (logs.isEmpty()) {
            item(key = "logs-empty") {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(
                            colors.inputBackground,
                            RoundedCornerShape(bottomStart = 8.dp, bottomEnd = 8.dp)
                        )
                        .padding(16.dp)
                ) {
                    Text(
                        text = "No log events yet.",
                        color = colors.textSecondary,
                        fontSize = 12.sp,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
        } else {
            items(logs, key = { it.id }) { entry ->
                val levelColor = when (entry.level.lowercase()) {
                    "error" -> colors.error
                    "warn" -> OutlinePalette.OrangeWarning
                    else -> OutlinePalette.Primary
                }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(colors.inputBackground)
                        .padding(horizontal = 14.dp, vertical = 5.dp),
                    verticalAlignment = Alignment.Top
                ) {
                    Text(
                        text = entry.level.uppercase(),
                        color = levelColor,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        modifier = Modifier.width(44.dp)
                    )
                    Text(
                        text = entry.message,
                        color = colors.textPrimary,
                        fontSize = 11.5.sp,
                        fontFamily = FontFamily.Monospace,
                        modifier = Modifier.weight(1f)
                    )
                }
            }
        }
    }
}

@Composable
private fun DiagRow(label: String, value: String) {
    val colors = LocalTadarColors.current
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        Text(label, color = colors.textSecondary, fontSize = 12.sp)
        Text(
            text = value,
            color = colors.textPrimary,
            fontSize = 12.sp,
            fontWeight = FontWeight.Medium,
            fontFamily = FontFamily.Monospace
        )
    }
}

@Composable
fun AboutScreen() {
    val colors = LocalTadarColors.current
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.background)
            .padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(18.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(
                modifier = Modifier
                    .size(54.dp)
                    .background(OutlinePalette.HeaderBackground, RoundedCornerShape(12.dp)),
                contentAlignment = Alignment.Center
            ) {
                OutlineLogoMark(size = 34.dp)
            }
            Spacer(Modifier.width(14.dp))
            Column {
                Text(
                    text = "Tadar",
                    color = colors.textPrimary,
                    fontSize = 20.sp,
                    fontWeight = FontWeight.SemiBold
                )
                Text(
                    text = "Version ${BuildConfig.VERSION_NAME} • Android",
                    color = colors.textSecondary,
                    fontSize = 12.5.sp
                )
            }
        }

        Text(
            text = "A native Android Outline VPN client matching Tadar's minimal experience while adding domain-based split tunneling powered by the official Outline SDK (golang.getoutline.org/sdk) and go-tun2socks.",
            color = colors.textPrimary,
            fontSize = 13.5.sp,
            lineHeight = 20.sp
        )

        TadarCard {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    text = "Security & Architecture",
                    color = colors.textPrimary,
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.SemiBold
                )
                Text(
                    text = "• Raw access keys are encrypted at rest with Android Keystore (AES-256-GCM).\n" +
                        "• Only synthetic Fake-IP ranges (198.18.0.0/15, fd00:198:18::/64) route through the VPN TUN interface.\n" +
                        "• Matching domains resolve via remote DNS inside the encrypted Outline tunnel to avoid shared-CDN IP collisions and DNS leaks.\n" +
                        "• Non-matching domains bypass the tunnel and forward directly to your network's upstream DNS.",
                    color = colors.textSecondary,
                    fontSize = 12.sp,
                    lineHeight = 18.sp
                )
            }
        }
    }
}
