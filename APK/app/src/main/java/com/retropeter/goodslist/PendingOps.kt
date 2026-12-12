package com.retropeter.goodslist

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/**
 * A change made on this phone. On a server list it waits until the server
 * has it (offline or not yet sent); the queue is sent in order as soon as
 * the server answers. On a local list it is applied at once.
 * Every operation is safe to repeat: setting "done" is absolute, and the
 * server skips an item that is already on the list.
 * Ids below zero are temporary: the item or photo is not on the server yet.
 */
@Serializable
sealed interface PendingOp {
    /**
     * New item. [clientId] is negative: a temporary id until the server
     * assigns one. [whole]: one item with exactly this text, even with
     * commas (undo, an edited item, a list moved to a server). With an
     * [amount] the text is always one item.
     */
    @Serializable
    @SerialName("add")
    data class Add(
        val clientId: Long,
        val text: String,
        val author: String,
        val done: Boolean = false,
        val whole: Boolean = false,
        val amount: String? = null,
    ) : PendingOp

    /** New item with a photo taken on this phone; its JPEG waits in the [OfflineStore] under [PhotoRef.name]. */
    @Serializable
    @SerialName("photo")
    data class AddPhoto(
        val clientId: Long,
        val photo: PhotoRef,
        val text: String,
        val author: String,
        val remember: Boolean,
        val done: Boolean = false,
        val amount: String? = null,
    ) : PendingOp

    /** A photo taken on this phone that only goes into the library (its item was deleted before it was sent). */
    @Serializable
    @SerialName("remember")
    data class RememberPhoto(val photo: PhotoRef, val label: String) : PendingOp

    /** New item with a photo the list already has (library suggestion, undo); null [text] = the photo's label. */
    @Serializable
    @SerialName("reuse")
    data class AddWithPhoto(
        val clientId: Long,
        val photo: PhotoRef,
        val text: String?,
        val author: String,
        val done: Boolean = false,
        val amount: String? = null,
    ) : PendingOp

    @Serializable
    @SerialName("done")
    data class SetDone(val itemId: Long, val done: Boolean) : PendingOp

    /** Text, amount ("" removes it) and/or remember flag of a photo item; null = leave as is. */
    @Serializable
    @SerialName("edit")
    data class Edit(
        val itemId: Long,
        val text: String?,
        val persist: Boolean? = null,
        val amount: String? = null,
    ) : PendingOp

    @Serializable
    @SerialName("delete")
    data class Delete(val itemId: Long) : PendingOp

    @Serializable
    @SerialName("clear")
    data object ClearDone : PendingOp

    /** Right after the open item [after]; null = to the top. */
    @Serializable
    @SerialName("move")
    data class Move(val itemId: Long, val after: Long?) : PendingOp

    @Serializable
    @SerialName("rename")
    data class Rename(val name: String) : PendingOp

    /** New label of a remembered photo; every item with the photo takes it. */
    @Serializable
    @SerialName("relabel")
    data class Relabel(val photoId: Long, val label: String) : PendingOp

    /** Removes a photo from the library; items keep it. */
    @Serializable
    @SerialName("forget")
    data class Forget(val photoId: Long) : PendingOp
}

/**
 * Pure queue logic: merging operations and showing them on top of the saved list.
 * A change to an item whose add is still queued goes into that add; any
 * other change - also one to an item whose add is being sent right now -
 * is queued on its own and follows the item's id once the server has it ([remap]).
 */
object PendingOps {
    fun isTemp(id: Long): Boolean = id < 0

    // Never on a decimal comma: "1,5 l Milch" stays one item.
    private val separators = Regex("[;\\n]|,(?!\\d)|(?<!\\d),")

    /** Same splitting as the server: commas, semicolons and newlines. */
    fun split(text: String): List<String> =
        text.split(separators).map { it.trim() }.filter { it.isNotEmpty() }

    /** Absolute: the last tap wins. */
    fun setDone(ops: List<PendingOp>, itemId: Long, done: Boolean): List<PendingOp> =
        if (ops.any { it.adds(itemId) }) {
            ops.map { if (it.adds(itemId)) it.withDone(done) else it }
        } else {
            ops.filterNot { it is PendingOp.SetDone && it.itemId == itemId } + PendingOp.SetDone(itemId, done)
        }

    /**
     * [text], [amount] ("" removes it) and/or [persist] (photo items:
     * remember or forget the photo); null = unchanged.
     */
    fun edit(
        ops: List<PendingOp>, itemId: Long, text: String?, persist: Boolean? = null, amount: String? = null,
    ): List<PendingOp> {
        if (ops.any { it.adds(itemId) }) {
            return ops.flatMap<PendingOp, PendingOp> { op ->
                when {
                    !op.adds(itemId) -> listOf(op)
                    // An edited text is one item, commas or not.
                    op is PendingOp.Add -> listOf(
                        if (text == null) op.copy(amount = changed(amount, op.amount))
                        else op.copy(text = text, whole = true, amount = changed(amount, op.amount)),
                    )
                    op is PendingOp.AddPhoto -> listOf(
                        op.copy(text = text ?: op.text, remember = persist ?: op.remember, amount = changed(amount, op.amount)),
                    )
                    op is PendingOp.AddWithPhoto -> listOfNotNull(
                        op.copy(text = text ?: op.text, amount = changed(amount, op.amount)),
                        // shortcut: remembering an unsent reused photo is not supported; forgetting it is.
                        PendingOp.Forget(op.photo.id).takeIf { persist == false },
                    )
                    else -> listOf(op)
                }
            }
        }
        val earlier = ops.filterIsInstance<PendingOp.Edit>().firstOrNull { it.itemId == itemId }
        return ops.filterNot { it === earlier } +
            PendingOp.Edit(itemId, text ?: earlier?.text, persist ?: earlier?.persist, amount ?: earlier?.amount)
    }

    /** An amount after an edit: null keeps [old], "" removes it. */
    private fun changed(amount: String?, old: String?): String? = if (amount == null) old else amount.ifEmpty { null }

    /** A queued item is simply never sent; a remembered photo of it stays in the library. */
    fun delete(ops: List<PendingOp>, itemId: Long): List<PendingOp> =
        if (ops.any { it.adds(itemId) }) {
            ops.mapNotNull { if (it.adds(itemId)) withoutItem(it) else it }
        } else {
            ops.filterNot { it.changes(itemId) } + PendingOp.Delete(itemId)
        }

    /** Checked-off items that were never sent are dropped; the server clears the rest. */
    fun clearDone(ops: List<PendingOp>): List<PendingOp> {
        val kept = ops.mapNotNull { if (it.addsDoneItem()) withoutItem(it) else it }
        return if (kept.lastOrNull() == PendingOp.ClearDone) kept else kept + PendingOp.ClearDone
    }

    /** Only the last move of an item counts. */
    fun move(ops: List<PendingOp>, itemId: Long, after: Long?): List<PendingOp> =
        ops.filterNot { it is PendingOp.Move && it.itemId == itemId } + PendingOp.Move(itemId, after)

    fun rename(ops: List<PendingOp>, name: String): List<PendingOp> =
        ops.filterNot { it is PendingOp.Rename } + PendingOp.Rename(name)

    fun relabel(ops: List<PendingOp>, photoId: Long, label: String): List<PendingOp> =
        ops.filterNot { it is PendingOp.Relabel && it.photoId == photoId } + PendingOp.Relabel(photoId, label)

    fun forget(ops: List<PendingOp>, photoId: Long): List<PendingOp> =
        ops.filterNot { it is PendingOp.Relabel && it.photoId == photoId } + PendingOp.Forget(photoId)

    /**
     * The item [tempId] is on the server as [serverId]: later changes use
     * that id. Null = the server skipped it (duplicate): its changes go too.
     */
    fun remap(ops: List<PendingOp>, tempId: Long, serverId: Long?): List<PendingOp> = ops.mapNotNull { op ->
        when {
            serverId == null -> op.takeUnless { it.changes(tempId) || (it is PendingOp.Move && it.after == tempId) }
            op is PendingOp.SetDone && op.itemId == tempId -> op.copy(itemId = serverId)
            op is PendingOp.Edit && op.itemId == tempId -> op.copy(itemId = serverId)
            op is PendingOp.Delete && op.itemId == tempId -> op.copy(itemId = serverId)
            op is PendingOp.Move && (op.itemId == tempId || op.after == tempId) -> op.copy(
                itemId = if (op.itemId == tempId) serverId else op.itemId,
                after = if (op.after == tempId) serverId else op.after,
            )
            else -> op
        }
    }

    /** The photo [tempId] was uploaded as [photo]: later operations use its server id and name. */
    fun resolvePhoto(ops: List<PendingOp>, tempId: Long, photo: PhotoRef): List<PendingOp> = ops.map { op ->
        when {
            op is PendingOp.AddWithPhoto && op.photo.id == tempId -> op.copy(photo = photo)
            op is PendingOp.Relabel && op.photoId == tempId -> op.copy(photoId = photo.id)
            op is PendingOp.Forget && op.photoId == tempId -> op.copy(photoId = photo.id)
            else -> op
        }
    }

    /** Names of the photos [snapshot] and [ops] show or still need (everything else may go). */
    fun photoNames(snapshot: OfflineSnapshot?, ops: List<PendingOp>): Set<String> = buildSet {
        snapshot?.items?.forEach { item -> item.photo?.let { add(it.name) } }
        snapshot?.photos?.forEach { add(it.name) }
        for (op in ops) {
            when (op) {
                is PendingOp.AddPhoto -> add(op.photo.name)
                is PendingOp.RememberPhoto -> add(op.photo.name)
                is PendingOp.AddWithPhoto -> add(op.photo.name)
                else -> Unit
            }
        }
    }

    /**
     * The saved list with all pending operations applied, in order.
     * [emojiOf]: the emoji of a known word, shown until the server assigns
     * its own (a typed emoji always wins).
     */
    fun apply(base: OfflineSnapshot, ops: List<PendingOp>, emojiOf: (String) -> String? = { null }): OfflineSnapshot =
        ops.fold(base) { s, op -> applyOne(s, op, emojiOf) }

    private fun applyOne(s: OfflineSnapshot, op: PendingOp, emojiOf: (String) -> String?): OfflineSnapshot = when (op) {
        is PendingOp.Add -> s.copy(items = addLocal(s.items, op, emojiOf))
        is PendingOp.AddPhoto -> s.copy(
            items = s.items + newItem(op.clientId, op.text, op.author, op.done, op.photo, op.amount, emojiOf),
            photos = if (op.remember && op.text.isNotBlank()) listOf(library(op.photo, op.text)) + s.photos else s.photos,
        )
        is PendingOp.RememberPhoto -> s.copy(photos = listOf(library(op.photo, op.label)) + s.photos)
        is PendingOp.AddWithPhoto -> {
            val text = op.text ?: s.photos.firstOrNull { it.id == op.photo.id }?.label.orEmpty()
            s.copy(items = s.items + newItem(op.clientId, text, op.author, op.done, op.photo, op.amount, emojiOf))
        }
        is PendingOp.SetDone -> s.copy(items = s.items.map { if (it.id == op.itemId) it.copy(done = op.done) else it })
        is PendingOp.Edit -> edited(s, op, emojiOf)
        is PendingOp.Delete -> s.copy(items = s.items.filterNot { it.id == op.itemId })
        PendingOp.ClearDone -> s.copy(items = s.items.filterNot { it.done })
        is PendingOp.Move -> s.copy(items = moved(s.items, op))
        is PendingOp.Rename -> s.copy(name = op.name)
        is PendingOp.Relabel -> s.copy(
            photos = s.photos.map { if (it.id == op.photoId) it.copy(label = op.label) else it },
            items = s.items.map { if (it.photo?.id == op.photoId) it.copy(text = op.label, emoji = null) else it },
        )
        is PendingOp.Forget -> s.copy(photos = s.photos.filterNot { it.id == op.photoId })
    }

    private fun edited(s: OfflineSnapshot, op: PendingOp.Edit, emojiOf: (String) -> String?): OfflineSnapshot {
        val item = s.items.firstOrNull { it.id == op.itemId } ?: return s
        val text = op.text ?: item.displayText
        val photo = item.photo
        val persist = op.persist
        val photos = when {
            photo == null || persist == null -> s.photos
            !persist -> s.photos.filterNot { it.id == photo.id }
            s.photos.any { it.id == photo.id } -> s.photos
            else -> listOf(library(photo, text)) + s.photos
        }
        val split = op.text?.let { resolve(it, emojiOf) }
        val items = s.items.map {
            if (it.id != op.itemId) return@map it
            val texted = if (split == null) it else it.copy(text = split.second, emoji = split.first)
            texted.copy(amount = changed(op.amount, it.amount))
        }
        return s.copy(items = items, photos = photos)
    }

    /** Like the server: a missing target leaves the order as it is. */
    private fun moved(items: List<Item>, op: PendingOp.Move): List<Item> {
        val item = items.firstOrNull { it.id == op.itemId } ?: return items
        val rest = items.filterNot { it.id == op.itemId }
        val index = if (op.after == null) 0 else rest.indexOfFirst { it.id == op.after } + 1
        if (op.after != null && index == 0) return items
        return rest.toMutableList().apply { add(index, item) }
    }

    /**
     * Like the server: a duplicate (same text and same amount) of an open
     * item is skipped, one of a checked-off item comes back.
     */
    private fun addLocal(items: List<Item>, op: PendingOp.Add, emojiOf: (String) -> String?): List<Item> {
        val key = duplicateKey(EmojiText.split(op.text).second, op.amount)
        val existing = items.firstOrNull { it.photo == null && duplicateKey(it.text, it.amount) == key }
        if (existing != null) {
            return if (existing.done) items.map { if (it.id == existing.id) it.copy(done = op.done) else it } else items
        }
        return items + newItem(op.clientId, op.text, op.author, op.done, photo = null, op.amount, emojiOf)
    }

    private fun duplicateKey(text: String, amount: String?): Pair<String, String> =
        text.trim().lowercase() to amount.orEmpty().lowercase()

    /** Like the server: a typed emoji wins, else the one of a known word. */
    private fun resolve(text: String, emojiOf: (String) -> String?): Pair<String?, String> {
        val (emoji, rest) = EmojiText.split(text)
        return (emoji ?: emojiOf(rest)) to rest
    }

    private fun newItem(
        id: Long, text: String, author: String, done: Boolean, photo: PhotoRef?, amount: String?,
        emojiOf: (String) -> String?,
    ): Item {
        val (emoji, rest) = resolve(text, emojiOf)
        return Item(
            id = id, text = rest, emoji = emoji, author = author.ifBlank { null }, done = done, photo = photo, amount = amount,
        )
    }

    private fun library(photo: PhotoRef, label: String) =
        LibraryPhoto(id = photo.id, name = photo.name, label = label, thumb = photo.thumb)

    private fun PendingOp.adds(itemId: Long): Boolean = when (this) {
        is PendingOp.Add -> clientId == itemId
        is PendingOp.AddPhoto -> clientId == itemId
        is PendingOp.AddWithPhoto -> clientId == itemId
        else -> false
    }

    /** A change to item [itemId] that deleting the item makes pointless. */
    private fun PendingOp.changes(itemId: Long): Boolean =
        (this is PendingOp.SetDone && this.itemId == itemId) ||
            (this is PendingOp.Edit && this.itemId == itemId) ||
            (this is PendingOp.Move && this.itemId == itemId)

    private fun PendingOp.addsDoneItem(): Boolean = when (this) {
        is PendingOp.Add -> done
        is PendingOp.AddPhoto -> done
        is PendingOp.AddWithPhoto -> done
        else -> false
    }

    private fun PendingOp.withDone(done: Boolean): PendingOp = when (this) {
        is PendingOp.Add -> copy(done = done)
        is PendingOp.AddPhoto -> copy(done = done)
        is PendingOp.AddWithPhoto -> copy(done = done)
        else -> this
    }

    /** An unsent item goes away: its add is dropped, except a remembered photo that stays in the library. */
    private fun withoutItem(op: PendingOp): PendingOp? =
        if (op is PendingOp.AddPhoto && op.remember && op.text.isNotBlank()) PendingOp.RememberPhoto(op.photo, op.text) else null
}
