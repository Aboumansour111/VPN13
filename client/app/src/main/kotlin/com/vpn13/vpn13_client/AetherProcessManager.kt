package com.vpn13.vpn13_client

import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.util.Log
import java.io.File
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread

/**
 * Owns the Aether command-line engine used by aether:// profiles.
 *
 * Xray remains the device TUN owner. Aether exposes a local SOCKS listener;
 * Xray routes application traffic to that listener. Aether's own upstream is
 * routed back through a dedicated Xray SOCKS inbound whose route is DIRECT,
 * preventing the Aether process from recursively entering its own tunnel.
 */
object AetherProcessManager {
    private const val TAG = "VPN13-Aether"
    private const val CORE_BINARY = "libaether.so"
    private const val PSIPHON_BINARY = "libpsiphon-tunnel-core.so"
    const val SOCKS_PORT = 1819
    const val UPSTREAM_PORT = 10808
    private const val CORE_PORT = 1820
    private const val START_TIMEOUT_MS = 180_000L

    @Volatile private var process: Process? = null
    // True only while the VPN service owns the Aether process. Ping probes must
    // never spawn a second Aether process during this session.
    @Volatile private var sessionActive = false

    @Synchronized
    fun start(
        context: Context,
        source: String,
        onOutput: (String) -> Unit = {},
        onExit: (Int) -> Unit = {},
        pingOnly: Boolean = false,
    ) {
        // start() is synchronized, so a concurrent measurePing() cannot race
        // this replacement. Stop only the previous child; set ownership once the
        // new process has actually been spawned.
        stopProcess()
        sessionActive = false
        // A previous session can leave Aether's Psiphon child (or Aether itself) orphaned:
        // Process.destroy() only signals the direct child. Those strays keep ports
        // 1819/1820/10808 bound, so the next start silently hangs until the app is killed.
        killStrays(context)
        require(Build.VERSION.SDK_INT >= 29) { "هسته Aether به اندروید ۱۰ یا بالاتر نیاز دارد." }
        val uri = Uri.parse(source)
        require(uri.scheme.equals("aether", ignoreCase = true)) { "لینک Aether معتبر نیست." }
        val query = uri.queryParameterNames.associateWith { uri.getQueryParameter(it).orEmpty() }
        fun endpoint(name: String): Pair<String, Int>? {
            val value = query[name]?.trim().orEmpty()
            if (value.isEmpty()) return null
            val parsed = Uri.parse("tcp://$value")
            val host = parsed.host?.takeIf { it.isNotBlank() } ?: error("آدرس $name در لینک Aether معتبر نیست.")
            val port = parsed.port.takeIf { it in 1..65535 } ?: error("پورت $name در لینک Aether معتبر نیست.")
            return host to port
        }
        val requestedProtocol = query["protocol"]?.takeIf { it.isNotBlank() } ?: "masque"
        val isMim = requestedProtocol == "mim"
        // wg-over-masque profiles carry their reachable endpoint in the outer
        // query parameter rather than in the URI authority.
        val isWgOverMasque = requestedProtocol == "wg-over-masque"
        val outer = if (isMim || isWgOverMasque) {
            endpoint("outer") ?: error("آدرس outer برای پروتکل انتخاب‌شده مشخص نیست.")
        } else null
        val inner = if (isMim) endpoint("inner") ?: error("آدرس inner برای MIM مشخص نیست.") else null
        val host = if (isMim || isWgOverMasque) outer!!.first else uri.host?.takeIf { it.isNotBlank() } ?: error("آدرس سرور Aether مشخص نیست.")
        val port = if (isMim || isWgOverMasque) outer!!.second else uri.port.takeIf { it in 1..65535 } ?: error("پورت سرور Aether معتبر نیست.")
        fun option(name: String, default: String) = query[name]?.takeIf { it.isNotBlank() } ?: default
        val protocol = if (isWgOverMasque) "gool" else if (requestedProtocol == "wireguard") "wg" else requestedProtocol
        val scan = option("scan", "balanced")
        val ip = option("ip", "both")
        val transport = option("transport", "auto")
        val psiphon = option("psiphon", "off")
        val psiphonMode = option("psiphon_mode", "auto")
        val region = query["region"]?.takeIf { it.isNotBlank() }
        // Options PattNG honours and VPN13 used to drop. Without --masque-sni the core falls back to
        // its default server name, which some operators block; a link's sni=chatgpt.com never reached it.
        // Any server name the user writes is passed through as-is (only whitespace, a leading dash and
        // IP literals, which TLS cannot carry as SNI, are refused).
        val sni = query["sni"]?.trim()?.removeSuffix(".")?.takeIf {
            it.isNotEmpty() && it.length <= 253 && !it.startsWith("-") && it.none(Char::isWhitespace) &&
                !it.matches(Regex("^[0-9.]+$")) && !it.contains(':')
        }
        val noize = query["noize"]?.trim()?.takeIf { it.isNotEmpty() && it != "auto" && it.matches(Regex("^[a-z0-9_-]+$")) }
        val fragment = query["fragment"] == "1"
        fun range(name: String) = query[name]?.trim()?.takeIf { it.matches(Regex("^[0-9]+(-[0-9]+)?$")) }
        val ech = query["ech"] == "1"
        val dns = query["dns"]?.trim()?.takeIf { it.isNotEmpty() && !it.startsWith("-") }
        val exitLoc = query["exit_loc"]?.trim()?.takeIf { it.isNotEmpty() && !it.startsWith("-") }
        val fingerprint = com.vpn13.vpn13_client.engine.AetherFingerprint.fromString(query["fingerprint"])

        require(protocol in setOf("masque", "wg", "gool", "mim")) {
            "پروتکل Aether پشتیبانی نمی‌شود: $protocol"
        }
        require(scan in setOf("turbo", "balanced", "thorough", "verified", "ironclad")) { "حالت اسکن Aether معتبر نیست: $scan" }
        require(ip in setOf("both", "v4", "v6")) { "نسخه IP در لینک Aether معتبر نیست." }
        require(transport in setOf("auto", "h2", "h3")) { "انتقال Aether معتبر نیست." }
        require(psiphon in setOf("off", "chain")) { "حالت Psiphon معتبر نیست." }
        require(psiphonMode in setOf("auto", "cdn", "direct")) { "روش Psiphon معتبر نیست." }

        val nativeDir = File(context.applicationInfo.nativeLibraryDir)
        val core = File(nativeDir, CORE_BINARY)
        require(core.isFile && core.canExecute()) {
            "فایل هسته Aether در APK موجود نیست؛ بسته باینری ARM64 باید ساخته شود."
        }
        val psiphonBinary = File(nativeDir, PSIPHON_BINARY)
        if (psiphon != "off") {
            require(psiphonBinary.isFile && psiphonBinary.canExecute()) {
                "فایل اجرایی Psiphon در APK موجود نیست."
            }
        }

        val workDir = File(context.filesDir, "aether").apply { mkdirs() }
        // Reuse Psiphon's local datastore between sessions so it can retain its
        // server/connection state instead of starting from an empty database every time.
        // start() stops and waits for the previous child before launching a new one,
        // so this directory is never intentionally shared by concurrent Aether processes.
        val psiphonDir = File(workDir, "psiphon-data").apply { mkdirs() }
        val reusedPsiphonStore = psiphonDir.list()?.isNotEmpty() == true
        DiagnosticsStore.record(context, "psiphon_datastore", "reused=$reusedPsiphonStore")
        val psiphonConfig = File(workDir, "psiphon-overlay.json").apply {
            writeText("""{"DNSResolverAlternateServers":["1.1.1.1","1.0.0.1","8.8.8.8","8.8.4.4"]}""")
        }
        val shippedPsiphonList = File(workDir, "psiphon_servers.dat")
        if (psiphon != "off") {
            if (!shippedPsiphonList.isFile) {
                context.assets.open("psiphon_servers.dat").use { input ->
                    shippedPsiphonList.outputStream().use { output -> input.copyTo(output) }
                }
            }
            require(shippedPsiphonList.isFile && shippedPsiphonList.length() > 0) {
                "فهرست سرورهای Psiphon در APK موجود نیست."
            }
        }
        val peerHost = if (host.contains(':') && !host.startsWith("[")) "[$host]" else host
        val ownPort = if (psiphon == "chain") CORE_PORT else SOCKS_PORT
        // GOOL's outer hop is a MASQUE endpoint. The CLI has a dedicated
        // --wiw-outer option for it; --peer is only for MASQUE/WireGuard peers
        // and does not correctly pin the outer hop of a WireGuard-over-MASQUE profile.
        val peerOption = if (isWgOverMasque) "--wiw-outer" else "--peer"
        val args = mutableListOf(
            "--bind", "127.0.0.1:$ownPort",
            "--protocol", protocol,
            "--scan", scan,
            "--ip", ip,
            peerOption, "$peerHost:$port",
            "--quick-reconnect",
            // Leave --validate-secs at the core's default (10 s) like PattNG: 5 s made
            // slow mobile operators fail validation and loop on reconnect.
            "--log-level", "info",
        )
        val overMasque = protocol in setOf("masque", "gool", "mim")
        val masqueH2 = overMasque && transport == "h2"
        if (noize != null && !masqueH2) args += listOf("--noize", noize)
        dns?.let { args += listOf("--dns", it) }
        exitLoc?.let { args += listOf("--exit-loc", it) }
        if (overMasque) args += listOf("--masque-sni", sni ?: "www.cloudflare.com")
        if (masqueH2 && fragment) {
            args += "--fragment"
            range("fragment_size")?.let { args += listOf("--fragment-size", it) }
            range("fragment_delay")?.let { args += listOf("--fragment-delay", it) }
        }
        if (overMasque && ech) {
            args += listOf("--ech", "auto",
                "--ech-dns", query["ech_dns"]?.trim()?.takeIf { it.isNotEmpty() && !it.startsWith("-") } ?: "udp://1.1.1.1",
                "--ech-domain", query["ech_domain"]?.trim()?.takeIf { it.isNotEmpty() && !it.startsWith("-") } ?: "cloudflare-ech.com")
        }
        if (overMasque) args += fingerprint.arguments
        // What the core sends ahead of every HTTP/3 handshake (PattNG's --opener). Some operators cut an unknown UDP
        // flow after a few packets but let one through that starts like a call (STUN). MASQUE over HTTP/2 makes no
        // HTTP/3 handshake, so the option only applies to h3/auto; "auto" is the core's own default and needs no flag.
        val opener = query["opener"]?.trim()?.lowercase()?.takeIf { it in setOf("stun", "quic-v2", "off") }
        if (overMasque && !masqueH2 && opener != null) args += listOf("--opener", opener)
        // A one-shot latency probe runs Aether directly, without the Xray
        // upstream listener that is only available during a normal VPN session.
        if (!pingOnly) args += listOf("--upstream", "socks5://127.0.0.1:$UPSTREAM_PORT")
        if (masqueH2) args += "--h2"
        if (isMim) {
            args.remove("--peer")
            args.remove("$peerHost:$port")
            args += listOf("--mim-outer", "${outer!!.first}:${outer.second}")
            args += listOf("--mim-inner", "${inner!!.first}:${inner.second}")
        }
        if (psiphon == "chain") {
            args += listOf("--psiphon", "--psiphon-bind", "127.0.0.1:$SOCKS_PORT")
            args += listOf("--psiphon-mode", psiphonMode, "--psiphon-server-entries", shippedPsiphonList.absolutePath)
            region?.let { args += listOf("--psiphon-region", it) }
        } else if (psiphon == "reverse") {
            args += listOf("--psiphon-reverse", "--psiphon-mode", psiphonMode, "--psiphon-server-entries", shippedPsiphonList.absolutePath)
            region?.let { args += listOf("--psiphon-region", it) }
        } else if (psiphon == "only") {
            args += listOf("--psiphon-only", "--psiphon-mode", psiphonMode, "--psiphon-server-entries", shippedPsiphonList.absolutePath)
            region?.let { args += listOf("--psiphon-region", it) }
        }

        val builder = ProcessBuilder(listOf(core.absolutePath) + args)
            .directory(workDir)
            .redirectErrorStream(true)
        builder.environment().apply {
            put("HOME", workDir.absolutePath)
            put("TMPDIR", context.cacheDir.absolutePath)
            put("AETHER_CONFIG", File(workDir, "aether.toml").absolutePath)
            put("AETHER_MASQUE_CONFIG", File(workDir, "aether-masque.toml").absolutePath)
            put("AETHER_WG_CONFIG", File(workDir, "aether-wg.toml").absolutePath)
            put("AETHER_PSIPHON_DIR", psiphonDir.absolutePath)
            put("AETHER_PSIPHON_CONFIG", psiphonConfig.absolutePath)
            if (psiphon != "off") put("AETHER_PSIPHON_BIN", psiphonBinary.absolutePath)
            val certDirs = listOf("/apex/com.android.conscrypt/cacerts", "/system/etc/security/cacerts")
                .filter { File(it).isDirectory }
            if (certDirs.isNotEmpty()) put("SSL_CERT_DIR", certDirs.joinToString(":"))
        }

        val startupStartedAt = SystemClock.elapsedRealtime()
        val processLaunchAt = startupStartedAt
        val started = builder.start()
        val processStartedAt = SystemClock.elapsedRealtime()
        process = started
        sessionActive = !pingOnly
        DiagnosticsStore.record(context, "aether_process_spawn", "duration_ms=${processStartedAt - processLaunchAt} psiphon=$psiphon protocol=$protocol transport=$transport scan=$scan ping_only=$pingOnly session_active=$sessionActive")
        Log.i(TAG, "TIMING process_spawn_ms=${processStartedAt - processLaunchAt} mode=$psiphon protocol=$protocol transport=$transport scan=$scan ping_only=$pingOnly session_active=$sessionActive")
        val psiphonReady = AtomicBoolean(psiphon != "chain")
        val psiphonReadyAt = AtomicLong(if (psiphon == "chain") 0L else processStartedAt)
        val firstOutputAt = AtomicLong(0L)
        val lastOutput = java.util.concurrent.atomic.AtomicReference("")
        thread(name = "vpn13-aether-output", isDaemon = true) {
            try {
                started.inputStream.bufferedReader().useLines { lines ->
                    lines.forEach { line ->
                        val outputAt = SystemClock.elapsedRealtime()
                        if (firstOutputAt.compareAndSet(0L, outputAt)) {
                            DiagnosticsStore.record(context, "aether_first_output", "duration_ms=${outputAt - processStartedAt}")
                            Log.i(TAG, "TIMING first_core_output_ms=${outputAt - processStartedAt}")
                        }
                        lastOutput.set((lastOutput.get() + "\n" + line).takeLast(1800))
                        Log.i(TAG, line)
                        if (line.contains("psiphon is ready", ignoreCase = true) && psiphonReady.compareAndSet(false, true)) {
                            psiphonReadyAt.set(outputAt)
                            DiagnosticsStore.record(context, "psiphon_ready", "duration_ms=${outputAt - processStartedAt}")
                            Log.i(TAG, "TIMING psiphon_ready_ms=${outputAt - processStartedAt} total_ms=${outputAt - startupStartedAt}")
                        }
                        onOutput(line)
                    }
                }
            } catch (error: Exception) {
                Log.w(TAG, "Aether output stream closed", error)
            } finally {
                val exitCode = try { started.waitFor() } catch (_: InterruptedException) { -1 }
                DiagnosticsStore.record(context, "aether_process_exit", "exit_code=$exitCode ping_only=$pingOnly session_active=$sessionActive")
                Log.w(TAG, "Aether process exited; exit_code=$exitCode ping_only=$pingOnly session_active=$sessionActive")
                if (process === started) {
                    process = null
                    onExit(exitCode)
                }
            }
        }

        val listenerPort = SOCKS_PORT
        val deadline = System.currentTimeMillis() + if (pingOnly) 60_000L else START_TIMEOUT_MS
        var socksReadyAt = 0L
        while (System.currentTimeMillis() < deadline) {
            // Check the child process before checking the shared reference. The output-reader
            // thread clears that reference after EOF; checking it first masked real startup
            // failures as a user cancellation.
            if (!started.isAlive) {
                val exitCode = try { started.exitValue() } catch (_: Exception) { -1 }
                if (process === started) process = null
                val diagnostic = lastOutput.get().trim()
                error(buildString {
                    append("هسته Aether پیش از آماده‌شدن متوقف شد (exit=$exitCode).")
                    if (diagnostic.isNotEmpty()) append("\nخروجی هسته:\n$diagnostic")
                })
            }
            if (process !== started) error("راه‌اندازی Aether به درخواست قطع اتصال لغو شد.")
            val ready = answersSocks(listenerPort)
            val checkAt = SystemClock.elapsedRealtime()
            if (ready && socksReadyAt == 0L) {
                socksReadyAt = checkAt
                DiagnosticsStore.record(context, "aether_socks_ready", "duration_ms=${checkAt - processStartedAt}")
                Log.i(TAG, "TIMING socks_ready_ms=${checkAt - processStartedAt} total_ms=${checkAt - startupStartedAt}")
            }
            if (ready && psiphonReady.get()) {
                val psiphonElapsed = psiphonReadyAt.get().takeIf { it > 0L }?.minus(processStartedAt) ?: 0L
                DiagnosticsStore.record(context, "aether_tunnel_ready", "total_ms=${checkAt - startupStartedAt} socks_ms=${socksReadyAt - processStartedAt} psiphon_ms=$psiphonElapsed")
                Log.i(TAG, "TIMING tunnel_ready_ms=${checkAt - startupStartedAt} socks_ms=${socksReadyAt - processStartedAt} psiphon_ms=$psiphonElapsed")
                return
            }
            // Poll promptly without spending a large fraction of startup time in socket timeouts.
            Thread.sleep(150)
        }
        DiagnosticsStore.record(context, "aether_startup_timeout", "duration_ms=${SystemClock.elapsedRealtime() - startupStartedAt} socks_ready=${socksReadyAt > 0L} psiphon_ready=${psiphonReady.get()}")
        Log.e(TAG, "TIMING startup_timeout_ms=${SystemClock.elapsedRealtime() - startupStartedAt} socks_ready=${socksReadyAt > 0L} psiphon_ready=${psiphonReady.get()}")
        stop()
        error("مهلت آماده‌شدن تونل Aether تمام شد.")
    }

    private fun answersSocks(port: Int): Boolean = try {
        Socket().use { socket ->
            socket.soTimeout = 250
            socket.connect(InetSocketAddress("127.0.0.1", port), 200)
            socket.getOutputStream().write(byteArrayOf(5, 1, 0))
            val response = ByteArray(2)
            java.io.DataInputStream(socket.getInputStream()).readFully(response)
            response[0].toInt() == 5 && response[1].toInt() == 0
        }
    } catch (_: Exception) {
        false
    }

    @Synchronized
    fun stop() {
        sessionActive = false
        stopProcess()
    }

    /** Stops the child process without changing who owns the current session. */
    private fun stopProcess() {
        val current = process ?: run { killStrays(null); return }
        process = null
        val tree = descendantsOf(pidOf(current))
        try {
            current.destroy()
            if (!current.waitFor(3, TimeUnit.SECONDS)) {
                current.destroyForcibly()
                current.waitFor(2, TimeUnit.SECONDS)
            }
        } catch (error: Exception) {
            Log.w(TAG, "Could not stop Aether cleanly", error)
            try { current.destroyForcibly() } catch (_: Exception) {}
        }
        killPids(tree)
        killStrays(null)
    }

    @Volatile private var nativeDirPath: String? = null

    /** Best-effort pid of a child Process (Android's ProcessImpl keeps it in a private field). */
    private fun pidOf(p: Process): Int {
        try {
            val f = p.javaClass.getDeclaredField("pid"); f.isAccessible = true
            return (f.get(p) as Number).toInt()
        } catch (_: Throwable) {}
        return Regex("pid=(\\d+)").find(p.toString())?.groupValues?.get(1)?.toIntOrNull() ?: -1
    }

    private fun procEntries(): List<Pair<Int, Int>> = (File("/proc").listFiles() ?: emptyArray())
        .mapNotNull { dir ->
            val pid = dir.name.toIntOrNull() ?: return@mapNotNull null
            try {
                val stat = File(dir, "stat").readText()
                val ppid = stat.substring(stat.lastIndexOf(')') + 2).split(' ')[1].toInt()
                pid to ppid
            } catch (_: Exception) { null }
        }

    private fun descendantsOf(root: Int): List<Int> {
        if (root <= 0) return emptyList()
        val entries = procEntries()
        val out = mutableListOf<Int>()
        var frontier = listOf(root)
        while (frontier.isNotEmpty()) {
            val next = entries.filter { it.second in frontier }.map { it.first }.filter { it !in out }
            out += next; frontier = next
        }
        return out
    }

    private fun killPids(pids: List<Int>) {
        val me = android.os.Process.myPid()
        pids.filter { it > 0 && it != me }.forEach { pid ->
            try { android.os.Process.killProcess(pid) } catch (_: Throwable) {}
        }
    }

    /** Kills every leftover Aether/Psiphon process of this app (same uid; others are invisible). */
    private fun killStrays(context: Context?) {
        context?.let { nativeDirPath = it.applicationInfo.nativeLibraryDir }
        val me = android.os.Process.myPid()
        val owned = process?.let { listOf(pidOf(it)) + descendantsOf(pidOf(it)) }.orEmpty()
        val strays = (File("/proc").listFiles() ?: emptyArray()).mapNotNull { dir ->
            val pid = dir.name.toIntOrNull() ?: return@mapNotNull null
            if (pid == me || pid in owned) return@mapNotNull null
            val cmd = try { File(dir, "cmdline").readText().substringBefore('\u0000') } catch (_: Exception) { return@mapNotNull null }
            val matches = cmd.endsWith("/$CORE_BINARY") || cmd.endsWith("/$PSIPHON_BINARY") ||
                cmd == CORE_BINARY || cmd == PSIPHON_BINARY ||
                (nativeDirPath != null && cmd.startsWith(nativeDirPath!!) && (cmd.contains("aether") || cmd.contains("psiphon")))
            if (matches) pid else null
        }
        if (strays.isEmpty()) return
        Log.w(TAG, "Killing ${strays.size} stray Aether/Psiphon process(es): $strays")
        killPids(strays)
        // Give the kernel a moment to release their listening ports.
        val until = SystemClock.elapsedRealtime() + 2_000
        while (SystemClock.elapsedRealtime() < until &&
            (answersSocks(SOCKS_PORT) || portBusy(CORE_PORT) || portBusy(UPSTREAM_PORT))) Thread.sleep(100)
    }

    private fun portBusy(port: Int): Boolean = try {
        Socket().use { it.connect(InetSocketAddress("127.0.0.1", port), 150); true }
    } catch (_: Exception) { false }

    /** Cancels an in-progress Aether startup without blocking the service command thread. */
    fun cancelStart() {
        sessionActive = false
        val current = process ?: return
        process = null
        val tree = descendantsOf(pidOf(current))
        try { current.destroy() } catch (_: Exception) {}
        thread(name = "vpn13-aether-cancel", isDaemon = true) {
            try {
                if (!current.waitFor(3, TimeUnit.SECONDS)) current.destroyForcibly()
            } catch (_: Exception) {
                try { current.destroyForcibly() } catch (_: Exception) {}
            }
            killPids(tree)
        }
    }

    /**
     * Measures an end-to-end HTTP round trip through Aether's SOCKS5 tunnel.
     * If Aether is already serving the active VPN session, reuse it. Otherwise
     * launch a temporary direct-dial instance, probe it, and always stop it.
     */
    @Synchronized
    fun measurePing(context: Context, source: String, sessionExpected: Boolean = false): Int {
        if (sessionExpected || sessionActive) {
            // During a VPN session, a ping is strictly observational: it may use
            // the session-owned SOCKS listener, but must never launch a replacement.
            if (!isRunning()) {
                DiagnosticsStore.record(context, "aether_ping_skipped", "reason=session_process_not_running expected=$sessionExpected owned=$sessionActive")
                Log.w(TAG, "Skipping Aether ping: VPN session owns the process but it is not running")
                error("فرایند اصلی Aether فعال نیست؛ برای جلوگیری از اجرای هم‌زمان، پینگ جدید اجرا نشد.")
            }
            DiagnosticsStore.record(context, "aether_ping_reused_session")
            return probeSocks(SOCKS_PORT)
        }

        // A temporary Aether process is permitted only when no VPN session owns it.
        DiagnosticsStore.record(context, "aether_ping_temporary_start")
        start(context, source, pingOnly = true)
        try {
            return probeSocks(SOCKS_PORT)
        } finally {
            stop()
        }
    }

    private fun probeSocks(port: Int): Int {
        val startedAt = System.nanoTime()
        Socket().use { socket ->
            socket.soTimeout = 8_000
            socket.connect(InetSocketAddress("127.0.0.1", port), 8_000)
            val input = java.io.DataInputStream(socket.getInputStream())
            val output = socket.getOutputStream()

            // SOCKS5, no authentication.
            output.write(byteArrayOf(5, 1, 0))
            output.flush()
            val greeting = ByteArray(2)
            input.readFully(greeting)
            check(greeting[0].toInt() == 5 && greeting[1].toInt() == 0) {
                "پروکسی Aether روش احراز هویت ناشناخته‌ای درخواست کرد."
            }

            // Resolve the probe host remotely through SOCKS to avoid local DNS.
            val host = "www.gstatic.com".toByteArray(Charsets.US_ASCII)
            output.write(byteArrayOf(5, 1, 0, 3, host.size.toByte()))
            output.write(host)
            output.write(byteArrayOf(0, 80))
            output.flush()

            val head = ByteArray(4)
            input.readFully(head)
            check(head[0].toInt() == 5 && head[1].toInt() == 0) {
                "تونل Aether نتوانست به مقصد آزمایش پینگ متصل شود."
            }
            when (head[3].toInt() and 0xff) {
                1 -> input.readFully(ByteArray(4))
                3 -> input.readFully(ByteArray(input.readUnsignedByte()))
                4 -> input.readFully(ByteArray(16))
                else -> error("پاسخ SOCKS5 نامعتبر است.")
            }
            input.readUnsignedShort()

            output.write(
                ("GET /generate_204 HTTP/1.1\r\n" +
                    "Host: www.gstatic.com\r\n" +
                    "Connection: close\r\n" +
                    "User-Agent: VPN13-Ping\r\n\r\n").toByteArray(Charsets.US_ASCII)
            )
            output.flush()

            val statusLine = StringBuilder()
            while (statusLine.length < 256) {
                val next = input.read()
                if (next < 0) break
                statusLine.append(next.toChar())
                if (statusLine.endsWith("\r\n")) break
            }
            val status = statusLine.toString().trim()
            check(status.contains(" 204 ") || status.contains(" 200 ")) {
                "پاسخ معتبر از مقصد پینگ دریافت نشد: $status"
            }
        }
        return ((System.nanoTime() - startedAt) / 1_000_000L).toInt().coerceAtLeast(1)
    }

    fun isRunning(): Boolean = process?.isAlive == true
}
