package com.retropeter.goodslist.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.IconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.retropeter.goodslist.AppError
import com.retropeter.goodslist.R
import com.retropeter.goodslist.UiState

/** Connection of a server list, as in Codex Culinarium: shape and color tell the state. */
internal enum class Cloud(val icon: Int, val label: Int) {
    DONE(R.drawable.ic_cloud_done, R.string.sync_done),
    SYNCING(R.drawable.ic_cloud_sync, R.string.sync_running),
    OFFLINE(R.drawable.ic_cloud_off, R.string.sync_offline),
    ERROR(R.drawable.ic_cloud_off, R.string.sync_error),
}

/** null = the list lives only on this phone: nothing to sync, no cloud. */
internal fun cloudOf(state: UiState): Cloud? = when {
    state.isLocal -> null
    state.error is AppError.Unreachable -> Cloud.OFFLINE
    state.error != null -> Cloud.ERROR
    state.connecting || state.refreshing || state.pendingChanges > 0 -> Cloud.SYNCING
    else -> Cloud.DONE
}

/** Head of the list: name with the list menu, cloud, settings, counts, share and photos. */
@Composable
internal fun ListHeader(
    state: UiState,
    selector: @Composable (Color) -> Unit,
    onCloud: (Cloud) -> Unit,
    onSettings: () -> Unit,
    onShare: () -> Unit,
    onPhotos: () -> Unit,
) {
    // Like Codex Culinarium: the title sits on the parchment page, no bar.
    val ink = MaterialTheme.colorScheme.onSurface
    Surface(color = MaterialTheme.colorScheme.background, contentColor = ink) {
        Column(
            modifier = Modifier
                .statusBarsPadding()
                .padding(start = 20.dp, end = 20.dp, top = 8.dp, bottom = 16.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) { selector(ink) }
                // Two separate buttons: connection and settings.
                cloudOf(state)?.let { cloud ->
                    HeaderIcon(cloud.icon, cloud.label, cloudTint(cloud)) { onCloud(cloud) }
                }
                HeaderIcon(R.drawable.ic_settings, R.string.action_settings, ink, onSettings)
            }
            Row(
                modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                val done = state.items.count { it.done }
                Text(
                    stringResource(R.string.list_counts, state.items.size - done, done),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                // A list on this phone has no code to share.
                if (!state.isLocal) HeaderButton(R.drawable.ic_share, R.string.action_share, ink, onShare)
                HeaderButton(R.drawable.ic_photos, R.string.action_photos, ink, onPhotos)
            }
        }
    }
}

@Composable
private fun HeaderButton(icon: Int, label: Int, ink: Color, onClick: () -> Unit) {
    OutlinedButton(
        onClick = onClick,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        colors = ButtonDefaults.outlinedButtonColors(
            containerColor = MaterialTheme.colorScheme.surfaceContainer,
            contentColor = ink,
        ),
        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 8.dp),
    ) {
        Icon(painterResource(icon), contentDescription = null, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(6.dp))
        Text(stringResource(label), fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun cloudTint(cloud: Cloud): Color {
    val palette = LocalPalette.current
    val colors = MaterialTheme.colorScheme
    return when (cloud) {
        Cloud.DONE -> palette.ok
        Cloud.SYNCING -> colors.onSurface
        Cloud.OFFLINE -> colors.onSurfaceVariant
        Cloud.ERROR -> palette.accentText
    }
}

/** A plain icon with a full-size tap area, as in Codex Culinarium. */
@Composable
private fun HeaderIcon(icon: Int, label: Int, tint: Color, onClick: () -> Unit) {
    IconButton(onClick = onClick) {
        Icon(painterResource(icon), contentDescription = stringResource(label), tint = tint, modifier = Modifier.size(26.dp))
    }
}
