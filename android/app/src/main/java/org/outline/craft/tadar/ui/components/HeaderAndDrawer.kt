package org.outline.craft.tadar.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Contrast
import androidx.compose.material.icons.filled.Dns
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Menu
import androidx.compose.material.icons.filled.MonitorHeart
import androidx.compose.material.icons.filled.Public
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalDrawerSheet
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.outline.craft.tadar.model.AppRoute
import org.outline.craft.tadar.ui.theme.LocalTadarColors
import org.outline.craft.tadar.ui.theme.OutlinePalette

@Composable
fun TadarTopBar(
    route: AppRoute,
    onMenuClick: () -> Unit,
    onBackClick: () -> Unit,
    onAddClick: () -> Unit
) {
    val showBack = route != AppRoute.SERVERS

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .background(OutlinePalette.HeaderBackground)
            .statusBarsPadding()
            .height(60.dp)
            .padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        IconButton(onClick = if (showBack) onBackClick else onMenuClick) {
            Icon(
                imageVector = if (showBack) Icons.AutoMirrored.Filled.ArrowBack else Icons.Filled.Menu,
                contentDescription = if (showBack) "Back" else "Menu",
                tint = Color.White
            )
        }

        Spacer(Modifier.weight(1f))

        Text(
            text = route.title,
            color = Color.White,
            fontSize = 21.sp,
            fontWeight = FontWeight.Medium,
            letterSpacing = 0.2.sp
        )

        Spacer(Modifier.weight(1f))

        if (route == AppRoute.SERVERS) {
            IconButton(onClick = onAddClick) {
                Icon(
                    imageVector = Icons.Filled.Add,
                    contentDescription = "Add VPN access key",
                    tint = Color.White
                )
            }
        } else {
            Spacer(Modifier.size(48.dp))
        }
    }
}

@Composable
fun TadarDrawerContent(
    currentRoute: AppRoute,
    enabledDomainCount: Int,
    onNavigate: (AppRoute) -> Unit
) {
    val colors = LocalTadarColors.current

    ModalDrawerSheet(
        modifier = Modifier
            .width(270.dp)
            .fillMaxHeight(),
        drawerContainerColor = colors.background
    ) {
        // Dark navy-slate branding header
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(OutlinePalette.HeaderBackground)
                .statusBarsPadding()
                .height(148.dp),
            verticalArrangement = Arrangement.Center,
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            OutlineLogoMark(size = 56.dp)
            Spacer(Modifier.height(10.dp))
            Text(
                text = "Tadar",
                color = Color.White,
                fontSize = 18.sp,
                fontWeight = FontWeight.Medium
            )
        }

        Spacer(Modifier.height(10.dp))

        DrawerItem(
            icon = Icons.Filled.Dns,
            title = "Servers",
            selected = currentRoute == AppRoute.SERVERS,
            onClick = { onNavigate(AppRoute.SERVERS) }
        )

        DrawerItem(
            icon = Icons.Filled.Public,
            title = "Domains",
            badge = enabledDomainCount.takeIf { it > 0 }?.toString(),
            selected = currentRoute == AppRoute.DOMAINS,
            onClick = { onNavigate(AppRoute.DOMAINS) }
        )

        HorizontalDivider(
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
            color = colors.hairline
        )

        DrawerItem(
            icon = Icons.Filled.Contrast,
            title = "Appearance",
            selected = currentRoute == AppRoute.APPEARANCE,
            onClick = { onNavigate(AppRoute.APPEARANCE) }
        )

        DrawerItem(
            icon = Icons.Filled.MonitorHeart,
            title = "Diagnostics",
            selected = currentRoute == AppRoute.DIAGNOSTICS,
            onClick = { onNavigate(AppRoute.DIAGNOSTICS) }
        )

        DrawerItem(
            icon = Icons.Filled.Info,
            title = "About",
            selected = currentRoute == AppRoute.ABOUT,
            onClick = { onNavigate(AppRoute.ABOUT) }
        )
    }
}

@Composable
private fun DrawerItem(
    icon: ImageVector,
    title: String,
    badge: String? = null,
    selected: Boolean,
    onClick: () -> Unit
) {
    val colors = LocalTadarColors.current
    val tint = if (selected) OutlinePalette.Primary else colors.textSecondary
    val textColor = if (selected) OutlinePalette.Primary else colors.textPrimary

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .background(if (selected) OutlinePalette.Primary.copy(alpha = 0.10f) else Color.Transparent)
            .clickable(onClick = onClick)
            .padding(horizontal = 20.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(22.dp)
        )
        Spacer(Modifier.width(16.dp))
        Text(
            text = title,
            color = textColor,
            fontSize = 15.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            modifier = Modifier.weight(1f)
        )
        if (badge != null) {
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(50))
                    .background(OutlinePalette.Primary)
                    .padding(horizontal = 8.dp, vertical = 2.dp)
            ) {
                Text(
                    text = badge,
                    color = Color.White,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
    }
}
