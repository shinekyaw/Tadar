package org.outline.craft.tadar.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.MonitorHeart
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.shape.GenericShape
import org.outline.craft.tadar.BuildConfig
import org.outline.craft.tadar.model.AppearancePreference
import org.outline.craft.tadar.model.ByteFormatter
import org.outline.craft.tadar.model.LogEntry
import org.outline.craft.tadar.model.TunnelStatusSnapshot
import org.outline.craft.tadar.ui.components.BackHeader
import org.outline.craft.tadar.ui.components.CardShape
import org.outline.craft.tadar.ui.components.OutlineLogoMark
import org.outline.craft.tadar.ui.components.TadarCard
import org.outline.craft.tadar.ui.theme.LocalTadarColors
import org.outline.craft.tadar.ui.theme.OutlinePalette

@Composable
fun SettingsScreen(
    appearance: AppearancePreference,
    connectionLabel: String,
    onSelectAppearance: (AppearancePreference) -> Unit,
    onOpenDiagnostics: () -> Unit,
    onOpenAbout: () -> Unit
) {
    val colors = LocalTadarColors.current
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.background)
            .statusBarsPadding()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 16.dp),
        verticalArrangement = Arrangement.spacedBy(28.dp)
    ) {
        Text(
            "Settings",
            color = colors.textPrimary,
            fontSize = 28.sp,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.padding(start = 4.dp, top = 20.dp)
        )
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text("Appearance", color = colors.textPrimary, fontSize = 17.sp, fontWeight = FontWeight.Medium, modifier = Modifier.padding(horizontal = 4.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                for (option in AppearancePreference.entries) {
                    ThemeOption(option, option == appearance, Modifier.weight(1f)) { onSelectAppearance(option) }
                }
            }
        }
        TadarCard {
            SettingsRow(Icons.Outlined.MonitorHeart, "Diagnostics", connectionLabel, onOpenDiagnostics)
            HorizontalDivider(color = colors.hairline)
            SettingsRow(Icons.Outlined.Info, "About", "Version ${BuildConfig.VERSION_NAME}", onOpenAbout)
        }
    }
}

@Composable
private fun ThemeOption(option: AppearancePreference, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val colors = LocalTadarColors.current
    val shape = RoundedCornerShape(18.dp)
    Column(
        modifier = modifier
            .clip(shape)
            .background(colors.cardBackground)
            .border(2.dp, if (selected) colors.accent else colors.hairline, shape)
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .padding(start = 6.dp, end = 6.dp, top = 6.dp, bottom = 10.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Box(Modifier.fillMaxWidth().height(124.dp).clip(RoundedCornerShape(12.dp))) {
            ThemePreview(dark = option == AppearancePreference.DARK)
            // "System" shows both, split along the diagonal.
            if (option == AppearancePreference.SYSTEM) ThemePreview(dark = true, shape = LowerRight)
        }
        Text(option.title, color = if (selected) colors.accent else colors.textPrimary, fontSize = 15.sp, fontWeight = FontWeight.Medium)
    }
}

private val LowerRight = GenericShape { size, _ ->
    moveTo(size.width, 0f)
    lineTo(size.width, size.height)
    lineTo(0f, size.height)
    close()
}

@Composable
private fun ThemePreview(dark: Boolean, shape: Shape = RoundedCornerShape(0.dp)) {
    val background = if (dark) Color(0xFF0E1521) else Color(0xFFF3F5F9)
    val header = if (dark) Color(0xFF26344C) else OutlinePalette.HeaderBackground
    val card = if (dark) Color(0xFF1F2A3D) else Color.White
    Column(
        modifier = Modifier.fillMaxSize().clip(shape).background(background),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Box(Modifier.fillMaxWidth().height(40.dp).background(header))
        repeat(2) {
            Box(Modifier.fillMaxWidth().padding(horizontal = 10.dp).height(22.dp).background(card, RoundedCornerShape(6.dp)))
        }
    }
}

@Composable
private fun SettingsRow(icon: ImageVector, title: String, value: String, onClick: () -> Unit) {
    val colors = LocalTadarColors.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .selectable(selected = false, role = Role.Button, onClick = onClick)
            .padding(start = 16.dp, end = 12.dp, top = 19.dp, bottom = 19.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(icon, contentDescription = null, tint = colors.accent)
        Spacer(Modifier.width(14.dp))
        Text(title, color = colors.textPrimary, fontSize = 17.sp, modifier = Modifier.weight(1f))
        Text(value, color = colors.textSecondary, fontSize = 15.sp)
        Spacer(Modifier.width(8.dp))
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = colors.textSecondary)
    }
}

@Composable
fun DiagnosticsScreen(
    status: TunnelStatusSnapshot,
    enabledDomainCount: Int,
    logs: List<LogEntry>,
    onClearLogs: () -> Unit,
    onBack: () -> Unit
) {
    val colors = LocalTadarColors.current
    val clipboard = LocalClipboardManager.current

    Column(Modifier.fillMaxSize().background(colors.background)) {
        BackHeader("Diagnostics", onBack)
        LazyColumn(
            modifier = Modifier.weight(1f).navigationBarsPadding(),
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            item(key = "runtime") {
                TadarCard {
                    Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 4.dp)) {
                        Text("Runtime status", color = colors.textSecondary, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                        Text(
                            status.state.displayLabel,
                            color = colors.textPrimary,
                            fontSize = 24.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier.padding(top = 4.dp, bottom = 16.dp)
                        )
                        DiagRow("Engine", "Android VpnService + Outline SDK")
                        DiagRow("Active domains", "$enabledDomainCount configured")
                        DiagRow(
                            "Upload / Download",
                            "${ByteFormatter.format(status.stats.bytesUp)} / ${ByteFormatter.format(status.stats.bytesDown)}"
                        )
                        DiagRow("Connections", "${status.stats.activeConns} active (total ${status.stats.totalConns})")
                        DiagRow("Fake-IP entries", "${status.fakeIpMappings}")
                        status.upstreamDns?.let { DiagRow("Upstream DNS", it) }
                        status.latencyMs?.let { DiagRow("Tunnel latency", "$it ms") }
                    }
                }
            }

            item(key = "log") {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .fillParentMaxHeight(0.55f)
                        .background(colors.header, CardShape)
                        .padding(start = 16.dp, end = 4.dp, top = 8.dp, bottom = 16.dp)
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text("Connection log", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Medium)
                            Text("Redacted", color = OutlinePalette.OnHeaderMuted, fontSize = 13.sp)
                        }
                        TextButton(onClick = {
                            clipboard.setText(AnnotatedString(logs.joinToString("\n") { "[${it.level.uppercase()}] ${it.message}" }))
                        }) { Text("Copy", color = Color(0xFF8DB9FF), fontSize = 15.sp) }
                        TextButton(onClick = onClearLogs) { Text("Clear", color = Color.White, fontSize = 15.sp) }
                    }
                    if (logs.isEmpty()) {
                        Text(
                            "No log events yet.",
                            color = OutlinePalette.OnHeaderMuted,
                            fontSize = 13.sp,
                            fontFamily = FontFamily.Monospace,
                            modifier = Modifier.padding(top = 12.dp)
                        )
                    } else {
                        LazyColumn(
                            modifier = Modifier.padding(top = 8.dp, end = 12.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            items(logs, key = { it.id }) { entry ->
                                val level = when (entry.level.lowercase()) {
                                    "error" -> Color(0xFFFF8A80)
                                    "warn" -> OutlinePalette.OrangeWarning
                                    else -> Color(0xFF8DB9FF)
                                }
                                Row {
                                    Text(
                                        entry.level.uppercase(),
                                        color = level,
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.Bold,
                                        fontFamily = FontFamily.Monospace,
                                        modifier = Modifier.width(44.dp)
                                    )
                                    Text(entry.message, color = Color.White, fontSize = 12.sp, fontFamily = FontFamily.Monospace, modifier = Modifier.weight(1f))
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun DiagRow(label: String, value: String) {
    val colors = LocalTadarColors.current
    HorizontalDivider(color = colors.hairline)
    Row(
        modifier = Modifier.fillMaxWidth().padding(vertical = 13.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(label, color = colors.textSecondary, fontSize = 14.sp)
        Text(
            value,
            color = colors.textPrimary,
            fontSize = 13.sp,
            lineHeight = 19.sp,
            fontFamily = FontFamily.Monospace,
            textAlign = TextAlign.End,
            modifier = Modifier.weight(1f).padding(start = 16.dp)
        )
    }
}

@Composable
fun AboutScreen(onBack: () -> Unit) {
    val colors = LocalTadarColors.current
    Column(Modifier.fillMaxSize().background(colors.background)) {
        BackHeader("About", onBack)
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .navigationBarsPadding()
                .padding(horizontal = 20.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(
                    modifier = Modifier
                        .size(76.dp)
                        .background(OutlinePalette.HeaderBackground, RoundedCornerShape(20.dp)),
                    contentAlignment = Alignment.Center
                ) {
                    OutlineLogoMark(size = 50.dp)
                }
                Spacer(Modifier.width(16.dp))
                Column {
                    Text("Tadar", color = colors.textPrimary, fontSize = 24.sp, fontWeight = FontWeight.Bold)
                    Text("Version ${BuildConfig.VERSION_NAME} for Android", color = colors.textSecondary, fontSize = 14.sp)
                }
            }

            Text(
                "A native Android Outline VPN client with domain-based split tunneling, powered by the official " +
                    "Outline SDK (golang.getoutline.org/sdk) and go-tun2socks.",
                color = colors.textPrimary,
                fontSize = 16.sp,
                lineHeight = 24.sp
            )

            TadarCard {
                Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 4.dp)) {
                    Text(
                        "Security & Architecture",
                        color = colors.textPrimary,
                        fontSize = 17.sp,
                        fontWeight = FontWeight.Medium,
                        modifier = Modifier.padding(bottom = 12.dp)
                    )
                    listOf(
                        "Raw access keys are encrypted at rest with Android Keystore (AES-256-GCM).",
                        "Only synthetic Fake-IP ranges (198.18.0.0/15, fd00:198:18::/64) route through the VPN TUN interface.",
                        "Matching domains resolve via remote DNS inside the encrypted Outline tunnel to avoid shared-CDN IP collisions and DNS leaks.",
                        "Non-matching domains bypass the tunnel and forward directly to your network's upstream DNS."
                    ).forEach { line ->
                        HorizontalDivider(color = colors.hairline)
                        Text(line, color = colors.textSecondary, fontSize = 14.sp, lineHeight = 21.sp, modifier = Modifier.padding(vertical = 12.dp))
                    }
                }
            }
        }
    }
}
