@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)

package com.retropeter.goodslist.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.TextFieldValue
import com.retropeter.goodslist.R

/** Centered input dialog for a text: item, list name, photo label. */
@Composable
internal fun TextDialog(
    title: String,
    initial: String,
    label: String,
    allowEmpty: Boolean,
    maxLength: Int = Int.MAX_VALUE,
    /** Quiet line under the field, e.g. what else the change affects. */
    supportingText: String? = null,
    /** Emoji button in the field (item texts and photo labels). */
    emojis: Boolean = false,
    confirmLabel: String,
    onConfirm: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    var value by remember { mutableStateOf(TextFieldValue(initial, TextRange(initial.length))) }
    val focus = remember { FocusRequester() }
    val keyboard = LocalSoftwareKeyboardController.current
    val canSubmit = allowEmpty || value.text.isNotBlank()
    val submit = {
        if (canSubmit) {
            onConfirm(value.text.trim())
            onDismiss()
        }
    }

    LaunchedEffect(Unit) {
        focus.requestFocus()
        keyboard?.show()
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            OutlinedTextField(
                value = value,
                onValueChange = { value = if (it.text.length <= maxLength) it else it.copy(text = it.text.take(maxLength)) },
                label = { Text(label) },
                leadingIcon = if (emojis) {
                    { EmojiButton { value = value.insert(it).let { v -> if (v.text.length <= maxLength) v else value } } }
                } else {
                    null
                },
                supportingText = supportingText?.let { { Text(it) } },
                singleLine = true,
                keyboardOptions = KeyboardOptions(
                    capitalization = KeyboardCapitalization.Sentences,
                    imeAction = ImeAction.Done,
                ),
                keyboardActions = KeyboardActions(onDone = { submit() }),
                modifier = Modifier
                    .fillMaxWidth()
                    .focusRequester(focus),
            )
        },
        confirmButton = {
            TextButton(onClick = submit, enabled = canSubmit) {
                Text(confirmLabel)
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(stringResource(R.string.dialog_cancel))
            }
        },
    )
}
