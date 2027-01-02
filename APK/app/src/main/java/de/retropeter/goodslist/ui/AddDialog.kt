@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)

package de.retropeter.goodslist.ui

import android.content.ActivityNotFoundException
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SuggestionChip
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import de.retropeter.goodslist.LibraryPhoto
import de.retropeter.goodslist.PhotoProcessor
import de.retropeter.goodslist.PhotoSuggestions
import de.retropeter.goodslist.PreparedPhoto
import de.retropeter.goodslist.R
import de.retropeter.goodslist.Word
import de.retropeter.goodslist.WordSuggestions
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Add dialog: text (bulk with commas), a remembered photo from the
 * suggestion row, or a new photo from camera/gallery with a caption
 * (required when it is remembered). The photo is scaled here already, the
 * upload only starts on confirm.
 */
@Composable
internal fun AddDialog(
    /** 1 = usual size; large text enlarges the whole mask. */
    textScale: Float,
    isCurrent: () -> Boolean,
    words: List<Word>,
    library: List<LibraryPhoto>,
    loadThumb: ThumbLoader,
    onAddText: (String, String) -> Unit,
    onAddPhoto: (PreparedPhoto, String, String, Boolean) -> Unit,
    onAddFromLibrary: (LibraryPhoto) -> Unit,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var value by remember { mutableStateOf(TextFieldValue("")) }
    var amount by remember { mutableStateOf("") }
    var photo by remember { mutableStateOf<PreparedPhoto?>(null) }
    var preview by remember { mutableStateOf<ImageBitmap?>(null) }
    var rememberPhoto by remember { mutableStateOf(false) }
    var processing by remember { mutableStateOf(false) }
    var unreadable by remember { mutableStateOf(false) }
    val focus = remember { FocusRequester() }
    val keyboard = LocalSoftwareKeyboardController.current
    val suggestions = remember(library, value.text) { PhotoSuggestions.filter(library, value.text) }
    val completions = remember(words, value.text) { WordSuggestions.suggest(words, value.text) }

    fun process(uri: Uri) {
        if (!isCurrent()) return
        processing = true
        unreadable = false
        scope.launch {
            val prepared = withContext(Dispatchers.IO) {
                runCatching { PhotoProcessor.prepare(context.contentResolver, uri) }.getOrNull()
            }
            if (!isCurrent()) return@launch
            if (prepared == null) {
                unreadable = true
            } else {
                photo = prepared
                preview = withContext(Dispatchers.Default) { PhotoProcessor.decode(prepared.jpeg, 768) }
            }
            processing = false
        }
    }

    val gallery = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        uri?.let(::process)
    }
    // The camera app writes into our cache through the FileProvider.
    val captureUri = remember {
        val dir = File(context.cacheDir, "photos").apply { mkdirs() }
        FileProvider.getUriForFile(context, "${context.packageName}.photos", File.createTempFile("capture-", ".jpg", dir))
    }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { saved ->
        if (saved) process(captureUri)
    }

    val captionMissing = photo != null && rememberPhoto && value.text.isBlank()
    val canSubmit = !processing && !captionMissing && (photo != null || value.text.isNotBlank())
    val submit = {
        val prepared = photo
        if (prepared != null) {
            onAddPhoto(prepared, value.text.trim(), amount, rememberPhoto)
            onDismiss()
        } else if (value.text.isNotBlank()) {
            onAddText(value.text.trim(), amount)
            onDismiss()
        }
    }

    LaunchedEffect(Unit) {
        focus.requestFocus()
        keyboard?.show()
    }

    // Camera and gallery share one line; large text needs the room the usual padding takes.
    val photoPadding = if (textScale > 1f) PaddingValues(horizontal = 12.dp, vertical = 8.dp) else ButtonDefaults.ContentPadding
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { LargerText(textScale.eased(TITLE_SHARE)) { Text(stringResource(R.string.dialog_add_title)) } },
        text = {
            LargerText(textScale) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    val image = preview
                    if (photo != null && image != null) {
                        Box {
                            Image(
                                bitmap = image,
                                contentDescription = null,
                                contentScale = ContentScale.Crop,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(200.dp)
                                    .clip(MaterialTheme.shapes.large),
                            )
                            FilledTonalIconButton(
                                onClick = {
                                    photo = null
                                    preview = null
                                    rememberPhoto = false
                                },
                                modifier = Modifier
                                    .align(Alignment.TopEnd)
                                    .padding(8.dp),
                            ) {
                                Icon(Icons.Default.Close, contentDescription = stringResource(R.string.photo_discard))
                            }
                        }
                    }
                    OutlinedTextField(
                        value = value,
                        onValueChange = { value = it },
                        label = { Text(stringResource(captionLabel(photo != null, rememberPhoto))) },
                        leadingIcon = { EmojiButton { value = value.insert(it) } },
                        supportingText = when {
                            photo == null -> {
                                // With an amount the text is one item: no comma hint then.
                                { Text(stringResource(if (amount.isBlank()) R.string.dialog_add_supporting else R.string.amount_hint)) }
                            }
                            captionMissing -> {
                                { Text(stringResource(R.string.photo_caption_missing)) }
                            }
                            else -> null
                        },
                        isError = captionMissing,
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(
                            capitalization = KeyboardCapitalization.Sentences,
                            imeAction = ImeAction.Done,
                        ),
                        keyboardActions = KeyboardActions(onDone = { if (canSubmit) submit() }),
                        modifier = Modifier
                            .fillMaxWidth()
                            .focusRequester(focus),
                    )
                    if (completions.isNotEmpty()) {
                        CompletionRow(completions) { word ->
                            val text = WordSuggestions.complete(value.text, word)
                            value = TextFieldValue(text, TextRange(text.length))
                            if (!processing) submit()
                        }
                    }
                    AmountField(amount, onChange = { amount = it })
                    if (photo != null) {
                        RememberPhotoRow(checked = rememberPhoto, onCheckedChange = { rememberPhoto = it })
                    } else {
                        if (suggestions.isNotEmpty()) {
                            SuggestionRow(
                                photos = suggestions,
                                load = loadThumb,
                                onPick = {
                                    onAddFromLibrary(it)
                                    onDismiss()
                                },
                            )
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedButton(
                                onClick = {
                                    // No camera app: nothing to do, the gallery still works.
                                    try {
                                        camera.launch(captureUri)
                                    } catch (e: ActivityNotFoundException) {
                                    }
                                },
                                enabled = !processing,
                                modifier = Modifier.weight(1f),
                            contentPadding = photoPadding,
                            ) {
                                Icon(painterResource(R.drawable.ic_camera), contentDescription = null)
                                Spacer(Modifier.width(8.dp))
                                Text(stringResource(R.string.photo_camera))
                            }
                            OutlinedButton(
                                onClick = {
                                    gallery.launch(
                                        PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly),
                                    )
                                },
                                enabled = !processing,
                                modifier = Modifier.weight(1f),
                            contentPadding = photoPadding,
                            ) {
                                Icon(painterResource(R.drawable.ic_image), contentDescription = null)
                                Spacer(Modifier.width(8.dp))
                                Text(stringResource(R.string.photo_gallery))
                            }
                        }
                    }
                    if (processing) {
                        LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
                    }
                    if (unreadable) {
                        Text(
                            stringResource(R.string.photo_unreadable),
                            color = MaterialTheme.colorScheme.error,
                            style = MaterialTheme.typography.bodySmall,
                        )
                    }
                }
            }
        },
        confirmButton = {
            LargerText(textScale) {
                TextButton(onClick = submit, enabled = canSubmit) {
                    Text(stringResource(R.string.action_add))
                }
            }
        },
        dismissButton = {
            LargerText(textScale) {
                TextButton(onClick = onDismiss) {
                    Text(stringResource(R.string.dialog_cancel))
                }
            }
        },
    )
}

private fun captionLabel(isPhoto: Boolean, remembered: Boolean): Int = when {
    !isPhoto -> R.string.dialog_field_label
    remembered -> R.string.photo_caption_required_label
    else -> R.string.photo_caption_label
}

/** Known words for the item being typed; a tap completes it and adds everything typed, like *Add*. */
@Composable
private fun CompletionRow(words: List<Word>, onPick: (Word) -> Unit) {
    LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        items(words, key = { it.word }) { word ->
            SuggestionChip(onClick = { onPick(word) }, label = { Text("${word.emoji} ${word.word}") })
        }
    }
}

/** Remembered photos matching the typed text; a tap adds one right away. */
@Composable
private fun SuggestionRow(photos: List<LibraryPhoto>, load: ThumbLoader, onPick: (LibraryPhoto) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(
            stringResource(R.string.action_library),
            style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            items(photos, key = { it.id }) { photo ->
                Column(
                    modifier = Modifier
                        .width(72.dp)
                        .clip(MaterialTheme.shapes.medium)
                        .clickable(onClickLabel = stringResource(R.string.action_add)) { onPick(photo) }
                        .padding(bottom = 4.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    RemoteThumbnail(
                        name = photo.name,
                        hasThumb = photo.thumb,
                        load = load,
                        modifier = Modifier
                            .size(64.dp)
                            .clip(MaterialTheme.shapes.medium),
                    )
                    Text(
                        photo.label,
                        style = MaterialTheme.typography.labelSmall,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }
        }
    }
}

/** Checkbox "Remember photo" with a one-line explanation; the whole row toggles. */
@Composable
private fun RememberPhotoRow(checked: Boolean, onCheckedChange: (Boolean) -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(MaterialTheme.shapes.small)
            .toggleable(value = checked, role = Role.Checkbox, onValueChange = onCheckedChange)
            .padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Checkbox(checked = checked, onCheckedChange = null)
        Spacer(Modifier.width(12.dp))
        Column {
            Text(stringResource(R.string.photo_remember), style = MaterialTheme.typography.bodyLarge)
            Text(
                stringResource(R.string.photo_remember_hint),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
