@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)

package de.retropeter.goodslist.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.LocalMinimumInteractiveComponentSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxState
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import de.retropeter.goodslist.GoodsListViewModel
import de.retropeter.goodslist.Item
import de.retropeter.goodslist.PhotoRef
import de.retropeter.goodslist.R
import de.retropeter.goodslist.TextSize
import kotlinx.coroutines.launch

@Composable
internal fun ItemRow(
    item: Item,
    vm: GoodsListViewModel,
    onEdit: () -> Unit,
    onOpenPhoto: () -> Unit,
    swipe: Boolean,
    /** 1 = usual size; above that the row takes the layout for large text. */
    textScale: Float,
    modifier: Modifier = Modifier,
    elevation: Dp = 0.dp,
    /** Drag handle of open items; done items have none. */
    handle: (@Composable () -> Unit)? = null,
) {
    val container = if (item.done) {
        MaterialTheme.colorScheme.surfaceContainerLowest
    } else {
        MaterialTheme.colorScheme.surfaceContainerLow
    }
    val untitled = item.text.isBlank()
    val badge: @Composable () -> Unit = {
        when {
            item.photo != null -> PhotoThumb(
                photo = item.photo,
                load = vm::thumbnail,
                done = item.done,
                onClick = onOpenPhoto,
            )
            item.done -> CheckBadge()
            // No emoji known: first letter, so the column stays aligned.
            else -> EmojiBadge(item.emoji ?: item.text.take(1).uppercase(), size = 44)
        }
    }
    val name: @Composable () -> Unit = {
        Text(
            if (untitled) stringResource(R.string.photo_untitled) else item.text,
            style = MaterialTheme.typography.bodyLarge,
            fontStyle = if (untitled) FontStyle.Italic else null,
            textDecoration = if (item.done) TextDecoration.LineThrough else null,
        )
    }
    // Items added without a name (e.g. by a script) have no author: no second line.
    val author: (@Composable () -> Unit)? = item.author?.let { author ->
        {
            Text(
                stringResource(R.string.item_author, author),
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
    val buttons: @Composable () -> Unit = {
        IconButton(onClick = onEdit) {
            Icon(
                Icons.Default.Edit,
                contentDescription = stringResource(R.string.action_edit),
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        IconButton(onClick = { vm.delete(item) }) {
            Icon(
                Icons.Default.Delete,
                contentDescription = stringResource(R.string.action_remove),
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        handle?.invoke()
    }
    // Tap = check off / back on, pencil = edit, handle = reorder.
    val tap = Modifier
        .clickable { vm.toggleDone(item) }
        .alpha(if (item.done) 0.6f else 1f)
    SwipeActions(enabled = swipe, onDelete = { vm.delete(item) }, onEdit = onEdit, modifier = modifier) {
    Card(
        modifier = Modifier.fillMaxWidth(),
        shape = MaterialTheme.shapes.large,
        colors = CardDefaults.cardColors(containerColor = container),
        elevation = CardDefaults.cardElevation(defaultElevation = elevation),
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
    ) {
        if (textScale > 1f) {
            LargeRow(tap, textScale, badge, name, item.amount, author, buttons)
        } else {
            ListItem(
                modifier = tap,
                supportingContent = author,
                leadingContent = { Box(Modifier.padding(end = 4.dp)) { badge() } },
                trailingContent = {
                    // ListItem shrinks touch targets in here; the buttons keep the full 48dp.
                    CompositionLocalProvider(LocalMinimumInteractiveComponentSize provides 48.dp) {
                        Row(Modifier.padding(start = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                            item.amount?.let { AmountLabel(it) }
                            buttons()
                        }
                    }
                },
                verticalAlignment = Alignment.CenterVertically,
                contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp),
                colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                content = name,
            )
        }
    }
    }
}

/**
 * Row for large text: the name keeps the whole line, amount and author follow below it.
 * On a phone the two largest sizes leave no room beside the name, so there the buttons
 * get a line of their own and grow with it.
 */
@Composable
private fun LargeRow(
    modifier: Modifier,
    scale: Float,
    badge: @Composable () -> Unit,
    name: @Composable () -> Unit,
    amount: String?,
    author: (@Composable () -> Unit)?,
    buttons: @Composable () -> Unit,
) {
    val stacked = scale >= TextSize.LARGER.factor
    val windowWidth = with(LocalDensity.current) { LocalWindowInfo.current.containerSize.width.toDp() }
    val buttonsBelow = stacked && windowWidth < 600.dp
    val details: @Composable () -> Unit = {
        amount?.let { Enlarged(scale) { AmountLabel(it) } }
        author?.let { LargerText(scale, it) }
    }
    Column(modifier.padding(start = 16.dp, end = 4.dp, top = 12.dp, bottom = if (buttonsBelow) 0.dp else 12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Enlarged(scale, badge)
            Spacer(Modifier.width(16.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                LargerText(scale, name)
                if (stacked) {
                    details()
                } else {
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                        itemVerticalAlignment = Alignment.CenterVertically,
                    ) { details() }
                }
            }
            if (!buttonsBelow) buttons()
        }
        if (buttonsBelow) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                Enlarged(scale.eased(0.5f)) {
                    Row(verticalAlignment = Alignment.CenterVertically) { buttons() }
                }
            }
        }
    }
}

/** The amount on the right of a row, like a small tag. */
@Composable
private fun AmountLabel(amount: String) {
    val palette = LocalPalette.current
    Surface(
        shape = CircleShape,
        color = Color.Transparent,
        border = BorderStroke(1.dp, palette.accent),
        modifier = Modifier.widthIn(max = 110.dp),
    ) {
        Text(
            amount,
            style = MaterialTheme.typography.labelLarge,
            fontWeight = FontWeight.SemiBold,
            color = palette.accentText,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
        )
    }
}

/**
 * Swipe left = delete, swipe right = edit (the row springs back and the editor
 * opens). Off: the content is shown as it is.
 */
@Composable
private fun SwipeActions(
    enabled: Boolean,
    onDelete: () -> Unit,
    onEdit: () -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit,
) {
    if (!enabled) {
        Box(modifier) { content() }
        return
    }
    val scope = rememberCoroutineScope()
    // Not saveable: a row that comes back (rejected deletion) must not start
    // out swiped away, which would delete it again.
    val dismiss = remember { SwipeToDismissBoxState(SwipeToDismissBoxValue.Settled) { it * 0.4f } }
    SwipeToDismissBox(
        state = dismiss,
        modifier = modifier,
        onDismiss = { value ->
            if (value == SwipeToDismissBoxValue.EndToStart) {
                onDelete()
            } else {
                onEdit()
                scope.launch { dismiss.reset() }
            }
        },
        backgroundContent = {
            val toDelete = dismiss.dismissDirection == SwipeToDismissBoxValue.EndToStart
            val toEdit = dismiss.dismissDirection == SwipeToDismissBoxValue.StartToEnd
            if (toDelete || toEdit) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .clip(MaterialTheme.shapes.large)
                        .background(
                            if (toDelete) MaterialTheme.colorScheme.errorContainer
                            else MaterialTheme.colorScheme.secondaryContainer,
                        )
                        .padding(horizontal = 24.dp),
                    contentAlignment = if (toDelete) Alignment.CenterEnd else Alignment.CenterStart,
                ) {
                    Icon(
                        if (toDelete) Icons.Default.Delete else Icons.Default.Edit,
                        contentDescription = null,
                    )
                }
            }
        },
    ) { content() }
}

/** ≡ at the end of an open item; dragging it moves the item. */
@Composable
internal fun DragHandle(modifier: Modifier) {
    Box(modifier = modifier.size(48.dp), contentAlignment = Alignment.Center) {
        Icon(
            painterResource(R.drawable.ic_drag_handle),
            contentDescription = stringResource(R.string.action_reorder),
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun CheckBadge() {
    Box(
        modifier = Modifier
            .size(44.dp)
            .background(MaterialTheme.colorScheme.primary, CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        Icon(Icons.Default.Check, contentDescription = null, tint = MaterialTheme.colorScheme.onPrimary)
    }
}

/** Rounded photo thumbnail in the list; tap opens the viewer. */
@Composable
private fun PhotoThumb(
    photo: PhotoRef,
    load: ThumbLoader,
    done: Boolean,
    onClick: () -> Unit,
) {
    Box(
        modifier = Modifier
            .size(64.dp)
            .clip(MaterialTheme.shapes.medium)
            .clickable(onClick = onClick),
    ) {
        RemoteThumbnail(name = photo.name, hasThumb = photo.thumb, load = load, modifier = Modifier.fillMaxSize())
        if (done) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color.Black.copy(alpha = 0.4f)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Default.Check, contentDescription = null, tint = Color.White)
            }
        }
    }
}

/** Loads a thumbnail by image name + "the server has a thumbnail". */
internal typealias ThumbLoader = suspend (name: String, hasThumb: Boolean) -> ImageBitmap?

/** Server thumbnail, cropped to fill [modifier]; a placeholder icon while loading. */
@Composable
internal fun RemoteThumbnail(name: String, hasThumb: Boolean, load: ThumbLoader, modifier: Modifier = Modifier) {
    // produceState keeps the old bitmap while a new key loads: no flicker
    // when the thumbnail replaces the full-image fallback.
    val bitmap by produceState<ImageBitmap?>(null, name, hasThumb) { value = load(name, hasThumb) }
    Box(
        modifier = modifier.background(MaterialTheme.colorScheme.surfaceVariant),
        contentAlignment = Alignment.Center,
    ) {
        val image = bitmap
        if (image != null) {
            Image(
                bitmap = image,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        } else {
            Icon(
                painterResource(R.drawable.ic_image),
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
