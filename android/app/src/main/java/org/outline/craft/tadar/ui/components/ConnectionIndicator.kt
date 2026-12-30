package org.outline.craft.tadar.ui.components

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import org.outline.craft.tadar.model.ConnectionState
import org.outline.craft.tadar.ui.theme.LocalTadarColors
import org.outline.craft.tadar.ui.theme.OutlinePalette

/**
 * Replicates Tadar's 3-concentric-circle connection indicator.
 */
@Composable
fun ConnectionIndicator(
    state: ConnectionState,
    size: Dp = 56.dp,
    modifier: Modifier = Modifier
) {
    val colors = LocalTadarColors.current
    val isConnected = state == ConnectionState.CONNECTED || state == ConnectionState.RECONNECTING
    val isAnimating = state == ConnectionState.CONNECTING ||
        state == ConnectionState.RECONNECTING ||
        state == ConnectionState.DISCONNECTING

    val outerTarget = when {
        isConnected -> OutlinePalette.PrimaryLight.copy(alpha = if (colors.isDark) 0.25f else 0.95f)
        colors.isDark -> Color.White.copy(alpha = 0.08f)
        else -> Color.Black.copy(alpha = 0.07f)
    }
    val middleTarget = when {
        isConnected -> OutlinePalette.PrimaryMedium.copy(alpha = if (colors.isDark) 0.45f else 0.85f)
        colors.isDark -> Color.White.copy(alpha = 0.14f)
        else -> Color.Black.copy(alpha = 0.12f)
    }
    val innerTarget = when {
        isConnected -> OutlinePalette.Primary
        state == ConnectionState.ERROR -> colors.error.copy(alpha = 0.85f)
        colors.isDark -> Color.White.copy(alpha = 0.28f)
        else -> Color.Black.copy(alpha = 0.26f)
    }

    val outerColor by animateColorAsState(outerTarget, animationSpec = tween(400), label = "outer")
    val middleColor by animateColorAsState(middleTarget, animationSpec = tween(400), label = "middle")
    val innerColor by animateColorAsState(innerTarget, animationSpec = tween(400), label = "inner")

    val infiniteTransition = rememberInfiniteTransition(label = "pulse")
    val pulse by infiniteTransition.animateFloat(
        initialValue = 0f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(
            animation = tween(900),
            repeatMode = RepeatMode.Reverse
        ),
        label = "phase"
    )
    val rotation by infiniteTransition.animateFloat(
        initialValue = 0f,
        targetValue = 360f,
        animationSpec = infiniteRepeatable(
            animation = tween(1050, easing = LinearEasing),
            repeatMode = RepeatMode.Restart
        ),
        label = "spin"
    )

    val outerScale = if (isAnimating) 0.82f + 0.18f * pulse else 1f
    val outerAlpha = if (isAnimating) 0.55f + 0.45f * pulse else 1f
    val midScale = if (isAnimating) 0.88f + 0.12f * (1f - pulse) else 1f

    Canvas(
        modifier = modifier
            .size(size)
            .semantics { contentDescription = state.displayLabel }
    ) {
        val diameter = this.size.minDimension
        val center = Offset(this.size.width / 2f, this.size.height / 2f)

        drawCircle(
            color = outerColor.copy(alpha = outerColor.alpha * outerAlpha),
            radius = (diameter / 2f) * outerScale,
            center = center
        )
        drawCircle(
            color = middleColor,
            radius = (diameter * 0.33f) * midScale,
            center = center
        )
        drawCircle(
            color = innerColor,
            radius = diameter * 0.17f,
            center = center
        )

        if (isAnimating) {
            val arcDiameter = diameter * 0.92f
            val strokePx = (diameter * 0.055f).coerceAtLeast(2.2.dp.toPx())
            drawArc(
                color = OutlinePalette.Primary,
                startAngle = rotation - 90f,
                sweepAngle = 115f,
                useCenter = false,
                topLeft = Offset(
                    center.x - arcDiameter / 2f,
                    center.y - arcDiameter / 2f
                ),
                size = Size(arcDiameter, arcDiameter),
                style = Stroke(width = strokePx, cap = StrokeCap.Round)
            )
        }
    }
}

/**
 * Minimalist concentric half-circle Tadar brand mark for the drawer header & About screen.
 */
@Composable
fun OutlineLogoMark(
    size: Dp = 56.dp,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier.size(size)) {
        val d = this.size.minDimension
        val center = Offset(this.size.width / 2f, this.size.height / 2f)
        val strokePx = d * 0.09f

        drawCircle(
            color = Color.White.copy(alpha = 0.28f),
            radius = (d - strokePx) / 2f,
            center = center,
            style = Stroke(width = strokePx)
        )

        val innerArcDiameter = d * 0.68f
        drawArc(
            color = OutlinePalette.Primary,
            startAngle = 90f,
            sweepAngle = 180f,
            useCenter = true,
            topLeft = Offset(
                center.x - innerArcDiameter / 2f,
                center.y - innerArcDiameter / 2f
            ),
            size = Size(innerArcDiameter, innerArcDiameter)
        )

        drawCircle(
            color = Color.White,
            radius = d * 0.12f,
            center = center
        )
    }
}
