package com.retropeter.goodslist.ui

import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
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
) {
    var name by rememberSaveable { mutableStateOf(initialName) }
    // "Without server" tapped with an empty name: the name field says what is missing.
    var nameMissing by rememberSaveable { mutableStateOf(false) }
    // Keyed: a share link opened during the first start may change the URL.
    var url by rememberSaveable(initialUrl) { mutableStateOf(initialUrl.takeUnless { it == LOCAL_SERVER }.orEmpty()) }
    val urlValid = ShareLinks.serverCandidates(url) != null
    val valid = name.isNotBlank() && urlValid && !busy
    val save = { if (valid) onSave(name.trim(), url.trim()) }

    SettingsColumn(snackbar) {
        AppLogo(size = 88)
        Text(
            stringResource(R.string.app_name),
            style = MaterialTheme.typography.headlineMedium,
            fontWeight = FontWeight.SemiBold,
        )
        Text(
            stringResource(R.string.settings_subtitle),
            style = MaterialTheme.typography.bodyLarge,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
        )
        Spacer(Modifier.height(8.dp))
        NameField(name, onName = { name = it; nameMissing = false }, missing = nameMissing)
        ServerField(url, { url = it }, urlValid, onDone = save)
        Button(onClick = save, enabled = valid, modifier = Modifier.fillMaxWidth().height(52.dp)) {
            Text(stringResource(R.string.settings_continue))
        }
        OutlinedButton(
            onClick = { if (name.isBlank()) nameMissing = true else onSave(name.trim(), LOCAL_SERVER) },
            enabled = !busy,
            modifier = Modifier.fillMaxWidth().height(52.dp),
        ) {
            Text(stringResource(R.string.settings_offline))
        }
        Text(
            stringResource(R.string.settings_offline_hint),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
        )
        BusyAndError(busy, error)
    }
}
