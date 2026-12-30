package org.outline.craft.tadar.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ContentPaste
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import org.outline.craft.tadar.model.AppErrorAlert
import org.outline.craft.tadar.model.DomainRule
import org.outline.craft.tadar.model.ServerConfig
import org.outline.craft.tadar.ui.theme.LocalTadarColors
import org.outline.craft.tadar.ui.theme.OutlinePalette

@Composable
fun AddServerDialog(
    initialKey: String,
    onDismiss: () -> Unit,
    onAdd: suspend (rawKey: String, customName: String) -> String?
) {
    val colors = LocalTadarColors.current
    val clipboard = LocalClipboardManager.current
    val scope = rememberCoroutineScope()

    var keyText by remember(initialKey) { mutableStateOf(initialKey) }
    var nameText by remember { mutableStateOf("") }
    var errorText by remember { mutableStateOf<String?>(null) }
    var isSaving by remember { mutableStateOf(false) }

    AlertDialog(
        onDismissRequest = { if (!isSaving) onDismiss() },
        containerColor = colors.cardBackground,
        title = {
            Text(
                text = "Add access key",
                color = colors.textPrimary,
                fontWeight = FontWeight.SemiBold,
                fontSize = 18.sp
            )
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = "Paste an ss://, ssconf://, or Outline SDK access key. Credentials are stored encrypted in the Android Keystore.",
                    color = colors.textSecondary,
                    fontSize = 12.5.sp,
                    lineHeight = 17.sp
                )

                OutlinedTextField(
                    value = keyText,
                    onValueChange = {
                        keyText = it
                        errorText = null
                    },
                    label = { Text("Access key") },
                    placeholder = { Text("ss://... or ssconf://...") },
                    modifier = Modifier.fillMaxWidth(),
                    maxLines = 4
                )

                OutlinedButton(
                    onClick = {
                        val pasted = clipboard.getText()?.text.orEmpty()
                        if (pasted.isNotBlank()) {
                            keyText = pasted.trim()
                            errorText = null
                        }
                    },
                    border = BorderStroke(1.dp, OutlinePalette.Primary),
                    shape = RoundedCornerShape(6.dp)
                ) {
                    Icon(
                        imageVector = Icons.Filled.ContentPaste,
                        contentDescription = null,
                        tint = OutlinePalette.Primary,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Text("PASTE", color = OutlinePalette.Primary, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                }

                OutlinedTextField(
                    value = nameText,
                    onValueChange = { nameText = it },
                    label = { Text("Display name (optional)") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )

                if (errorText != null) {
                    Text(
                        text = errorText!!,
                        color = colors.error,
                        fontSize = 12.sp
                    )
                }
            }
        },
        confirmButton = {
            Button(
                enabled = !isSaving && keyText.isNotBlank(),
                onClick = {
                    isSaving = true
                    errorText = null
                    scope.launch {
                        val err = onAdd(keyText, nameText)
                        isSaving = false
                        if (err != null) {
                            errorText = err
                        } else {
                            onDismiss()
                        }
                    }
                },
                colors = ButtonDefaults.buttonColors(containerColor = OutlinePalette.Primary)
            ) {
                if (isSaving) {
                    CircularProgressIndicator(
                        color = Color.White,
                        strokeWidth = 2.dp,
                        modifier = Modifier.size(16.dp)
                    )
                } else {
                    Text("ADD SERVER", fontWeight = FontWeight.SemiBold)
                }
            }
        },
        dismissButton = {
            TextButton(enabled = !isSaving, onClick = onDismiss) {
                Text("CANCEL", color = colors.textSecondary)
            }
        }
    )
}

@Composable
fun RenameServerDialog(
    server: ServerConfig,
    onDismiss: () -> Unit,
    onConfirm: (String) -> Unit
) {
    val colors = LocalTadarColors.current
    var name by remember(server.id) { mutableStateOf(server.name) }

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = colors.cardBackground,
        title = { Text("Rename server", color = colors.textPrimary, fontWeight = FontWeight.SemiBold) },
        text = {
            OutlinedTextField(
                value = name,
                onValueChange = { name = it },
                label = { Text("Server name") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
        },
        confirmButton = {
            Button(
                enabled = name.isNotBlank(),
                onClick = {
                    onConfirm(name)
                    onDismiss()
                },
                colors = ButtonDefaults.buttonColors(containerColor = OutlinePalette.Primary)
            ) {
                Text("SAVE")
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text("CANCEL", color = colors.textSecondary)
            }
        }
    )
}

@Composable
fun ServerInfoDialog(
    server: ServerConfig,
    onDismiss: () -> Unit
) {
    val colors = LocalTadarColors.current

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = colors.cardBackground,
        title = { Text(server.name, color = colors.textPrimary, fontWeight = FontWeight.SemiBold) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                InfoRow("Address", server.addressDisplay)
                InfoRow("Method", server.method)
                InfoRow("Prefix obfuscation", if (server.hasPrefix) "Enabled" else "None")
                InfoRow("Key type", if (server.isDynamic) "Dynamic (ssconf://)" else "Static")
                if (server.redactedKey.isNotBlank()) {
                    Spacer(Modifier.height(2.dp))
                    Text("Redacted key", color = colors.textSecondary, fontSize = 11.5.sp)
                    Text(
                        text = server.redactedKey,
                        color = colors.textPrimary,
                        fontSize = 11.sp,
                        fontFamily = FontFamily.Monospace,
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(colors.inputBackground, RoundedCornerShape(6.dp))
                            .padding(10.dp)
                    )
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text("CLOSE", color = OutlinePalette.Primary, fontWeight = FontWeight.SemiBold)
            }
        }
    )
}

@Composable
private fun InfoRow(label: String, value: String) {
    val colors = LocalTadarColors.current
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        Text(label, color = colors.textSecondary, fontSize = 12.5.sp)
        Text(value, color = colors.textPrimary, fontSize = 12.5.sp, fontWeight = FontWeight.Medium)
    }
}

@Composable
fun EditDomainDialog(
    rule: DomainRule,
    onDismiss: () -> Unit,
    onSave: (pattern: String, note: String) -> String?
) {
    val colors = LocalTadarColors.current
    var pattern by remember(rule.id) { mutableStateOf(rule.pattern) }
    var note by remember(rule.id) { mutableStateOf(rule.note.orEmpty()) }
    var errorText by remember { mutableStateOf<String?>(null) }

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = colors.cardBackground,
        title = { Text("Edit domain rule", color = colors.textPrimary, fontWeight = FontWeight.SemiBold) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(
                    value = pattern,
                    onValueChange = {
                        pattern = it
                        errorText = null
                    },
                    label = { Text("Domain or wildcard") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = note,
                    onValueChange = { note = it },
                    label = { Text("Optional label") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                if (errorText != null) {
                    Text(errorText!!, color = colors.error, fontSize = 12.sp)
                }
            }
        },
        confirmButton = {
            Button(
                onClick = {
                    val err = onSave(pattern, note)
                    if (err != null) {
                        errorText = err
                    } else {
                        onDismiss()
                    }
                },
                colors = ButtonDefaults.buttonColors(containerColor = OutlinePalette.Primary)
            ) {
                Text("SAVE")
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text("CANCEL", color = colors.textSecondary)
            }
        }
    )
}

@Composable
fun ErrorAlertDialog(
    alert: AppErrorAlert,
    onDismiss: () -> Unit
) {
    val colors = LocalTadarColors.current
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = colors.cardBackground,
        icon = {
            Icon(
                imageVector = Icons.Filled.Warning,
                contentDescription = null,
                tint = colors.error
            )
        },
        title = {
            Text(alert.title, color = colors.textPrimary, fontWeight = FontWeight.SemiBold)
        },
        text = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = alert.message,
                    color = colors.textSecondary,
                    fontSize = 13.sp,
                    lineHeight = 18.sp
                )
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text("OK", color = OutlinePalette.Primary, fontWeight = FontWeight.SemiBold)
            }
        }
    )
}
