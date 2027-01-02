package de.retropeter.goodslist.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density

/** Text inside grows by [scale]; sizes given in dp stay as they are. */
@Composable
internal fun LargerText(scale: Float, content: @Composable () -> Unit) {
    val density = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides Density(density.density, density.fontScale * scale), content = content)
}

/** Everything inside grows by [scale] as one piece: text, symbols and spacing. Not to be nested in [LargerText]. */
@Composable
internal fun Enlarged(scale: Float, content: @Composable () -> Unit) {
    val density = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides Density(density.density * scale, density.fontScale), content = content)
}

/** Only a [share] of the growth: headings and buttons grow less than the text beside them. */
internal fun Float.eased(share: Float): Float = 1 + (this - 1) * share

/** A dialog title is large already: it takes a third of the growth, so it still fits one line. */
internal const val TITLE_SHARE = 1 / 3f
