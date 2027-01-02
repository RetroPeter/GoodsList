@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)

package de.retropeter.goodslist.ui

import android.content.res.Resources
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalResources
import androidx.core.view.WindowCompat
import de.retropeter.goodslist.Action
import de.retropeter.goodslist.AppError
import de.retropeter.goodslist.GoodsListViewModel
import de.retropeter.goodslist.Language
import de.retropeter.goodslist.Look
import de.retropeter.goodslist.R
import de.retropeter.goodslist.Screen
import de.retropeter.goodslist.TransferFailure
import de.retropeter.goodslist.UiMessage

@Composable
fun GoodsListApp(vm: GoodsListViewModel, look: Look, onLanguage: (Language) -> Unit) {
    val dark = isDarkLook(look.appearance)
    GoodsListTheme(dark) {
        val state by vm.state.collectAsState()
        // LocalResources, not LocalContext: follows configuration changes (locale).
        val res = LocalResources.current
        // One snackbar for all screens: messages (e.g. an invalid deep link)
        // also arrive while the start screen is shown.
        val snackbar = remember { SnackbarHostState() }
        var showSettings by rememberSaveable { mutableStateOf(false) }
        // Keyed on the list: the library of one list never shows for another.
        var showLibrary by rememberSaveable(state.session) { mutableStateOf(false) }

        var connectionMode by rememberSaveable(state.session) { mutableStateOf<ListConnectionMode?>(null) }
        var connectionUrl by rememberSaveable(state.session) { mutableStateOf(state.apiUrl) }
        fun openConnection(mode: ListConnectionMode) {
            vm.cancelListConnection()
            // From a list only on this phone, the settings decide where a new list goes.
            connectionUrl = if (state.isLocal) state.defaultApiUrl else state.apiUrl
            connectionMode = mode
        }
        LaunchedEffect(state.session) { snackbar.currentSnackbarData?.dismiss() }
        LaunchedEffect(vm, state.session) {
            vm.messages.collect { event ->
                if (event.session == null || vm.isCurrentSession(event.session))
                    showMessage(event.message, snackbar, res, vm, event.session)
            }
        }

        // Status bar icons follow the chosen look, not only the phone's.
        val window = LocalActivity.current?.window
        SideEffect {
            window?.let {
                WindowCompat.getInsetsController(it, it.decorView).run {
                    isAppearanceLightStatusBars = !dark
                    isAppearanceLightNavigationBars = !dark
                }
            }
        }
        val lookControls: @Composable (Boolean) -> Unit = { spelledOut ->
            LookControls(look, onLanguage, spelledOut)
        }

        Box(modifier = Modifier.fillMaxSize()) {
            key(state.session) {
                when {
                    state.screen == Screen.SETTINGS -> WelcomeScreen(
                        initialName = state.userName,
                        initialUrl = state.defaultApiUrl,
                        busy = state.settingsBusy,
                        error = state.settingsError,
                        onSave = { name, url -> vm.saveSettings(name, url) },
                        snackbar = snackbar,
                        lookControls = lookControls,
                    )
                    showSettings -> SettingsScreen(
                        initialName = state.userName,
                        initialUrl = state.defaultApiUrl,
                        busy = state.settingsBusy,
                        error = state.settingsError,
                        snackbar = snackbar,
                        onSave = { name, url -> vm.saveSettings(name, url) { showSettings = false } },
                        swipeGestures = state.swipeGestures,
                        onSwipeGestures = vm::setSwipeGestures,
                        largeText = state.largeText,
                        onLargeText = vm::setLargeText,
                        textSize = state.textSize,
                        onTextSize = vm::setTextSize,
                        lookControls = lookControls,
                        listName = state.name,
                        listCode = state.code,
                        listLocal = state.isLocal,
                        onShare = { showSettings = false; vm.openShare() },
                        onLeave = { showSettings = false; vm.leave() },
                        onLibrary = { showSettings = false; showLibrary = true },
                        onPrivacy = if (state.isLocal) null else vm::showPrivacy,
                        onBack = {
                            vm.cancelSettings()
                            showSettings = false
                        },
                    )
                    showLibrary && state.screen == Screen.LIST -> PhotoLibraryScreen(
                        photos = state.photos,
                        items = state.items,
                        snackbar = snackbar,
                        loadThumb = vm::thumbnail,
                        onRelabel = vm::relabelPhoto,
                        onForget = vm::forgetPhoto,
                        onBack = { showLibrary = false },
                    )
                    state.screen == Screen.START -> StartScreen(
                        state = state,
                        snackbar = snackbar,
                        onCreate = { openConnection(ListConnectionMode.CREATE) },
                        onJoin = { openConnection(ListConnectionMode.JOIN) },
                        onSettings = { showSettings = true },
                        onPrivacy = if (state.isLocal) null else vm::showPrivacy,
                    )
                    else -> GoodsListScreen(
                        vm = vm,
                        state = state,
                        snackbar = snackbar,
                        onSettings = { showSettings = true },
                        onLibrary = { showLibrary = true },
                        onCreateList = { openConnection(ListConnectionMode.CREATE) },
                        onJoinList = { openConnection(ListConnectionMode.JOIN) },
                    )
                }
            }
            // Full-screen overlay above every screen.
            state.privacy?.let {
                PrivacyScreen(state = it, onDismiss = vm::dismissPrivacy, onRetry = vm::retryPrivacy)
            }
        }
        connectionMode?.let { mode ->
            ListConnectionDialog(
                mode = mode,
                initialUrl = connectionUrl,
                busy = state.listConnectionBusy,
                error = state.listConnectionError,
                onSubmit = { input, url ->
                    when {
                        mode == ListConnectionMode.CREATE -> vm.createList(input, url)
                        vm.openBundle(input, url) -> connectionMode = null
                        else -> vm.join(input, url)
                    }
                },
                onDismiss = { vm.cancelListConnection(); connectionMode = null },
            )
        }
        // One join dialog at a time: a bundle link replaces a pending list link.
        val pendingBundle = state.pendingBundle
        if (pendingBundle != null) {
            BundleJoinDialog(
                pending = pendingBundle,
                currentApiUrl = state.apiUrl,
                onConfirm = vm::confirmBundle,
                onDismiss = vm::cancelBundle,
            )
        } else {
            state.pendingJoin?.let {
                JoinDialog(
                    pending = it,
                    currentApiUrl = state.apiUrl,
                    onConfirm = vm::confirmJoin,
                    onDismiss = vm::cancelJoin,
                )
            }
        }
        state.share?.let {
            ShareDialog(share = it, onToggle = vm::toggleShare, onDismiss = vm::closeShare)
        }
        state.uploadOffer?.let {
            UploadDialog(
                offer = it,
                server = state.uploadServer.orEmpty(),
                onConfirm = vm::confirmUpload,
                onDismiss = vm::cancelUpload,
            )
        }
        // Last: above the join dialog that may have triggered it.
        state.certPrompt?.let {
            CertDialog(cert = it, onTrust = vm::trustCertificate, onDismiss = vm::declineCertificate)
        }
    }
}

private suspend fun showMessage(
    msg: UiMessage,
    snackbar: SnackbarHostState,
    res: Resources,
    vm: GoodsListViewModel,
    session: Long?,
) {
    when (msg) {
        is UiMessage.Skipped -> snackbar.showSnackbar(
            res.getQuantityString(R.plurals.msg_skipped, msg.count, msg.count),
        )
        is UiMessage.Transferred -> {
            val result = snackbar.showSnackbar(
                res.getString(R.string.msg_transferred, msg.target.name),
                actionLabel = res.getString(R.string.action_undo),
                duration = SnackbarDuration.Short,
            )
            if (result == SnackbarResult.ActionPerformed && session != null)
                vm.undoTransfer(msg.itemId, msg.target.identity, msg.operation, session)
        }
        is UiMessage.Cleared -> snackbar.showSnackbar(
            res.getQuantityString(R.plurals.msg_cleared, msg.count, msg.count),
        )
        is UiMessage.Removed -> {
            val label = msg.item.text.ifBlank { res.getString(R.string.photo_untitled) }
            val result = snackbar.showSnackbar(
                message = res.getString(R.string.msg_removed, label),
                actionLabel = res.getString(R.string.action_undo),
                duration = SnackbarDuration.Short,
            )
            if (result == SnackbarResult.ActionPerformed) session?.let { vm.restore(msg.item, it) }
        }
        is UiMessage.Failed -> {
            val text = when (msg.action) {
                Action.ADD -> R.string.msg_add_failed
                Action.EDIT -> R.string.msg_edit_failed
                Action.REMOVE, Action.CLEAR, Action.FORGET -> R.string.msg_remove_failed
                Action.DELETE_LIST -> R.string.msg_delete_list_failed
                Action.CHECK -> R.string.msg_check_failed
                Action.PHOTO -> R.string.msg_photo_failed
                Action.RENAME, Action.RELABEL -> R.string.msg_rename_failed
                Action.MOVE -> R.string.msg_move_failed
                Action.RESTORE -> R.string.msg_restore_failed
            }
            snackbar.showSnackbar(res.getString(text, res.errorText(msg.error)))
        }
        is UiMessage.SyncDropped -> snackbar.showSnackbar(
            res.getQuantityString(R.plurals.msg_sync_dropped, msg.count, msg.count),
        )
        UiMessage.ListGone -> snackbar.showSnackbar(res.getString(R.string.start_list_gone))
        UiMessage.InvalidLink -> snackbar.showSnackbar(res.getString(R.string.msg_invalid_link))
        UiMessage.PhotoLimit -> snackbar.showSnackbar(res.getString(R.string.error_photo_limit))
        is UiMessage.SyncPaused -> {
            val minutes = ((msg.seconds + 59) / 60).toInt()
            snackbar.showSnackbar(res.getQuantityString(R.plurals.msg_sync_paused, minutes, minutes))
        }
        UiMessage.NotSaved -> snackbar.showSnackbar(res.getString(R.string.msg_not_saved))
    }
}

@Composable
internal fun errorText(error: AppError): String = LocalResources.current.errorText(error)

/** Non-composable variant for the snackbar (runs inside a coroutine). */
internal fun Resources.errorText(error: AppError): String = when (error) {
    is AppError.Unreachable -> getString(R.string.error_unreachable)
    is AppError.Transfer -> getString(when (error.failure) {
        TransferFailure.DUPLICATE -> R.string.transfer_duplicate
        TransferFailure.CHANGED -> R.string.transfer_changed
        TransferFailure.EXPIRED -> R.string.transfer_expired
        TransferFailure.NOT_FOUND -> R.string.transfer_not_found
        TransferFailure.TARGET_GONE -> R.string.transfer_target_gone
        TransferFailure.UNAVAILABLE -> R.string.transfer_unavailable
        TransferFailure.OTHER_SERVER -> R.string.transfer_other_server
    })
    AppError.NotGoodsList -> getString(R.string.error_not_goodslist)
    AppError.HttpsRequired -> getString(R.string.error_https_required)
    AppError.InvalidResponse -> getString(R.string.error_invalid_response)
    AppError.ListNotFound -> getString(R.string.error_list_not_found)
    AppError.InvalidCode -> getString(R.string.error_invalid_code)
    AppError.PhotoLimit -> getString(R.string.error_photo_limit)
    AppError.PhotoGone -> getString(R.string.error_photo_gone)
    AppError.BundleNotFound -> getString(R.string.error_bundle_not_found)
    AppError.BundlesUnsupported -> getString(R.string.error_bundles_unsupported)
    is AppError.RateLimited -> error.retryAfterSeconds?.takeIf { it > 0 }?.let {
        val minutes = ((it + 59) / 60).toInt()
        getQuantityString(R.plurals.error_rate_limited_minutes, minutes, minutes)
    } ?: getString(R.string.error_rate_limited)
    is AppError.UntrustedCertificate -> getString(R.string.error_untrusted_certificate)
    is AppError.Http -> getString(R.string.error_http, error.status)
    AppError.LocalUnreadable -> getString(R.string.error_local_unreadable)
}
