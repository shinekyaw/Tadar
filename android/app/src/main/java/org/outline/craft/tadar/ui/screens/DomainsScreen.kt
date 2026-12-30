package org.outline.craft.tadar.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Code
import androidx.compose.material.icons.filled.Forum
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.PlayCircle
import androidx.compose.material.icons.filled.Public
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Work
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.Layers
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MenuDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import org.outline.craft.tadar.data.DomainPresetPack
import org.outline.craft.tadar.data.DomainPresets
import org.outline.craft.tadar.data.DomainValidator
import org.outline.craft.tadar.data.ServiceNames
import org.outline.craft.tadar.model.ConnectionState
import org.outline.craft.tadar.model.DomainRule
import org.outline.craft.tadar.model.DomainTestResult
import org.outline.craft.tadar.model.RemoteDnsResult
import org.outline.craft.tadar.ui.components.CardShape
import org.outline.craft.tadar.ui.components.OutlineLogoMark
import org.outline.craft.tadar.ui.components.PrimaryButton
import org.outline.craft.tadar.ui.components.SecondaryButton
import org.outline.craft.tadar.ui.components.TadarCard
import org.outline.craft.tadar.ui.components.TadarField
import org.outline.craft.tadar.ui.components.TadarSheet
import org.outline.craft.tadar.ui.components.TadarSwitch
import org.outline.craft.tadar.ui.theme.LocalTadarColors
import org.outline.craft.tadar.ui.theme.OutlinePalette

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DomainsScreen(
    domains: List<DomainRule>,
    connectionState: ConnectionState,
    onAddDomain: (raw: String, note: String) -> String?,
    onToggleDomain: (DomainRule) -> Unit,
    onUpdateDomain: (DomainRule, pattern: String, note: String) -> String?,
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

    var searchQuery by remember { mutableStateOf("") }
    var selectedCategory by remember { mutableStateOf("all") }
    var sheet by remember { mutableStateOf<DomainSheet?>(null) }
    var menuOpen by remember { mutableStateOf(false) }
    var confirm by remember { mutableStateOf<BulkAction?>(null) }

    val enabledCount = domains.count { it.enabled }
    val categoryTabs = remember(domains) {
        buildList {
            add(Triple("all", "All", domains.size))
            for (pack in DomainPresets.all) {
                val n = domains.count { it.displayCategory == pack.id }
                if (n > 0) add(Triple(pack.id, pack.title.substringBefore(" "), n))
            }
            val custom = domains.count { it.displayCategory == "custom" }
            if (custom > 0) add(Triple("custom", "Custom", custom))
        }
    }
    // A chip disappears with its last rule; fall back to "All" so the list is not stuck empty.
    val category = if (categoryTabs.any { it.first == selectedCategory }) selectedCategory else "all"
    val filteredDomains = remember(domains, searchQuery, category) {
        val q = searchQuery.trim().lowercase()
        domains.filter { rule ->
            (category == "all" || rule.displayCategory == category) &&
                (q.isEmpty() ||
                    rule.pattern.lowercase().contains(q) ||
                    rule.note.orEmpty().lowercase().contains(q))
        }
    }

    val groups = remember(filteredDomains) {
        // Rules the user typed in come first; presets are grouped by service.
        filteredDomains.groupBy {
            if (it.displayCategory == "custom") "Added by you" else ServiceNames.of(it.pattern)
        }.toList()
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.background)
            .statusBarsPadding()
    ) {
        Column(
            modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text("Domains", color = colors.textPrimary, fontSize = 28.sp, fontWeight = FontWeight.Bold)
                    Text("$enabledCount of ${domains.size} use the VPN", color = colors.textSecondary, fontSize = 14.sp)
                }
                Box(Modifier.offset(x = 12.dp)) {
                    IconButton(onClick = { menuOpen = true }) {
                        Icon(Icons.Filled.MoreVert, contentDescription = "Domain list options", tint = colors.textPrimary)
                    }
                    DropdownMenu(
                        expanded = menuOpen,
                        onDismissRequest = { menuOpen = false },
                        shape = CardShape,
                        modifier = Modifier.width(236.dp)
                    ) {
                        MenuRow(Icons.Outlined.Layers, "Preset packs") { menuOpen = false; sheet = DomainSheet.Presets }
                        MenuRow(Icons.Filled.Search, "Test a domain") { menuOpen = false; sheet = DomainSheet.Test("") }
                        MenuRow(Icons.Filled.Refresh, "Reset to defaults") { menuOpen = false; confirm = BulkAction.RESET }
                        HorizontalDivider(color = colors.hairline)
                        MenuRow(Icons.Outlined.Delete, "Remove all", colors.error, enabled = domains.isNotEmpty()) {
                            menuOpen = false; confirm = BulkAction.CLEAR
                        }
                    }
                }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                SearchField(searchQuery, { searchQuery = it }, Modifier.weight(1f))
                Box(
                    modifier = Modifier
                        .size(52.dp)
                        .clip(RoundedCornerShape(14.dp))
                        .background(OutlinePalette.Primary)
                        .clickable(onClickLabel = "Add domain", role = Role.Button) { sheet = DomainSheet.Add },
                    contentAlignment = Alignment.Center
                ) {
                    Icon(Icons.Filled.Add, contentDescription = "Add domain", tint = Color.White)
                }
            }

            Row(
                modifier = Modifier.horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                for ((id, title, count) in categoryTabs) {
                    Chip("$title $count", selected = category == id) { selectedCategory = id }
                }
            }
        }

        if (filteredDomains.isEmpty()) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 40.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                Text(
                    text = if (domains.isEmpty()) "No domains added yet" else "No domains match your search.",
                    color = colors.textSecondary,
                    fontSize = 15.sp
                )
                if (domains.isEmpty()) {
                    SecondaryButton("Browse preset packs", { sheet = DomainSheet.Presets })
                }
            }
        } else {
            val listState = rememberLazyListState()
            // A newly added domain opens a group above the current position; bring it into view.
            LaunchedEffect(groups.first().first) { listState.scrollToItem(0) }
            LazyColumn(
                state = listState,
                modifier = Modifier.weight(1f),
                contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 20.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                items(groups, key = { it.first }) { (name, rules) ->
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(
                            name,
                            color = colors.textSecondary,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier.padding(horizontal = 4.dp)
                        )
                        TadarCard {
                            rules.forEachIndexed { index, rule ->
                                if (index > 0) HorizontalDivider(color = colors.hairline)
                                DomainRow(
                                    rule = rule,
                                    onClick = { sheet = DomainSheet.Actions(rule) },
                                    onToggle = { onToggleDomain(rule) }
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    val close = { sheet = null }
    when (val current = sheet) {
        null -> Unit

        DomainSheet.Add -> TadarSheet("Add domain", close, "Only listed domains use the VPN. Everything else connects directly.") {
            DomainForm("Add domain", "", "", onSubmit = onAddDomain, onDone = close)
        }

        is DomainSheet.Edit -> TadarSheet("Edit domain", close) {
            DomainForm(
                action = "Save",
                initialDomain = current.rule.pattern,
                initialLabel = current.rule.note.orEmpty(),
                onSubmit = { pattern, note -> onUpdateDomain(current.rule, pattern, note) },
                onDone = close
            )
        }

        DomainSheet.Presets -> TadarSheet("Preset packs", close, "Turn a pack on to send its domains through the VPN.") {
            Column {
                for (pack in DomainPresets.all) {
                    HorizontalDivider(color = colors.hairline)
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

        is DomainSheet.Test -> TadarSheet("Test a domain", close) {
            TestDomainContent(
                initial = current.domain,
                connectionState = connectionState,
                onTestRoute = onTestRoute,
                onResolveRemoteDns = onResolveRemoteDns
            )
        }

        is DomainSheet.Actions -> {
            val rule = current.rule
            TadarSheet(rule.pattern, close, rule.note) {
                Column {
                    SheetAction(Icons.Filled.Search, "Test routing") {
                        sheet = DomainSheet.Test(if (rule.isWildcard) "sub.${rule.baseDomain}" else rule.pattern)
                    }
                    SheetAction(Icons.Outlined.Edit, "Edit") { sheet = DomainSheet.Edit(rule) }
                    HorizontalDivider(color = colors.hairline, modifier = Modifier.padding(vertical = 6.dp))
                    SheetAction(Icons.Outlined.Delete, "Remove", colors.error) {
                        sheet = null
                        onRemoveDomain(rule)
                    }
                }
            }
        }
    }

    confirm?.let { action ->
        AlertDialog(
            onDismissRequest = { confirm = null },
            title = { Text(if (action == BulkAction.CLEAR) "Remove all domains?" else "Reset to defaults?") },
            text = { Text("Your current domain list will be replaced. This cannot be undone.") },
            confirmButton = {
                TextButton(onClick = {
                    confirm = null
                    if (action == BulkAction.CLEAR) onClearAll() else onResetDefaults()
                }) { Text(if (action == BulkAction.CLEAR) "Remove all" else "Reset") }
            },
            dismissButton = { TextButton(onClick = { confirm = null }) { Text("Cancel") } }
        )
    }
}

private sealed interface DomainSheet {
    data object Add : DomainSheet
    data class Edit(val rule: DomainRule) : DomainSheet
    data object Presets : DomainSheet
    data class Test(val domain: String) : DomainSheet
    data class Actions(val rule: DomainRule) : DomainSheet
}

private enum class BulkAction { CLEAR, RESET }

@Composable
private fun SearchField(value: String, onChange: (String) -> Unit, modifier: Modifier) {
    val colors = LocalTadarColors.current
    val shape = RoundedCornerShape(14.dp)
    BasicTextField(
        value = value,
        onValueChange = onChange,
        singleLine = true,
        textStyle = TextStyle(color = colors.textPrimary, fontSize = 16.sp),
        cursorBrush = SolidColor(colors.accent),
        keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search),
        modifier = modifier,
        decorationBox = { inner ->
            Row(
                modifier = Modifier
                    .height(52.dp)
                    .background(colors.cardBackground, shape)
                    .border(1.dp, colors.inputBorder, shape)
                    .padding(start = 16.dp, end = 4.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(Icons.Filled.Search, contentDescription = null, tint = colors.textSecondary)
                Spacer(Modifier.width(10.dp))
                Box(Modifier.weight(1f)) {
                    if (value.isEmpty()) Text("Search domains", color = colors.textSecondary, fontSize = 16.sp, maxLines = 1)
                    inner()
                }
                if (value.isNotEmpty()) {
                    IconButton(onClick = { onChange("") }) {
                        Icon(Icons.Filled.Close, contentDescription = "Clear search", tint = colors.textSecondary)
                    }
                }
            }
        }
    )
}

@Composable
private fun Chip(label: String, selected: Boolean, onClick: () -> Unit) {
    val colors = LocalTadarColors.current
    val line = if (selected) colors.textPrimary else colors.inputBorder
    Box(
        modifier = Modifier
            .height(44.dp)
            .clip(CircleShape)
            .background(if (selected) colors.textPrimary else colors.cardBackground)
            .border(1.dp, line, CircleShape)
            .selectable(selected = selected, role = Role.Tab, onClick = onClick)
            .padding(horizontal = 16.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(label, color = if (selected) colors.background else colors.textPrimary, fontSize = 14.sp, fontWeight = FontWeight.Medium)
    }
}

@Composable
private fun MenuRow(icon: ImageVector, label: String, tint: Color? = null, enabled: Boolean = true, onClick: () -> Unit) {
    val color = tint ?: LocalTadarColors.current.textPrimary
    DropdownMenuItem(
        text = { Text(label, fontSize = 16.sp) },
        leadingIcon = { Icon(icon, contentDescription = null) },
        enabled = enabled,
        colors = MenuDefaults.itemColors(textColor = color, leadingIconColor = color),
        onClick = onClick
    )
}

@Composable
private fun SheetAction(icon: ImageVector, label: String, tint: Color? = null, onClick: () -> Unit) {
    val color = tint ?: LocalTadarColors.current.textPrimary
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(icon, contentDescription = null, tint = color)
        Spacer(Modifier.width(20.dp))
        Text(label, color = color, fontSize = 16.sp)
    }
}

@Composable
private fun DomainForm(
    action: String,
    initialDomain: String,
    initialLabel: String,
    onSubmit: (raw: String, note: String) -> String?,
    onDone: () -> Unit
) {
    var domainInput by remember { mutableStateOf(initialDomain) }
    var noteInput by remember { mutableStateOf(initialLabel) }
    var inputError by remember { mutableStateOf<String?>(null) }
    val submit = {
        if (domainInput.isNotBlank()) {
            inputError = onSubmit(domainInput, noteInput)
            if (inputError == null) onDone()
        }
    }

    TadarField(
        label = "Domain",
        value = domainInput,
        onValueChange = {
            domainInput = it
            inputError = null
        },
        placeholder = "example.com",
        support = inputError ?: "Use *.example.com to include all subdomains.",
        isError = inputError != null,
        keyboardOptions = KeyboardOptions(
            capitalization = KeyboardCapitalization.None,
            autoCorrectEnabled = false,
            keyboardType = KeyboardType.Uri,
            imeAction = ImeAction.Next
        )
    )
    TadarField(
        label = "Label (optional)",
        value = noteInput,
        onValueChange = { noteInput = it },
        placeholder = "Example",
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
        keyboardActions = KeyboardActions(onDone = { submit() })
    )
    PrimaryButton(action, { submit() }, Modifier.fillMaxWidth(), enabled = domainInput.isNotBlank())
}

@Composable
private fun TestDomainContent(
    initial: String,
    connectionState: ConnectionState,
    onTestRoute: (String) -> DomainTestResult,
    onResolveRemoteDns: suspend (String) -> Result<RemoteDnsResult>
) {
    val colors = LocalTadarColors.current
    val scope = rememberCoroutineScope()
    var testInput by remember { mutableStateOf(initial) }
    var testResult by remember { mutableStateOf(initial.takeIf { it.isNotEmpty() }?.let(onTestRoute)) }
    var dnsResult by remember { mutableStateOf<RemoteDnsResult?>(null) }
    var dnsError by remember { mutableStateOf<String?>(null) }
    var isResolving by remember { mutableStateOf(false) }

    TadarField(
        label = "Domain",
        value = testInput,
        onValueChange = { testInput = it },
        placeholder = "example.com",
        keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Uri)
    )
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        PrimaryButton(
            text = "Test route",
            onClick = {
                testResult = onTestRoute(testInput)
                dnsResult = null
                dnsError = null
            },
            modifier = Modifier.weight(1f),
            enabled = testInput.isNotBlank()
        )
        PrimaryButton(
            text = if (isResolving) "Resolving" else "Resolve DNS",
            onClick = {
                val normalized = DomainValidator.normalize(testInput)
                if (normalized.isNotEmpty()) {
                    isResolving = true
                    dnsResult = null
                    dnsError = null
                    scope.launch {
                        onResolveRemoteDns(normalized)
                            .onSuccess { dnsResult = it }
                            .onFailure { dnsError = it.message ?: "DNS resolve failed" }
                        isResolving = false
                    }
                }
            },
            modifier = Modifier.weight(1f),
            // Remote DNS goes through the tunnel, so it needs a connection.
            enabled = connectionState == ConnectionState.CONNECTED && !isResolving && testInput.isNotBlank()
        )
    }

    testResult?.let { res ->
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(colors.accentSoft, RoundedCornerShape(16.dp))
                .padding(16.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                modifier = Modifier
                    .size(width = 52.dp, height = 44.dp)
                    .background(OutlinePalette.HeaderBackground, RoundedCornerShape(12.dp)),
                contentAlignment = Alignment.Center
            ) {
                if (res.matched) {
                    OutlineLogoMark(size = 30.dp)
                } else {
                    Icon(Icons.Filled.Public, contentDescription = null, tint = Color.White)
                }
            }
            Spacer(Modifier.width(14.dp))
            Column {
                Text(
                    if (res.matched) "Goes through the VPN" else "Connects directly",
                    color = colors.textPrimary,
                    fontSize = 16.sp,
                    fontWeight = FontWeight.Medium
                )
                Text(
                    if (res.matched) "Matched ${res.matchedRule}" else "${res.domain} is not on the list",
                    color = colors.textSecondary,
                    fontSize = 14.sp
                )
            }
        }
    }

    dnsResult?.let { dns ->
        for ((family, addresses) in listOf("IPv4" to dns.ipv4, "IPv6" to dns.ipv6)) {
            if (addresses.isNotEmpty()) {
                Text(
                    "$family (via Outline): ${addresses.joinToString(", ")}",
                    color = colors.accent,
                    fontSize = 13.sp,
                    fontFamily = FontFamily.Monospace
                )
            }
        }
    }

    dnsError?.let { Text(it, color = colors.error, fontSize = 14.sp) }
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

    val icon = when (pack.id) {
        "dev" -> Icons.Filled.Code
        "social" -> Icons.Filled.Forum
        "media" -> Icons.Filled.PlayCircle
        "productivity" -> Icons.Filled.Work
        else -> Icons.Filled.Public
    }
    val status = when {
        matching.isEmpty() -> "$totalCount domains"
        allEnabled -> "All $totalCount domains on"
        else -> "$enabledCount of $totalCount domains on"
    }

    Row(modifier = Modifier.padding(top = 14.dp, bottom = 4.dp)) {
        Box(
            modifier = Modifier
                .size(44.dp)
                .background(colors.accentSoft, RoundedCornerShape(12.dp)),
            contentAlignment = Alignment.Center
        ) {
            Icon(icon, contentDescription = null, tint = colors.accent)
        }
        Column(
            modifier = Modifier
                .weight(1f)
                .padding(start = 14.dp, end = 6.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            Text(pack.title, color = colors.textPrimary, fontSize = 17.sp, fontWeight = FontWeight.Medium)
            Text(status, color = colors.textSecondary, fontSize = 14.sp)
            Text(pack.summary, color = colors.textSecondary, fontSize = 14.sp, lineHeight = 20.sp)
            if (matching.isNotEmpty()) {
                Box(
                    modifier = Modifier
                        .height(44.dp)
                        .clickable(role = Role.Button, onClick = onRemove),
                    contentAlignment = Alignment.CenterStart
                ) {
                    Text("Remove from list", color = colors.error, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                }
            }
        }
        // On adds and enables every domain in the pack, off disables them.
        Box(
            modifier = Modifier
                .size(width = 56.dp, height = 48.dp)
                .toggleable(value = allEnabled, role = Role.Switch) { if (it) onApply() else onDisable() }
                .semantics { contentDescription = pack.title },
            contentAlignment = Alignment.Center
        ) {
            TadarSwitch(allEnabled)
        }
    }
}

@Composable
private fun DomainRow(
    rule: DomainRule,
    onClick: () -> Unit,
    onToggle: () -> Unit
) {
    val colors = LocalTadarColors.current

    Row(
        modifier = Modifier.padding(end = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(
            modifier = Modifier
                .weight(1f)
                .clickable(onClickLabel = "Domain options", onClick = onClick)
                .heightIn(min = 62.dp)
                .padding(start = 16.dp, top = 9.dp, bottom = 9.dp),
            verticalArrangement = Arrangement.Center
        ) {
            Text(
                text = rule.pattern,
                color = if (rule.enabled) colors.textPrimary else colors.textSecondary,
                fontSize = 16.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                text = rule.note ?: if (rule.isWildcard) "All subdomains" else "Exact host",
                color = colors.textSecondary,
                fontSize = 13.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        Box(
            modifier = Modifier
                .size(width = 56.dp, height = 48.dp)
                .toggleable(value = rule.enabled, role = Role.Switch) { onToggle() }
                .semantics { contentDescription = rule.pattern },
            contentAlignment = Alignment.Center
        ) {
            TadarSwitch(rule.enabled)
        }
    }
}
