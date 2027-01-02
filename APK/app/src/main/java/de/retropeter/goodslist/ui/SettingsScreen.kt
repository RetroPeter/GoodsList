@file:OptIn(ExperimentalMaterial3Api::class)

package de.retropeter.goodslist.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import de.retropeter.goodslist.AppError
import de.retropeter.goodslist.LOCAL_SERVER
import de.retropeter.goodslist.R
import de.retropeter.goodslist.ShareLinks
import de.retropeter.goodslist.TextSize

/** User name, default server for new lists and app options; saved lists keep their own server. */
@Composable
fun SettingsScreen(
    initialName: String,
    initialUrl: String,
    busy: Boolean,
    error: AppError?,
    snackbar: SnackbarHostState,
    onSave: (String, String) -> Unit,
    onBack: () -> Unit,
    swipeGestures: Boolean,
    onSwipeGestures: (Boolean) -> Unit,
    largeText: Boolean,
    onLargeText: (Boolean) -> Unit,
    textSize: TextSize,
    onTextSize: (TextSize) -> Unit,
    lookControls: @Composable (spelledOut: Boolean) -> Unit,
    listName: String,
    listCode: String?,
    /** The open list lives only on this phone: no code, no sharing, no leaving. */
    listLocal: Boolean,
    onShare: () -> Unit,
    onLeave: () -> Unit,
    onLibrary: () -> Unit,
    /** null = no server notice to show. */
    onPrivacy: (() -> Unit)?,
) {
    var confirmLeave by remember { mutableStateOf(false) }
    var showAbout by rememberSaveable { mutableStateOf(false) }
    if (showAbout) {
        AboutScreen(snackbar, onBack = { showAbout = false }, onPrivacy = onPrivacy)
        return
    }
    var name by rememberSaveable { mutableStateOf(initialName) }
    var url by rememberSaveable(initialUrl) { mutableStateOf(initialUrl.takeUnless { it == LOCAL_SERVER }.orEmpty()) }
    var useServer by rememberSaveable(initialUrl) { mutableStateOf(initialUrl != LOCAL_SERVER) }
    val urlValid = ShareLinks.serverCandidates(url) != null
    val valid = name.isNotBlank() && (!useServer || urlValid) && !busy
    val save = { if (valid) onSave(name.trim(), if (useServer) url.trim() else LOCAL_SERVER) }
    BackHandler(onBack = onBack)

    SettingsColumn(
        snackbar = snackbar,
        topBar = {
            TopAppBar(
                title = { Text(stringResource(R.string.settings_title), fontWeight = FontWeight.SemiBold) },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = stringResource(R.string.action_back))
                    }
                },
            )
        },
    ) {
        TitledCard(R.string.settings_group_personal) {
            NameField(name, onName = { name = it })
            lookControls(true)
            SwitchRow(R.string.settings_swipe_title, R.string.settings_swipe_hint, swipeGestures, onSwipeGestures)
            SwitchRow(R.string.settings_large_text_title, R.string.settings_large_text_hint, largeText, onLargeText)
            if (largeText) {
                Segmented(
                    options = TextSize.entries.map { it to stringResource(it.label) },
                    selected = textSize,
                    onSelect = onTextSize,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }
        TitledCard(R.string.settings_group_server) {
            SwitchRow(R.string.settings_server_title, R.string.settings_server_hint, useServer, { useServer = it }, enabled = !busy)
            if (useServer) ServerField(url, { url = it }, urlValid, onDone = save)
        }
        // Saves the cards above; the list actions below take effect at once.
        Button(onClick = save, enabled = valid, modifier = Modifier.fillMaxWidth().height(52.dp)) {
            Text(stringResource(R.string.dialog_save))
        }
        BusyAndError(busy, error)
        if (listCode != null) {
            TitledCard(R.string.settings_group_list) {
                if (!listLocal) {
                    Column {
                        Text(
                            stringResource(R.string.settings_list_code),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        SelectionContainer {
                            Text(
                                ShareLinks.formatCode(listCode),
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.bodyLarge,
                                softWrap = false,
                            )
                        }
                    }
                    HorizontalDivider()
                    NavRow(R.drawable.ic_share, R.string.action_share, onClick = onShare)
                    HorizontalDivider()
                }
                NavRow(R.drawable.ic_photos, R.string.action_library, onClick = onLibrary)
                if (!listLocal) {
                    HorizontalDivider()
                    NavRow(R.drawable.ic_leave, R.string.action_leave, danger = true) { confirmLeave = true }
                }
            }
        }
        TitledCard(R.string.settings_group_about) {
            NavRow(R.drawable.ic_info, R.string.about_title) { showAbout = true }
        }
    }
    if (confirmLeave) {
        AlertDialog(
            onDismissRequest = { confirmLeave = false },
            title = { Text(stringResource(R.string.leave_title)) },
            text = { Text(stringResource(R.string.leave_body, listName)) },
            confirmButton = {
                TextButton(onClick = { confirmLeave = false; onLeave() }) {
                    Text(stringResource(R.string.leave_confirm))
                }
            },
            dismissButton = {
                TextButton(onClick = { confirmLeave = false }) {
                    Text(stringResource(R.string.dialog_cancel))
                }
            },
        )
    }
}

/** Scrollable, centered form column shared by the welcome and settings screens. */
@Composable
internal fun SettingsColumn(
    snackbar: SnackbarHostState,
    topBar: @Composable () -> Unit = {},
    maxWidth: Dp = 480.dp,
    content: @Composable ColumnScope.() -> Unit,
) {
    Scaffold(
        // Every screen hosts the snackbar: showSnackbar suspends the message
        // collector until it is shown.
        snackbarHost = { SnackbarHost(snackbar) },
        topBar = topBar,
    ) { padding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .imePadding()
                .verticalScroll(rememberScrollState()),
            contentAlignment = Alignment.Center,
        ) {
            Column(
                modifier = Modifier
                    .widthIn(max = maxWidth)
                    .padding(24.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                content = content,
            )
        }
    }
}

/** [missing]: a button needing the name was tapped while it is empty. */
@Composable
internal fun NameField(name: String, onName: (String) -> Unit, missing: Boolean = false) {
    OutlinedTextField(
        value = name,
        onValueChange = { onName(it.take(40)) },
        label = { Text(stringResource(R.string.settings_name_label)) },
        supportingText = {
            Text(stringResource(if (missing) R.string.settings_name_missing else R.string.settings_name_hint))
        },
        isError = missing,
        singleLine = true,
        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next),
        modifier = Modifier.fillMaxWidth(),
    )
}

@Composable
internal fun ServerField(url: String, onUrl: (String) -> Unit, valid: Boolean, onDone: () -> Unit) {
    OutlinedTextField(
        value = url,
        onValueChange = onUrl,
        label = { Text(stringResource(R.string.settings_url_label)) },
        supportingText = { Text(stringResource(R.string.settings_url_hint)) },
        singleLine = true,
        isError = url.isNotBlank() && !valid,
        keyboardOptions = KeyboardOptions(
            keyboardType = KeyboardType.Uri,
            autoCorrectEnabled = false,
            imeAction = ImeAction.Done,
        ),
        keyboardActions = KeyboardActions(onDone = { onDone() }),
        modifier = Modifier.fillMaxWidth(),
    )
}

@Composable
internal fun BusyAndError(busy: Boolean, error: AppError?) {
    if (busy) LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
    error?.let {
        Text(
            errorText(it),
            color = MaterialTheme.colorScheme.error,
            style = MaterialTheme.typography.bodyMedium,
            textAlign = TextAlign.Center,
        )
    }
}

private val TextSize.label: Int
    get() = when (this) {
        TextSize.LARGE -> R.string.text_size_large
        TextSize.LARGER -> R.string.text_size_larger
        TextSize.HUGE -> R.string.text_size_huge
    }

@Composable
private fun SwitchRow(title: Int, hint: Int, checked: Boolean, onChange: (Boolean) -> Unit, enabled: Boolean = true) {
    Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(modifier = Modifier.weight(1f)) {
            Text(stringResource(title), style = MaterialTheme.typography.bodyLarge)
            Text(
                stringResource(hint),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        Switch(checked = checked, onCheckedChange = onChange, enabled = enabled)
    }
}
