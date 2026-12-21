package com.retropeter.goodslist.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.retropeter.goodslist.Appearance
import com.retropeter.goodslist.Language
import com.retropeter.goodslist.Look
import com.retropeter.goodslist.R

/** Appearance (system, light, dark) and language, as in Codex Culinarium. */
@Composable
internal fun LookControls(look: Look, onLanguage: (Language) -> Unit, spelledOut: Boolean = false) {
    val context = LocalContext.current
    val language = look.language(context)
    Column(
        modifier = Modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Segmented(
            options = listOf(
                Appearance.SYSTEM to stringResource(R.string.look_system),
                Appearance.LIGHT to stringResource(R.string.look_light),
                Appearance.DARK to stringResource(R.string.look_dark),
            ),
            selected = look.appearance,
            onSelect = { look.appearance = it },
            modifier = Modifier.fillMaxWidth(),
        )
        Segmented(
            // Settings: each language in its own name, whatever the app's language.
            options = Language.entries.map {
                it to if (spelledOut) (if (it == Language.DE) "Deutsch" else "English") else it.tag.uppercase()
            },
            selected = language,
            onSelect = { if (it != language) onLanguage(it) },
            modifier = Modifier.width(if (spelledOut) 260.dp else 180.dp),
        )
    }
}

/** One row of buttons, exactly one selected: navy when picked, no check mark. */
@Composable
private fun <T> Segmented(
    options: List<Pair<T, String>>,
    selected: T,
    onSelect: (T) -> Unit,
    modifier: Modifier,
) {
    val colors = MaterialTheme.colorScheme
    SingleChoiceSegmentedButtonRow(modifier) {
        options.forEachIndexed { index, (value, caption) ->
            SegmentedButton(
                selected = value == selected,
                onClick = { onSelect(value) },
                shape = SegmentedButtonDefaults.itemShape(index, options.size),
                icon = {},
                colors = SegmentedButtonDefaults.colors(
                    activeContainerColor = colors.primary,
                    activeContentColor = colors.onPrimary,
                    activeBorderColor = colors.outlineVariant,
                    inactiveContainerColor = colors.surfaceVariant,
                    inactiveContentColor = colors.onSurfaceVariant,
                    inactiveBorderColor = colors.outlineVariant,
                ),
            ) {
                Text(caption, style = MaterialTheme.typography.labelLarge)
            }
        }
    }
}
