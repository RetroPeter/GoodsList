package com.retropeter.goodslist

import androidx.lifecycle.ViewModelStore
import io.ktor.client.engine.mock.MockEngine
import io.ktor.client.engine.mock.MockRequestHandleScope
import io.ktor.client.engine.mock.respond
import io.ktor.client.engine.mock.toByteArray
import io.ktor.client.request.HttpRequestData
import io.ktor.client.request.HttpResponseData
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.http.Url
import io.ktor.http.headersOf
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.*
import org.junit.Assert.*
import org.junit.Test

/** Nothing but GET /info may reach a server that is not GoodsList. */
@OptIn(ExperimentalCoroutinesApi::class)
class ServerIdentityTest {
    private val food = FollowedList(ListIdentity("https://list.example:6060", "0123456789abcdefgh01234567"), "Food")
    private val oldServer = """{"version":"1.5.5","api_url":null,"share_url":null,"privacy":null,"words_hash":"abc"}"""

    private class Answer(val body: String, val status: HttpStatusCode = HttpStatusCode.OK, val type: String = "application/json")

    /** Each answers every path the same way, as a stranger might - even with our own "list_not_found". */
    private val strangers = mapOf(
        "own server, other project" to Answer("""{"name":"Cartarium","version":"1.0.10"}"""),
        "other name despite our fields" to Answer("""{"name":"Cartarium","version":"1","words_hash":"x"}"""),
        "other JSON" to Answer("""{"version":"1.0.10"}"""),
        "empty object" to Answer("{}"),
        "JSON list" to Answer("[]"),
        "wrong types" to Answer("""{"version":{"major":1},"words_hash":[]}"""),
        "HTML page" to Answer("<html>Router</html>", type = "text/html"),
        "404 page" to Answer("<html>Not Found</html>", HttpStatusCode.NotFound, "text/html"),
        "404 list_not_found" to Answer("""{"detail":"list_not_found"}""", HttpStatusCode.NotFound),
        "login wall" to Answer("", HttpStatusCode.Unauthorized),
    )

    private suspend fun MockRequestHandleScope.reply(answer: Answer) =
        respond(answer.body, answer.status, headersOf(HttpHeaders.ContentType, answer.type))

    private fun MockRequestHandleScope.reply(json: String) =
        respond(json, HttpStatusCode.OK, headersOf(HttpHeaders.ContentType, "application/json"))

    private fun TestScope.withVm(
        saved: FollowedLists = FollowedLists(),
        offline: OfflineStore = OfflineStore.None,
        requests: MutableList<HttpRequestData>,
        handler: suspend MockRequestHandleScope.(HttpRequestData) -> HttpResponseData,
        body: TestScope.(GoodsListViewModel, MemorySettings) -> Unit,
    ) {
        Dispatchers.setMain(StandardTestDispatcher(testScheduler))
        val store = MemorySettings().apply { followedLists = saved }
        val vm = GoodsListViewModel(store, offline, StandardTestDispatcher(testScheduler)) { url, code ->
            GoodsListClient(url, code, MockEngine.create {
                dispatcher = StandardTestDispatcher(testScheduler)
                addHandler { requests += it; handler(it) }
            })
        }
        vm.onBackground()
        val owner = ViewModelStore().apply { put("vm", vm) }
        try { body(vm, store) } finally { owner.clear(); runCurrent(); Dispatchers.resetMain() }
    }

    private suspend fun assertNothingSecret(case: String, requests: List<HttpRequestData>) {
        assertTrue(case, requests.isNotEmpty())
        for (request in requests) {
            assertEquals(case, "/info", request.url.encodedPath)
            assertNull(case, request.headers[LIST_HEADER])
            assertEquals(case, 0, request.body.toByteArray().size)
        }
    }

    @Test fun serversWithAndWithoutANameAreAccepted() = runTest {
        for (info in listOf(oldServer, """{"name":"GoodsList","version":"9"}""")) {
            val requests = mutableListOf<HttpRequestData>()
            withVm(requests = requests, handler = { reply(info) }) { vm, store ->
                vm.saveSettings("Alex", "https://new.example")
                advanceUntilIdle()
                assertNull(vm.state.value.settingsError)
                assertEquals("https://new.example", store.defaultApiUrl)
            }
        }
    }

    @Test fun aStrangerIsNotSavedAsServer() = runTest {
        for ((case, answer) in strangers) for (typed in listOf("https://new.example", "192.168.1.10:6060")) {
            val requests = mutableListOf<HttpRequestData>()
            withVm(requests = requests, handler = { reply(answer) }) { vm, store ->
                val before = store.defaultApiUrl
                requests.clear()
                vm.saveSettings("Alex", typed)
                advanceUntilIdle()
                assertEquals(case, AppError.NotGoodsList, vm.state.value.settingsError)
                assertEquals(case, before, store.defaultApiUrl)
            }
            assertNothingSecret(case, requests)
        }
    }

    @Test fun anEmptyPortStaysNoConnection() = runTest {
        val requests = mutableListOf<HttpRequestData>()
        withVm(requests = requests, handler = { throw IOException("Connection refused") }) { vm, store ->
            val before = store.defaultApiUrl
            requests.clear()
            vm.saveSettings("Alex", "192.168.1.10:6060")
            advanceUntilIdle()
            assertTrue(vm.state.value.settingsError is AppError.Unreachable)
            assertEquals(before, store.defaultApiUrl)
        }
    }

    @Test fun httpIsStillFoundBehindAStrangeHttpsPort() = runTest {
        val requests = mutableListOf<HttpRequestData>()
        withVm(requests = requests, handler = {
            if (it.url.protocol.name == "https") reply(strangers.getValue("HTML page")) else reply(oldServer)
        }) { vm, store ->
            vm.saveSettings("Alex", "192.168.1.10:4040")
            advanceUntilIdle()
            assertEquals("http://192.168.1.10:4040", store.defaultApiUrl)
        }
    }

    @Test fun linksToAStrangerSendNoCode() = runTest {
        val code = food.identity.code
        for ((case, answer) in strangers) for (link in listOf(
            "https://new.example/#$code", "goodslist://join?api=https%3A%2F%2Fnew.example#$code",
            "https://new.example/#b$code", "goodslist://join?api=https%3A%2F%2Fnew.example#b$code",
        )) {
            val requests = mutableListOf<HttpRequestData>()
            withVm(requests = requests, handler = { reply(answer) }) { vm, store ->
                requests.clear()
                vm.openLink(link)
                advanceUntilIdle()
                assertEquals("$case $link", AppError.NotGoodsList, vm.state.value.run { pendingJoin?.error ?: pendingBundle?.error })
                vm.cancelJoin()
                vm.cancelBundle()
                vm.join(link)
                advanceUntilIdle()
                assertEquals("$case $link", AppError.NotGoodsList,
                    vm.state.value.run { listConnectionError ?: pendingBundle?.error })
                assertTrue(store.followedLists.lists.isEmpty())
            }
            assertNothingSecret("$case $link", requests)
        }
    }

    @Test fun aWrongSavedAddressGetsNoCodeAndLosesNothing() = runTest {
        for ((case, answer) in strangers) {
            val requests = mutableListOf<HttpRequestData>()
            val offline = MemoryOffline()
            val saved = OfflineList(OfflineSnapshot("Food", listOf(Item(7, "Milk"))),
                listOf(PendingOp.Add(-1, "Bread", "Alex")), -2)
            offline.save(food.identity, saved)
            withVm(FollowedLists().upsert(food), offline, requests, { reply(answer) }) { vm, store ->
                advanceUntilIdle()
                assertEquals(case, AppError.NotGoodsList, vm.state.value.error)
                vm.refreshNow()
                advanceUntilIdle()
                assertEquals(case, AppError.NotGoodsList, vm.state.value.error)
                assertEquals(case, listOf(food), store.followedLists.lists)
                assertEquals(case, saved, offline.load(food.identity))
                assertEquals(case, listOf("Milk", "Bread"), vm.state.value.items.map { it.text }.sortedDescending())
            }
            assertNothingSecret(case, requests)
        }
    }

    @Test fun afterAnInterruptionTheServerIdentifiesItselfAgain() = runTest {
        var stranger = false
        var down = false
        val requests = mutableListOf<HttpRequestData>()
        val client = GoodsListClient(food.identity.apiUrl, food.identity.code, MockEngine.create {
            addHandler {
                requests += it
                when {
                    down -> throw IOException("gone")
                    stranger -> reply(strangers.getValue("404 list_not_found"))
                    it.url.encodedPath == "/info" -> reply(oldServer)
                    else -> reply("""{"name":"Food","items":[],"photos":[],"revision":1}""")
                }
            }
        })
        client.list()
        client.list()
        assertEquals(listOf("/info", "/list", "/list"), requests.map { it.url.encodedPath })
        down = true
        assertThrows(IOException::class.java) { kotlinx.coroutines.runBlocking { client.list() } }
        down = false
        stranger = true
        requests.clear()
        assertThrows(NotGoodsListException::class.java) { kotlinx.coroutines.runBlocking { client.list() } }
        assertNothingSecret("replaced server", requests)
        client.close()
    }

    @Test fun aRedirectNeverCarriesTheCodeToAnotherServer() = runTest {
        for ((target, followed) in listOf(
            "https://list.example:6060/list2" to true, "https://other.example/list" to false,
            "https://list.example:4040/list" to false, "http://list.example:6060/list" to false,
        )) {
            val urls = mutableListOf<String>()
            val client = GoodsListClient(food.identity.apiUrl, food.identity.code, MockEngine.create {
                addHandler {
                    urls += it.url.toString()
                    when (it.url.encodedPath) {
                        "/info" -> reply(oldServer)
                        "/list2" -> reply("""{"name":"Food","items":[],"photos":[],"revision":1}""")
                        else -> respond("", HttpStatusCode.Found, headersOf(HttpHeaders.Location, target))
                    }
                }
            })
            val error = runCatching { client.list() }.exceptionOrNull()
            assertEquals(target, followed, error == null)
            if (!followed) {
                assertEquals(target, AppError.NotGoodsList, error!!.toAppError())
                assertEquals(listOf("https://list.example:6060/info", "https://list.example:6060/list"), urls)
            }
            client.close()
        }
        assertTrue(ShareLinks.isSameServer(Url("http://nas.local:8080/list"), Url("https://nas.local/list")))
    }

    @Test fun aBusyServerIsNotAStranger() = runTest {
        for (status in listOf(HttpStatusCode.BadGateway, HttpStatusCode.ServiceUnavailable, HttpStatusCode.TooManyRequests)) {
            val client = GoodsListClient("https://list.example", null, MockEngine.create {
                addHandler { reply(Answer("<html>later</html>", status, "text/html")) }
            })
            val error = runCatching { client.info() }.exceptionOrNull()!!
            assertNotEquals(AppError.NotGoodsList, error.toAppError())
            client.close()
        }
    }

    @Test fun aSavedAddressThatNeedsHttpsGetsNothingAndSaysWhy() = runTest {
        val requests = mutableListOf<HttpRequestData>()
        val saved = FollowedLists().upsert(food.copy(identity = food.identity.copy(apiUrl = "http://0815nas:8000")))
        withVm(saved, MemoryOffline(), requests, { reply(oldServer) }) { vm, store ->
            vm.connect()
            advanceTimeBy(5_000)
            assertEquals(AppError.HttpsRequired, vm.state.value.error)
            vm.add("Milk")
            advanceTimeBy(60_000)
            assertEquals(1, vm.state.value.pendingChanges)
            assertEquals(saved, store.followedLists)
        }
        assertEquals(emptyList<HttpRequestData>(), requests)
    }
}
