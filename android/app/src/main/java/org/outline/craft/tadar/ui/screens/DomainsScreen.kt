package org.outline.craft.tadar.ui.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Public
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.VerifiedUser
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import org.outline.craft.tadar.data.DomainPresetPack
import org.outline.craft.tadar.data.DomainPresets
import org.outline.craft.tadar.data.DomainValidator
import org.outline.craft.tadar.model.ConnectionState
import org.outline.craft.tadar.model.DomainRule
import org.outline.craft.tadar.model.DomainTestResult
import org.outline.craft.tadar.model.RemoteDnsResult
import org.outline.craft.tadar.ui.theme.LocalTadarColors
import org.outline.craft.tadar.ui.theme.OutlinePalette

@Composable
fun DomainsScreen(
    domains: List<DomainRule>,
    connectionState: ConnectionState,
    onAddDomain: (raw: String, note: String) -> String?,
    onToggleDomain: (DomainRule) -> Unit,
    onEditDomain: (DomainRule) -> Unit,
    onRemoveDomain: (DomainRule) -> Unit,
    onClearAll: () -> Unit,
    onApplyPreset: (DomainPresetPack) -> Unit,
    onSetPresetEnabled: (DomainPresetPack, Boolean) -> Unit,
    onRemovePreset: (DomainPresetPack) -> Unit,
    onResetDefaults: () -> Unit,
    onTestRoute: (String) -> DomainTestResult,
    onResolveRemoteDns: suspend (String) -> Result<RemoteDnsResult>
) {
    val colors = LocalTadarColors.current
    val scope = rememberCoroutineScope()

    var domainInput by remember { mutableStateOf("") }
    var noteInput by remember { mutableStateOf("") }
    var inputError by remember { mutableStateOf<String?>(null) }

    var searchQuery by remember { mutableStateOf("") }
    var selectedCategory by remember { mutableStateOf("all") }

    var testInput by remember { mutableStateOf("") }
    var testResult by remember { mutableStateOf<DomainTestResult?>(null) }
    var dnsResult by remember { mutableStateOf<RemoteDnsResult?>(null) }
    var dnsError by remember { mutableStateOf<String?>(null) }
    var isResolving by remember { mutableStateOf(false) }

    val enabledCount = domains.count { it.enabled }
    val filteredDomains = remember(domains, searchQuery, selectedCategory) {
        val q = searchQuery.trim().lowercase()
        domains.filter { rule ->
            val catOk = selectedCategory == "all" || rule.displayCategory == selectedCategory
            val qOk = q.isEmpty() ||
                rule.pattern.lowercase().contains(q) ||
                rule.note.orEmpty().lowercase().contains(q)
            catOk && qOk
        }
    }

    val categoryTabs = remember(domains) {
        buildList {
            add("all" to "All")
            for (pack in DomainPresets.all) {
                if (domains.any { it.displayCategory == pack.id }) {
                    add(pack.id to pack.title.substringBefore(" "))
                }
            }
            if (domains.any { it.displayCategory == "custom" }) {
                add("custom" to "Custom")
            }
        }
    }

    LazyColumn(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.background),
        contentPadding = PaddingValues(16.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        // 1. Add domain card
        item(key = "add-domain") {
            TadarCard {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        text = "Add domain for VPN routing",
                        color = colors.textPrimary,
                        fontSize = 14.5.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        OutlinedTextField(
                            value = domainInput,
                            onValueChange = {
                                domainInput = it
                                inputError = null
                            },
                            placeholder = { Text("example.com or *.example.com", fontSize = 13.sp) },
                            singleLine = true,
                            modifier = Modifier.weight(1f)
                        )
                        Button(
                            enabled = domainInput.isNotBlank(),
                            onClick = {
                                val err = onAddDomain(domainInput, noteInput)
                                if (err != null) {
                                    inputError = err
                                } else {
                                    domainInput = ""
                                    noteInput = ""
                                    inputError = null
                                }
                            },
                            colors = ButtonDefaults.buttonColors(containerColor = OutlinePalette.Primary),
                            shape = RoundedCornerShape(6.dp)
                        ) {
                            Text("ADD", fontWeight = FontWeight.SemiBold)
                        }
                    }

                    OutlinedTextField(
                        value = noteInput,
                        onValueChange = { noteInput = it },
                        placeholder = { Text("Optional label (e.g. Work docs)", fontSize = 12.5.sp) },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )

                    if (inputError != null) {
                        Text(inputError!!, color = colors.error, fontSize = 12.sp)
                    } else {
                        Text(
                            text = "Exact rules (example.com) match only that host. Wildcards (*.example.com) route all subdomains via VPN. Everything else connects directly.",
                            color = colors.textSecondary,
                            fontSize = 11.5.sp,
                            lineHeight = 16.sp
                        )
                    }
                }
            }
        }

        // 2. Preset packs card
        item(key = "presets") {
            TadarCard {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = "Preset domain packs",
                            color = colors.textPrimary,
                            fontSize = 14.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.weight(1f)
                        )
                        TextButton(onClick = onResetDefaults) {
                            Text("Reset defaults", color = OutlinePalette.Primary, fontSize = 12.sp)
                        }
                    }
                    for (pack in DomainPresets.all) {
                        PresetPackRow(
                            pack = pack,
                            domains = domains,
                            onApply = { onApplyPreset(pack) },
                            onDisable = { onSetPresetEnabled(pack, false) },
                            onRemove = { onRemovePreset(pack) }
                        )
                    }
                }
            }
        }

        // 3. Domain list header & filters
        item(key = "domain-list-header") {
            Card(
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(topStart = 8.dp, topEnd = 8.dp),
                colors = CardDefaults.cardColors(containerColor = colors.cardBackground),
                border = BorderStroke(1.dp, colors.hairline)
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = "Configured domains (${domains.size})",
                            color = colors.textPrimary,
                            fontSize = 14.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.weight(1f)
                        )
                        Text(
                            text = "$enabledCount active",
                            color = OutlinePalette.Primary,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium
                        )
                        if (domains.isNotEmpty()) {
                            Spacer(Modifier.width(8.dp))
                            Text(
                                text = "Clear",
                                color = colors.error,
                                fontSize = 12.sp,
                                modifier = Modifier.clickable(onClick = onClearAll)
                            )
                        }
                    }

                    if (domains.isNotEmpty()) {
                        Spacer(Modifier.height(10.dp))
                        OutlinedTextField(
                            value = searchQuery,
                            onValueChange = { searchQuery = it },
                            placeholder = { Text("Filter domains...", fontSize = 12.5.sp) },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth()
                        )
                        Spacer(Modifier.height(8.dp))
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            for ((id, title) in categoryTabs) {
                                val selected = selectedCategory == id
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(50))
                                        .background(
                                            if (selected) OutlinePalette.Primary
                                            else colors.textSecondary.copy(alpha = 0.14f)
                                        )
                                        .clickable { selectedCategory = id }
                                        .padding(horizontal = 12.dp, vertical = 5.dp)
                                ) {
                                    Text(
                                        text = title,
                                        color = if (selected) Color.White else colors.textSecondary,
                                        fontSize = 11.5.sp,
                                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }

        if (filteredDomains.isEmpty()) {
            item(key = "domain-empty") {
                Card(
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(bottomStart = 8.dp, bottomEnd = 8.dp),
                    colors = CardDefaults.cardColors(containerColor = colors.cardBackground),
                    border = BorderStroke(1.dp, colors.hairline)
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 26.dp),
                        horizontalAlignment = Alignment.CenterHorizontally
                    ) {
                        Icon(
                            imageVector = Icons.Filled.Public,
                            contentDescription = null,
                            tint = colors.textSecondary.copy(alpha = 0.5f),
                            modifier = Modifier.size(28.dp)
                        )
                        Spacer(Modifier.height(8.dp))
                        Text(
                            text = if (domains.isEmpty()) "No domains added yet" else "No matching domains",
                            color = colors.textSecondary,
                            fontSize = 13.sp
                        )
                    }
                }
            }
        } else {
            itemsIndexed(filteredDomains, key = { _, r -> r.id }) { idx, rule ->
                val isLast = idx == filteredDomains.lastIndex
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(
                            color = colors.cardBackground,
                            shape = if (isLast) RoundedCornerShape(bottomStart = 8.dp, bottomEnd = 8.dp) else RoundedCornerShape(0.dp)
                        )
                ) {
                    Column {
                        DomainRow(
                            rule = rule,
                            onToggle = { onToggleDomain(rule) },
                            onTest = {
                                testInput = if (rule.isWildcard) "sub.${rule.baseDomain}" else rule.pattern
                                testResult = onTestRoute(testInput)
                                dnsResult = null
                                dnsError = null
                            },
                            onEdit = { onEditDomain(rule) },
                            onRemove = { onRemoveDomain(rule) }
                        )
                        if (!isLast) {
                            HorizontalDivider(
                                color = colors.hairline,
                                modifier = Modifier.padding(start = 16.dp)
                            )
                        }
                    }
                }
            }
        }

        // 4. Route & remote DNS tester
        item(key = "route-tester") {
            TadarCard {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        text = "Test domain routing",
                        color = colors.textPrimary,
                        fontSize = 14.5.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                    OutlinedTextField(
                        value = testInput,
                        onValueChange = { testInput = it },
                        placeholder = { Text("e.g. api.example.com", fontSize = 13.sp) },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(
                            enabled = testInput.isNotBlank(),
                            onClick = {
                                testResult = onTestRoute(testInput)
                                dnsResult = null
                                dnsError = null
                            },
                            border = BorderStroke(1.dp, OutlinePalette.Primary),
                            shape = RoundedCornerShape(6.dp)
                        ) {
                            Text("TEST ROUTE", color = OutlinePalette.Primary, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                        }
                        Button(
                            enabled = connectionState == ConnectionState.CONNECTED && !isResolving && testInput.isNotBlank(),
                            onClick = {
                                val normalized = DomainValidator.normalize(testInput)
                                if (normalized.isEmpty()) return@Button
                                isResolving = true
                                dnsResult = null
                                dnsError = null
                                scope.launch {
                                    val res = onResolveRemoteDns(normalized)
                                    res.onSuccess { dnsResult = it }
                                        .onFailure { dnsError = it.message ?: "DNS resolve failed" }
                                    isResolving = false
                                }
                            },
                            colors = ButtonDefaults.buttonColors(containerColor = OutlinePalette.Primary),
                            shape = RoundedCornerShape(6.dp)
                        ) {
                            if (isResolving) {
                                CircularProgressIndicator(
                                    color = Color.White,
                                    strokeWidth = 2.dp,
                                    modifier = Modifier.size(14.dp)
                                )
                            } else {
                                Text("RESOLVE DNS", fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                            }
                        }
                    }

                    testResult?.let { res ->
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(
                                imageVector = if (res.matched) Icons.Filled.VerifiedUser else Icons.Filled.Public,
                                contentDescription = null,
                                tint = if (res.matched) OutlinePalette.Primary else colors.textSecondary,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(Modifier.width(8.dp))
                            Text(
                                text = if (res.matched) {
                                    "${res.domain} → VPN (matched ${res.matchedRule})"
                                } else {
                                    "${res.domain} → DIRECT (bypasses VPN)"
                                },
                                color = colors.textPrimary,
                                fontSize = 12.5.sp
                            )
                        }
                    }

                    dnsResult?.let { dns ->
                        if (dns.ipv4.isNotEmpty()) {
                            Text(
                                text = "IPv4 (via Outline): ${dns.ipv4.joinToString(", ")}",
                                color = OutlinePalette.Primary,
                                fontSize = 11.5.sp,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                        if (dns.ipv6.isNotEmpty()) {
                            Text(
                                text = "IPv6 (via Outline): ${dns.ipv6.joinToString(", ")}",
                                color = OutlinePalette.Primary,
                                fontSize = 11.5.sp,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                    }

                    dnsError?.let { err ->
                        Text(err, color = colors.error, fontSize = 12.sp)
                    }
                }
            }
        }
    }
}

@Composable
private fun PresetPackRow(
    pack: DomainPresetPack,
    domains: List<DomainRule>,
    onApply: () -> Unit,
    onDisable: () -> Unit,
    onRemove: () -> Unit
) {
    val colors = LocalTadarColors.current
    val patterns = remember(pack) {
        pack.entries.mapNotNull { DomainValidator.validate(it.pattern).getOrNull() }.toSet()
    }
    val matching = domains.filter { patterns.contains(it.pattern) }
    val enabledCount = matching.count { it.enabled }
    val totalCount = patterns.size
    val allEnabled = matching.size >= totalCount && enabledCount == totalCount

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(6.dp))
            .background(colors.inputBackground)
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = pack.title,
                    color = colors.textPrimary,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold
                )
                Spacer(Modifier.width(6.dp))
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(50))
                        .background(if (enabledCount > 0) colors.badgeBg else colors.textSecondary.copy(alpha = 0.14f))
                        .padding(horizontal = 6.dp, vertical = 1.dp)
                ) {
                    Text(
                        text = "$enabledCount/$totalCount",
                        color = if (enabledCount > 0) colors.badgeText else colors.textSecondary,
                        fontSize = 10.5.sp,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
            Text(
                text = pack.summary,
                color = colors.textSecondary,
                fontSize = 11.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }

        if (allEnabled) {
            OutlinedButton(
                onClick = onDisable,
                shape = RoundedCornerShape(5.dp),
                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp),
                border = BorderStroke(1.dp, colors.hairline)
            ) {
                Text("Disable", color = colors.textSecondary, fontSize = 11.sp)
            }
        } else {
            Button(
                onClick = onApply,
                colors = ButtonDefaults.buttonColors(containerColor = OutlinePalette.Primary),
                shape = RoundedCornerShape(5.dp),
                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp)
            ) {
                Text(if (matching.isEmpty()) "Add" else "Enable all", fontSize = 11.sp)
            }
        }

        if (matching.isNotEmpty()) {
            IconButton(onClick = onRemove, modifier = Modifier.size(30.dp)) {
                Icon(
                    imageVector = Icons.Filled.Close,
                    contentDescription = "Remove ${pack.title}",
                    tint = colors.textSecondary.copy(alpha = 0.7f),
                    modifier = Modifier.size(16.dp)
                )
            }
        }
    }
}

@Composable
private fun DomainRow(
    rule: DomainRule,
    onToggle: () -> Unit,
    onTest: () -> Unit,
    onEdit: () -> Unit,
    onRemove: () -> Unit
) {
    val colors = LocalTadarColors.current

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Switch(
            checked = rule.enabled,
            onCheckedChange = { onToggle() },
            colors = SwitchDefaults.colors(
                checkedThumbColor = Color.White,
                checkedTrackColor = OutlinePalette.Primary
            )
        )
        Spacer(Modifier.width(10.dp))
        Column(modifier = Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = rule.pattern,
                    color = if (rule.enabled) colors.textPrimary else colors.textSecondary,
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.Medium,
                    fontFamily = FontFamily.Monospace,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false)
                )
                Spacer(Modifier.width(6.dp))
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(50))
                        .background(if (rule.enabled) colors.badgeBg else colors.textSecondary.copy(alpha = 0.14f))
                        .padding(horizontal = 6.dp, vertical = 1.dp)
                ) {
                    Text(
                        text = rule.scopeBadge,
                        color = if (rule.enabled) colors.badgeText else colors.textSecondary,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }
            Text(
                text = rule.note ?: if (rule.isWildcard) "Subdomains of ${rule.baseDomain}" else "Exact host",
                color = colors.textSecondary,
                fontSize = 11.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        IconButton(onClick = onTest, modifier = Modifier.size(32.dp)) {
            Icon(Icons.Filled.Search, contentDescription = "Test", tint = colors.textSecondary, modifier = Modifier.size(17.dp))
        }
        IconButton(onClick = onEdit, modifier = Modifier.size(32.dp)) {
            Icon(Icons.Filled.Edit, contentDescription = "Edit", tint = colors.textSecondary, modifier = Modifier.size(17.dp))
        }
        IconButton(onClick = onRemove, modifier = Modifier.size(32.dp)) {
            Icon(Icons.Filled.Delete, contentDescription = "Remove", tint = colors.error.copy(alpha = 0.85f), modifier = Modifier.size(17.dp))
        }
    }
}

@Composable
fun TadarCard(content: @Composable () -> Unit) {
    val colors = LocalTadarColors.current
    Card(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(8.dp),
        colors = CardDefaults.cardColors(containerColor = colors.cardBackground),
        border = BorderStroke(1.dp, colors.hairline)
    ) {
        Box(modifier = Modifier.padding(16.dp)) {
            content()
        }
    }
}
