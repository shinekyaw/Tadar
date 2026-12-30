package org.outline.craft.tadar.ui.components

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import org.outline.craft.tadar.ui.theme.OutlinePalette

enum class BridgeState {
    /** No server yet: the far tower is only sketched. */
    EMPTY,
    /** Server saved but not connected: the deck has a gap. */
    OPEN,
    /** Connected: lit, with traffic on the deck. */
    LINKED
}

// The drawing uses the design's 390x190 coordinate space.
private const val W = 390f
private const val H = 190f
private const val DECK = 140f

// Side cable heights, every 6 units from x = -2 to the tower at x = 118.
private val SIDE = floatArrayOf(
    134f, 133.6f, 132.1f, 130.1f, 127.5f, 124.4f, 120.9f, 117f, 112.7f, 108.1f, 103.2f,
    97.9f, 92.4f, 86.5f, 80.4f, 74f, 67.3f, 60.3f, 53.1f, 45.7f, 38f
)

// Main span heights, every 7.7 units from a tower to mid-span.
private val SPAN = floatArrayOf(38f, 52.1f, 64.6f, 75.7f, 85.4f, 93.5f, 100.2f, 105.3f, 109f, 111.3f, 112f)

private val Muted = Color(0xFF5C7296)
private val Faint = Color(0xFF42526E)
private val Ghost = Color(0xFF7F8FAA)
private val LitHanger = Color(0xFF6E9BE0)
private val Lamp = Color(0xFFFFC46B)

private fun sidePath(mirrored: Boolean) = Path().apply {
    SIDE.forEachIndexed { i, y ->
        val x = -2f + i * 6f
        val px = if (mirrored) W - x else x
        if (i == 0) moveTo(px, y) else lineTo(px, y)
    }
}

private fun spanPath() = Path().apply {
    moveTo(118f, SPAN.first())
    for (i in 1..SPAN.lastIndex) lineTo(118f + i * 7.7f, SPAN[i])
    for (i in SPAN.lastIndex - 1 downTo 0) lineTo(272f - i * 7.7f, SPAN[i])
}

private fun spanHeight(x: Float): Float {
    val t = (77f - kotlin.math.abs(x - 195f)) / 7.7f
    val i = t.toInt().coerceIn(0, SPAN.lastIndex - 1)
    return SPAN[i] + (SPAN[i + 1] - SPAN[i]) * (t - i)
}

private fun DrawScope.line(color: Color, x1: Float, y1: Float, x2: Float, y2: Float, width: Float, dashed: Boolean = false) {
    drawLine(
        color, Offset(x1, y1), Offset(x2, y2), strokeWidth = width,
        pathEffect = if (dashed) PathEffect.dashPathEffect(floatArrayOf(4f, 5f)) else null
    )
}

@Composable
fun BridgeIllustration(state: BridgeState, modifier: Modifier = Modifier) {
    // Only the connected bridge animates, so the other states cost no frames.
    val phase = if (state == BridgeState.LINKED) {
        val transition = rememberInfiniteTransition(label = "traffic")
        transition.animateFloat(
            initialValue = 39f,
            targetValue = 0f,
            animationSpec = infiniteRepeatable(tween(1100, easing = LinearEasing), RepeatMode.Restart),
            label = "phase"
        )
    } else {
        remember { mutableStateOf(0f) }
    }
    val description = when (state) {
        BridgeState.EMPTY -> "A bridge with its far tower missing"
        BridgeState.OPEN -> "A bridge with a gap in the middle"
        BridgeState.LINKED -> "A complete bridge carrying traffic"
    }
    Canvas(
        modifier = modifier
            .fillMaxWidth()
            .aspectRatio(W / H)
            .semantics { contentDescription = description }
    ) {
        scale(size.width / W, size.width / W, pivot = Offset.Zero) {
            val phaseNow by phase
            drawBridge(state, phaseNow)
        }
    }
}

private fun DrawScope.drawBridge(state: BridgeState, phase: Float) {
    val linked = state == BridgeState.LINKED
    val empty = state == BridgeState.EMPTY
    val hanger = if (linked) LitHanger else Faint
    val cable = if (linked) OutlinePalette.Cable else Muted
    val cableStroke = Stroke(4f, cap = StrokeCap.Round, join = StrokeJoin.Round)
    val sketch = Stroke(
        2f, cap = StrokeCap.Round, join = StrokeJoin.Round,
        pathEffect = PathEffect.dashPathEffect(floatArrayOf(3f, 7f))
    )

    for (i in 0..8) {
        val x = 10f + i * 12f
        val y = SIDE[2 + i * 2]
        line(hanger, x, y, x, 136f, 1.5f)
        if (!empty) line(hanger, W - x, y, W - x, 136f, 1.5f)
    }
    if (!empty) {
        for (i in 0..11) {
            val x = 129f + i * 12f
            val overGap = x > 156f && x < 234f
            if (linked || !overGap) line(hanger, x, spanHeight(x), x, 136f, 1.5f)
        }
    }

    drawPath(sidePath(false), cable, style = cableStroke)
    drawPath(spanPath(), cable, style = if (empty) sketch else cableStroke)
    drawPath(sidePath(true), cable, style = if (empty) sketch else cableStroke)

    line(Color.White, 118f, 20f, 118f, 168f, 9f)
    if (empty) {
        line(Ghost, 267.5f, 20f, 267.5f, 168f, 1.5f, dashed = true)
        line(Ghost, 276.5f, 20f, 276.5f, 168f, 1.5f, dashed = true)
        line(Ghost, 267.5f, 20f, 276.5f, 20f, 1.5f, dashed = true)
    } else {
        line(Color.White, 272f, 20f, 272f, 168f, 9f)
    }

    when (state) {
        BridgeState.EMPTY -> {
            line(Color.White, 0f, DECK, 150f, DECK, 9f)
            line(Ghost, 158f, DECK, W, DECK, 1.5f, dashed = true)
        }
        BridgeState.OPEN -> {
            line(Color.White, 0f, DECK, 164f, DECK, 9f)
            line(Color.White, 226f, DECK, W, DECK, 9f)
            line(Ghost, 172f, DECK, 220f, DECK, 1.5f, dashed = true)
        }
        BridgeState.LINKED -> {
            line(Color.White, 0f, DECK, W, DECK, 9f)
            drawLine(
                OutlinePalette.Primary, Offset(0f, DECK), Offset(W, DECK), strokeWidth = 3f,
                pathEffect = PathEffect.dashPathEffect(floatArrayOf(14f, 25f), phase)
            )
            drawCircle(Lamp, 5f, Offset(118f, 16f))
            drawCircle(Lamp, 5f, Offset(272f, 16f))
            for (i in 0..12) drawCircle(Lamp, 2.5f, Offset(21f + i * 29f, 129f))
        }
    }

    val water = if (linked) Lamp.copy(alpha = 0.55f) else Faint
    val towers = if (empty) listOf(118f) else listOf(118f, 272f)
    for (x in towers) {
        drawLine(water, Offset(x - 14f, 176f), Offset(x + 14f, 176f), 2f, StrokeCap.Round)
        drawLine(water, Offset(x - 8f, 184f), Offset(x + 8f, 184f), 2f, StrokeCap.Round)
    }
}
