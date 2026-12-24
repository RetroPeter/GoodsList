package com.retropeter.goodslist

import io.ktor.client.HttpClient
import io.ktor.client.call.body
import io.ktor.client.engine.HttpClientEngine
import io.ktor.client.engine.okhttp.OkHttp
import io.ktor.client.plugins.ClientRequestException
import io.ktor.client.plugins.HttpResponseValidator
import io.ktor.client.plugins.HttpSend
import io.ktor.client.plugins.HttpTimeout
import io.ktor.client.plugins.RedirectResponseException
import io.ktor.client.plugins.ResponseException
import io.ktor.client.plugins.contentnegotiation.ContentNegotiation
import io.ktor.client.plugins.plugin
import io.ktor.client.request.HttpSendPipeline
import io.ktor.client.request.delete
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.parameter
import io.ktor.client.request.patch
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.HttpStatusCode
import io.ktor.http.Url
import io.ktor.http.content.ByteArrayContent
import io.ktor.http.contentType
import io.ktor.http.encodeURLParameter
import io.ktor.serialization.kotlinx.json.json
import io.ktor.util.AttributeKey
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json as KxJson

/** Header that carries the list code - never put it into a path or query. */
const val LIST_HEADER = "X-GoodsList-List"
const val TARGET_LIST_HEADER = "X-GoodsList-Target-List"
const val BUNDLE_HEADER = "X-GoodsList-Bundle"
const val TEXT_HEADER = "X-GoodsList-Text"
const val AUTHOR_HEADER = "X-GoodsList-Author"
const val AMOUNT_HEADER = "X-GoodsList-Amount"

/** Something answers at this address, but it is no GoodsList server. */
class NotGoodsListException : Exception("not a GoodsList server")

/** A saved address outside the local network without https: nothing was sent there. */
class HttpsRequiredException : Exception("https required")

/** Marks GET /info: sent without a list code and before the server is known. */
private val InfoRequest = AttributeKey<Unit>("GoodsListInfo")

/** 404 `{"detail":"list_not_found"}`: unknown/invalid code or the list was removed. */
class ListNotFoundException : Exception("list_not_found")

/** 404 `{"detail":"photo not found"}`: the photo does not exist (deleted) or is not remembered. */
class PhotoNotFoundException : Exception("photo not found")

/** 409 `{"detail":"photo_limit"}`: the list already remembers as many photos as the server allows. */
class PhotoLimitException : Exception("photo_limit")

/** 404 `{"detail":"bundle_not_found"}`: expired, unknown, or all its lists are gone. */
class BundleNotFoundException : Exception("bundle_not_found")

/** The server has no `/bundles` endpoint: it can only share single lists. */
class BundlesUnsupportedException : Exception("bundles_unsupported")

/**
 * HTTP client for one API URL. [code] = the list all list-scoped requests
 * go to; null for the list-independent calls (info, privacy, create).
 *
 * Nothing but GET /info leaves this client before the server has identified
 * itself as GoodsList: no list code, no text, no photo. Whatever interrupts
 * a request (network change, server gone, app in the background) makes the
 * client ask again, as someone else may answer at the address by then.
 */
class GoodsListClient(baseUrl: String, private val code: String?, suppliedEngine: HttpClientEngine? = null) {

    private val json: KxJson = KxJson {
        ignoreUnknownKeys = true
        encodeDefaults = true
        // Unset optional fields stay out of the body (PATCH changes only what is sent).
        explicitNulls = false
    }

    // Own engine per client on purpose: a shared one would keep TLS connections and
    // sessions that were trusted under a certificate pin the user has changed since.
    private val engine = suppliedEngine ?: OkHttp.create { config { CertTrust.install(this) } }
    private val http: HttpClient = HttpClient(engine) {
        expectSuccess = true
        install(ContentNegotiation) {
            json(json)
        }
        install(HttpTimeout) {
            requestTimeoutMillis = 40_000
            connectTimeoutMillis = 10_000
            // The long poll stays open up to 25s without a single byte -
            // without an explicit socket timeout the engine may cut it.
            socketTimeoutMillis = 40_000
        }
        HttpResponseValidator {
            // Typed errors for the details the app reacts to; other 404s/409s
            // (item gone, image gone) stay plain ResponseExceptions.
            handleResponseExceptionWithRequest { cause, request ->
                if (InfoRequest in request.attributes) return@handleResponseExceptionWithRequest
                // Not followed, see ShareLinks.isSameServer.
                if (cause is RedirectResponseException) throw NotGoodsListException()
                val e = cause as? ClientRequestException ?: return@handleResponseExceptionWithRequest
                val status = e.response.status
                if (status != HttpStatusCode.NotFound && status != HttpStatusCode.Conflict) {
                    return@handleResponseExceptionWithRequest
                }
                val detail = runCatching {
                    json.decodeFromString<ErrorResponse>(e.response.bodyAsText()).detail
                }.getOrNull()
                when (detail) {
                "transfer_duplicate" -> throw TransferException(TransferFailure.DUPLICATE)
                "transfer_changed" -> throw TransferException(TransferFailure.CHANGED)
                "transfer_expired" -> throw TransferException(TransferFailure.EXPIRED)
                "transfer_not_found" -> throw TransferException(TransferFailure.NOT_FOUND)
                "transfer_target_not_found" -> throw TransferException(TransferFailure.TARGET_GONE)
                    "list_not_found" -> throw ListNotFoundException()
                    "bundle_not_found" -> throw BundleNotFoundException()
                    "photo not found" -> throw PhotoNotFoundException()
                    "photo_limit" -> throw PhotoLimitException()
                }
            }
        }
    }

    @Volatile private var identified = false
    private val identifying = Mutex()

    init {
        // Every single request, redirects included: never plain http outside the local network,
        // and a list code never moves on to another server.
        http.sendPipeline.intercept(HttpSendPipeline.Before) {
            if (ShareLinks.httpUrl(baseUrl) == null) throw HttpsRequiredException()
            if (!ShareLinks.isSameServer(Url(baseUrl), context.url.build())) throw NotGoodsListException()
        }
        http.plugin(HttpSend).intercept { request ->
            if (InfoRequest in request.attributes) return@intercept execute(request)
            if (!identified) identifying.withLock { if (!identified) info() }
            if (code != null) request.headers[LIST_HEADER] = code
            try {
                execute(request)
            } catch (e: Throwable) {
                identified = false
                throw e
            }
        }
    }

    /** Paths are relative to the API URL (it may carry a prefix). */
    private val base = baseUrl.trimEnd('/')

    /** Throws [NotGoodsListException] for every answer that is not a GoodsList server's. */
    suspend fun info(): ServerInfo {
        val body = try {
            http.get("$base/info") { attributes.put(InfoRequest, Unit) }.bodyAsText()
        } catch (e: ResponseException) {
            // A busy server or a proxy without its server says nothing about who it is.
            val status = e.response.status.value
            if (status == 408 || status == 429 || status >= 500) throw e
            throw NotGoodsListException()
        }
        val info = try {
            json.decodeFromString<ServerInfo>(body)
        } catch (e: SerializationException) {
            throw NotGoodsListException()
        }
        if (!info.isGoodsList) throw NotGoodsListException()
        identified = true
        return info
    }

    suspend fun words(): WordList =
        http.get("$base/words").body()

    /** Rendered markdown of the privacy notice; [lang] = `de` or `en`. */
    suspend fun privacy(lang: String): String =
        http.get("$base/privacy") { parameter("lang", lang) }.bodyAsText()

    suspend fun createList(name: String): CreateListResponse =
        http.post("$base/lists") {
            contentType(ContentType.Application.Json)
            setBody(NamePayload(name))
        }.body()

    suspend fun list(): ListResponse =
        http.get("$base/list").body()

    suspend fun renameList(name: String): RenameResponse =
        http.patch("$base/list") {
            contentType(ContentType.Application.Json)
            setBody(NamePayload(name))
        }.body()

    /** Deletes the whole list on the server for everyone who has its code. */
    suspend fun deleteList() {
        http.delete("$base/list")
    }

    /** [whole]: one item with exactly this text (else commas split it, like typed text); so does an [amount]. */
    suspend fun add(text: String, author: String, whole: Boolean = false, amount: String? = null): AddResponse =
        http.post("$base/items") {
            contentType(ContentType.Application.Json)
            setBody(AddPayload(text = text, author = author, single = whole, amount = amount))
        }.body()

    /** One item with a photo of the list; null [text] = the photo's label. */
    suspend fun addWithPhoto(photoId: Long, text: String?, author: String, amount: String? = null): AddResponse =
        http.post("$base/items") {
            contentType(ContentType.Application.Json)
            setBody(AddPayload(text = text, author = author, photoId = photoId, amount = amount))
        }.body()

    /** Text, amount ("" removes it) and/or remember flag of an item; null = leave as is. */
    suspend fun update(id: Long, text: String?, persist: Boolean?, amount: String? = null): Item =
        http.patch("$base/items/$id") {
            contentType(ContentType.Application.Json)
            setBody(PatchPayload(text = text, persist = persist, amount = amount))
        }.body()

    suspend fun move(id: Long, after: Long?) {
        http.post("$base/items/$id/move") {
            contentType(ContentType.Application.Json)
            setBody(MovePayload(after))
        }
    }

    suspend fun setDone(id: Long, done: Boolean): Item =
        http.patch("$base/items/$id") {
            contentType(ContentType.Application.Json)
            setBody(PatchPayload(done = done))
        }.body()

    suspend fun clearDone(): ClearResponse =
        http.delete("$base/items") { parameter("done", true) }.body()

    /** Raw JPEG body; caption, author and amount in headers (proxies log URLs), the remember flag as query parameter. */
    suspend fun addPhoto(
        jpeg: ByteArray, caption: String, author: String, persist: Boolean, amount: String? = null,
    ): PhotoUploadResponse =
        http.post("$base/photos") {
            header(TEXT_HEADER, caption.encodeURLParameter())
            header(AUTHOR_HEADER, author.encodeURLParameter())
            amount?.let { header(AMOUNT_HEADER, it.encodeURLParameter()) }
            parameter("persist", persist)
            // OutgoingContent bypasses ContentNegotiation (no JSON wrapping).
            setBody(ByteArrayContent(jpeg, ContentType.Image.JPEG))
        }.body()

    suspend fun uploadThumbnail(photoId: Long, jpeg: ByteArray): OkResponse =
        http.put("$base/photos/$photoId/thumb") {
            setBody(ByteArrayContent(jpeg, ContentType.Image.JPEG))
        }.body()

    /** Renames a remembered photo and every item that uses it. */
    suspend fun relabelPhoto(photoId: Long, label: String): LabelResponse =
        http.patch("$base/photos/$photoId") {
            contentType(ContentType.Application.Json)
            setBody(LabelPayload(label))
        }.body()

    /** Removes a photo from the library; items keep it. */
    suspend fun forgetPhoto(photoId: Long): OkResponse =
        http.delete("$base/photos/$photoId").body()

    /** [thumb]: the thumbnail (the full image when the photo has none). */
    suspend fun image(name: String, thumb: Boolean): ByteArray =
        http.get("$base/images/$name") { if (thumb) parameter("size", "thumb") }.body()

    suspend fun delete(id: Long) {
        http.delete("$base/items/$id")
    }

    /** [amount]: null keeps it, "" removes it. */
    suspend fun transfer(
        item: Item, targetCode: String, text: String, amount: String?, persist: Boolean?, operation: String,
    ): TransferResult {
        return transferRequest {
            http.post("$base/items/${item.id}/transfer") {
                header(TARGET_LIST_HEADER, targetCode)
                contentType(ContentType.Application.Json)
                setBody(TransferPayload(operation, item, text, persist, amount))
            }.body<TransferResult>()
        }
    }

    suspend fun undoTransfer(itemId: Long, targetCode: String, operation: String) {
        transferRequest {
            http.post("$base/items/$itemId/transfer/undo") {
                header(TARGET_LIST_HEADER, targetCode)
                contentType(ContentType.Application.Json)
                setBody(TransferUndoPayload(operation))
            }
        }
    }

    private suspend fun <T> transferRequest(block: suspend () -> T): T {
        try { return block() }
        catch (e: kotlinx.coroutines.CancellationException) { throw e }
        catch (e: ResponseException) {
            if (e.response.status == HttpStatusCode.NotFound) {
                val detail = runCatching { json.decodeFromString<ErrorResponse>(e.response.bodyAsText()).detail }.getOrNull()
                throw TransferException(if (detail == "item not found") TransferFailure.CHANGED else TransferFailure.UNAVAILABLE)
            }
            throw e
        }
        catch (e: Exception) {
            if (e is TransferException || e is ListNotFoundException || e.toAppError() is AppError.UntrustedCertificate) throw e
            // Same operation ID on retry: a lost success response never moves twice.
            return block()
        }
    }

    /** Token of a new share bundle; [codes] travel in the body only. */
    suspend fun createBundle(codes: List<String>): String = try {
        http.post("$base/bundles") {
            contentType(ContentType.Application.Json)
            setBody(BundlePayload(codes))
        }.body<BundleCreated>().token
    } catch (e: ResponseException) {
        // list_not_found is already a typed exception; any other 404 = route missing.
        if (e.response.status == HttpStatusCode.NotFound) throw BundlesUnsupportedException()
        throw e
    }

    suspend fun bundle(token: String): BundleResponse =
        http.get("$base/bundle") { header(BUNDLE_HEADER, token) }.body()

    suspend fun events(since: Long): Long =
        http.get("$base/events") { parameter("since", since) }.body<EventsResponse>().revision

    fun close() {
        http.close()
        engine.close()
    }
}

/** Runs [block] with a short-lived client and closes it afterwards. */
suspend fun <T> withClient(url: String, code: String?, block: suspend (GoodsListClient) -> T): T {
    val client = GoodsListClient(url, code)
    return try {
        block(client)
    } finally {
        client.close()
    }
}
