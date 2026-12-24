package com.retropeter.goodslist

import io.ktor.http.URLProtocol
import io.ktor.http.Url
import java.net.URI
import java.net.URLDecoder

/** Result of reading a pasted link / typed code / deep link. */
sealed interface JoinTarget {
    /** Normalized list code. */
    val code: String

    /** Server known: [apiUrl], or the configured server when null (plain code). */
    data class Direct(val apiUrl: String?, override val code: String) : JoinTarget

    /** Share link of another host: `GET <base>/info` tells the API URL. */
    data class Lookup(val base: String, override val code: String) : JoinTarget
}

/** Share bundle link: several lists behind one token (`#b<token>`). */
data class BundleTarget(
    /** API from a `goodslist://join?api=` link. */
    val apiUrl: String?,
    /** Share host of an http(s) link: `GET <base>/info` tells the API URL. */
    val lookupBase: String?,
    val token: String,
)

/**
 * List codes and share links. Mirrors `api: app/codes.py` - normalization
 * must match the server exactly. The client never generates codes.
 */
object ShareLinks {
    /** Crockford Base32, lowercase. */
    const val ALPHABET = "0123456789abcdefghjkmnpqrstvwxyz"
    const val CODE_LENGTH = 26
    private const val GROUP = 4

    /** Lowercase, drop `-` and whitespace, o->0, i/l->1; null unless 26 valid symbols remain. */
    fun normalizeCode(input: String): String? {
        val sb = StringBuilder(input.length)
        for (c in input.lowercase()) {
            when {
                c == '-' || c.isWhitespace() -> Unit
                c == 'o' -> sb.append('0')
                c == 'i' || c == 'l' -> sb.append('1')
                else -> sb.append(c)
            }
        }
        val code = sb.toString()
        return code.takeIf { it.length == CODE_LENGTH && it.all { c -> c in ALPHABET } }
    }

    /** Display form: groups of 4 joined by `-` (6x4 + 2). */
    fun formatCode(code: String): String = code.chunked(GROUP).joinToString("-")

    /** `<share base>/#<grouped code>`: the fragment never reaches a server. */
    fun buildLink(shareBase: String, code: String): String =
        "${shareBase.trimEnd('/')}/#${formatCode(code)}"

    /**
     * Reads what the user pasted or what a deep link carried:
     * - plain code -> configured server
     * - `goodslist://join?api=<url>#<code>` -> that API
     * - any other `http(s)://<base>/#<code>` -> look up `<base>/info`
     * - a text containing one of these links (the pasted share message)
     * Bundle links (`#b…`) are not list links: see [parseBundle].
     * @return null when nothing usable was found.
     */
    fun parse(input: String): JoinTarget? {
        parseSingle(input.trim())?.let { return it }
        // The whole share text pasted from a messenger ("Join our list … : <link>"):
        // use the first link in it that carries a valid code.
        for (match in linkInText.findAll(input)) {
            parseSingle(match.value.trimEnd(*trailingPunctuation))?.let { return it }
        }
        return null
    }

    private val linkInText = Regex("(?i)(?:https?|goodslist)://\\S+")
    private val trailingPunctuation = charArrayOf('.', ',', ';', ':', '!', '?', ')', '"', '\'', '”', '“', '»', '«')

    private fun parseSingle(text: String): JoinTarget? {
        normalizeCode(text)?.let { return JoinTarget.Direct(null, it) }
        val uri = uri(text) ?: return null
        // Decoded: a landing page or messenger may percent-encode the fragment.
        val code = uri.fragment?.let(::normalizeCode) ?: return null
        val server = linkServer(uri) ?: return null
        return server.lookupBase?.let { JoinTarget.Lookup(it, code) } ?: JoinTarget.Direct(server.api, code)
    }

    /** Where a link points: its API ([api], null = the configured server) or a share host to look up. */
    private class LinkServer(val api: String?, val lookupBase: String?)

    private fun linkServer(uri: URI): LinkServer? = when (uri.scheme?.lowercase()) {
        "goodslist" -> {
            val api = queryParameter(uri.rawQuery, "api")
            when {
                uri.host?.lowercase() != "join" -> null
                api == null -> LinkServer(null, null)
                else -> httpUrl(api)?.let { LinkServer(it, null) }
            }
        }
        "http", "https" -> when {
            uri.host.isNullOrEmpty() -> null
            uri.scheme.equals("http", true) && !isLocalHost(uri.host) -> null
            // Base = scheme + host(+port) + path; query and fragment dropped.
            else -> LinkServer(null, "${uri.scheme}://${uri.rawAuthority}${uri.rawPath.orEmpty()}".trimEnd('/'))
        }
        else -> null
    }

    private fun uri(text: String): URI? = try {
        URI(text)
    } catch (e: Exception) {
        null
    }

    /** `<share base>/#b<token>`: 27 characters, never mistaken for a code. */
    fun buildBundleLink(shareBase: String, token: String): String =
        "${shareBase.trimEnd('/')}/#b$token"

    /** Bundle token of a fragment (`b` + a token in code form), else null. */
    fun normalizeBundle(fragment: String): String? {
        val text = fragment.lowercase().filterNot { it == '-' || it.isWhitespace() }
        return if (text.startsWith("b")) normalizeCode(text.substring(1)) else null
    }

    /** Like [parse], for bundle links (also inside pasted share text). */
    fun parseBundle(input: String): BundleTarget? {
        parseBundleSingle(input.trim())?.let { return it }
        for (match in linkInText.findAll(input)) {
            parseBundleSingle(match.value.trimEnd(*trailingPunctuation))?.let { return it }
        }
        return null
    }

    private fun parseBundleSingle(text: String): BundleTarget? {
        val uri = uri(text) ?: return null
        val token = uri.fragment?.let(::normalizeBundle) ?: return null
        val server = linkServer(uri) ?: return null
        return BundleTarget(server.api, server.lookupBase, token)
    }

    /**
     * API URLs to try for a typed server address: an http(s) URL as it is;
     * without a scheme `https://` first, then `http://`. Null when nothing
     * usable is left.
     */
    fun serverCandidates(input: String): List<String>? {
        val text = input.trim()
        if (text.contains("://")) return httpUrl(text)?.let(::listOf)
        if (text.isEmpty()) return null
        // Plain http is only tried for addresses on the local network.
        return listOfNotNull(httpUrl("https://$text"), httpUrl("http://$text")).ifEmpty { null }
    }

    /** Trimmed URL without trailing `/` if it is an absolute http(s) URL, else null. */
    fun httpUrl(value: String): String? {
        val url = value.trim().trimEnd('/')
        val uri = uri(url) ?: return null
        val scheme = uri.scheme?.lowercase()
        if (scheme != "http" && scheme != "https") return null
        val host = uri.host
        if (host.isNullOrEmpty()) return null
        if (scheme == "http" && !isLocalHost(host)) return null
        return url
    }

    /** Whether a redirect stays on the server: same address, or the step from http to https. */
    fun isSameServer(from: Url, to: Url): Boolean = from.host.equals(to.host, ignoreCase = true) &&
        if (from.protocol == to.protocol) from.port == to.port
        else from.protocol == URLProtocol.HTTP && to.protocol == URLProtocol.HTTPS

    /**
     * Hosts for which plain http is acceptable: local network only (loopback,
     * private and link-local ranges, CGNAT/Tailscale, `.local`/`.lan`/
     * `.home.arpa` names, single-label names). Literal addresses are parsed
     * here, never resolved. Everything else needs https. The rule and its
     * cases are shared by all apps (`testdata/server-addresses.json`).
     */
    fun isLocalHost(rawHost: String): Boolean {
        val host = rawHost.trim().removeSurrounding("[", "]").lowercase().trimEnd('.')
        if (host.isEmpty()) return false
        if (host.contains(':')) {
            // IPv6 literal: loopback, unique local fc00::/7, link-local fe80::/10.
            if (host == "::1") return true
            val first = host.substringBefore(':').ifEmpty { "0" }.toIntOrNull(16) ?: return false
            return (first and 0xfe00) == 0xfc00 || (first and 0xffc0) == 0xfe80
        }
        val parts = host.split('.')
        if (parts.last().firstOrNull()?.let { it in '0'..'9' } == true) {
            // An IPv4 address is four decimal parts without leading zeros. Anything else that
            // ends in a number (134744072, 0x08080808, 192.168.1) is an address in disguise.
            val n = parts.map { if (IPV4_PART.matches(it)) it.toInt() else return false }
            if (n.size != 4 || n.any { it > 255 }) return false
            return n[0] == 10 || n[0] == 127 ||
                (n[0] == 172 && n[1] in 16..31) ||
                (n[0] == 192 && n[1] == 168) ||
                (n[0] == 169 && n[1] == 254) ||
                (n[0] == 100 && n[1] in 64..127)
        }
        if (parts.size == 1) return host[0] in 'a'..'z'
        return host.endsWith(".local") || host.endsWith(".lan") ||
            host.endsWith(".home.arpa") || host.endsWith(".internal")
    }

    private val IPV4_PART = Regex("0|[1-9][0-9]{0,2}")

    private fun queryParameter(rawQuery: String?, name: String): String? {
        rawQuery ?: return null
        for (pair in rawQuery.split('&')) {
            val key = pair.substringBefore('=')
            if (key == name && pair.contains('=')) {
                return try {
                    URLDecoder.decode(pair.substringAfter('='), "UTF-8")
                } catch (e: IllegalArgumentException) {
                    null
                }
            }
        }
        return null
    }
}
