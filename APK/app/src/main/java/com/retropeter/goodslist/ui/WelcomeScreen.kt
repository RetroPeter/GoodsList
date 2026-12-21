package com.retropeter.goodslist.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.maxLength
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.TextFieldLabelPosition
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import kotlinx.coroutines.flow.drop
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.retropeter.goodslist.AppError
import com.retropeter.goodslist.LOCAL_SERVER
import com.retropeter.goodslist.R
import com.retropeter.goodslist.ShareLinks

/** First start: the user's name, then a server or none ([LOCAL_SERVER]). */
@Composable
fun WelcomeScreen(
    initialName: String,
    initialUrl: String,
    busy: Boolean,
    error: AppError?,
    snackbar: SnackbarHostState,
    onSave: (String, String) -> Unit,
    lookControls: @Composable (spelledOut: Boolean) -> Unit,
) {
    var name by rememberSaveable { mutableStateOf(initialName) }
    // "Without server" tapped with an empty name: the name field says what is missing.
    var nameMissing by rememberSaveable { mutableStateOf(false) }
    // Keyed: a share link opened during the first start may change the URL.
    var url by rememberSaveable(initialUrl) { mutableStateOf(initialUrl.takeUnless { it == LOCAL_SERVER }.orEmpty()) }
    val urlValid = ShareLinks.serverCandidates(url) != null
    val valid = name.isNotBlank() && urlValid && !busy
    val save = { if (valid) onSave(name.trim(), url.trim()) }
    val muted = MaterialTheme.colorScheme.onSurfaceVariant

    SettingsColumn(snackbar) {
        StackedLogo()
        Text(
            stringResource(R.string.welcome_intro),
            style = MaterialTheme.typography.bodyLarge,
            color = muted,
            textAlign = TextAlign.Center,
        )
        CenteredField(
            initial = name,
            onChange = { name = it; nameMissing = false },
            label = R.string.settings_name_label,
            hint = if (nameMissing) R.string.settings_name_missing else R.string.settings_name_hint,
            isError = nameMissing,
            maxLength = 40,
            keyboard = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next),
        )
        CenteredField(
            initial = url,
            onChange = { url = it },
            label = R.string.welcome_url_label,
            hint = R.string.welcome_url_hint,
            isError = url.isNotBlank() && !urlValid,
            keyboard = KeyboardOptions(
                keyboardType = KeyboardType.Uri,
                autoCorrectEnabled = false,
                imeAction = ImeAction.Done,
            ),
            onDone = save,
        )
        Button(
            onClick = save,
            enabled = valid,
            shape = MaterialTheme.shapes.medium,
            modifier = Modifier.fillMaxWidth().height(52.dp),
        ) {
            Text(stringResource(R.string.settings_continue), fontWeight = FontWeight.SemiBold)
        }
        BusyAndError(busy, error)
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(stringResource(R.string.welcome_no_server), color = muted, style = MaterialTheme.typography.bodyMedium)
            TextButton(
                onClick = { if (name.isBlank()) nameMissing = true else onSave(name.trim(), LOCAL_SERVER) },
                enabled = !busy,
            ) {
                Text(
                    stringResource(R.string.settings_offline),
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.onSurface,
                )
            }
            Text(
                stringResource(R.string.settings_offline_hint),
                style = MaterialTheme.typography.bodySmall,
                color = muted,
                textAlign = TextAlign.Center,
            )
        }
        Spacer(Modifier.height(4.dp))
        lookControls(false)
    }
}

/** Label on the border and text in the middle, as in Codex Culinarium. */
@Composable
private fun CenteredField(
    initial: String,
    onChange: (String) -> Unit,
    label: Int,
    hint: Int,
    isError: Boolean,
    keyboard: KeyboardOptions,
    maxLength: Int? = null,
    onDone: () -> Unit = {},
) {
    // Only this overload can center the label; the screen keeps the plain string.
    val field = rememberTextFieldState(initial)
    val change by rememberUpdatedState(onChange)
    LaunchedEffect(field) { snapshotFlow { field.text.toString() }.drop(1).collect { change(it) } }
    OutlinedTextField(
        state = field,
        label = { Text(stringResource(label)) },
        labelPosition = TextFieldLabelPosition.Attached(
            alwaysMinimize = true,
            minimizedAlignment = Alignment.CenterHorizontally,
        ),
        supportingText = {
            Text(stringResource(hint), modifier = Modifier.fillMaxWidth(), textAlign = TextAlign.Center)
        },
        isError = isError,
        textStyle = LocalTextStyle.current.copy(textAlign = TextAlign.Center),
        lineLimits = TextFieldLineLimits.SingleLine,
        inputTransformation = maxLength?.let { InputTransformation.maxLength(it) },
        keyboardOptions = keyboard,
        onKeyboardAction = { onDone() },
        shape = MaterialTheme.shapes.medium,
        modifier = Modifier.fillMaxWidth(),
    )
}
