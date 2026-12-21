package com.retropeter.goodslist

import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec
import java.io.File
import java.security.SecureRandom
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class PendingOpsTest {
    private fun item(id: Long, text: String, done: Boolean = false) = Item(id = id, text = text, done = done)
    private val base = listOf(item(1, "Milk"), item(2, "Bread", done = true), item(3, "Eggs"))
    private fun shown(ops: List<PendingOp>) = PendingOps.apply(OfflineSnapshot("Food", base), ops).items

    @Test fun splitsLikeTheServer() {
        assertEquals(listOf("a", "b", "c d"), PendingOps.split(" a, b;\nc d ,, "))
        assertTrue(PendingOps.split(" , ").isEmpty())
        // Never on a decimal comma.
        assertEquals(listOf("1,5 l Milk", "Bread", "0,5 kg"), PendingOps.split("1,5 l Milk, Bread,0,5 kg"))
    }

    @Test fun anAmountMakesItsOwnItemAndTheSameAmountIsADuplicate() {
        val ops = listOf<PendingOp>(
            PendingOp.Add(-1, "Milk", "", whole = true, amount = "2 l"),
            PendingOp.Add(-2, "milk", "", whole = true, amount = "2 L"),
            PendingOp.Add(-3, "Milk", ""),
        )
        assertEquals(listOf("Milk" to null, "Bread" to null, "Eggs" to null, "Milk" to "2 l"), shown(ops).map { it.text to it.amount })
    }

    @Test fun aKnownWordShowsItsEmojiAtOnceAndATypedOneWins() {
        val words = listOf(Word("Joghurt", "🥛"))
        val emojiOf = { text: String -> WordSuggestions.emojiOf(words, text) }
        val ops = listOf<PendingOp>(
            PendingOp.Add(-1, "joghurt", ""),
            PendingOp.Add(-2, "🍓 Joghurt", "", amount = "2 Stück"),
            PendingOp.Add(-3, "Bio-Joghurt", ""),
            PendingOp.Edit(1, "Joghurt"),
        )
        val items = PendingOps.apply(OfflineSnapshot("Food", base), ops, emojiOf).items
        assertEquals("🥛", items.first { it.id == -1L }.emoji)
        assertEquals("🍓", items.first { it.id == -2L }.emoji)
        assertEquals(null, items.first { it.id == -3L }.emoji)
        assertEquals("🥛", items.first { it.id == 1L }.emoji)
        // A list on this phone keeps the emoji.
        assertEquals("🥛", LocalLists.commit(OfflineSnapshot("Home", emptyList()), ops.take(1), emojiOf).items.single().emoji)
    }

    @Test fun editingTheAmountChangesOrRemovesIt() {
        var ops = listOf<PendingOp>(PendingOp.Add(-1, "Flour", "", amount = "1 kg"))
        ops = PendingOps.edit(ops, -1, null, amount = "2 kg")
        assertEquals("2 kg", shown(ops).last().amount)
        ops = PendingOps.edit(ops, -1, null, amount = "")
        assertEquals(null, shown(ops).last().amount)
        val edit = PendingOps.edit(emptyList(), 1, null, amount = "3 l")
        assertEquals(listOf<PendingOp>(PendingOp.Edit(1, null, amount = "3 l")), edit)
        assertEquals("3 l", shown(edit).first { it.id == 1L }.amount)
    }

    @Test fun lastCheckWinsAndStaysOneOperation() {
        var ops = PendingOps.setDone(emptyList(), 1, true)
        ops = PendingOps.setDone(ops, 1, false)
        assertEquals(listOf<PendingOp>(PendingOp.SetDone(1, false)), ops)
        assertFalse(shown(ops).first { it.id == 1L }.done)
    }

    @Test fun checkingOffShowsInOverlay() {
        val ops = PendingOps.setDone(emptyList(), 1, true)
        assertTrue(shown(ops).first { it.id == 1L }.done)
        // The server list is untouched.
        assertFalse(base.first { it.id == 1L }.done)
    }

    @Test fun addedItemAppearsAndCheckAndEditStayInItsAddOperation() {
        var ops = listOf<PendingOp>(PendingOp.Add(-1, "Apples", "Pat"))
        ops = PendingOps.setDone(ops, -1, true)
        ops = PendingOps.edit(ops, -1, "Green apples")
        // The edited text is one item, also with commas.
        assertEquals(listOf<PendingOp>(PendingOp.Add(-1, "Green apples", "Pat", done = true, whole = true)), ops)
        val shown = shown(ops).last()
        assertEquals(-1L, shown.id)
        assertEquals("Green apples", shown.text)
        assertEquals("Pat", shown.author)
        assertTrue(shown.done)
    }

    @Test fun deletingATemporaryItemRemovesItsAdd() {
        val ops = PendingOps.delete(listOf(PendingOp.Add(-1, "Apples", "")), -1)
        assertTrue(ops.isEmpty())
    }

    @Test fun deletingARealItemDropsItsEarlierChanges() {
        var ops = PendingOps.setDone(emptyList(), 1, true)
        ops = PendingOps.edit(ops, 1, "Oat milk")
        ops = PendingOps.delete(ops, 1)
        assertEquals(listOf<PendingOp>(PendingOp.Delete(1)), ops)
        assertTrue(shown(ops).none { it.id == 1L })
    }

    @Test fun clearingRemovesDoneItemsAndUnsentDoneAdds() {
        var ops = listOf<PendingOp>(PendingOp.Add(-1, "Apples", "", done = true), PendingOp.Add(-2, "Pears", ""))
        ops = PendingOps.clearDone(ops)
        assertEquals(listOf<PendingOp>(PendingOp.Add(-2, "Pears", ""), PendingOp.ClearDone), ops)
        assertEquals(listOf("Milk", "Eggs", "Pears"), shown(ops).map { it.text })
        // Clearing twice queues one clear only.
        assertEquals(ops, PendingOps.clearDone(ops))
    }

    @Test fun addingADuplicateOfAnOpenItemIsSkippedAndOfADoneItemBringsItBack() {
        val ops = listOf<PendingOp>(PendingOp.Add(-1, "milk", ""), PendingOp.Add(-2, "BREAD", ""))
        val shown = shown(ops)
        assertEquals(3, shown.size)
        assertFalse(shown.first { it.id == 2L }.done)
    }

    @Test fun operationsOnAMissingItemChangeNothing() {
        val ops = listOf<PendingOp>(PendingOp.SetDone(99, true), PendingOp.Edit(99, "x"), PendingOp.Delete(99))
        assertEquals(base, shown(ops))
    }

    // --- photos, order, name ----------------------------------------------------

    private val cheese = PhotoRef(-5, "local-1", thumb = true)

    @Test fun photoTakenOfflineShowsAndIsRememberedWithItsCaption() {
        val ops = listOf<PendingOp>(PendingOp.AddPhoto(-6, cheese, "Cheese", "Pat", remember = true))
        val view = PendingOps.apply(OfflineSnapshot("Food", base), ops)
        assertEquals(cheese, view.items.last().photo)
        assertEquals(listOf(LibraryPhoto(-5, "local-1", "Cheese", thumb = true)), view.photos)
    }

    @Test fun deletingAnUnsentRememberedPhotoItemKeepsTheLibraryEntry() {
        var ops = listOf<PendingOp>(PendingOp.AddPhoto(-6, cheese, "Cheese", "Pat", remember = true))
        ops = PendingOps.delete(ops, -6)
        assertEquals(listOf<PendingOp>(PendingOp.RememberPhoto(cheese, "Cheese")), ops)
        val view = PendingOps.apply(OfflineSnapshot("Food", base), ops)
        assertTrue(view.items.none { it.id == -6L })
        assertEquals(1, view.photos.size)
        // A photo not remembered simply goes.
        assertTrue(PendingOps.delete(listOf(PendingOp.AddPhoto(-6, cheese, "", "", remember = false)), -6).isEmpty())
    }

    @Test fun editingAnUnsentPhotoItemChangesItsUpload() {
        var ops = listOf<PendingOp>(PendingOp.AddPhoto(-6, cheese, "Cheese", "Pat", remember = false))
        ops = PendingOps.edit(ops, -6, "Brie", persist = true)
        assertEquals(listOf<PendingOp>(PendingOp.AddPhoto(-6, cheese, "Brie", "Pat", remember = true)), ops)
    }

    @Test fun editsOfARealItemMergeIntoOne() {
        var ops = PendingOps.edit(emptyList(), 1, "Oat milk")
        ops = PendingOps.edit(ops, 1, null, persist = true)
        assertEquals(listOf<PendingOp>(PendingOp.Edit(1, "Oat milk", persist = true)), ops)
    }

    @Test fun moveRenameAndRelabelShowAtOnce() {
        val photo = PhotoRef(7, "p.jpg")
        val snapshot = OfflineSnapshot("Food", base + Item(4, "Cheese", photo = photo), listOf(LibraryPhoto(7, "p.jpg", "Cheese")))
        var ops = PendingOps.move(emptyList(), 3, null)
        ops = PendingOps.move(ops, 3, 1)
        ops = PendingOps.rename(ops, "Groceries")
        ops = PendingOps.relabel(ops, 7, "Brie")
        val view = PendingOps.apply(snapshot, ops)
        assertEquals(listOf(1L, 3L, 2L, 4L), view.items.map { it.id })
        assertEquals("Groceries", view.name)
        assertEquals("Brie", view.items.last().text)
        assertEquals("Brie", view.photos.single().label)
        assertEquals(1, ops.count { it is PendingOp.Move })
    }

    @Test fun uploadedPhotoGivesLaterChangesItsServerId() {
        val real = PhotoRef(20, "srv.jpg", thumb = true)
        val ops = listOf(
            PendingOp.AddWithPhoto(-7, cheese, null, "Pat"),
            PendingOp.Relabel(-5, "Brie"),
            PendingOp.Forget(-5),
            PendingOp.Delete(1),
        )
        assertEquals(
            listOf(PendingOp.AddWithPhoto(-7, real, null, "Pat"), PendingOp.Relabel(20, "Brie"), PendingOp.Forget(20), PendingOp.Delete(1)),
            PendingOps.resolvePhoto(ops, -5, real),
        )
    }

    @Test fun changesFollowTheServerIdOfTheirItem() {
        val ops = listOf(PendingOp.SetDone(-1, true), PendingOp.Edit(-1, "Pears"), PendingOp.Move(3, -1), PendingOp.Delete(2))
        assertEquals(
            listOf(PendingOp.SetDone(9, true), PendingOp.Edit(9, "Pears"), PendingOp.Move(3, 9), PendingOp.Delete(2)),
            PendingOps.remap(ops, -1, 9),
        )
        // Skipped by the server (duplicate): its changes go too.
        assertEquals(listOf<PendingOp>(PendingOp.Delete(2)), PendingOps.remap(ops, -1, null))
    }

    @Test fun changesToAnItemBeingSentAreQueuedOnTheirOwn() {
        // The add itself is no longer in the queue while it is sent (see OfflineQueue).
        assertEquals(listOf<PendingOp>(PendingOp.SetDone(-1, true)), PendingOps.setDone(emptyList(), -1, true))
        assertEquals(listOf<PendingOp>(PendingOp.Delete(-1)), PendingOps.delete(emptyList(), -1))
    }

    // --- encrypted storage --------------------------------------------------

    private class TestCrypter(seed: Int) : Crypter {
        private val key = SecretKeySpec(ByteArray(32) { (it * 7 + seed).toByte() }, "AES")
        override fun encrypt(plain: ByteArray): ByteArray {
            val iv = ByteArray(12).also { SecureRandom().nextBytes(it) }
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, key, GCMParameterSpec(128, iv))
            return iv + cipher.doFinal(plain)
        }
        override fun decrypt(data: ByteArray): ByteArray {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, data, 0, 12))
            return cipher.doFinal(data, 12, data.size - 12)
        }
    }

    private val identity = ListIdentity("https://one.example", "0123456789abcdefgh01234567")

    private fun tempDir(): File = File.createTempFile("offline", "").let {
        it.delete()
        it.mkdirs()
        it.deleteOnExit()
        it
    }

    @Test fun storeRoundTripsSnapshotAndQueueAndIsEncrypted() {
        val dir = tempDir()
        val store = FileOfflineStore(dir, TestCrypter(1))
        val data = OfflineList(
            snapshot = OfflineSnapshot("Food", base, emptyList(), 7),
            ops = listOf(PendingOp.Add(-1, "Apples", "Pat", done = true), PendingOp.SetDone(1, true), PendingOp.ClearDone),
            nextClientId = -2,
        )
        assertTrue(store.save(identity, data))
        assertEquals(data, store.load(identity))
        val raw = dir.listFiles { f -> f.name.endsWith(".bin") }!!.single().readBytes().decodeToString()
        assertFalse(raw.contains("Milk"))
        assertFalse(raw.contains(identity.code))
    }

    @Test fun storeDropsAFileItCannotDecrypt() {
        val dir = tempDir()
        FileOfflineStore(dir, TestCrypter(1)).save(identity, OfflineList())
        val other = FileOfflineStore(dir, TestCrypter(2))
        assertNull(other.load(identity))
        assertTrue(dir.listFiles { f -> f.name.endsWith(".bin") }!!.isEmpty())
    }

    @Test fun storeKeepsALocalListItCannotDecrypt() {
        val dir = tempDir()
        val local = ListIdentity(LOCAL_SERVER, "home")
        FileOfflineStore(dir, TestCrypter(1)).save(local, OfflineList())
        val other = FileOfflineStore(dir, TestCrypter(2))
        assertThrows(UnreadableListException::class.java) { other.load(local) }
        // Still there: the right key may come back (e.g. after a restart).
        assertNotNull(FileOfflineStore(dir, TestCrypter(1)).load(local))
    }

    @Test fun storeRenamesKeepsAndMovesPhotos() {
        val store = FileOfflineStore(tempDir(), TestCrypter(1))
        store.savePhoto(identity, "local-1", thumb = false, jpeg = byteArrayOf(1))
        store.savePhoto(identity, "local-2", thumb = true, jpeg = byteArrayOf(2))
        store.renamePhoto(identity, "local-1", "srv.jpg")
        assertArrayEquals(byteArrayOf(1), store.photo(identity, "srv.jpg", thumb = false))
        assertNull(store.photo(identity, "local-1", thumb = false))
        store.keepPhotos(identity, setOf("srv.jpg"))
        assertNull(store.photo(identity, "local-2", thumb = true))
        val moved = ListIdentity("https://two.example", "zyxwvutsrqponmlkjihgfedcba")
        store.save(identity, OfflineList(OfflineSnapshot("Food", base)))
        store.move(identity, moved)
        assertNull(store.load(identity))
        assertEquals("Food", store.load(moved)?.snapshot?.name)
        assertArrayEquals(byteArrayOf(1), store.photo(moved, "srv.jpg", thumb = false))
    }

    @Test fun storeDeleteAndUnknownList() {
        val store = FileOfflineStore(tempDir(), TestCrypter(1))
        assertNull(store.load(identity))
        store.save(identity, OfflineList())
        assertNotNull(store.load(identity))
        store.delete(identity)
        assertNull(store.load(identity))
    }
}
