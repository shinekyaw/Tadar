package org.outline.craft.tadar.ui.components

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
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ContentPaste
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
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
import org.outline.craft.tadar.model.ServerConfig
import org.outline.craft.tadar.ui.theme.LocalTadarColors
import org.outline.craft.tadar.ui.theme.OutlinePalette

@Composable
fun AddServerSheet(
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

    TadarSheet(
        title = "Add access key",
        onDismiss = onDismiss,
        subtitle = "Paste an ss://, ssconf://, or Outline SDK access key. Credentials are stored encrypted in the Android Keystore."
    ) {
        TadarField(
            label = "Access key",
            value = keyText,
            onValueChange = {
                keyText = it
                errorText = null
            },
            placeholder = "ss:// or ssconf://",
            support = errorText,
            isError = errorText != null,
            keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Password),
            trailing = {
                TextButton(
                    onClick = {
                        val pasted = clipboard.getText()?.text.orEmpty()
                        if (pasted.isNotBlank()) {
                            keyText = pasted.trim()
                            errorText = null
                        }
                    },
                    shape = RoundedCornerShape(10.dp),
                    colors = ButtonDefaults.textButtonColors(containerColor = colors.accentSoft)
                ) {
                    Icon(Icons.Filled.ContentPaste, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(6.dp))
                    Text("Paste", fontSize = 15.sp, fontWeight = FontWeight.Medium)
                }
            }
        )
        TadarField(
            label = "Display name (optional)",
            value = nameText,
            onValueChange = { nameText = it },
            placeholder = "My server"
        )
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            SecondaryButton("Cancel", onDismiss, Modifier.weight(1f), enabled = !isSaving)
            PrimaryButton(
                text = if (isSaving) "Adding" else "Add server",
                onClick = {
                    isSaving = true
                    errorText = null
                    scope.launch {
                        val err = onAdd(keyText, nameText)
                        isSaving = false
                        if (err != null) errorText = err else onDismiss()
                    }
                },
                modifier = Modifier.weight(1f),
                enabled = !isSaving && keyText.isNotBlank()
            )
        }
    }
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
                colors = ButtonDefaults.buttonColors(containerColor = OutlinePalette.Primary, contentColor = Color.White)
            ) {
                Text("Save")
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text("Cancel", color = colors.textSecondary)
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
                            .background(colors.background, RoundedCornerShape(10.dp))
                            .padding(10.dp)
                    )
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text("Close", color = colors.accent, fontWeight = FontWeight.SemiBold)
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
                Text("OK", color = colors.accent, fontWeight = FontWeight.SemiBold)
            }
        }
    )
}
