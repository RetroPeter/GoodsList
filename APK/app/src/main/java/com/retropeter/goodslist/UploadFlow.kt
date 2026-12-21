package com.retropeter.goodslist

import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Moving lists kept only on this phone to a server ([UiState.uploadOffer]):
 * the question, then the move. Each list is created on the server and its
 * items and photos are queued like changes made offline, then sent; what
 * cannot be sent now stays queued and follows as soon as the list is opened.
 * Runs in [scope], not in the list's scope: opening the moved list must not stop it.
 */
internal class UploadFlow(
    private val host: FlowHost,
    private val scope: CoroutineScope,
    private val store: AppSettings,
    private val offline: OfflineStore,
    private val io: CoroutineDispatcher,
    /** The open list moves: the queue must not write it meanwhile. */
    private val closeOpenList: () -> Unit,
    private val open: (FollowedList) -> Unit,
    private val reconnect: () -> Unit,
    private val message: (UiMessage) -> Unit,
) {
    private val state get() = host.state

    /** List menu: offers to move the open local list. */
    fun offerOpen() {
        store.followedLists.activeList?.takeIf { it.identity.isLocal }?.let { offer(listOf(it)) }
    }

    fun offer(lists: List<FollowedList>) {
        if (lists.isNotEmpty()) state.update { it.copy(uploadOffer = UploadOffer(lists)) }
    }

    fun cancel() {
        if (state.value.uploadOffer?.busy != true) state.update { it.copy(uploadOffer = null) }
    }

    /** Moves the offered lists to [UiState.uploadServer]; the dialog blocks changes meanwhile. */
    fun confirm() {
        val offer = state.value.uploadOffer ?: return
        val server = state.value.uploadServer ?: return
        if (offer.busy) return
        val active = store.followedLists.active
        val activeMoves = offer.lists.any { it.identity == active }
        if (activeMoves) closeOpenList()
        state.update { it.copy(uploadOffer = offer.copy(busy = true, error = null)) }
        scope.launch {
            var report = SyncReport()
            val error = tryOrElse<AppError?>({
                for (list in offer.lists) report += upload(list, server)
                null
            }) { e -> host.mapError(e, true) { confirm() } }
            report.messages().forEach(message)
            val left = offer.lists.filter { list -> store.followedLists.lists.any { it.identity == list.identity } }
            state.update { it.copy(uploadOffer = error?.let { e -> UploadOffer(left, error = e) }) }
            val now = store.followedLists.activeList
            when {
                !activeMoves -> Unit
                now != null && now.identity != active -> open(now)
                else -> reconnect()
            }
        }
    }

    /** One list: created on [server], then filled. Throws when it could not be created. */
    private suspend fun upload(list: FollowedList, server: String): SyncReport {
        val snapshot = withContext(io) { offline.load(list.identity) }?.snapshot
            ?: OfflineSnapshot(list.name, emptyList())
        val created = host.withClient(server, null) { it.createList(list.name) }
        val target = FollowedList(ListIdentity(server, ShareLinks.normalizeCode(created.code) ?: created.code), created.name)
        var next = -1L
        val ops = LocalLists.recreate(snapshot) { next-- }
        withContext(io) {
            offline.move(list.identity, target.identity)
            offline.save(target.identity, OfflineList(OfflineSnapshot(created.name, emptyList()), ops, next))
        }
        store.followedLists = store.followedLists.replace(list.identity, target)
        state.update { it.copy(followedLists = store.followedLists.lists) }
        val queue = OfflineQueue(offline, io = io).apply { load(target.identity) }
        var report = SyncReport()
        host.withClient(server, target.identity.code) { client ->
            queue.flush(client, isCurrent = { true }, onSent = {}, report = { report = it })
        }
        return report
    }
}
