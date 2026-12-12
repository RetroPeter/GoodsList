package com.retropeter.goodslist

import io.ktor.client.plugins.ResponseException
import io.ktor.http.HttpHeaders
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * What a flush tells the user: duplicates the server skipped, changes it
 * refused, a photo not remembered, and how long sending waits after the
 * server said "too many requests" (0 = it did not).
 */
data class SyncReport(
    val skipped: Int = 0,
    val dropped: Int = 0,
    val photoLimit: Boolean = false,
    val pausedSeconds: Long = 0,
) {
    operator fun plus(other: SyncReport) = SyncReport(
        skipped + other.skipped,
        dropped + other.dropped,
        photoLimit || other.photoLimit,
        maxOf(pausedSeconds, other.pausedSeconds),
    )

    fun messages(): List<UiMessage> = listOfNotNull(
        UiMessage.Skipped(skipped).takeIf { skipped > 0 },
        UiMessage.SyncDropped(dropped).takeIf { dropped > 0 },
        UiMessage.PhotoLimit.takeIf { photoLimit },
        UiMessage.SyncPaused(pausedSeconds).takeIf { pausedSeconds > 0 },
    )
}

/**
 * The saved copy of the open list and the changes made on this phone that
 * the server does not have yet. Every change is written to [store] at once,
 * so it survives the app being closed. A local list has no server: its
 * changes become part of the saved copy right away.
 *
 * Sending: one flush at a time, oldest change first. While a change is on
 * its way it stays untouched at the head of the queue; once the server has
 * it, it is replaced by what follows from the answer (the server's ids, a
 * "done" still to set) and the queue is saved - one step, nothing sent twice.
 */
internal class OfflineQueue(
    private val store: OfflineStore,
    private val clock: () -> Long = System::currentTimeMillis,
    io: CoroutineDispatcher = Dispatchers.IO,
    /** The emoji of a known word, for items the server has not seen yet. */
    private val emojiOf: (String) -> String? = { null },
) {
    var snapshot: OfflineSnapshot? = null
        private set
    var ops: List<PendingOp> = emptyList()
        private set

    /** The saved copy of this local list cannot be read: it is left untouched, changes are refused. */
    var unreadable = false
        private set

    private var nextClientId = -1L
    private var owner: ListIdentity? = null
    private val flushing = Mutex()

    /** The head of [ops] is on its way to the server. */
    private var sending = false

    /** Server ids of items added here, by temporary id: the list may still show the temporary one. */
    private val confirmed = mutableMapOf<Long, Long?>()

    /** The server asked to wait ("too many requests"): nothing is sent before this time. */
    private var pausedUntil = 0L

    // One file operation at a time, in order: a photo saved after the clean-up started is never deleted by it.
    private val disk = io.limitedParallelism(1)

    /** Loads the saved copy of [identity], once per list (again after it could not be read). False = already loaded. */
    fun load(identity: ListIdentity): Boolean {
        if (owner == identity && !unreadable) return false
        owner = identity
        confirmed.clear()
        pausedUntil = 0L
        val saved = try {
            store.load(identity).also { unreadable = false }
        } catch (e: UnreadableListException) {
            unreadable = true
            null
        }
        snapshot = saved?.snapshot
        ops = saved?.ops.orEmpty()
        nextClientId = saved?.nextClientId ?: -1L
        return true
    }

    /** List closed: forget it in memory (the saved copy stays). */
    fun reset() {
        owner = null
        snapshot = null
        ops = emptyList()
        unreadable = false
    }

    /** A new temporary (negative) id for an item or photo added offline. */
    fun newClientId(): Long = nextClientId--

    /** The list as the user sees it: the saved copy plus the changes not sent yet. */
    fun view(name: String): OfflineSnapshot = PendingOps.apply(snapshot ?: OfflineSnapshot(name, emptyList()), ops, emojiOf)

    /**
     * Applies [change] and saves. False = not kept on this phone: refused
     * (unreadable local list) or not written; a local list then stays as it was.
     */
    fun change(change: (List<PendingOp>) -> List<PendingOp>): Boolean {
        if (unreadable) return false
        val previous = snapshot to ops
        val head = if (sending) ops.take(1) else emptyList()
        val tail = confirmed.entries.fold(change(ops.drop(head.size))) { acc, (temp, id) -> PendingOps.remap(acc, temp, id) }
        ops = head + tail
        if (owner?.isLocal == true) {
            snapshot = LocalLists.commit(snapshot ?: OfflineSnapshot("", emptyList()), ops, emojiOf)
            ops = emptyList()
        }
        if (save()) return true
        if (owner?.isLocal == true) {
            snapshot = previous.first
            ops = previous.second
        }
        return false
    }

    fun received(list: ListResponse) {
        snapshot = OfflineSnapshot(list.name, list.items, list.photos, list.revision)
        save()
    }

    /** Keeps a photo taken here until the list no longer needs it. */
    suspend fun savePhoto(name: String, photo: PreparedPhoto) {
        val identity = owner ?: return
        withContext(disk) {
            store.savePhoto(identity, name, thumb = false, jpeg = photo.jpeg)
            store.savePhoto(identity, name, thumb = true, jpeg = photo.thumb)
        }
    }

    /**
     * Deletes the photos the list no longer needs. Once per list opening:
     * while it is open, a removed photo stays for "undo".
     */
    suspend fun cleanPhotos() {
        val identity = owner ?: return
        val names = PendingOps.photoNames(snapshot, ops)
        withContext(disk) { store.keepPhotos(identity, names) }
    }

    /**
     * Sends the pending changes in order while [isCurrent]. Stops at the
     * first connection problem (the rest stays queued) and pauses after
     * "too many requests"; changes the server refuses are dropped. [onSent]
     * gets the number still pending after each change; [report] runs at the
     * end in any case.
     */
    suspend fun flush(
        client: GoodsListClient,
        isCurrent: () -> Boolean,
        onSent: (pending: Int) -> Unit,
        report: (SyncReport) -> Unit,
    ) = flushing.withLock {
        var total = SyncReport()
        try {
            while (isCurrent() && clock() >= pausedUntil) {
                val op = ops.firstOrNull() ?: break
                val sent = sendHead(client, op)
                total += sent.report
                if (sent.paused) break
                ops = sent.then(ops.drop(1))
                save()
                onSent(ops.size)
            }
        } finally {
            report(total)
        }
    }

    /** What sending one change came to: the report, and what replaces it in the queue. */
    private class Sent(
        val report: SyncReport = SyncReport(),
        val paused: Boolean = false,
        val then: (List<PendingOp>) -> List<PendingOp> = { it },
    )

    private suspend fun sendHead(client: GoodsListClient, op: PendingOp): Sent {
        sending = true
        return try {
            send(client, op)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            val wait = rateLimitSeconds(e)
            when {
                wait != null -> {
                    pausedUntil = clock() + wait * 1000
                    Sent(SyncReport(pausedSeconds = wait), paused = true)
                }
                !isRefused(e) -> throw e
                // An item someone else already removed is not worth a message.
                else -> Sent(SyncReport(dropped = if (op is PendingOp.Delete) 0 else 1))
            }
        } finally {
            sending = false
        }
    }

    /** One change, sent to the server. */
    private suspend fun send(client: GoodsListClient, op: PendingOp): Sent {
        when (op) {
            is PendingOp.Add -> {
                val result = client.add(op.text, op.author, whole = op.whole, amount = op.amount)
                return added(op.clientId, result.created.firstOrNull(), op.done, SyncReport(skipped = result.skipped))
            }
            is PendingOp.AddWithPhoto -> {
                val result = client.addWithPhoto(op.photo.id, op.text, op.author, op.amount)
                return added(op.clientId, result.created.firstOrNull(), op.done, SyncReport(skipped = result.skipped))
            }
            is PendingOp.AddPhoto -> return sendPhoto(client, op.photo, op.text, op.author, op.remember, op.amount) { item ->
                confirmed[op.clientId] = item.id
                listOfNotNull(PendingOp.SetDone(item.id, true).takeIf { op.done }) to op.clientId
            }
            // Only for the library: the item the upload creates goes again.
            is PendingOp.RememberPhoto -> return sendPhoto(client, op.photo, op.label, "", remember = true) { item ->
                listOf(PendingOp.Delete(item.id)) to null
            }
            is PendingOp.SetDone -> client.setDone(op.itemId, op.done)
            is PendingOp.Edit -> try {
                client.update(op.itemId, op.text, op.persist, op.amount)
            } catch (e: PhotoLimitException) {
                // Text and amount belong to the same PATCH: save them alone.
                if (op.text != null || op.amount != null) client.update(op.itemId, op.text, persist = null, amount = op.amount)
                return Sent(SyncReport(photoLimit = true))
            }
            is PendingOp.Delete -> client.delete(op.itemId)
            PendingOp.ClearDone -> client.clearDone()
            is PendingOp.Move -> client.move(op.itemId, op.after)
            is PendingOp.Rename -> client.renameList(op.name)
            is PendingOp.Relabel -> client.relabelPhoto(op.photoId, op.label)
            is PendingOp.Forget -> client.forgetPhoto(op.photoId)
        }
        return Sent()
    }

    /** The item [tempId] is on the server as [created] (null = skipped as a duplicate): later changes follow it. */
    private fun added(tempId: Long, created: Item?, done: Boolean, report: SyncReport): Sent {
        confirmed[tempId] = created?.id
        return Sent(report) { rest ->
            val follow = listOfNotNull(created?.takeIf { done && !it.done }?.let { PendingOp.SetDone(it.id, true) })
            follow + PendingOps.remap(rest, tempId, created?.id)
        }
    }

    /**
     * Uploads a photo kept on this phone, then its thumbnail (not fatal:
     * without one the server serves the full image). The file takes the
     * server's name; [follow] says what still has to happen to the new item
     * and which temporary item id it replaces.
     */
    private suspend fun sendPhoto(
        client: GoodsListClient,
        photo: PhotoRef,
        text: String,
        author: String,
        remember: Boolean,
        amount: String? = null,
        follow: (Item) -> Pair<List<PendingOp>, Long?>,
    ): Sent {
        val identity = owner ?: return Sent()
        val jpeg = withContext(disk) { store.photo(identity, photo.name, thumb = false) }
            ?: return Sent(SyncReport(dropped = 1))
        val result = client.addPhoto(jpeg, text, author, persist = remember, amount = amount)
        val report = SyncReport(skipped = result.skipped, photoLimit = result.photoLimitReached)
        val created = result.created.firstOrNull()
        val ref = created?.photo ?: return Sent(report)
        val thumb = withContext(disk) { store.photo(identity, photo.name, thumb = true) }?.let { bytes ->
            tryOrElse({ client.uploadThumbnail(ref.id, bytes); true }) { _ -> false }
        } ?: false
        withContext(disk) { store.renamePhoto(identity, photo.name, ref.name) }
        val (next, tempItem) = follow(created)
        return Sent(report) { rest ->
            val remapped = tempItem?.let { PendingOps.remap(rest, it, created.id) } ?: rest
            next + PendingOps.resolvePhoto(remapped, photo.id, ref.copy(thumb = thumb))
        }
    }

    private fun save(): Boolean {
        val identity = owner ?: return true
        return store.save(identity, OfflineList(snapshot, ops, nextClientId))
    }

    /** Seconds to wait when the server said "too many requests"; null for any other failure. */
    private fun rateLimitSeconds(e: Exception): Long? {
        val response = (e as? ResponseException)?.response ?: return null
        if (response.status.value != 429) return null
        return response.headers[HttpHeaders.RetryAfter]?.toLongOrNull()?.coerceIn(1, 3600) ?: 60
    }

    /** The server refused this change for good (not a connection problem). */
    private fun isRefused(e: Exception): Boolean {
        if (e is PhotoNotFoundException || e is PhotoLimitException) return true
        if (e is ListNotFoundException) return false
        val status = (e as? ResponseException)?.response?.status?.value ?: return false
        return status in 400..499 && status != 408 && status != 429
    }
}
