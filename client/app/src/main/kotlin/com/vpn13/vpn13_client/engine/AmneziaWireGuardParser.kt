package com.vpn13.vpn13_client.engine

/**
 * Converts an AmneziaWG .conf into Xray's native WireGuard outbound.
 *
 * Xray implements standard WireGuard, not AmneziaWG's transport obfuscation.
 * This adapter therefore accepts only profiles whose shared transport
 * mutations are disabled (S1-S4 = 0, H1-H4 = the standard 1..4 values).
 * Client-only CPS/junk packets (I1-I5, Jc/Jmin/Jmax) may safely be omitted.
 */
object AmneziaWireGuardParser {
    private val standardHeaders = mapOf("h1" to "1", "h2" to "2", "h3" to "3", "h4" to "4")
    private val sharedPadding = setOf("s1", "s2", "s3", "s4")
    private val clientOnlyFields = setOf("jc", "jmin", "jmax", "i1", "i2", "i3", "i4", "i5",
        "rekeyaftertime", "rekeytimeout", "rejectaftertime", "keepalivetimeout", "maxhandshakeattempts")

    fun looksLikeConfig(source: String): Boolean {
        val normalized = source.removePrefix("\uFEFF").trimStart()
        return normalized.startsWith("[Interface]", ignoreCase = true) ||
            Regex("(?im)^\\s*\\[Interface]\\s*$").containsMatchIn(normalized)
    }

    fun toXrayConfiguration(source: String): String {
        val sections = parseSections(source)
        val interfaceSections = sections.filter { it.first == "interface" }
        if (interfaceSections.size != 1) throw ProfileFormatException("کانفیگ باید دقیقاً یک بخش [Interface] داشته باشد.")
        val iface = interfaceSections.single().second
        val peers = sections.filter { it.first == "peer" }.map { it.second }
        if (peers.isEmpty()) throw ProfileFormatException("حداقل یک بخش [Peer] لازم است.")

        val privateKey = iface["privatekey"]?.trim().orEmpty()
        if (privateKey.isEmpty()) throw ProfileFormatException("PrivateKey در بخش [Interface] وجود ندارد.")
        val addresses = splitList(iface["address"])
        if (addresses.isEmpty()) throw ProfileFormatException("Address در بخش [Interface] وجود ندارد.")

        validateCompatibility(iface)
        val mtuValue = iface["mtu"]?.trim()
        val mtu = mtuValue?.toIntOrNull()
        if (mtuValue != null && (mtu == null || mtu !in 576..9000))
            throw ProfileFormatException("مقدار MTU معتبر نیست.")

        val peerConfigs = peers.mapIndexed { index, peer ->
            val unknownPeerKey = peer.keys.firstOrNull { it !in setOf("publickey", "presharedkey", "endpoint", "allowedips", "persistentkeepalive") }
            if (unknownPeerKey != null) throw ProfileFormatException("پارامتر ناشناخته در Peer شماره ${index + 1}: $unknownPeerKey")
            val publicKey = peer["publickey"]?.trim().orEmpty()
            val endpoint = peer["endpoint"]?.trim().orEmpty()
            if (publicKey.isEmpty()) throw ProfileFormatException("PublicKey در بخش Peer شماره ${index + 1} وجود ندارد.")
            validateEndpoint(endpoint, index)
            val allowed = splitList(peer["allowedips"])
            val keepAliveValue = peer["persistentkeepalive"]?.trim()
            val keepAlive = keepAliveValue?.takeUnless { it.equals("off", ignoreCase = true) }?.toIntOrNull()
            if (keepAliveValue != null && !keepAliveValue.equals("off", ignoreCase = true) &&
                (keepAlive == null || keepAlive !in 0..65535))
                throw ProfileFormatException("PersistentKeepalive در Peer شماره ${index + 1} معتبر نیست.")
            jmap("publicKey" to publicKey, "endpoint" to endpoint).apply {
                peer["presharedkey"]?.trim()?.takeIf { it.isNotEmpty() }?.let { put("preSharedKey", it) }
                if (allowed.isNotEmpty()) put("allowedIPs", allowed.toMutableList())
                keepAlive?.takeIf { it > 0 }?.let { put("keepAlive", it) }
            }
        }

        val settings = jmap(
            "secretKey" to privateKey,
            "address" to addresses.map(::withHostPrefix),
            "peers" to peerConfigs,
        )
        mtu?.let { settings["mtu"] = it }
        val dns = splitList(iface["dns"])
        if (dns.isNotEmpty()) settings["remoteDNS"] = dns.toMutableList()

        val config = jmap(
            "remarks" to "AmneziaWG",
            "log" to jmap("loglevel" to "error"),
            "inbounds" to jlist(jmap(
                "tag" to "in_proxy", "listen" to "127.0.0.1", "port" to 10807, "protocol" to "socks",
                "settings" to jmap("auth" to "noauth", "udp" to true, "userLevel" to 8),
                "sniffing" to jmap("enabled" to true, "destOverride" to jlist("http", "tls", "quic"), "metadataOnly" to false),
            )),
            "outbounds" to jlist(
                jmap("tag" to "proxy", "protocol" to "wireguard", "settings" to settings),
                jmap("tag" to "direct", "protocol" to "freedom", "settings" to jmap("domainStrategy" to "AsIs")),
                jmap("tag" to "blackhole", "protocol" to "blackhole", "settings" to jmap()),
            ),
            "routing" to jmap("domainStrategy" to "AsIs", "rules" to jlist(), "balancers" to jlist()),
        )
        return JsonAny.encode(config)
    }

    private fun validateCompatibility(iface: Map<String, String>) {
        for (key in sharedPadding) {
            val value = iface[key]?.trim()?.takeIf { it.isNotEmpty() } ?: "0"
            if (value != "0") {
                throw ProfileFormatException("این پروفایل AmneziaWG دارای ${key.uppercase()} فعال است؛ هسته فعلی VPN13 فقط حالت سازگار با WireGuard استاندارد را می‌پذیرد.")
            }
        }
        for ((key, expected) in standardHeaders) {
            val value = iface[key]?.trim()?.takeIf { it.isNotEmpty() } ?: expected
            if (value != expected) {
                throw ProfileFormatException("مقدار سفارشی $key به مبهم‌سازی اختصاصی AmneziaWG نیاز دارد و در این نسخه پشتیبانی نمی‌شود.")
            }
        }
        if (!iface["headerprotectionkey"].isNullOrBlank()) {
            throw ProfileFormatException("HeaderProtectionKey در این نسخه پشتیبانی نمی‌شود.")
        }
        val padding = iface["contentpaddingaddition"]?.trim()?.lowercase()
        if (!padding.isNullOrEmpty() && padding !in setOf("0", "0-0", "off")) {
            throw ProfileFormatException("ContentPaddingAddition در این نسخه پشتیبانی نمی‌شود.")
        }
        if (iface["randomtrailers"]?.trim()?.equals("on", ignoreCase = true) == true) {
            throw ProfileFormatException("RandomTrailers در این نسخه پشتیبانی نمی‌شود.")
        }
        if (iface["disablecookies"]?.trim()?.equals("on", ignoreCase = true) == true) {
            throw ProfileFormatException("DisableCookies در این نسخه پشتیبانی نمی‌شود.")
        }
        val known = setOf("privatekey", "address", "dns", "mtu", "listenport", "table", "saveconfig",
            "excludedapplications", "includedapplications") + sharedPadding + standardHeaders.keys +
            clientOnlyFields + setOf("headerprotectionkey", "contentpaddingaddition", "randomtrailers", "disablecookies")
        val unknown = iface.keys.firstOrNull { it !in known }
        if (unknown != null) throw ProfileFormatException("پارامتر AmneziaWG ناشناخته است: $unknown")
    }

    private fun parseSections(source: String): List<Pair<String, Map<String, String>>> {
        val result = mutableListOf<Pair<String, Map<String, String>>>()
        var sectionName: String? = null
        var current = linkedMapOf<String, String>()
        fun flush() {
            val name = sectionName ?: return
            result += name to current.toMap()
            current = linkedMapOf()
        }
        source.removePrefix("\uFEFF").lineSequence().forEachIndexed { index, raw ->
            val line = raw.substringBefore('#').trim()
            if (line.isEmpty()) return@forEachIndexed
            if (line.startsWith("[") && line.endsWith("]")) {
                flush()
                sectionName = when (line.substring(1, line.length - 1).trim().lowercase()) {
                    "interface" -> "interface"
                    "peer" -> "peer"
                    else -> throw ProfileFormatException("بخش ناشناخته در خط ${index + 1}.")
                }
                return@forEachIndexed
            }
            val name = sectionName ?: throw ProfileFormatException("پارامتر خارج از بخش در خط ${index + 1}.")
            val split = line.indexOf('=')
            if (split <= 0) throw ProfileFormatException("ساختار خط ${index + 1} معتبر نیست.")
            val key = line.substring(0, split).trim().lowercase()
            val value = line.substring(split + 1).trim()
            if (key.isEmpty() || value.isEmpty()) throw ProfileFormatException("مقدار خط ${index + 1} خالی است.")
            if (current.put(key, value) != null) throw ProfileFormatException("پارامتر تکراری در خط ${index + 1}: $key")
        }
        flush()
        return result
    }

    private fun splitList(value: String?): List<String> =
        value?.split(',')?.map { it.trim() }?.filter { it.isNotEmpty() } ?: emptyList()

    private fun withHostPrefix(value: String): String {
        if (value.contains('/')) return value
        return if (value.contains(':')) "$value/128" else "$value/32"
    }

    private fun validateEndpoint(value: String, peerIndex: Int) {
        val portText: String
        val host: String
        if (value.startsWith("[")) {
            val close = value.indexOf(']')
            if (close <= 1 || close + 1 >= value.length || value[close + 1] != ':')
                throw ProfileFormatException("Endpoint در Peer شماره ${peerIndex + 1} معتبر نیست.")
            host = value.substring(1, close)
            portText = value.substring(close + 2)
        } else {
            val colon = value.lastIndexOf(':')
            if (colon <= 0) throw ProfileFormatException("Endpoint در Peer شماره ${peerIndex + 1} معتبر نیست.")
            host = value.substring(0, colon)
            portText = value.substring(colon + 1)
        }
        val port = portText.toIntOrNull()
        if (host.isBlank() || port == null || port !in 1..65535)
            throw ProfileFormatException("Endpoint در Peer شماره ${peerIndex + 1} معتبر نیست.")
    }
}
