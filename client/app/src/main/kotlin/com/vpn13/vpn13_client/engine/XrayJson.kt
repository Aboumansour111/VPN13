package com.vpn13.vpn13_client.engine

/** Go struct-field folding against ASCII Xray schema names. */
fun foldXraySchemaField(key: String): String = buildString {
    key.codePoints().forEach { cp ->
        appendCodePoint(
            when (cp) {
                in 0x41..0x5a -> cp + 0x20
                0x017f -> 0x73
                0x212a -> 0x6b
                else -> cp
            }
        )
    }
}

/** Reads one schema field; throws on conflicting aliases. */
fun readXraySchemaField(obj: Map<String, Any?>, field: String): Any? {
    val wanted = foldXraySchemaField(field)
    var value: Any? = null
    var present = false
    for ((k, v) in obj) {
        if (foldXraySchemaField(k) != wanted) continue
        if (present) throw IllegalArgumentException("Xray config has conflicting aliases for \"$field\"")
        present = true
        value = v
    }
    return value
}

/** Decodes Xray JSON with Core-style //, /* */ and # comments and an optional BOM. */
fun decodeXrayJson(input: String): Any? {
    val source = if (input.startsWith("\uFEFF")) input.substring(1) else input
    val out = StringBuilder()
    var quote = 0.toChar()
    var escaped = false
    var lineComment = false
    var blockComment = false
    var blockStar = false
    var i = 0
    while (i < source.length) {
        val c = source[i]
        val next = if (i + 1 < source.length) source[i + 1] else 0.toChar()
        if (lineComment) {
            if (c == '\n') { lineComment = false; out.append(c) }
            i++; continue
        }
        if (blockComment) {
            if (blockStar) {
                if (c == '/') { blockComment = false; blockStar = false }
                else if (c == '\n') out.append(c)
                else if (c != '*') blockStar = false
            } else if (c == '*') blockStar = true
            else if (c == '\n') out.append(c)
            i++; continue
        }
        if (quote != 0.toChar()) {
            out.append(c)
            if (escaped) escaped = false
            else if (c == '\\') escaped = true
            else if (c == quote) quote = 0.toChar()
            i++; continue
        }
        if (c == '"' || c == '\'') {
            quote = c
        } else if (c == '#' || (c == '/' && next == '/')) {
            lineComment = true
            if (c == '/') i++
            i++; continue
        } else if (c == '/' && next == '*') {
            blockComment = true
            i += 2; continue
        }
        out.append(c)
        i++
    }
    return JsonAny.decode(out.toString())
}

private fun matchesField(key: String, field: String) = foldXraySchemaField(key) == field

private fun isRoutingAttrs(path: List<String>) = path.size == 4 &&
    matchesField(path[0], "routing") && matchesField(path[1], "rules") && path[2] == "*" && matchesField(path[3], "attrs")

private fun isTransportHeaders(path: List<String>): Boolean {
    if (path.size < 5 || !matchesField(path.last(), "headers")) return false
    val f = path.map(::foldXraySchemaField)
    if (f[0] !in setOf("inbounds", "outbounds") || f[1] != "*" || f[2] != "streamsettings") return false
    var cursor = 3
    while (cursor < f.size - 1) {
        when (f[cursor++]) {
            "xhttpsettings", "splithttpsettings" -> {
                if (f[cursor] == "extra") cursor++
                if (cursor < f.size - 1 && f[cursor] == "downloadsettings") { cursor++; continue }
                return cursor == f.size - 1
            }
            "wssettings", "httpupgradesettings", "masquesettings" -> return cursor == f.size - 1
            "tcpsettings", "rawsettings" -> return cursor + 3 == f.size && f[cursor] == "header" && f[cursor + 1] in setOf("request", "response")
            "hysteriasettings" -> return cursor + 2 == f.size && f[cursor] == "masquerade"
            else -> return false
        }
    }
    return false
}

private fun normalizeStreamSettingsAliases(map: JMap): Boolean {
    var changed = false
    fun move(from: String, to: String) {
        if (!map.containsKey(from)) return
        changed = true
        val v = map.remove(from)
        if (!map.containsKey(to)) map[to] = v
    }
    move("xHTTPSettings", "xhttpSettings")
    move("httpUpgradeSettings", "httpupgradeSettings")
    move("splitHTTPSettings", "splithttpSettings")
    val network = map["network"]
    if (network is String && network != network.lowercase()) { changed = true; map["network"] = network.lowercase() }
    return changed
}

/**
 * Port of `sanitizeXrayJson`. With [preserveStructure] false (typed generators)
 * nulls and empty containers are removed; with true the raw tree is copied and
 * only schema-owned compatibility edits are applied.
 */
fun sanitizeXrayJson(params: Any?, preserveStructure: Boolean = false): Any? {
    val result = sanitizeInner(params, preserveStructure, root = true, dnsFields = false, dictionaryData = false, path = emptyList())
    if (preserveStructure && result is MutableMap<*, *>) normalizeRawStreamFields(result.asJMap()!!)
    return result
}

private fun sanitizeInner(params: Any?, preserveStructure: Boolean, root: Boolean, dnsFields: Boolean, dictionaryData: Boolean, path: List<String>): Any? {
    if (params is Map<*, *>) {
        val source = LinkedHashMap<String, Any?>()
        params.forEach { (k, v) -> source[k.toString()] = v }
        if (!preserveStructure && !dictionaryData) {
            normalizeStreamSettingsAliases(source)
            source.remove("allowInsecure")
        }
        val map = LinkedHashMap<String, Any?>()
        source.forEach { (key, value) ->
            val childPath = path + key
            val s = sanitizeInner(
                value, preserveStructure, root = false,
                dnsFields = root && matchesField(key, "dns"),
                dictionaryData = dictionaryData || (dnsFields && matchesField(key, "hosts")) || isTransportHeaders(childPath) || isRoutingAttrs(childPath),
                path = childPath,
            )
            if (preserveStructure || s != null) map[key] = s
        }
        return if (!preserveStructure && map.isEmpty()) null else map
    }
    if (params is Iterable<*>) {
        val list = ArrayList<Any?>()
        for (v in params) {
            val s = sanitizeInner(v, preserveStructure, false, false, dictionaryData, path + "*")
            if (preserveStructure || s != null) list.add(s)
        }
        return if (!preserveStructure && list.isEmpty()) null else list
    }
    return params
}

private fun rawObjectField(obj: Map<String, Any?>, name: String): JMap? = readXraySchemaField(obj, name).asJMap()

private fun normalizeRawTls(tls: JMap?) {
    if (tls == null) return
    readXraySchemaField(tls, "allowInsecure")
    tls.keys.filter { matchesField(it, "allowinsecure") }.forEach { tls.remove(it) }
}

private fun normalizeRawStreamFields(config: JMap) {
    for (name in listOf("inbounds", "outbounds")) {
        val handlers = readXraySchemaField(config, name) as? Iterable<*> ?: continue
        for (h in handlers) {
            val handler = h.asJMap() ?: continue
            rawObjectField(handler, "streamSettings")?.let(::normalizeRawStream)
        }
    }
}

private fun normalizeRawStream(stream: JMap) {
    normalizeStreamSettingsAliases(stream)
    normalizeRawTls(rawObjectField(stream, "tlsSettings"))
    val mask = rawObjectField(stream, "finalmask")
    val udp = mask?.let { readXraySchemaField(it, "udp") }
    if (udp is Iterable<*>) {
        for (e in udp) {
            val entry = e.asJMap() ?: continue
            val type = readXraySchemaField(entry, "type") as? String ?: continue
            val settings = rawObjectField(entry, "settings") ?: continue
            when (type.lowercase()) {
                "realm" -> normalizeRawTls(rawObjectField(settings, "tlsConfig"))
                "xdns" -> (readXraySchemaField(settings, "resolvers") as? Iterable<*>)?.forEach { r ->
                    r.asJMap()?.let { normalizeRawTls(rawObjectField(it, "tlsConfig")) }
                }
            }
        }
    }
    val xhttp = rawObjectField(stream, "xhttpSettings") ?: rawObjectField(stream, "splithttpSettings") ?: return
    val extra = readXraySchemaField(xhttp, "extra")
    val hasExtra = xhttp.keys.any { matchesField(it, "extra") }
    val effective = if (hasExtra) extra.asJMap() else xhttp
    effective ?: return
    rawObjectField(effective, "downloadSettings")?.let(::normalizeRawStream)
}

/** Early structural checks for imported Xray configurations (XrayConfigValidator). */
object XrayConfigValidator {
    fun validate(config: Map<String, Any?>) {
        objectSection(config, "log")
        objectSection(config, "routing")
        inbounds(readXraySchemaField(config, "inbounds"))
        outbounds(readXraySchemaField(config, "outbounds"))
        geodata(config)
    }

    private fun objectSection(config: Map<String, Any?>, key: String) {
        val v = readXraySchemaField(config, key) ?: return
        if (v !is Map<*, *>) throw IllegalArgumentException("Xray config \"$key\" must be a JSON object")
    }

    private fun requiredString(section: Map<String, Any?>, key: String, name: String, i: Int) {
        val v = readXraySchemaField(section, key)
        if (v !is String || v.isEmpty()) throw IllegalArgumentException("Xray $name at index $i must contain \"$key\"")
    }

    private fun inbounds(value: Any?) {
        value ?: return
        val list = value as? List<*> ?: throw IllegalArgumentException("Xray config \"inbounds\" must be a JSON array")
        list.forEachIndexed { i, item ->
            val inbound = item.asJMap() ?: throw IllegalArgumentException("Xray inbound at index $i must be a JSON object")
            requiredString(inbound, "protocol", "inbound", i)
            val port = readXraySchemaField(inbound, "port")
            if (port != null && !validPort(port)) throw IllegalArgumentException("Xray inbound at index $i has invalid port")
        }
    }

    private fun outbounds(value: Any?) {
        val list = value as? List<*> ?: throw IllegalArgumentException("Xray config must contain an \"outbounds\" array")
        if (list.isEmpty()) throw IllegalArgumentException("Xray config must contain at least one outbound")
        list.forEachIndexed { i, item ->
            val outbound = item.asJMap() ?: throw IllegalArgumentException("Xray outbound at index $i must be a JSON object")
            requiredString(outbound, "protocol", "outbound", i)
            val stream = readXraySchemaField(outbound, "streamSettings")
            if (stream != null) {
                val s = stream.asJMap() ?: throw IllegalArgumentException("Xray outbound at index $i has invalid streamSettings")
                val network = readXraySchemaField(s, "network")
                if (network != null && network !is String) throw IllegalArgumentException("Xray outbound at index $i has invalid streamSettings.network")
            }
        }
    }

    private fun validPort(value: Any): Boolean {
        value.dartInt()?.let { return it in 0..65535 }
        if (value !is String) return false
        for (raw in value.split(',')) {
            val part = raw.trim()
            if (part.isEmpty()) continue
            if (part.startsWith("env:")) { if (part.length == 4) return false; continue }
            val limits = part.split('-')
            if (limits.size > 2) return false
            for (text in limits) {
                val syntax = if (limits.size == 1) Regex("^(0|[1-9][0-9]*)$") else Regex("^[0-9]+$")
                val n = text.toIntOrNull()
                if (!syntax.matches(text) || n == null || n > 65535) return false
            }
        }
        return true
    }

    private fun geodata(config: Map<String, Any?>) {
        val value = readXraySchemaField(config, "geodata") ?: return
        val g = value.asJMap() ?: throw IllegalArgumentException("Xray geodata must be a JSON object")
        val cron = readXraySchemaField(g, "cron")
        if (cron != null && cron !is String) throw IllegalArgumentException("Xray geodata cron must be a string")
        if (cron == "") throw IllegalArgumentException("Xray geodata cron must not be empty; omit it to disable scheduling")
        val outbound = readXraySchemaField(g, "outbound")
        if (outbound != null && outbound !is String) throw IllegalArgumentException("Xray geodata outbound must be a string")
        val rawAssets = readXraySchemaField(g, "assets")
        if (rawAssets != null && rawAssets !is List<*>) throw IllegalArgumentException("Xray geodata assets must be an array")
        val assets = rawAssets as? List<*> ?: emptyList<Any?>()
        val active = cron is String && cron.isNotEmpty()
        if (active && assets.size > 100) throw IllegalArgumentException("Xray geodata supports at most 100 assets")
        if (active) {
            val delay = constantDelayNanos(cron as String)
            if (delay != null && delay < java.math.BigInteger.valueOf(60_000_000_000L)) throw IllegalArgumentException("Xray geodata interval must be at least one minute")
        }
        assets.forEachIndexed { index, a ->
            val asset = a.asJMap() ?: throw IllegalArgumentException("Xray geodata asset at index $index must be an object")
            val url = readXraySchemaField(asset, "url") as? String
            val uri = url?.let { ShareUri.tryParse(it) }
            if (uri == null || uri.scheme != "https" || uri.host.isEmpty()) throw IllegalArgumentException("Xray geodata asset at index $index requires an HTTPS URL")
            val file = readXraySchemaField(asset, "file")
            if (file != null && file !is String) throw IllegalArgumentException("Xray geodata asset at index $index has an invalid file type")
            if (active && (file !is String || !file.lowercase().endsWith(".dat"))) throw IllegalArgumentException("Xray geodata asset at index $index requires a .dat file")
        }
    }

    private fun constantDelayNanos(cron: String): java.math.BigInteger? {
        if (!cron.startsWith("@every ")) return null
        var input = cron.substring(7)
        if (input.length > 256) return null
        var negative = false
        if (input.startsWith("-") || input.startsWith("+")) { negative = input.startsWith("-"); input = input.substring(1) }
        if (input == "0") return java.math.BigInteger.ZERO
        val pattern = Regex("([0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(ns|us|µs|μs|ms|s|m|h)")
        val scales = mapOf("ns" to 1L, "us" to 1000L, "µs" to 1000L, "μs" to 1000L, "ms" to 1_000_000L, "s" to 1_000_000_000L, "m" to 60_000_000_000L, "h" to 3_600_000_000_000L)
        var offset = 0
        var total = java.math.BigInteger.ZERO
        for (m in pattern.findAll(input)) {
            if (m.range.first != offset) return null
            val parts = m.groupValues[1].split('.')
            val scale = java.math.BigInteger.valueOf(scales.getValue(m.groupValues[2]))
            total += java.math.BigInteger(parts[0].ifEmpty { "0" }) * scale
            if (parts.size == 2 && parts[1].isNotEmpty()) total += java.math.BigInteger(parts[1]) * scale / java.math.BigInteger.TEN.pow(parts[1].length)
            offset = m.range.last + 1
        }
        val limit = java.math.BigInteger.ONE.shiftLeft(63) - (if (negative) java.math.BigInteger.ZERO else java.math.BigInteger.ONE)
        if (offset == 0 || offset != input.length || total > limit) return null
        return if (negative) total.negate() else total
    }
}
