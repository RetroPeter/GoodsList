package com.retropeter.goodslist

import io.ktor.client.engine.mock.MockEngine
import io.ktor.client.engine.mock.respond
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.http.content.TextContent
import io.ktor.http.headersOf
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class OfflineQueueTest {
    private val list = ListIdentity("https://one.example", "0123456789abcdefgh01234567")
    private val json = headersOf(HttpHeaders.ContentType, "application/json")

    /** Client whose server answers [answer] for "METHOD path"; records every request but GET /info. */
    private fun client(requests: MutableList<String>, answer: (String) -> Pair<String, HttpStatusCode>) =
        GoodsListClient(list.apiUrl, list.code, MockEngine { request ->
            if (request.url.encodedPath == "/info") return@MockEngine respond("""{"name":"GoodsList"}""", HttpStatusCode.OK, json)
            val key = "${request.method.value} ${request.url.encodedPath}"
            requests += key
            val (body, status) = answer(key)
            respond(body, status, json)
        })

    private val added = """{"created":[],"skipped":0,"revision":2}""" to HttpStatusCode.OK
    private val item = """{"id":5,"text":"Milk"}""" to HttpStatusCode.OK

    @Test fun changesAreSavedAtOnceAndSurviveAReload() {
        val store = MemoryOffline()
        val queue = OfflineQueue(store)
        assertTrue(queue.load(list))
        queue.change { it + PendingOp.Add(queue.newClientId(), "Milk", "Alex") + PendingOp.Add(queue.newClientId(), "Eggs", "Alex") }
        assertEquals(listOf(-1L, -2L), queue.ops.map { (it as PendingOp.Add).clientId })

        val again = OfflineQueue(store)
        again.load(list)
        assertEquals(queue.ops, again.ops)
        assertEquals(-3L, again.newClientId())
        assertEquals(false, again.load(list))
    }

    @Test fun resetForgetsTheListInMemoryOnly() {
        val store = MemoryOffline()
        val queue = OfflineQueue(store)
        queue.load(list)
        queue.change { it + PendingOp.Delete(5) }
        queue.reset()
        assertTrue(queue.ops.isEmpty())
        assertNull(queue.snapshot)
        assertTrue(queue.load(list))
        assertEquals(listOf(PendingOp.Delete(5)), queue.ops)
    }

    @Test fun flushSendsInOrderAndEmptiesTheQueue() = runTest {
        val queue = OfflineQueue(MemoryOffline()).apply { load(list) }
        queue.change { listOf(PendingOp.Add(-1, "Milk", "Alex"), PendingOp.SetDone(5, true), PendingOp.Edit(5, "Oat milk"), PendingOp.Delete(5)) }
        val requests = mutableListOf<String>()
        val pending = mutableListOf<Int>()
        var report: Pair<Int, Int>? = null
        val c = client(requests) { if (it.startsWith("POST")) added else item }
        queue.flush(c, isCurrent = { true }, onSent = { pending += it }, report = { r -> report = r.skipped to r.dropped })
        assertEquals(listOf("POST /items", "PATCH /items/5", "PATCH /items/5", "DELETE /items/5"), requests)
        assertEquals(listOf(3, 2, 1, 0), pending)
        assertEquals(0 to 0, report)
        assertTrue(queue.ops.isEmpty())
    }

    @Test fun refusedChangesAreDroppedAndCountedExceptDeletes() = runTest {
        val queue = OfflineQueue(MemoryOffline()).apply { load(list) }
        queue.change { listOf(PendingOp.SetDone(7, true), PendingOp.Delete(7), PendingOp.Edit(8, "x")) }
        var report: Pair<Int, Int>? = null
        val c = client(mutableListOf()) { """{"detail":"item not found"}""" to HttpStatusCode.NotFound }
        queue.flush(c, isCurrent = { true }, onSent = {}, report = { r -> report = r.skipped to r.dropped })
        assertTrue(queue.ops.isEmpty())
        assertEquals(0 to 2, report)
    }

    @Test fun connectionProblemStopsAndKeepsTheRest() = runTest {
        val queue = OfflineQueue(MemoryOffline()).apply { load(list) }
        queue.change { listOf(PendingOp.Delete(1), PendingOp.Delete(2), PendingOp.Delete(3)) }
        var report: Pair<Int, Int>? = null
        val c = client(mutableListOf()) {
            if (it.endsWith("/1")) item else "" to HttpStatusCode.ServiceUnavailable
        }
        val failure = runCatching {
            queue.flush(c, isCurrent = { true }, onSent = {}, report = { r -> report = r.skipped to r.dropped })
        }.exceptionOrNull()
        assertTrue(failure != null)
        assertEquals(listOf(PendingOp.Delete(2), PendingOp.Delete(3)), queue.ops)
        assertEquals(0 to 0, report)
    }

    @Test fun flushStopsWhenTheListIsNoLongerCurrent() = runTest {
        val queue = OfflineQueue(MemoryOffline()).apply { load(list) }
        queue.change { listOf(PendingOp.Delete(1), PendingOp.Delete(2)) }
        var current = true
        val requests = mutableListOf<String>()
        val c = client(requests) { current = false; item }
        queue.flush(c, isCurrent = { current }, onSent = {}, report = {})
        assertEquals(listOf("DELETE /items/1"), requests)
        assertEquals(listOf(PendingOp.Delete(2)), queue.ops)
    }

    @Test fun skippedDuplicatesAreReported() = runTest {
        val queue = OfflineQueue(MemoryOffline()).apply { load(list) }
        queue.change { listOf(PendingOp.Add(-1, "Milk, Eggs", "Alex", done = true)) }
        val requests = mutableListOf<String>()
        var report: Pair<Int, Int>? = null
        val c = client(requests) { """{"created":[],"skipped":2,"revision":2}""" to HttpStatusCode.OK }
        queue.flush(c, isCurrent = { true }, onSent = {}, report = { r -> report = r.skipped to r.dropped })
        // Skipped: nothing new to check off, so no extra request.
        assertEquals(listOf("POST /items"), requests)
        assertEquals(2 to 0, report)
    }

    private val created9 = """{"created":[{"id":9,"text":"Milk"}],"skipped":0,"revision":2}""" to HttpStatusCode.OK

    @Test fun addedOfflineAsDoneIsCheckedOffAfterwards() = runTest {
        val queue = OfflineQueue(MemoryOffline()).apply { load(list) }
        queue.change { listOf(PendingOp.Add(-1, "Milk", "Alex", done = true)) }
        val requests = mutableListOf<String>()
        val c = client(requests) { if (it == "POST /items") created9 else """{"id":9,"text":"Milk","done":true}""" to HttpStatusCode.OK }
        queue.flush(c, isCurrent = { true }, onSent = {}, report = {})
        assertEquals(listOf("POST /items", "PATCH /items/9"), requests)
    }

    @Test fun laterChangesToAnAddedItemUseItsServerId() = runTest {
        val queue = OfflineQueue(MemoryOffline()).apply { load(list) }
        queue.change { listOf(PendingOp.Add(-1, "Milk", "Alex"), PendingOp.Delete(3)) }
        val requests = mutableListOf<String>()
        val c = client(requests) {
            if (it == "POST /items") {
                // Made while the add is on its way: it must not be merged into the add nor sent twice.
                queue.change { ops -> PendingOps.setDone(ops, -1, true) }
                created9
            } else {
                item
            }
        }
        queue.flush(c, isCurrent = { true }, onSent = {}, report = {})
        assertEquals(listOf("POST /items", "DELETE /items/3", "PATCH /items/9"), requests)
        assertTrue(queue.ops.isEmpty())
        // A change made after the flush still finds the item by its temporary id.
        queue.change { ops -> PendingOps.edit(ops, -1, "Oat milk") }
        assertEquals(listOf<PendingOp>(PendingOp.Edit(9, "Oat milk")), queue.ops)
    }

    @Test fun tooManyRequestsPausesWithoutDroppingAnything() = runTest {
        var now = 0L
        val queue = OfflineQueue(MemoryOffline(), clock = { now }).apply { load(list) }
        queue.change { listOf(PendingOp.Delete(1), PendingOp.Delete(2)) }
        val requests = mutableListOf<String>()
        val c = GoodsListClient(list.apiUrl, list.code, MockEngine { request ->
            if (request.url.encodedPath == "/info") return@MockEngine respond("""{"name":"GoodsList"}""", HttpStatusCode.OK, json)
            requests += request.url.encodedPath
            respond("", HttpStatusCode.TooManyRequests, headersOf(HttpHeaders.RetryAfter, "30"))
        })
        var report: SyncReport? = null
        queue.flush(c, isCurrent = { true }, onSent = {}, report = { report = it })
        assertEquals(SyncReport(pausedSeconds = 30), report)
        assertEquals(2, queue.ops.size)
        // Paused: no request until the time is up.
        queue.flush(c, isCurrent = { true }, onSent = {}, report = {})
        assertEquals(1, requests.size)
        now = 30_000
        queue.flush(c, isCurrent = { true }, onSent = {}, report = {})
        assertEquals(2, requests.size)
    }

    @Test fun aCommaInAWholeItemIsSentAsOneItem() = runTest {
        val queue = OfflineQueue(MemoryOffline()).apply { load(list) }
        queue.change { listOf(PendingOp.Add(-1, "Salt, coarse", "Alex", whole = true)) }
        val bodies = mutableListOf<String>()
        val c = GoodsListClient(list.apiUrl, list.code, MockEngine { request ->
            if (request.url.encodedPath == "/info") return@MockEngine respond("""{"name":"GoodsList"}""", HttpStatusCode.OK, json)
            bodies += (request.body as TextContent).text
            respond(added.first, HttpStatusCode.OK, json)
        })
        queue.flush(c, isCurrent = { true }, onSent = {}, report = {})
        assertTrue(bodies.single(), bodies.single().contains("\"single\":true"))
    }

    @Test fun aLocalListThatCannotBeReadIsNeitherShownNorOverwritten() {
        val store = MemoryOffline()
        val local = ListIdentity(LOCAL_SERVER, "home")
        store.save(local, OfflineList(OfflineSnapshot("Home", listOf(Item(1, "Milk")))))
        store.unreadable = true
        val queue = OfflineQueue(store).apply { load(local) }
        assertTrue(queue.unreadable)
        assertEquals(false, queue.change { it + PendingOp.Add(-1, "Eggs", "") })
        // Readable again (e.g. key available after a restart): loaded on the next attempt.
        store.unreadable = false
        assertTrue(queue.load(local))
        assertEquals(listOf("Milk"), queue.snapshot!!.items.map { it.text })
    }

    @Test fun aLocalChangeThatCannotBeSavedIsUndone() {
        val store = MemoryOffline()
        val local = ListIdentity(LOCAL_SERVER, "home")
        store.save(local, OfflineList(OfflineSnapshot("Home", emptyList())))
        val queue = OfflineQueue(store).apply { load(local) }
        store.full = true
        assertEquals(false, queue.change { it + PendingOp.Add(-1, "Milk", "") })
        assertTrue(queue.snapshot!!.items.isEmpty())
    }

    @Test fun receivedListBecomesTheSnapshot() {
        val store = MemoryOffline()
        val queue = OfflineQueue(store).apply { load(list) }
        queue.received(ListResponse(name = "Food", items = listOf(Item(1, "Milk")), photos = emptyList(), revision = 4))
        assertEquals(4L, queue.snapshot?.revision)
        assertEquals(4L, store.saved[list]?.snapshot?.revision)
    }

    @Test fun aLocalListKeepsChangesAtOnceWithoutQueue() {
        val store = MemoryOffline()
        val local = ListIdentity(LOCAL_SERVER, "home")
        store.save(local, OfflineList(OfflineSnapshot("Home", emptyList())))
        val queue = OfflineQueue(store).apply { load(local) }
        queue.change { it + PendingOp.Add(queue.newClientId(), "Milk", "Alex") }
        queue.change { PendingOps.setDone(it, queue.snapshot!!.items.single().id, true) }
        assertTrue(queue.ops.isEmpty())
        val saved = store.saved[local]!!.snapshot!!
        assertEquals("Home", saved.name)
        assertTrue(saved.items.single().done)
        assertTrue(saved.items.single().id > 0)
    }

    @Test fun photoTakenOfflineIsUploadedAndLaterChangesUseItsServerId() = runTest {
        val store = MemoryOffline()
        val queue = OfflineQueue(store).apply { load(list) }
        store.savePhoto(list, "local-1", thumb = false, jpeg = byteArrayOf(1))
        store.savePhoto(list, "local-1", thumb = true, jpeg = byteArrayOf(2))
        val photo = PhotoRef(-2, "local-1", thumb = true)
        queue.change {
            listOf(PendingOp.AddPhoto(-1, photo, "Cheese", "Alex", remember = true, amount = "1,5 kg"), PendingOp.AddWithPhoto(-3, photo, null, "Alex"))
        }
        val requests = mutableListOf<String>()
        var amountHeader: String? = null
        val c = GoodsListClient(list.apiUrl, list.code, MockEngine { request ->
            if (request.url.encodedPath == "/info") return@MockEngine respond("""{"name":"GoodsList"}""", HttpStatusCode.OK, json)
            val key = "${request.method.value} ${request.url.encodedPath}"
            if (key == "POST /photos") amountHeader = request.headers[AMOUNT_HEADER]
            requests += key + ((request.body as? TextContent)?.text?.let { " $it" } ?: "")
            when (key) {
                "POST /photos" -> respond(
                    """{"created":[{"id":10,"text":"Cheese","photo":{"id":20,"name":"srv.jpg"}}],"skipped":0,"revision":3}""",
                    HttpStatusCode.OK, json,
                )
                "PUT /photos/20/thumb" -> respond("""{"ok":true,"revision":4}""", HttpStatusCode.OK, json)
                else -> respond(added.first, HttpStatusCode.OK, json)
            }
        })
        var report: SyncReport? = null
        queue.flush(c, isCurrent = { true }, onSent = {}, report = { report = it })
        assertEquals("POST /photos", requests[0])
        // The amount travels with the upload, percent-encoded like the caption.
        assertEquals("1%2C5%20kg", amountHeader)
        assertEquals("PUT /photos/20/thumb", requests[1])
        assertTrue(requests[2], requests[2].startsWith("POST /items") && requests[2].contains("\"photo_id\":20"))
        assertEquals(SyncReport(), report)
        assertTrue(queue.ops.isEmpty())
        // Kept under its server name: it shows offline without a download.
        assertTrue(store.photo(list, "srv.jpg", thumb = false)!!.contentEquals(byteArrayOf(1)))
        assertNull(store.photo(list, "local-1", thumb = false))
    }

    @Test fun aPhotoMissingOnThePhoneIsDroppedNotRetriedForever() = runTest {
        val queue = OfflineQueue(MemoryOffline()).apply { load(list) }
        queue.change { listOf(PendingOp.AddPhoto(-1, PhotoRef(-2, "gone"), "", "Alex", remember = false)) }
        val requests = mutableListOf<String>()
        var report: SyncReport? = null
        queue.flush(client(requests) { added }, isCurrent = { true }, onSent = {}, report = { report = it })
        assertTrue(requests.isEmpty())
        assertEquals(SyncReport(dropped = 1), report)
        assertTrue(queue.ops.isEmpty())
    }
}
