package org.outline.craft.tadar.ui.components

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.scale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import org.outline.craft.tadar.R

/** The Tadar bridge mark, for use on the navy header and tiles. */
@Composable
fun OutlineLogoMark(size: Dp, modifier: Modifier = Modifier) {
    Image(
        painter = painterResource(R.drawable.ic_launcher_foreground),
        contentDescription = "Tadar logo",
        // The launcher foreground carries adaptive-icon padding; scale it back up.
        modifier = modifier
            .size(size)
            .scale(1.6f)
    )
}
