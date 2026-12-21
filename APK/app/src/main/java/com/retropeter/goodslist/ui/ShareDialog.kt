@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)

package com.retropeter.goodslist.ui

import android.content.Context
import android.content.Intent
import android.content.res.Resources
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.SheetValue
import androidx.compose.material3.rememberBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.retropeter.goodslist.AppError
import com.retropeter.goodslist.GoodsListViewModel
import com.retropeter.goodslist.R
import com.retropeter.goodslist.ShareLinks
import com.retropeter.goodslist.ShareState

/** Share as a sheet: lists as chips (all preselected), then one card with
 * the QR code and the link, plus the code when exactly one list is chosen.
 * Phones stack the card, tablets and landscape put the QR code beside it. */
@Composable
internal fun ShareDialog(
    share: ShareState,
    onToggle: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    // LocalResources, not LocalContext: follows configuration changes (locale).
    val res = LocalResources.current
    val link = share.link
    val wide = LocalWindowInfo.current.containerDpSize.width >= 600.dp
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        // Hidden and expanded only: the sheet opens fully, never half.
        sheetState = rememberBottomSheetState(SheetValue.Hidden, setOf(SheetValue.Hidden, SheetValue.Expanded)),
        containerColor = MaterialTheme.colorScheme.surfaceContainer,
    ) {
        Column(
            modifier = Modifier
                .verticalScroll(rememberScrollState())
                .padding(start = 20.dp, end = 20.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    stringResource(R.string.share_title),
                    style = MaterialTheme.typography.headlineSmall,
                    modifier = Modifier.weight(1f),
                )
                IconButton(onClick = onDismiss) {
                    Icon(Icons.Filled.Close, contentDescription = stringResource(R.string.action_close))
                }
            }
            CardTitle(R.string.share_lists)
            ListChips(share, onToggle)
            val full = share.selected.size >= GoodsListViewModel.MAX_BUNDLE_LISTS
            when {
                share.selected.isEmpty() -> Hint(stringResource(R.string.share_none))
                full && share.candidates.size > share.selected.size -> Hint(stringResource(R.string.share_max))
            }
            when {
                share.error != null -> Text(
                    if (share.error == AppError.ListNotFound) stringResource(R.string.share_list_gone)
                    else errorText(share.error),
                    color = MaterialTheme.colorScheme.error,
                )
                share.loading -> LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
                link != null -> {
                    // A typed code joins one list; several lists exist only as a link.
                    val code = share.selected.singleOrNull()
                    ShareCard(link, code, wide)
                    Hint(stringResource(if (code != null) R.string.join_body else R.string.join_body_bundle))
                    Button(
                        onClick = {
                            val names = share.candidates.filter { it.identity.code in share.selected }.map { it.name }
                            sendShare(context, res, names, link)
                        },
                        modifier = Modifier.fillMaxWidth().height(52.dp),
                    ) {
                        Icon(painterResource(R.drawable.ic_share), contentDescription = null, modifier = Modifier.size(20.dp))
                        Text("  " + stringResource(R.string.share_send) + " …")
                    }
                }
            }
        }
    }
}

@Composable
private fun ListChips(share: ShareState, onToggle: (String) -> Unit) {
    val full = share.selected.size >= GoodsListViewModel.MAX_BUNDLE_LISTS
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        for (list in share.candidates) {
            val code = list.identity.code
            val checked = code in share.selected
            FilterChip(
                selected = checked,
                onClick = { onToggle(code) },
                enabled = checked || !full,
                label = { Text(list.name) },
                leadingIcon = if (checked) {
                    { Icon(Icons.Filled.Check, contentDescription = null, modifier = Modifier.size(18.dp)) }
                } else null,
                shape = MaterialTheme.shapes.extraLarge,
                colors = FilterChipDefaults.filterChipColors(
                    containerColor = MaterialTheme.colorScheme.surfaceVariant,
                    labelColor = MaterialTheme.colorScheme.onSurfaceVariant,
                    selectedContainerColor = MaterialTheme.colorScheme.primary,
                    selectedLabelColor = MaterialTheme.colorScheme.onPrimary,
                    selectedLeadingIconColor = MaterialTheme.colorScheme.onPrimary,
                ),
            )
        }
    }
}

@Composable
private fun ShareCard(link: String, code: String?, wide: Boolean) {
    val fields: @Composable ColumnScope.() -> Unit = {
        CopyField(R.string.share_link, link, monospace = false)
        if (code != null) CopyField(R.string.code_title, ShareLinks.formatCode(code), monospace = true)
    }
    Surface(
        shape = MaterialTheme.shapes.large,
        color = MaterialTheme.colorScheme.surfaceVariant,
        modifier = Modifier.fillMaxWidth(),
    ) {
        if (wide) {
            Row(
                modifier = Modifier.padding(20.dp),
                horizontalArrangement = Arrangement.spacedBy(24.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                QrImage(link)
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(14.dp), content = fields)
            }
        } else {
            Column(
                modifier = Modifier.padding(16.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                QrImage(link)
                fields()
            }
        }
    }
}

/** A value to copy: coral caption, the value in a field, its own copy button. */
@Composable
private fun CopyField(label: Int, value: String, monospace: Boolean) {
    val context = LocalContext.current
    val title = stringResource(label)
    var copied by remember(value) { mutableStateOf(false) }
    Column(modifier = Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        CardTitle(label)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Surface(
                shape = MaterialTheme.shapes.medium,
                color = MaterialTheme.colorScheme.surfaceContainer,
                border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                modifier = Modifier.weight(1f),
            ) {
                SelectionContainer {
                    // The link is long and cut; the code wraps at its dashes so it stays readable.
                    Text(
                        value,
                        fontFamily = if (monospace) FontFamily.Monospace else null,
                        maxLines = if (monospace) 2 else 1,
                        overflow = TextOverflow.Ellipsis,
                        style = MaterialTheme.typography.bodyMedium,
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                    )
                }
            }
            OutlinedButton(
                onClick = {
                    copyToClipboard(context, title, value)
                    copied = true
                },
            ) { Text(stringResource(if (copied) R.string.code_copied else R.string.action_copy)) }
        }
    }
}

@Composable
private fun Hint(text: String) {
    Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
}

@Composable
private fun QrImage(link: String) {
    val bitmap = remember(link) { qrBitmap(link) }
    // Dark on light regardless of the theme: scanners expect it.
    Box(
        modifier = Modifier
            .clip(MaterialTheme.shapes.large)
            .background(Color.White)
            .border(1.dp, MaterialTheme.colorScheme.outlineVariant, MaterialTheme.shapes.large)
            .padding(12.dp),
    ) {
        Image(
            bitmap = bitmap,
            contentDescription = stringResource(R.string.qr_description),
            filterQuality = FilterQuality.None,
            modifier = Modifier.size(180.dp),
        )
    }
}

/** Android share sheet with the invitation text + link. */
private fun sendShare(context: Context, res: Resources, names: List<String>, link: String) {
    val text = if (names.size == 1) {
        res.getString(R.string.share_text, names[0], link)
    } else {
        res.getString(R.string.share_text_many, names.joinToString(", "), link)
    }
    val send = Intent(Intent.ACTION_SEND).apply {
        type = "text/plain"
        putExtra(Intent.EXTRA_TEXT, text)
    }
    context.startActivity(Intent.createChooser(send, res.getString(R.string.share_chooser)))
}
