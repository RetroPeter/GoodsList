package com.retropeter.goodslist.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SuggestionChip
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.retropeter.goodslist.Amount
import com.retropeter.goodslist.R

/** Optional amount with quick-select units: a tap appends the unit, another unit replaces it. */
@Composable
internal fun AmountField(value: String, onChange: (String) -> Unit, enabled: Boolean = true) {
    val units = if (LocalConfiguration.current.locales[0].language == "de") Amount.unitsDe else Amount.unitsEn
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        OutlinedTextField(
            value = value,
            onValueChange = { if (it.length <= Amount.MAX_LENGTH) onChange(it) },
            enabled = enabled,
            label = { Text(stringResource(R.string.amount_label)) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(autoCorrectEnabled = false),
            modifier = Modifier.fillMaxWidth(),
        )
        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            items(units) { unit ->
                SuggestionChip(onClick = { onChange(Amount.withUnit(value, unit)) }, enabled = enabled, label = { Text(unit) })
            }
        }
    }
}
