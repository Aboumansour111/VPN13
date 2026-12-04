package com.vpn13.vpn13_client.engine

import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction

/**
 * Lenient share-link URI with the semantics of Dart's `Uri` that the former
 * parser relied on: raw (still-encoded) userInfo/fragment, decoded lowercase
 * host without IPv6 brackets, Dart query splitting (last key wins, '+' = space).
 */
class ShareUri private constructor(
    val scheme: String,
    val userInfo: String,
    val host: String,
    private val portOrNull: Int?,
    val path: String,
    val query: String?,
    val fragment: String,
) {
    val hasPort: Boolean get() = portOrNull != null
    val port: Int get() = portOrNull ?: 0
    val queryParameters: Map<String, String> by lazy { splitQuery(query.orEmpty()) }
    val hasAuthority: Boolean get() = true

    companion object {
        fun tryParse(input: String): ShareUri? = try { parse(input) } catch (_: Exception) { null }

        fun parse(input: String): ShareUri {
            val sep = input.indexOf("://")
            require(sep > 0) { "missing scheme" }
            val scheme = input.substring(0, sep).lowercase()
            require(scheme.matches(Regex("[a-z][a-z0-9+.\\-]*"))) { "invalid scheme" }
            var rest = input.substring(sep + 3)
            var fragment = ""
            rest.indexOf('#').takeIf { it >= 0 }?.let { fragment = rest.substring(it + 1); rest = rest.substring(0, it) }
            var query: String? = null
            rest.indexOf('?').takeIf { it >= 0 }?.let { query = rest.substring(it + 1); rest = rest.substring(0, it) }
            val slash = rest.indexOf('/')
            val authority = if (slash >= 0) rest.substring(0, slash) else rest
            val path = if (slash >= 0) rest.substring(slash) else ""
            val at = authority.lastIndexOf('@')
            val userInfo = if (at >= 0) authority.substring(0, at) else ""
            val hostPort = if (at >= 0) authority.substring(at + 1) else authority
            var host: String
            var port: Int? = null
            if (hostPort.startsWith("[")) {
                val end = hostPort.indexOf(']')
                require(end > 0) { "unterminated IPv6" }
                host = hostPort.substring(1, end)
                require(isIpv6Literal(host.substringBefore('%'))) { "invalid IPv6" }
                val after = hostPort.substring(end + 1)
                if (after.isNotEmpty()) {
                    require(after.startsWith(":")) { "invalid port" }
                    port = parsePort(after.substring(1))
                }
            } else {
                val colon = hostPort.lastIndexOf(':')
                if (colon >= 0) {
                    host = hostPort.substring(0, colon)
                    require(!host.contains(':')) { "invalid host" }
                    port = parsePort(hostPort.substring(colon + 1))
                } else host = hostPort
                host = percentDecode(host)
            }
            return ShareUri(scheme, userInfo, host.lowercase(), port, path, query, fragment)
        }

        private fun parsePort(text: String): Int? {
            if (text.isEmpty()) return null
            require(text.all { it.isDigit() }) { "invalid port" }
            return text.toInt()
        }

        fun splitQuery(query: String): Map<String, String> {
            val map = LinkedHashMap<String, String>()
            for (element in query.split('&')) {
                val index = element.indexOf('=')
                if (index == -1) {
                    if (element.isNotEmpty()) map[decodeQueryComponent(element)] = ""
                } else if (index != 0) {
                    map[decodeQueryComponent(element.substring(0, index))] = decodeQueryComponent(element.substring(index + 1))
                }
            }
            return map
        }

        fun decodeQueryComponent(value: String): String = percentDecode(value.replace('+', ' '))

        /** Dart `Uri.decodeComponent`/`decodeFull`; malformed escapes are kept literally. */
        fun percentDecode(value: String): String {
            if (!value.contains('%')) return value
            val out = ByteArrayOutputStream()
            var i = 0
            val bytes = value.toByteArray(Charsets.UTF_8)
            while (i < bytes.size) {
                val b = bytes[i]
                if (b == '%'.code.toByte() && i + 2 < bytes.size + 0 && i + 2 <= bytes.size - 1) {
                    val hex = String(byteArrayOf(bytes[i + 1], bytes[i + 2]), Charsets.US_ASCII).toIntOrNull(16)
                    if (hex != null) { out.write(hex); i += 3; continue }
                }
                out.write(b.toInt()); i++
            }
            return String(out.toByteArray(), Charsets.UTF_8)
        }

        private const val COMPONENT_SAFE = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"
        private const val QUERY_SAFE = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"

        private fun encode(value: String, safe: String, spaceToPlus: Boolean): String = buildString {
            for (byte in value.toByteArray(Charsets.UTF_8)) {
                val c = byte.toInt() and 0xff
                when {
                    c < 128 && safe.indexOf(c.toChar()) >= 0 -> append(c.toChar())
                    spaceToPlus && c == ' '.code -> append('+')
                    else -> append('%').append("0123456789ABCDEF"[c shr 4]).append("0123456789ABCDEF"[c and 15])
                }
            }
        }

        fun encodeComponent(value: String) = encode(value, COMPONENT_SAFE, false)
        fun encodeQueryComponent(value: String) = encode(value, QUERY_SAFE, true)

        /** Dart `Uri.parseIPv6Address` acceptance (incl. trailing dotted IPv4). */
        fun isIpv6Literal(value: String): Boolean {
            if (value.isEmpty() || !value.contains(':')) return false
            val doubleColon = value.indexOf("::")
            if (doubleColon >= 0 && value.indexOf("::", doubleColon + 1) >= 0) return false
            fun groups(part: String): List<String>? = if (part.isEmpty()) emptyList() else part.split(':')
            val head = groups(if (doubleColon >= 0) value.substring(0, doubleColon) else value) ?: return false
            val tail = if (doubleColon >= 0) groups(value.substring(doubleColon + 2)) ?: return false else emptyList()
            val all = head + tail
            var count = 0
            all.forEachIndexed { index, g ->
                if (index == all.lastIndex && g.contains('.')) {
                    if (!isIpv4Literal(g)) return false
                    count += 2
                } else {
                    if (g.isEmpty() || g.length > 4 || !g.all { it.isDigit() || it.lowercaseChar() in 'a'..'f' }) return false
                    count++
                }
            }
            return if (doubleColon >= 0) count <= 7 else count == 8
        }

        fun isIpv4Literal(value: String): Boolean {
            val parts = value.split('.')
            return parts.size == 4 && parts.all { it.isNotEmpty() && it.length <= 3 && it.all(Char::isDigit) && it.toInt() <= 255 }
        }
    }
}

/** Dart `base64Decode` (accepts URL-safe alphabet) + strict `utf8.decode`. */
fun dartBase64Utf8(value: String): String? = try {
    val bytes = java.util.Base64.getDecoder().decode(value.replace('-', '+').replace('_', '/'))
    Charsets.UTF_8.newDecoder()
        .onMalformedInput(CodingErrorAction.REPORT)
        .onUnmappableCharacter(CodingErrorAction.REPORT)
        .decode(ByteBuffer.wrap(bytes)).toString()
} catch (_: Exception) {
    null
}

fun base64Encode(bytes: ByteArray): String = java.util.Base64.getEncoder().encodeToString(bytes)
