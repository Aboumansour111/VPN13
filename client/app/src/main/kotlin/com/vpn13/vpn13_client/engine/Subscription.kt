package com.vpn13.vpn13_client.engine

/** Offline importer for link lists, Xray JSON, sing-box JSON and Clash YAML. */
object SubscriptionParser {
    private val schemes = setOf("vmess", "vless", "trojan", "ss", "socks", "hysteria2", "hy2")

    fun parseMany(input: String, parseUrl: (String) -> ProfileUrl, parseJson: (String) -> ProfileUrl): List<ProfileUrl> {
        val trimmed = input.trim()
        if (trimmed.isEmpty()) throw IllegalArgumentException("subscription is empty")
        parseJsonPayload(trimmed, parseUrl, parseJson).takeIf { it.isNotEmpty() }?.let { return it }
        parseShareLines(trimmed, parseUrl).takeIf { it.isNotEmpty() }?.let { return it }
        val decoded = decodeBase64Subscription(trimmed)
        if (decoded != null && decoded.trim() != trimmed) {
            parseJsonPayload(decoded.trim(), parseUrl, parseJson).takeIf { it.isNotEmpty() }?.let { return it }
            parseShareLines(decoded, parseUrl).takeIf { it.isNotEmpty() }?.let { return it }
            parseClashYaml(decoded, parseUrl, parseJson).takeIf { it.isNotEmpty() }?.let { return it }
        }
        parseClashYaml(trimmed, parseUrl, parseJson).takeIf { it.isNotEmpty() }?.let { return it }
        throw IllegalArgumentException("subscription is invalid or unsupported")
    }

    private fun parseJsonPayload(input: String, parseUrl: (String) -> ProfileUrl, parseJson: (String) -> ProfileUrl): List<ProfileUrl> {
        val decoded = try { decodeXrayJson(input) } catch (_: Exception) { return emptyList() }
        decoded.asJMap()?.let { map ->
            if (isXrayConfig(map)) return listOf(parseJson(JsonAny.encode(map)))
            if (isSingBoxConfig(map)) return parseSingBox(map, parseUrl, parseJson)
            return emptyList()
        }
        val list = decoded as? List<*> ?: return emptyList()
        val configs = ArrayList<ProfileUrl>()
        for (i in list) {
            val item = i.asJMap() ?: continue
            if (isXrayConfig(item)) configs += parseJson(JsonAny.encode(item))
            else if (item["type"] is String) {
                val link = linkFromSingBox(item)
                if (link != null) configs += parseUrl(link)
                else xrayFromSingBox(item)?.let { configs += parseJson(JsonAny.encode(it)) }
            }
        }
        return configs
    }

    private fun isXrayConfig(config: JMap) = config.entries.filter { foldXraySchemaField(it.key) == "outbounds" }.any { e ->
        (e.value as? List<*>)?.any { o -> o.asJMap()?.entries?.any { f -> foldXraySchemaField(f.key) == "protocol" && f.value is String } == true } == true
    }

    private fun isSingBoxConfig(config: JMap) = (config["outbounds"] as? List<*>)?.any { it.asJMap()?.get("type") is String } == true

    private fun parseSingBox(config: JMap, parseUrl: (String) -> ProfileUrl, parseJson: (String) -> ProfileUrl): List<ProfileUrl> {
        val outbounds = config["outbounds"] as? List<*> ?: return emptyList()
        val parsed = ArrayList<ProfileUrl>()
        for (o in outbounds) {
            val outbound = o.asJMap() ?: continue
            val link = linkFromSingBox(outbound)
            if (link != null) { parsed += parseUrl(link); continue }
            xrayFromSingBox(outbound)?.let { parsed += parseJson(JsonAny.encode(it)) }
        }
        return parsed
    }

    private fun parseShareLines(input: String, parseUrl: (String) -> ProfileUrl): List<ProfileUrl> =
        input.split(Regex("[\r\n]+")).map { it.trim() }
            .filter { it.isNotEmpty() && !it.startsWith("#") && it.split("://").first().lowercase() in schemes }
            .map(parseUrl)

    private fun decodeBase64Subscription(input: String): String? {
        var n = input.replace(Regex("\\s+"), "").replace('-', '+').replace('_', '/')
        if (n.length % 4 > 0) n += "=".repeat(4 - n.length % 4)
        return dartBase64Utf8(n)
    }

    private fun parseClashYaml(input: String, parseUrl: (String) -> ProfileUrl, parseJson: (String) -> ProfileUrl): List<ProfileUrl> {
        val root = try { normalizeYaml(org.yaml.snakeyaml.Yaml().load<Any?>(input)) } catch (_: Throwable) { null }
        val proxies = root.asJMap()?.get("proxies") as? List<*> ?: return emptyList()
        val parsed = ArrayList<ProfileUrl>()
        for (p in proxies) {
            val proxy = p.asJMap() ?: continue
            val link = linkFromClash(proxy)
            if (link != null) { parsed += parseUrl(link); continue }
            xrayFromClash(proxy)?.let { parsed += parseJson(JsonAny.encode(it)) }
        }
        return parsed
    }

    private fun normalizeYaml(value: Any?): Any? = when (value) {
        is Map<*, *> -> LinkedHashMap<String, Any?>().also { m -> value.forEach { (k, v) -> m[k.toString()] = normalizeYaml(v) } }
        is List<*> -> value.mapTo(ArrayList()) { normalizeYaml(it) }
        is Int -> value.toLong()
        else -> value
    }

    private fun linkFromClash(p: JMap): String? = when (str(p, "type")?.lowercase()) {
        "vless" -> vlessFromClash(p)
        "vmess" -> vmessFromClash(p)
        "trojan" -> trojanFromFields(str(p, "server"), int(p, "port"), str(p, "password"), str(p, "name"), str(p, "network") ?: "tcp",
            if (bool(p, "tls") == false) "none" else "tls", str(p, "sni") ?: str(p, "servername"), strOrList(p["alpn"]),
            transportHost(str(p, "network") ?: "tcp", p), transportPath(str(p, "network") ?: "tcp", p), grpcServiceName(p))
        "ss", "shadowsocks" -> shadowsocksFromMap(p)
        "socks", "socks5" -> socksFromMap(p)
        else -> null
    }

    private fun xrayFromClash(p: JMap): JMap? = when (str(p, "type")?.lowercase()) {
        "http", "https" -> httpConfig(str(p, "name"), str(p, "server"), int(p, "port"), str(p, "username") ?: str(p, "user"),
            str(p, "password") ?: str(p, "pass"), stringMap(p["headers"]) ?: stringMap(map(httpProxyOptions(p), "headers")),
            str(p, "path") ?: str(httpProxyOptions(p), "path"),
            str(p, "type")?.lowercase() == "https" || bool(p, "tls") == true, str(p, "sni") ?: str(p, "servername"),
            strOrList(p["alpn"]), str(p, "client-fingerprint"),
            firstString(p, "pcs", "pinned-peer-cert-sha256", "pinnedPeerCertSha256"), firstString(p, "vcn", "verify-peer-cert-by-name", "verifyPeerCertByName"))
        "wireguard" -> wireGuardFromClash(p)
        "hysteria2", "hy2" -> hysteria2Config(str(p, "name"), str(p, "server"), int(p, "port"), str(p, "password") ?: str(p, "auth"),
            str(p, "sni") ?: str(p, "servername"), strOrList(p["alpn"]), str(p, "client-fingerprint"),
            firstString(p, "pcs", "pinned-peer-cert-sha256", "pinnedPeerCertSha256"), firstString(p, "vcn", "verify-peer-cert-by-name", "verifyPeerCertByName"),
            int(p, "udp-idle-timeout"))
        else -> null
    }

    private fun linkFromSingBox(o: JMap): String? = when (str(o, "type")?.lowercase()) {
        "vless" -> vlessFromSingBox(o)
        "vmess" -> vmessFromSingBox(o)
        "trojan" -> {
            val transport = map(o, "transport"); val tls = map(o, "tls")
            trojanFromFields(str(o, "server"), int(o, "server_port"), str(o, "password"), str(o, "tag"), singBoxTransportType(transport),
                if (bool(tls, "enabled") == true) "tls" else "none", str(tls, "server_name"), strOrList(tls?.get("alpn")),
                singBoxHost(transport), singBoxPath(transport), str(transport, "service_name"))
        }
        "shadowsocks" -> shadowsocksFromMap(o)
        "socks" -> socksFromMap(o)
        else -> null
    }

    private fun xrayFromSingBox(o: JMap): JMap? {
        val tls = map(o, "tls")
        return when (str(o, "type")?.lowercase()) {
            "http" -> httpConfig(str(o, "tag"), str(o, "server"), int(o, "server_port"), str(o, "username") ?: str(o, "user"),
                str(o, "password") ?: str(o, "pass"), stringMap(o["headers"]), str(o, "path"), bool(tls, "enabled") == true,
                str(tls, "server_name"), strOrList(tls?.get("alpn")), str(map(tls, "utls"), "fingerprint"),
                firstString(tls ?: jmap(), "pcs", "pinned_peer_cert_sha256", "pinnedPeerCertSha256"),
                firstString(tls ?: jmap(), "vcn", "verify_peer_cert_by_name", "verifyPeerCertByName"))
            "wireguard" -> wireGuardFromSingBox(o)
            "hysteria2" -> hysteria2Config(str(o, "tag"), str(o, "server"), int(o, "server_port"), str(o, "password") ?: str(o, "auth"),
                str(tls, "server_name"), strOrList(tls?.get("alpn")), str(map(tls, "utls"), "fingerprint"),
                firstString(tls ?: jmap(), "pcs", "pinned_peer_cert_sha256", "pinnedPeerCertSha256"),
                firstString(tls ?: jmap(), "vcn", "verify_peer_cert_by_name", "verifyPeerCertByName"), int(o, "udp_idle_timeout"))
            else -> null
        }
    }

    private fun tlsMap(sni: String?, server: String, alpn: String?, fp: String?, pcs: String?, vcn: String?) = jmap("serverName" to (sni ?: server)).apply {
        if (alpn != null) put("alpn", alpn.split(",").toMutableList())
        if (fp != null) put("fingerprint", fp)
        if (pcs != null) put("pinnedPeerCertSha256", pcs)
        if (vcn != null) put("verifyPeerCertByName", vcn)
    }

    private fun httpConfig(remark: String?, server: String?, port: Int?, username: String?, password: String?, headers: JMap?, path: String?,
                           useTls: Boolean, sni: String?, alpn: String?, fp: String?, pcs: String?, vcn: String?): JMap? {
        if (server == null || port == null || !path.isNullOrEmpty()) return null
        val settings = jmap("address" to server, "port" to port).apply {
            if (username != null) put("user", username)
            if (password != null) put("pass", password)
            if (!headers.isNullOrEmpty()) put("headers", headers)
        }
        val outbound = jmap("tag" to "proxy", "protocol" to "http", "settings" to settings)
        if (useTls) outbound["streamSettings"] = jmap("network" to "raw", "security" to "tls", "tlsSettings" to tlsMap(sni, server, alpn, fp, pcs, vcn))
        return fullXrayConfig(remark ?: server, outbound)
    }

    private fun wireGuardFromClash(p: JMap): JMap? {
        val server = str(p, "server"); val port = int(p, "port")
        val secret = firstString(p, "private-key", "private_key", "secret-key", "secretKey")
        val pub = firstString(p, "public-key", "public_key", "peer-public-key", "peer_public_key")
        if (server == null || port == null || secret == null || pub == null) return null
        val addresses = ((listOfStrings(p["local-address"]) ?: listOfStrings(p["local_address"]) ?: listOfStrings(p["address"])).orEmpty() +
            listOfNotNull(str(p, "ip"), str(p, "ipv6"))).ifEmpty { null }
        val settings = wireGuardSettings(secret, addresses,
            wireGuardPeer("$server:$port", pub, firstString(p, "pre-shared-key", "pre_shared_key", "preshared-key", "preshared_key"),
                firstInt(p, "keepalive", "keep-alive", "persistent-keepalive", "persistent_keepalive"),
                listOfStrings(p["allowed-ips"]) ?: listOfStrings(p["allowed_ips"])),
            int(p, "mtu"), int(p, "workers"), reservedToBase64(p["reserved"]),
            domainStrategy(str(p, "domain-strategy") ?: str(p, "domain_strategy")), bool(p, "no-kernel-tun") ?: bool(p, "no_kernel_tun"))
        return fullXrayConfig(str(p, "name") ?: server, jmap("tag" to "proxy", "protocol" to "wireguard", "settings" to settings))
    }

    private fun wireGuardFromSingBox(o: JMap): JMap? {
        val server = str(o, "server"); val port = int(o, "server_port")
        val secret = str(o, "private_key"); val pub = str(o, "peer_public_key")
        if (server == null || port == null || secret == null || pub == null) return null
        val settings = wireGuardSettings(secret, listOfStrings(o["local_address"]) ?: listOfStrings(o["address"]),
            wireGuardPeer("$server:$port", pub, str(o, "pre_shared_key"), firstInt(o, "persistent_keepalive_interval", "keep_alive", "keepalive"),
                listOfStrings(o["allowed_ips"])),
            int(o, "mtu"), int(o, "workers"), reservedToBase64(o["reserved"]), domainStrategy(str(o, "domain_strategy")), bool(o, "no_kernel_tun"))
        return fullXrayConfig(str(o, "tag") ?: server, jmap("tag" to "proxy", "protocol" to "wireguard", "settings" to settings))
    }

    private fun hysteria2Config(remark: String?, server: String?, port: Int?, auth: String?, sni: String?, alpn: String?, fp: String?,
                                pcs: String?, vcn: String?, udpIdle: Int?): JMap? {
        if (server == null || port == null || auth == null) return null
        val hy = jmap("version" to 2, "auth" to auth).apply { if (udpIdle != null) put("udpIdleTimeout", udpIdle) }
        return fullXrayConfig(remark ?: server, jmap(
            "tag" to "proxy", "protocol" to "hysteria",
            "settings" to jmap("version" to 2, "address" to server, "port" to port),
            "streamSettings" to jmap("network" to "hysteria", "security" to "tls", "tlsSettings" to tlsMap(sni, server, alpn, fp, pcs, vcn), "hysteriaSettings" to hy),
        ))
    }

    private fun vlessFromClash(p: JMap): String? {
        val server = str(p, "server") ?: return null; val port = int(p, "port") ?: return null; val uuid = str(p, "uuid") ?: return null
        val network = str(p, "network") ?: "tcp"
        val reality = map(p, "reality-opts") ?: map(p, "reality_opts")
        val q = linkedMapOf("type" to network, "security" to (if (reality != null) "reality" else if (bool(p, "tls") == true) "tls" else str(p, "security") ?: "none"))
        add(q, "flow", str(p, "flow")); add(q, "encryption", str(p, "encryption"))
        add(q, "sni", str(p, "servername") ?: str(p, "sni")); add(q, "fp", str(p, "client-fingerprint"))
        if (reality != null) {
            add(q, "pbk", str(reality, "public-key") ?: str(reality, "public_key"))
            add(q, "sid", str(reality, "short-id") ?: str(reality, "short_id"))
            add(q, "spx", str(reality, "spider-x") ?: str(reality, "spider_x"))
        }
        add(q, "host", transportHost(network, p)); add(q, "path", transportPath(network, p)); add(q, "serviceName", grpcServiceName(p))
        add(q, "mode", str(map(p, "xhttp-opts"), "mode"))
        if (network == "httpupgrade") add(q, "extra", extraWithHeaders(headersWithoutHost(stringMap(map(httpUpgradeOptions(p), "headers")))))
        return uriWithUserInfo("vless", uuid, server, port, q, str(p, "name") ?: server)
    }

    private fun vlessFromSingBox(o: JMap): String? {
        val server = str(o, "server") ?: return null; val port = int(o, "server_port") ?: return null; val uuid = str(o, "uuid") ?: return null
        val transport = map(o, "transport"); val tls = map(o, "tls"); val reality = map(tls, "reality")
        val network = singBoxTransportType(transport)
        val q = linkedMapOf("type" to network, "security" to (if (bool(reality, "enabled") == true) "reality" else if (bool(tls, "enabled") == true) "tls" else "none"))
        add(q, "flow", str(o, "flow")); add(q, "encryption", str(o, "encryption")); add(q, "sni", str(tls, "server_name"))
        add(q, "alpn", strOrList(tls?.get("alpn"))); add(q, "fp", str(map(tls, "utls"), "fingerprint"))
        if (reality != null) { add(q, "pbk", str(reality, "public_key")); add(q, "sid", str(reality, "short_id")) }
        add(q, "host", singBoxHost(transport)); add(q, "path", singBoxPath(transport)); add(q, "serviceName", str(transport, "service_name"))
        if (network == "xhttp") add(q, "mode", str(transport, "mode"))
        if (network == "httpupgrade") add(q, "extra", extraWithHeaders(headersWithoutHost(stringMap(map(transport, "headers")))))
        return uriWithUserInfo("vless", uuid, server, port, q, str(o, "tag") ?: server)
    }

    private fun vmessLink(config: JMap) = "vmess://" + base64Encode(JsonAny.encode(config).toByteArray(Charsets.UTF_8))

    private fun vmessFromClash(p: JMap): String? {
        val server = str(p, "server") ?: return null; val port = int(p, "port") ?: return null; val uuid = str(p, "uuid") ?: return null
        val network = str(p, "network") ?: "tcp"
        return vmessLink(jmap("v" to "2", "ps" to (str(p, "name") ?: server), "add" to server, "port" to port.toString(), "id" to uuid,
            "aid" to (int(p, "alterId") ?: int(p, "alter-id") ?: 0).toString(), "scy" to (str(p, "cipher") ?: "auto"), "net" to network,
            "type" to (str(p, "headerType") ?: "none"), "host" to (transportHost(network, p) ?: ""), "path" to (transportPath(network, p) ?: ""),
            "tls" to (if (bool(p, "tls") == true) "tls" else ""), "sni" to (str(p, "servername") ?: str(p, "sni") ?: ""),
            "fp" to (str(p, "client-fingerprint") ?: ""), "alpn" to (strOrList(p["alpn"]) ?: "")))
    }

    private fun vmessFromSingBox(o: JMap): String? {
        val server = str(o, "server") ?: return null; val port = int(o, "server_port") ?: return null; val uuid = str(o, "uuid") ?: return null
        val transport = map(o, "transport"); val tls = map(o, "tls")
        return vmessLink(jmap("v" to "2", "ps" to (str(o, "tag") ?: server), "add" to server, "port" to port.toString(), "id" to uuid,
            "aid" to (int(o, "alter_id") ?: 0).toString(), "scy" to (str(o, "security") ?: "auto"), "net" to singBoxTransportType(transport),
            "type" to "none", "host" to (singBoxHost(transport) ?: ""), "path" to (singBoxPath(transport) ?: ""),
            "tls" to (if (bool(tls, "enabled") == true) "tls" else ""), "sni" to (str(tls, "server_name") ?: ""),
            "fp" to (str(map(tls, "utls"), "fingerprint") ?: ""), "alpn" to (strOrList(tls?.get("alpn")) ?: "")))
    }

    private fun trojanFromFields(server: String?, port: Int?, password: String?, remark: String?, network: String, security: String,
                                 sni: String?, alpn: String?, host: String?, path: String?, serviceName: String?): String? {
        if (server == null || port == null || password == null) return null
        val q = linkedMapOf("type" to network, "security" to security)
        add(q, "sni", sni); add(q, "alpn", alpn); add(q, "host", host); add(q, "path", path); add(q, "serviceName", serviceName)
        return uriWithUserInfo("trojan", password, server, port, q, remark ?: server)
    }

    private fun shadowsocksFromMap(s: JMap): String? {
        val server = str(s, "server") ?: return null
        val port = int(s, "server_port") ?: int(s, "port") ?: return null
        val method = str(s, "method") ?: str(s, "cipher") ?: return null
        val password = str(s, "password") ?: return null
        return uriWithUserInfo("ss", base64Encode("$method:$password".toByteArray()), server, port, emptyMap(), str(s, "tag") ?: str(s, "name") ?: server)
    }

    private fun socksFromMap(s: JMap): String? {
        val server = str(s, "server") ?: return null
        val port = int(s, "server_port") ?: int(s, "port") ?: return null
        val username = str(s, "username")
        val info = if (username == null) "" else base64Encode("$username:${str(s, "password") ?: ""}".toByteArray())
        return uriWithUserInfo("socks", info, server, port, emptyMap(), str(s, "tag") ?: str(s, "name") ?: server)
    }

    private fun transportHost(network: String, p: JMap): String? = when (network) {
        "ws" -> map(map(p, "ws-opts"), "headers").let { str(it, "Host") ?: str(it, "host") }
        "xhttp" -> str(map(p, "xhttp-opts"), "host") ?: str(map(p, "xhttp_opts"), "host")
        "httpupgrade" -> { val h = stringMap(map(httpUpgradeOptions(p), "headers")); str(httpUpgradeOptions(p), "host") ?: str(h, "Host") ?: str(h, "host") }
        "grpc" -> str(p, "servername") ?: str(p, "sni")
        else -> str(p, "host")
    }

    private fun transportPath(network: String, p: JMap): String? = when (network) {
        "ws" -> str(map(p, "ws-opts"), "path")
        "xhttp" -> str(map(p, "xhttp-opts"), "path") ?: str(map(p, "xhttp_opts"), "path")
        "httpupgrade" -> str(httpUpgradeOptions(p), "path")
        "h2", "http" -> str(map(p, "h2-opts"), "path") ?: str(map(p, "http-opts"), "path")
        else -> str(p, "path")
    }

    private fun grpcServiceName(p: JMap) = str(map(p, "grpc-opts"), "grpc-service-name") ?: str(map(p, "grpc-opts"), "serviceName") ?: str(map(p, "grpc_opts"), "service_name")
    private fun httpUpgradeOptions(p: JMap) = map(p, "httpupgrade-opts") ?: map(p, "httpupgrade_opts") ?: map(p, "http-upgrade-opts") ?: map(p, "http_upgrade_opts")
    private fun httpProxyOptions(p: JMap) = map(p, "http-opts") ?: map(p, "http_opts")
    private fun extraWithHeaders(h: JMap?) = if (h.isNullOrEmpty()) null else JsonAny.encode(jmap("headers" to h))
    private fun headersWithoutHost(h: JMap?): JMap? = h?.filterKeys { it.lowercase() != "host" }?.toMutableMap()?.ifEmpty { null }

    private fun singBoxTransportType(t: JMap?): String = when (val type = str(t, "type")?.lowercase()) {
        "websocket" -> "ws"
        "http" -> "h2"
        "raw", "tcp", "grpc", "quic", "xhttp" -> type
        "mkcp" -> "kcp"
        "httpupgrade", "http_upgrade" -> "httpupgrade"
        else -> "tcp"
    }

    private fun singBoxHost(t: JMap?) = map(t, "headers").let { str(it, "Host") ?: str(it, "host") } ?: str(t, "host")
    private fun singBoxPath(t: JMap?): String? {
        val path = t?.get("path")
        if (path is List<*>) return path.firstOrNull()?.dartString()
        return str(t, "path")
    }

    private fun fullXrayConfig(remark: String, outbound: JMap) = jmap(
        "remarks" to remark,
        "log" to jmap("loglevel" to "error"),
        "inbounds" to jlist(jmap("tag" to "in_proxy", "listen" to "127.0.0.1", "port" to 10807, "protocol" to "socks",
            "settings" to jmap("auth" to "noauth", "udp" to true, "userLevel" to 8),
            "sniffing" to jmap("enabled" to true, "destOverride" to jlist("http", "tls", "quic"), "metadataOnly" to false))),
        "outbounds" to jlist(outbound,
            jmap("tag" to "direct", "protocol" to "freedom", "settings" to jmap("domainStrategy" to "AsIs")),
            jmap("tag" to "blackhole", "protocol" to "blackhole", "settings" to jmap())),
        "routing" to jmap("domainStrategy" to "AsIs", "rules" to jlist(), "balancers" to jlist()),
    )

    private fun wireGuardSettings(secret: String, addresses: List<String>?, peer: JMap, mtu: Int?, workers: Int?, reserved: String?, ds: String?, noKernelTun: Boolean?) =
        jmap("secretKey" to secret).apply {
            if (!addresses.isNullOrEmpty()) put("address", addresses.toMutableList())
            put("peers", jlist(peer))
            mtu?.let { put("mtu", it) }; workers?.let { put("workers", it) }; reserved?.let { put("reserved", it) }
            ds?.let { put("domainStrategy", it) }; noKernelTun?.let { put("noKernelTun", it) }
        }

    private fun wireGuardPeer(endpoint: String, pub: String, psk: String?, keepAlive: Int?, allowed: List<String>?) =
        jmap("publicKey" to pub, "endpoint" to endpoint).apply {
            psk?.let { put("preSharedKey", it) }; keepAlive?.let { put("keepAlive", it) }
            if (!allowed.isNullOrEmpty()) put("allowedIPs", allowed.toMutableList())
        }

    private fun reservedToBase64(value: Any?): String? {
        value ?: return null
        if (value is List<*>) {
            val bytes = value.map { (it.dartInt() ?: it.dartString().toIntOrNull())?.takeIf { b -> b in 0..255 } ?: return null }
            return if (bytes.isEmpty()) null else base64Encode(ByteArray(bytes.size) { bytes[it].toByte() })
        }
        val text = value.dartString().trim()
        if (text.isEmpty()) return null
        val parts = text.split(Regex("[\\s,]+")).filter { it.isNotEmpty() }.map { it.toIntOrNull() }
        if (parts.size == 3 && parts.all { it != null }) return base64Encode(ByteArray(3) { parts[it]!!.toByte() })
        return text
    }

    private fun domainStrategy(value: String?): String? = value?.let {
        when (it.lowercase().replace('-', '_')) {
            "forceip", "force_ip" -> "ForceIP"
            "forceipv4", "force_ipv4", "ipv4_only" -> "ForceIPv4"
            "forceipv6", "force_ipv6", "ipv6_only" -> "ForceIPv6"
            "forceipv4v6", "force_ipv4v6", "prefer_ipv4" -> "ForceIPv4v6"
            "forceipv6v4", "force_ipv6v4", "prefer_ipv6" -> "ForceIPv6v4"
            else -> it
        }
    }

    private fun uriWithUserInfo(scheme: String, userInfo: String, host: String, port: Int, query: Map<String, String>, fragment: String): String {
        val info = if (userInfo.isEmpty()) "" else "${ShareUri.encodeComponent(userInfo)}@"
        val qs = query.filter { it.value.isNotEmpty() }.entries.joinToString("&") { "${ShareUri.encodeQueryComponent(it.key)}=${ShareUri.encodeQueryComponent(it.value)}" }
        return "$scheme://$info$host:$port${if (qs.isEmpty()) "" else "?$qs"}#${ShareUri.encodeComponent(fragment)}"
    }

    private fun map(s: Map<String, Any?>?, k: String): JMap? = s?.get(k).asJMap()
    private fun str(s: Map<String, Any?>?, k: String): String? = s?.get(k)?.dartString()?.ifEmpty { null }
    private fun strOrList(v: Any?): String? = if (v is List<*>) v.joinToString(",") { it.dartString() } else v?.dartString()?.ifEmpty { null }
    private fun firstString(s: Map<String, Any?>, vararg keys: String) = keys.firstNotNullOfOrNull { str(s, it) }
    private fun firstInt(s: Map<String, Any?>, vararg keys: String) = keys.firstNotNullOfOrNull { int(s, it) }
    private fun int(s: Map<String, Any?>, k: String): Int? = s[k].dartInt() ?: s[k]?.dartString()?.toIntOrNull()
    private fun bool(s: Map<String, Any?>?, k: String): Boolean? = when (val v = s?.get(k)) { is Boolean -> v; is String -> v.lowercase() == "true"; else -> null }
    private fun add(q: MutableMap<String, String>, k: String, v: String?) { if (!v.isNullOrEmpty()) q[k] = v }
    private fun listOfStrings(v: Any?): List<String>? = when (v) {
        is List<*> -> v.map { it.dartString() }.filter { it.isNotEmpty() }.ifEmpty { null }
        is String -> v.trim().let { t -> if (t.isEmpty()) null else if (t.contains(',')) t.split(',').map { it.trim() }.filter { it.isNotEmpty() }.ifEmpty { null } else listOf(t) }
        else -> null
    }
    private fun stringMap(v: Any?): JMap? {
        if (v !is Map<*, *>) return null
        val r = jmap()
        v.forEach { (k, i) -> val t = i?.dartString(); if (!t.isNullOrEmpty()) r[k.toString()] = t }
        return r.ifEmpty { null }
    }
}
