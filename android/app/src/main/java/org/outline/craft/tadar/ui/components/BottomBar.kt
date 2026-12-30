package org.outline.craft.tadar.ui.components

import androidx.compose.foundation.layout.Column
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Dns
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import org.outline.craft.tadar.model.AppRoute
import org.outline.craft.tadar.ui.theme.LocalTadarColors

@Composable
fun TadarBottomBar(current: AppRoute, onSelect: (AppRoute) -> Unit) {
    val colors = LocalTadarColors.current
    Column {
        HorizontalDivider(color = colors.hairline)
        NavigationBar(containerColor = colors.cardBackground) {
            listOf(
                AppRoute.SERVERS to Icons.Outlined.Dns,
                AppRoute.DOMAINS to Icons.Outlined.Language,
                AppRoute.SETTINGS to Icons.Outlined.Tune
            ).forEach { (route, icon) ->
                val selected = route == current
                NavigationBarItem(
                    selected = selected,
                    onClick = { onSelect(route) },
                    icon = { Icon(icon, contentDescription = null) },
                    label = {
                        Text(
                            if (route == AppRoute.SERVERS) "Servers" else route.title,
                            fontSize = 13.sp,
                            fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium
                        )
                    },
                    colors = NavigationBarItemDefaults.colors(
                        selectedIconColor = colors.accent,
                        selectedTextColor = colors.accent,
                        indicatorColor = colors.accentSoft,
                        unselectedIconColor = colors.textSecondary,
                        unselectedTextColor = colors.textSecondary
                    )
                )
            }
        }
    }
}
