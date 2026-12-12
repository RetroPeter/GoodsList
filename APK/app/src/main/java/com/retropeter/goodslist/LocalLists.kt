package com.retropeter.goodslist

import java.util.UUID

/** Lists kept only on this phone: changes are applied at once instead of being sent. */
internal object LocalLists {
    fun newIdentity(): ListIdentity = ListIdentity(LOCAL_SERVER, UUID.randomUUID().toString())

    /**
     * [ops] applied to [snapshot]. New items and photos get their final
     * (positive) ids, so a local list never shows temporary ones. Ids are
     * never handed out twice ([OfflineSnapshot.lastId]), like on the server.
     */
    fun commit(snapshot: OfflineSnapshot, ops: List<PendingOp>, emojiOf: (String) -> String? = { null }): OfflineSnapshot {
        val applied = PendingOps.apply(snapshot, ops, emojiOf)
        val used = applied.items.map { it.id } + applied.items.mapNotNull { it.photo?.id } + applied.photos.map { it.id }
        var next = maxOf(snapshot.lastId, used.maxOrNull() ?: 0L)
        // Items and photos draw from one counter, so one map serves both.
        val ids = mutableMapOf<Long, Long>()
        fun finalId(id: Long): Long = if (PendingOps.isTemp(id)) ids.getOrPut(id) { ++next } else id
        return applied.copy(
            items = applied.items.map { item -> item.copy(id = finalId(item.id), photo = item.photo?.let { it.copy(id = finalId(it.id)) }) },
            photos = applied.photos.map { it.copy(id = finalId(it.id)) },
        ).copy(lastId = next)
    }

    /**
     * Operations that rebuild [snapshot] on a server, like changes made
     * offline: the items in their order, then remembered photos no item
     * uses. [newId] hands out temporary ids. A photo used by several items
     * is uploaded once.
     */
    fun recreate(snapshot: OfflineSnapshot, newId: () -> Long): List<PendingOp> {
        val remembered = snapshot.photos.map { it.id }.toSet()
        val uploaded = mutableMapOf<Long, Long>()
        val ops = snapshot.items.map { item ->
            val photo = item.photo
            val author = item.author.orEmpty()
            val text = item.displayText
            val sent = photo?.let { uploaded[it.id] }
            when {
                photo == null -> PendingOp.Add(newId(), text, author, item.done, whole = true, amount = item.amount)
                sent != null -> PendingOp.AddWithPhoto(newId(), photo.copy(id = sent), text, author, item.done, item.amount)
                else -> {
                    val temp = newId().also { uploaded[photo.id] = it }
                    PendingOp.AddPhoto(
                        newId(), photo.copy(id = temp), text, author,
                        remember = photo.id in remembered, done = item.done, amount = item.amount,
                    )
                }
            }
        }
        val unused = snapshot.photos.filterNot { it.id in uploaded }.map { photo ->
            PendingOp.RememberPhoto(PhotoRef(newId(), photo.name, photo.thumb), photo.label)
        }
        return ops + unused
    }
}
