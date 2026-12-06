package com.vpn13.vpn13_client.engine

class ProfileFormatException(message: String) : IllegalArgumentException(message) {
    override fun toString() = "FormatException: $message"
}

/** Parsed representation of an Aether share URI. */
data class AetherProfile(
    val source: String, val server: String, val port: Int, val name: String, val protocol: String, val scan: String,
    val ipVersion: String, val transport: String, val psiphon: String, val psiphonMode: String,
    val region: String?, val outer: String?, val inner: String?, val options: Map<String, String>,
) {
    val socksPort get() = 1819

    fun toNativeMap(): Map<String, Any?> = buildMap {
        put("source", source); put("server", server); put("port", port); put("name", name); put("protocol", protocol)
        put("scan", scan); put("ip", ipVersion); put("transport", transport); put("psiphon", psiphon); put("psiphon_mode", psiphonMode)
        region?.let { put("region", it) }; outer?.let { put("outer", it) }; inner?.let { put("inner", it) }; put("options", options)
    }

    companion object {
        private val protocols = setOf("masque", "wireguard", "wg", "wg-over-masque", "mim")
        private val scans = setOf("turbo", "balanced", "thorough", "verified", "ironclad")

        fun parse(input: String): AetherProfile {
            val source = input.trim()
            val uri = ShareUri.tryParse(source)
            if (uri == null || uri.scheme != "aether") throw ProfileFormatException("لینک Aether معتبر نیست.")
            val query = uri.queryParameters
            fun option(key: String, fallback: String) = query[key]?.trim()?.takeIf { it.isNotEmpty() }?.lowercase() ?: fallback
            fun endpoint(value: String?, label: String): String? {
                if (value.isNullOrBlank()) return null
                val e = ShareUri.tryParse("tcp://${value.trim()}")
                if (e == null || e.host.isEmpty() || e.port < 1 || e.port > 65535) throw ProfileFormatException("آدرس $label در لینک Aether معتبر نیست.")
                return "${e.host}:${e.port}"
            }
            val protocol = option("protocol", "masque")
            val scan = option("scan", "balanced")
            val ip = option("ip", "both")
            val transport = option("transport", "auto")
            val psiphon = option("psiphon", "off")
            val psiphonMode = option("psiphon_mode", "auto")
            val outer = endpoint(query["outer"], "outer")
            val inner = endpoint(query["inner"], "inner")
            val isMim = protocol == "mim"
            val usesOuter = isMim || protocol == "wg-over-masque"
            val server = if (usesOuter) outer?.substring(0, outer.lastIndexOf(':')) ?: "" else uri.host
            val port = if (usesOuter) outer?.substring(outer.lastIndexOf(':') + 1)?.toInt() ?: 0 else uri.port
            if (server.isEmpty() || port < 1 || port > 65535) throw ProfileFormatException("آدرس یا پورت سرور Aether معتبر نیست.")
            if (isMim && (outer == null || inner == null)) throw ProfileFormatException("برای پروتکل MIM باید هر دو آدرس outer و inner مشخص باشند.")
            if (isMim && outer == inner) throw ProfileFormatException("آدرس outer و inner در MIM باید متفاوت باشند.")
            if (protocol !in protocols) throw ProfileFormatException("پروتکل Aether پشتیبانی نمی‌شود: $protocol")
            if (scan !in scans) throw ProfileFormatException("حالت اسکن Aether معتبر نیست: $scan")
            if (ip !in setOf("both", "v4", "v6")) throw ProfileFormatException("نسخه IP در لینک Aether معتبر نیست.")
            if (transport !in setOf("auto", "h2", "h3")) throw ProfileFormatException("انتقال Aether معتبر نیست: $transport")
            if (psiphon !in setOf("off", "chain")) throw ProfileFormatException("حالت Psiphon معتبر نیست: $psiphon")
            if (psiphonMode !in setOf("auto", "cdn", "direct")) throw ProfileFormatException("روش Psiphon معتبر نیست: $psiphonMode")
            if (psiphon != "off" && protocol !in setOf("masque", "mim", "wg-over-masque")) throw ProfileFormatException("برای این حالت Psiphon، پروتکل MASQUE یا MIM لازم است.")
            val name = ShareUri.percentDecode(uri.fragment).trim()
            return AetherProfile(source, server, port, name.ifEmpty { "Aether" }, protocol, scan, ip, transport, psiphon, psiphonMode,
                query["region"]?.trim()?.ifEmpty { null }, outer, inner, query.toMap())
        }
    }
}

/** Converts supported profile inputs into a validated Xray-core configuration. */
object EngineRouter {
    private val shareScheme = Regex("^(vless|vmess|trojan|ss|socks|hysteria2|hy2)://", RegexOption.IGNORE_CASE)

    fun isAether(config: String) = config.trimStart().lowercase().startsWith("aether://")

    fun toXrayConfiguration(source: String, remoteDns: String = "1.1.1.1"): String {
        val value = source.trim()
        if (value.lowercase().startsWith("aether://")) return aetherConfiguration(remoteDns)
        if (shareScheme.containsMatchIn(value)) return enableTrafficStats(XrayProfileParser.parse(value).getFullConfiguration(), remoteDns)
        if (AmneziaWireGuardParser.looksLikeConfig(value)) {
            return enableTrafficStats(AmneziaWireGuardParser.toXrayConfiguration(value), remoteDns)
        }

        val decoded = JsonAny.tryDecode(value).asJMap() ?: throw ProfileFormatException("فرمت کانفیگ برای هسته Xray معتبر نیست.")
        val hasOutbounds = decoded["outbounds"] is List<*>
        val outbounds = if (hasOutbounds) (decoded["outbounds"] as List<*>).mapNotNull { it.asJMap() }
        else if (decoded.containsKey("type")) listOf(decoded) else emptyList()
        val xhttp = outbounds.firstOrNull(::isXhttpOutbound)
        if (xhttp != null && xhttp["protocol"] == null) return enableTrafficStats(xhttpOutboundToXray(xhttp), remoteDns)
        val input = when {
            hasOutbounds -> decoded
            decoded.containsKey("type") -> jmap("outbounds" to jlist(decoded))
            else -> throw ProfileFormatException("کانفیگ باید یک outbound یا پروفایل کامل sing-box باشد.")
        }
        return enableTrafficStats(XrayProfileParser.parse(JsonAny.encode(input)).getFullConfiguration(), remoteDns)
    }

    private fun aetherConfiguration(remoteDns: String): String {
        val config = jmap(
            "log" to jmap("loglevel" to "warning"),
            "inbounds" to jlist(
                jmap("tag" to "tun", "port" to 0, "protocol" to "tun", "settings" to jmap("name" to "VPN13", "mtu" to 1500)),
                jmap("tag" to "aether-upstream", "listen" to "127.0.0.1", "port" to 10808, "protocol" to "socks", "settings" to jmap("auth" to "noauth", "udp" to true)),
            ),
            "outbounds" to jlist(
                jmap("tag" to "aether-out", "protocol" to "socks", "settings" to jmap("servers" to jlist(jmap("address" to "127.0.0.1", "port" to 1819)))),
                jmap("tag" to "direct", "protocol" to "freedom"),
                jmap("tag" to "block", "protocol" to "blackhole"),
            ),
            "routing" to jmap("domainStrategy" to "AsIs", "rules" to jlist(
                jmap("type" to "field", "inboundTag" to jlist("aether-upstream"), "outboundTag" to "direct"),
                jmap("type" to "field", "inboundTag" to jlist("tun"), "outboundTag" to "aether-out"),
            )),
        )
        return enableTrafficStats(JsonAny.encode(config), remoteDns)
    }

    private fun xhttpOutboundToXray(outbound: JMap): String {
        val transport = outbound["transport"].asJMap() ?: jmap()
        val tls = outbound["tls"].asJMap() ?: jmap()
        val reality = tls["reality"].asJMap() ?: jmap()
        val utls = tls["utls"].asJMap() ?: jmap()
        val raw = outbound["server"]?.dartString()
        val server = if (raw != null && raw.startsWith("[") && raw.endsWith("]")) raw.substring(1, raw.length - 1) else raw
        val uuid = outbound["uuid"]?.dartString()
        val port = outbound["server_port"] as? Number
        if (server.isNullOrEmpty() || uuid.isNullOrEmpty() || port == null || port.toDouble() < 1 || port.toDouble() > 65535)
            throw ProfileFormatException("اطلاعات VLESS + XHTTP ناقص است.")
        val q = linkedMapOf("type" to "xhttp", "security" to if (reality["enabled"] == true) "reality" else if (tls["enabled"] == true) "tls" else "none")
        fun add(k: String, v: Any?) { val s = v?.dartString(); if (v != null && !s.isNullOrEmpty()) q[k] = s }
        add("sni", tls["server_name"])
        add("alpn", (tls["alpn"] as? List<*>)?.joinToString(",") { it.dartString() } ?: tls["alpn"])
        add("fp", utls["fingerprint"]); add("encryption", outbound["encryption"]); add("pbk", reality["public_key"])
        add("sid", reality["short_id"]); add("flow", outbound["flow"]); add("host", transport["host"])
        add("path", transport["path"]); add("mode", transport["mode"])
        if (transport["extra"] != null) q["extra"] = JsonAny.encode(transport["extra"])
        val host = if (server.contains(':')) "[$server]" else server
        val qs = q.entries.joinToString("&") { "${ShareUri.encodeQueryComponent(it.key)}=${ShareUri.encodeQueryComponent(it.value)}" }
        val fragment = outbound["tag"]?.dartString() ?: server
        val link = "vless://${ShareUri.encodeComponent(uuid)}@$host:${port.toInt()}?$qs#${ShareUri.encodeComponent(fragment)}"
        return XrayProfileParser.parse(link).getFullConfiguration()
    }

    private fun enableTrafficStats(source: String, remoteDns: String): String {
        val config = JsonAny.decode(source).asJMap() ?: throw ProfileFormatException("پیکربندی تولیدشده Xray معتبر نیست.")
        // AndroidLibXrayLite reads the VpnService fd only when a TUN inbound exists.
        val inbounds = (config["inbounds"] as? List<*>)?.toMutableList() ?: mutableListOf()
        inbounds.removeAll { it.asJMap()?.get("protocol") == "tun" }
        inbounds.add(0, jmap("tag" to "tun", "port" to 0, "protocol" to "tun", "settings" to jmap("name" to "VPN13", "mtu" to 1500)))
        config["inbounds"] = inbounds

        val outbounds = (config["outbounds"] as? List<*>)?.toMutableList() ?: mutableListOf()
        var proxyTag: String? = null
        for (item in outbounds) {
            val m = item.asJMap() ?: continue
            val tag = m["tag"]?.dartString()
            val protocol = m["protocol"]?.dartString()
            if (!tag.isNullOrEmpty() && protocol != "freedom" && protocol != "blackhole" && protocol != "dns") { proxyTag = tag; break }
        }
        if (proxyTag == null) proxyTag = outbounds.firstNotNullOfOrNull { it.asJMap()?.get("tag") as? String }

        val dnsEndpoint = if (remoteDns.contains(':') && !remoteDns.startsWith("[")) "[$remoteDns]" else remoteDns
        config["dns"] = jmap("servers" to jlist("tcp://$dnsEndpoint"), "queryStrategy" to "UseIP", "tag" to "vpn13-dns")
        outbounds.removeAll { val t = it.asJMap()?.get("tag"); t == "vpn13-dns-out" || t == "vpn13-dns-direct" }
        outbounds.add(jmap("tag" to "vpn13-dns-out", "protocol" to "dns",
            "settings" to jmap("rules" to jlist(jmap("action" to "hijack"), jmap("action" to "direct")))).also {
            if (proxyTag != null) it["streamSettings"] = jmap("sockopt" to jmap("dialerProxy" to proxyTag))
        })
        config["outbounds"] = outbounds

        val routing = config["routing"].asJMap() ?: jmap()
        val rules = (routing["rules"] as? List<*>)?.toMutableList() ?: mutableListOf()
        rules.removeAll { it.asJMap()?.get("ruleTag") == "VPN13 DNS interception" }
        rules.add(0, jmap("type" to "field", "ruleTag" to "VPN13 DNS interception", "inboundTag" to jlist("tun"),
            "network" to "tcp,udp", "port" to "53", "outboundTag" to "vpn13-dns-out"))
        routing["rules"] = rules
        config["routing"] = routing

        config["stats"] = config["stats"].asJMap() ?: jmap()
        val policy = config["policy"].asJMap() ?: jmap()
        val system = policy["system"].asJMap() ?: jmap()
        system["statsOutboundUplink"] = true
        system["statsOutboundDownlink"] = true
        policy["system"] = system
        config["policy"] = policy
        return JsonAny.encode(config)
    }

    private fun isXhttpOutbound(o: JMap): Boolean {
        val t = o["transport"].asJMap()
        if (t != null && t["type"]?.dartString()?.lowercase() == "xhttp") return true
        return o["streamSettings"].asJMap()?.get("network")?.dartString()?.lowercase() == "xhttp"
    }
}

/** Privacy-safe diagnostic lines (no addresses, credentials or links). */
object ConnectionDiagnostics {
    private val link = Regex("\\b[a-zA-Z][a-zA-Z0-9+.\\-]*://\\S+")
    private val jsonSecret = Regex("\"(password|pass|id|uuid|psk|key|publicKey|privateKey|secretKey|auth|shortId)\"\\s*:\\s*\"[^\"]*\"", RegexOption.IGNORE_CASE)
    private val bracketedIp = Regex("\\[[0-9a-fA-F:.%a-zA-Z]+\\]")
    private val ipv6 = Regex("\\b(?:[0-9a-fA-F]{1,4}:){2,7}(?::?[0-9a-fA-F]{1,4})?")
    private val ipv4 = Regex("\\b\\d{1,3}(?:\\.\\d{1,3}){3}\\b")
    private val token = Regex("(?=[A-Za-z0-9+/_\\-]*\\d)(?=[A-Za-z0-9+/_\\-]*[A-Za-z])[A-Za-z0-9+/_\\-]{16,}={0,2}")

    fun sanitize(text: Any?, maxLength: Int = 400): String {
        val v = (text ?: "").toString()
            .replace(link, "<link>")
            .replace(jsonSecret) { "\"${it.groupValues[1]}\":\"<redacted>\"" }
            .replace(bracketedIp, "<ip>").replace(ipv6, "<ip>").replace(ipv4, "<ip>")
            .replace(token, "<redacted>")
            .replace(Regex("[\r\n\t]+"), " ").trim()
        return if (v.length > maxLength) v.substring(0, maxLength) else v
    }

    fun describeProfile(source: String): String {
        val v = source.trim()
        val sep = v.indexOf("://")
        val scheme = if (AmneziaWireGuardParser.looksLikeConfig(v)) "amneziawg" else if (sep > 0) v.substring(0, sep).lowercase() else if (v.startsWith("{")) "json" else "unknown"
        return "scheme=$scheme length=${v.length}"
    }

    fun describeXrayConfig(config: String): String = try {
        val decoded = JsonAny.decode(config).asJMap() ?: return "config=invalid"
        val outbounds = decoded["outbounds"] as? List<*>
        val proxy = outbounds?.firstOrNull().asJMap()
        if (proxy == null) "outbounds=none" else {
            val parts = mutableListOf("protocol=${proxy["protocol"].dartString()}")
            val settings = proxy["settings"].asJMap()
            var server: JMap? = null
            if (settings != null) {
                for (k in listOf("servers", "vnext")) { val l = settings[k] as? List<*>; val f = l?.firstOrNull().asJMap(); if (f != null) { server = f; break } }
                if (server == null && settings["address"] != null) server = settings
            }
            server?.let { s ->
                (s["method"] as? String)?.takeIf { it.isNotEmpty() }?.let { parts += "method=$it" }
                parts += "host=${addressKind(s["address"]?.dartString() ?: "")}"
                val port = s["port"].dartInt()
                parts += "port_valid=${port != null && port in 1..65535}"
            }
            proxy["streamSettings"].asJMap()?.let { st ->
                parts += "network=${st["network"]?.dartString() ?: "tcp"}"
                val sec = st["security"] as? String
                parts += "security=${if (!sec.isNullOrEmpty()) sec else "none"}"
            }
            parts.joinToString(" ")
        }
    } catch (_: Exception) {
        "config=invalid"
    }

    fun addressKind(address: String): String {
        val v = address.trim()
        if (v.isEmpty()) return "empty"
        if (v.startsWith("[") && v.endsWith("]")) return "ipv6-bracketed"
        if (ShareUri.isIpv4Literal(v)) return "ipv4"
        if (ShareUri.isIpv6Literal(v)) return "ipv6"
        return "domain"
    }
}
