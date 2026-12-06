package com.vpn13.vpn13_client.engine

import org.junit.Assert.*
import org.junit.Test

/** Ports of the former Dart tests (engine_router, ss2022, aether, diagnostics). */
class EngineTest {
    private val serverKey = "q83vEjRWeJAB/c3vEjRWeA=="
    private val userKey = "ZmFrZS9rZXkvMTIzNDU2Nw=="
    private val rawPw = "$serverKey:$userKey"
    private val encodedPw = "q83vEjRWeJAB%2Fc3vEjRWeA==%3AZmFrZS9rZXkvMTIzNDU2Nw=="
    private val v6 = "2001:db8:1b1e:f1d9::1"

    private fun cfg(src: String) = JsonAny.decode(EngineRouter.toXrayConfiguration(src)).asJMap()!!
    private fun proxy(c: JMap) = (c["outbounds"] as List<*>).first().asJMap()!!
    private fun ssServer(link: String) = ((proxy(cfg(link))["settings"].asJMap()!!["servers"]) as List<*>).single().asJMap()!!

    @Test fun singBoxShadowsocks() {
        val c = cfg("""{"type":"shadowsocks","tag":"vpn13-ss","server":"ss.example.com","server_port":443,"method":"2022-blake3-aes-256-gcm","password":"server-key:client-key"}""")
        val tun = (c["inbounds"] as List<*>).map { it.asJMap()!! }.first { it["protocol"] == "tun" }
        assertEquals("tun", tun["tag"]); assertEquals(0L, tun["port"])
        val s = ((proxy(c)["settings"].asJMap()!!["servers"]) as List<*>).first().asJMap()!!
        assertEquals("shadowsocks", proxy(c)["protocol"])
        assertEquals("2022-blake3-aes-256-gcm", s["method"]); assertEquals("server-key:client-key", s["password"])
    }

    @Test fun xhttpAndStats() {
        val c = cfg("""{"type":"vless","tag":"xhttp-test","server":"example.com","server_port":443,"uuid":"00000000-0000-4000-8000-000000000000",
            "transport":{"type":"xhttp","path":"/edge","mode":"auto","extra":{"xPaddingBytes":"100-1000"}},
            "tls":{"enabled":true,"server_name":"example.com","reality":{"enabled":true,"public_key":"public-key","short_id":"abcd1234"}}}""")
        val stream = proxy(c)["streamSettings"].asJMap()!!
        assertEquals("xhttp", stream["network"]); assertEquals("auto", stream["xhttpSettings"].asJMap()!!["mode"])
        val sys = c["policy"].asJMap()!!["system"].asJMap()!!
        assertEquals(true, sys["statsOutboundUplink"]); assertEquals(true, sys["statsOutboundDownlink"])
    }

    @Test fun ss2022Link() {
        val link = "ss://2022-blake3-aes-128-gcm:$encodedPw@185.206.168.30:24863#SS2022"
        val ss = XrayProfileParser.parse(link) as ShadowsocksUrl
        assertEquals("2022-blake3-aes-128-gcm", ss.method); assertEquals(rawPw, ss.password)
        assertEquals("185.206.168.30", ss.address); assertEquals(24863, ss.port); assertEquals("SS2022", ss.remark)
        val c = cfg(link); val p = proxy(c)
        assertEquals("proxy", p["tag"]); assertEquals("tcp", p["streamSettings"].asJMap()!!["network"])
        assertEquals(false, p["mux"].asJMap()!!["enabled"])
        val rules = c["routing"].asJMap()!!["rules"] as List<*>
        assertEquals(1, rules.size); assertEquals("53", rules.single().asJMap()!!["port"])
        val dnsOut = (c["outbounds"] as List<*>).map { it.asJMap()!! }.first { it["tag"] == "vpn13-dns-out" }
        assertEquals("proxy", dnsOut["streamSettings"].asJMap()!!["sockopt"].asJMap()!!["dialerProxy"])
        assertEquals(listOf("tcp://1.1.1.1"), c["dns"].asJMap()!!["servers"])
        assertEquals("UseIP", c["dns"].asJMap()!!["queryStrategy"])
    }

    @Test fun ssVariants() {
        fun check(link: String, addr: String) {
            val s = ssServer(link)
            assertEquals(link, addr, s["address"]); assertEquals(24863L, s["port"]); assertEquals(rawPw, s["password"])
        }
        check("ss://2022-blake3-aes-128-gcm:$encodedPw@[$v6]:24863#SS2022", v6)
        check("ss://2022-blake3-aes-128-gcm:$rawPw@[$v6]:24863#SS2022", v6)
        check("ss://2022-blake3-aes-128-gcm:$rawPw@185.206.168.30:24863#SS2022", "185.206.168.30")
        check("ss://2022-blake3-aes-128-gcm:$encodedPw@$v6:24863#v6", v6)
        val legacy = java.util.Base64.getEncoder().encodeToString("2022-blake3-aes-128-gcm:$rawPw@[$v6]:24863".toByteArray())
        check("ss://$legacy#legacy", v6)
        val info = java.util.Base64.getEncoder().encodeToString("2022-blake3-aes-128-gcm:$rawPw".toByteArray())
        check("ss://$info@[$v6]:24863/?type=tcp#SS2022", v6)
        check("ss://${ShareUri.encodeComponent(info)}@[$v6]:24863?type=tcp#x", v6)
        val urlInfo = java.util.Base64.getUrlEncoder().withoutPadding().encodeToString("chacha20-ietf-poly1305:dummy-pass".toByteArray())
        val ss = XrayProfileParser.parse("ss://$urlInfo@example.com:8388#c") as ShadowsocksUrl
        assertEquals("chacha20-ietf-poly1305", ss.method); assertEquals("dummy-pass", ss.password); assertEquals(8388, ss.port)
        assertEquals("My SS", (XrayProfileParser.parse("ss://2022-blake3-aes-128-gcm:$rawPw@[$v6]:24863#My%20SS") as ShadowsocksUrl).remark)
    }

    @Test fun vmessIpv6() {
        val vm = java.util.Base64.getEncoder().encodeToString(
            """{"v":"2","ps":"v6","add":"[$v6]","port":"443","id":"00000000-0000-4000-8000-000000000000","aid":"0","net":"tcp","type":"none","tls":""}""".toByteArray())
        val vnext = (proxy(cfg("vmess://$vm"))["settings"].asJMap()!!["vnext"] as List<*>).single().asJMap()!!
        assertEquals(v6, vnext["address"])
    }

    @Test fun aether() {
        val link = "aether://162.159.198.169:443?protocol=masque&scan=balanced&ip=both&transport=h2&psiphon=chain&psiphon_mode=auto&region=NL#test3"
        val a = AetherProfile.parse(link)
        assertEquals("162.159.198.169", a.server); assertEquals(443, a.port); assertEquals("test3", a.name); assertEquals("NL", a.region)
        val c = cfg(link)
        val up = (c["inbounds"] as List<*>).map { it.asJMap()!! }.first { it["tag"] == "aether-upstream" }
        assertEquals(true, up["settings"].asJMap()!!["udp"])
        val mim = AetherProfile.parse("aether://?protocol=mim&scan=balanced&ip=v4&transport=h2&outer=162.159.198.105%3A443&inner=162.159.198.184%3A443&psiphon=chain&psiphon_mode=auto#sjjssh")
        assertEquals("162.159.198.105", mim.server); assertEquals("162.159.198.184:443", mim.inner)
        val wg = AetherProfile.parse("aether://?protocol=wg-over-masque&scan=turbo&ip=v4&transport=h2&outer=162.159.198.86%3A443&psiphon=chain&psiphon_mode=auto&region=DK#wireguard")
        assertEquals("162.159.198.86", wg.server); assertEquals("wireguard", wg.name); assertEquals("DK", wg.region)
        assertThrows(ProfileFormatException::class.java) { AetherProfile.parse("aether://?protocol=mim&outer=162.159.198.105%3A443") }
        assertThrows(ProfileFormatException::class.java) { AetherProfile.parse("vless://uuid@example.com:443") }
        assertThrows(ProfileFormatException::class.java) { AetherProfile.parse("aether://example.com:443?scan=stealth") }
        assertThrows(ProfileFormatException::class.java) { AetherProfile.parse("aether://example.com:443?protocol=masque&transport=quicx") }
    }

    @Test fun diagnostics() {
        val link = "ss://2022-blake3-aes-128-gcm:$serverKey:$userKey@[2001:db8::30]:24863#SS2022"
        val line = ConnectionDiagnostics.describeXrayConfig(EngineRouter.toXrayConfiguration(link))
        listOf("protocol=shadowsocks", "method=2022-blake3-aes-128-gcm", "host=ipv6", "port_valid=true", "network=tcp").forEach { assertTrue(line, line.contains(it)) }
        assertFalse(line.contains("2001:db8"))
        assertEquals("ipv6-bracketed", ConnectionDiagnostics.addressKind("[2001:db8::1]"))
        assertEquals("ipv6", ConnectionDiagnostics.addressKind("2001:db8::1"))
        assertEquals("ipv4", ConnectionDiagnostics.addressKind("185.206.168.30"))
        assertEquals("domain", ConnectionDiagnostics.addressKind("example.com"))
        val clean = ConnectionDiagnostics.sanitize("FormatException: bad $link; dial tcp [2001:db8::30]:24863 and 185.206.168.30:24863 failed; {\"password\":\"$rawPw\"} key $userKey")
        listOf(serverKey, userKey, "2001:db8", "185.206", "ss://").forEach { assertFalse(clean, clean.contains(it)) }
        assertTrue(clean.contains("failed"))
        assertThrows(Exception::class.java) { XrayProfileParser.parse("ss://") }
    }
    @Test fun amneziaWireGuardConfigUsesCompatibleXrayOutbound() {
        val privateKey = "MDEyMzQ1Njc4OTAxMjM0NTY3ODkwMTIzNDU2Nzg5MDE="
        val publicKey = "YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXpBQkNERUY="
        val source = """
            [Interface]
            PrivateKey = $privateKey
            Address = 172.16.0.2, 2606:4700:110:8cd3::1
            DNS = 1.1.1.1, 2606:4700:4700::1111
            MTU = 1280
            Jc = 4
            Jmin = 40
            Jmax = 70
            S1 = 0
            S2 = 0
            S3 = 0
            S4 = 0
            H1 = 1
            H2 = 2
            H3 = 3
            H4 = 4
            I1 = <b 0x01020304>
            I2 = <b 0x05060708>

            [Peer]
            PublicKey = $publicKey
            AllowedIPs = 0.0.0.0/0, ::/0
            Endpoint = 162.159.192.9:864
        """.trimIndent()

        val config = JsonAny.decode(EngineRouter.toXrayConfiguration(source)).asJMap()!!
        val outbound = proxy(config)
        assertEquals("wireguard", outbound["protocol"])
        val settings = outbound["settings"].asJMap()!!
        assertEquals(privateKey, settings["secretKey"])
        assertEquals(listOf("172.16.0.2/32", "2606:4700:110:8cd3::1/128"), settings["address"])
        assertEquals(1280L, settings["mtu"])
        val peer = (settings["peers"] as List<*>).single().asJMap()!!
        assertEquals(publicKey, peer["publicKey"])
        assertEquals("162.159.192.9:864", peer["endpoint"])
        assertEquals(listOf("0.0.0.0/0", "::/0"), peer["allowedIPs"])
        assertEquals(listOf("1.1.1.1", "2606:4700:4700::1111"), settings["remoteDNS"])
        assertEquals("UseIP", config["dns"].asJMap()!!["queryStrategy"])
    }

    @Test fun amneziaWireGuardRejectsActiveSharedObfuscation() {
        val source = """
            [Interface]
            PrivateKey = MDEyMzQ1Njc4OTAxMjM0NTY3ODkwMTIzNDU2Nzg5MDE=
            Address = 10.0.0.2/32
            S1 = 32
            [Peer]
            PublicKey = YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXpBQkNERUY=
            Endpoint = example.com:51820
            AllowedIPs = 0.0.0.0/0
        """.trimIndent()
        val error = assertThrows(ProfileFormatException::class.java) {
            EngineRouter.toXrayConfiguration(source)
        }
        assertTrue(error.message!!.contains("S1"))
    }

}
