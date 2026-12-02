package com.vpn13.vpn13_client

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import libv2ray.CoreCallbackHandler
import libv2ray.CoreController
import libv2ray.Libv2ray
import go.Seq
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

class XrayVpnService : VpnService(), CoreCallbackHandler {
    @Volatile private var tunnel: ParcelFileDescriptor? = null
    @Volatile private var controller: CoreController? = null
    private val worker = Executors.newSingleThreadExecutor()
    // Teardown must never queue behind Aether/Psiphon startup on the connection worker.
    private val stopWorker = Executors.newSingleThreadExecutor()
    private val operationGeneration = AtomicLong(0L)
    private val statsWorker = Executors.newSingleThreadScheduledExecutor()
    @Volatile private var statsTask: ScheduledFuture<*>? = null
    @Volatile private var lastUploadSample = 0L
    @Volatile private var lastDownloadSample = 0L
    @Volatile private var lastStatsSampleNanos = 0L
    @Volatile private var profileName = "VPN13"
    @Volatile private var uiForeground = true
    @Volatile private var warmStandby = false
    @Volatile private var prewarming = false
    @Volatile private var warmAetherLink: String? = null
    @Volatile private var activeAetherLink: String? = null
    @Volatile private var activeConfig: String? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_UI_FOREGROUND, ACTION_UI_BACKGROUND -> {
                updateUiVisibility(intent.action == ACTION_UI_FOREGROUND)
                return START_NOT_STICKY
            }
            ACTION_PRECONNECT -> {
                val config = intent.getStringExtra(EXTRA_CONFIG)
                val aetherLink = intent.getStringExtra(EXTRA_AETHER_LINK)
                if (config.isNullOrBlank() || aetherLink.isNullOrBlank()) {
                    stopSelfResult(startId)
                    return START_NOT_STICKY
                }
                if (currentState in setOf("connecting", "connected", "disconnecting")) {
                    publish(currentState, currentMessage)
                    return START_NOT_STICKY
                }
                if (warmStandby && warmAetherLink == aetherLink && AetherProcessManager.isRunning()) {
                    publish("disconnected", "آماده‌باش فعال است؛ اتصال سریع آماده است")
                    getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, buildNotification())
                    return START_NOT_STICKY
                }
                profileName = intent.getStringExtra(EXTRA_PROFILE_NAME)?.takeIf { it.isNotBlank() } ?: "VPN13"
                prewarming = true
                startForeground(NOTIFICATION_ID, buildNotification())
                val dnsAddress = intent.getStringExtra(EXTRA_DNS)?.takeIf { it.isNotBlank() } ?: "1.1.1.1"
                val excludedApps = intent.getStringArrayListExtra(EXTRA_EXCLUDED_APPS) ?: arrayListOf()
                activeConfig = config
                val generation = operationGeneration.incrementAndGet()
                worker.execute { preconnectTunnel(config, dnsAddress, excludedApps, aetherLink, generation, startId) }
                return START_NOT_STICKY
            }
            ACTION_STOP -> {
                DiagnosticsStore.record(applicationContext, "disconnect_requested")
                if (currentState == "connected" && !activeAetherLink.isNullOrBlank()) {
                    val generation = operationGeneration.incrementAndGet()
                    publish("disconnecting", "در حال ورود به حالت آماده‌باش")
                    worker.execute { enterWarmStandby(generation, startId) }
                } else {
                    operationGeneration.incrementAndGet()
                    AetherProcessManager.cancelStart()
                    publish("disconnecting", "در حال قطع اتصال")
                    stopWorker.execute {
                        stopCoreAndTunnel()
                        mainHandler.post {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                                stopForeground(STOP_FOREGROUND_REMOVE)
                            } else {
                                @Suppress("DEPRECATION")
                                stopForeground(true)
                            }
                            stopSelfResult(startId)
                        }
                    }
                }
                return START_NOT_STICKY
            }
            ACTION_START -> {
                val config = intent.getStringExtra(EXTRA_CONFIG)
                if (config.isNullOrBlank()) {
                    publish("error", "کانفیگ Xray خالی است")
                    stopSelf()
                    return START_NOT_STICKY
                }
                profileName = intent.getStringExtra(EXTRA_PROFILE_NAME)?.takeIf { it.isNotBlank() } ?: "VPN13"
                startForeground(NOTIFICATION_ID, buildNotification())
                val dnsAddress = intent.getStringExtra(EXTRA_DNS)?.takeIf { it.isNotBlank() } ?: "1.1.1.1"
                val excludedApps = intent.getStringArrayListExtra(EXTRA_EXCLUDED_APPS) ?: arrayListOf()
                val aetherLink = intent.getStringExtra(EXTRA_AETHER_LINK)
                activeConfig = config
                val generation = operationGeneration.incrementAndGet()
                worker.execute { startTunnel(config, dnsAddress, excludedApps, aetherLink, generation) }
                return START_NOT_STICKY
            }
            else -> return START_NOT_STICKY
        }
    }

    private fun startTunnel(config: String, dnsAddress: String, excludedApps: List<String>, aetherLink: String?, generation: Long) {
        val startupAt = android.os.SystemClock.elapsedRealtime()
        DiagnosticsStore.record(applicationContext, "connection_start", "aether=${!aetherLink.isNullOrBlank()}")
        android.util.Log.i("VPN13-Startup", "TIMING connection_start aether=${!aetherLink.isNullOrBlank()}")
        try {
            val reuseWarmAether = warmStandby &&
                warmAetherLink == aetherLink &&
                !aetherLink.isNullOrBlank() &&
                AetherProcessManager.isRunning()
            if (reuseWarmAether) {
                stopXrayAndTunnel()
                warmStandby = false
                prewarming = false
                DiagnosticsStore.record(applicationContext, "warm_standby_resume", "aether_reused=true")
            } else {
                stopCoreAndTunnel()
                warmStandby = false
                warmAetherLink = null
            }
            activeAetherLink = aetherLink
            ensureCurrentOperation(generation)
            publish("connecting", if (aetherLink.isNullOrBlank()) "در حال راه‌اندازی هسته Xray" else "در حال راه‌اندازی هسته‌های Xray و Aether")
            val builder = Builder()
                .setSession(profileName)
                .setMtu(1500)
                .addAddress("10.13.0.1", 30)
                .addRoute("0.0.0.0", 0)
                .addDnsServer(dnsAddress)
                .addAddress("fd13:13::1", 126)
                .addRoute("::", 0)
                .addDisallowedApplication(packageName)
            excludedApps.filter { it.isNotBlank() && it != packageName }.forEach { app ->
                try { builder.addDisallowedApplication(app) } catch (_: Exception) { /* app may have been uninstalled */ }
            }

            val establishStartedAt = android.os.SystemClock.elapsedRealtime()
            val established = builder.establish()
                ?: throw IllegalStateException("Android did not establish the VPN interface")
            tunnel = established
            val vpnInterfaceMs = android.os.SystemClock.elapsedRealtime() - establishStartedAt
            DiagnosticsStore.record(applicationContext, "vpn_interface_ready", "duration_ms=$vpnInterfaceMs")
            android.util.Log.i("VPN13-Startup", "TIMING vpn_interface_ms=$vpnInterfaceMs")
            ensureCurrentOperation(generation)

            Seq.setContext(applicationContext)
            // Let Xray generate and retain its own cryptographically random
            // 32-byte XUDP base key. Android ID is not a valid Base64URL key.
            Libv2ray.initCoreEnv(filesDir.absolutePath, "")
            val core = Libv2ray.newCoreController(this)
            controller = core
            val xrayStartedAt = android.os.SystemClock.elapsedRealtime()
            core.startLoop(config, established.fd)
            val xrayStartMs = android.os.SystemClock.elapsedRealtime() - xrayStartedAt
            DiagnosticsStore.record(applicationContext, "xray_started", "duration_ms=$xrayStartMs")
            android.util.Log.i("VPN13-Startup", "TIMING xray_start_ms=$xrayStartMs total_ms=${android.os.SystemClock.elapsedRealtime() - startupAt}")

            if (!core.isRunning) {
                throw IllegalStateException("Xray core did not enter running state")
            }
            ensureCurrentOperation(generation)
            if (!aetherLink.isNullOrBlank() && !AetherProcessManager.isRunning()) {
                publish("connecting", "در حال اتصال هسته Aether و زنجیره Psiphon")
                val aetherStartedAt = android.os.SystemClock.elapsedRealtime()
                DiagnosticsStore.record(applicationContext, "aether_start_begin")
                android.util.Log.i("VPN13-Startup", "TIMING aether_start_begin total_ms=${aetherStartedAt - startupAt}")
                AetherProcessManager.start(
                    applicationContext,
                    aetherLink,
                    onOutput = { line ->
                        if (line.contains("ERROR", ignoreCase = true)) {
                            android.util.Log.w("VPN13-Aether", line)
                        }
                    },
                    onExit = { exitCode ->
                        mainHandler.post {
                            if (currentState == "connecting" || currentState == "connected") {
                                publish("error", "هسته Aether متوقف شد (کد $exitCode)")
                                worker.execute {
                                    stopCoreAndTunnel(preserveAetherSession = true)
                                    stopSelf()
                                }
                            }
                        }
                    },
                )
                val aetherStartMs = android.os.SystemClock.elapsedRealtime() - aetherStartedAt
                DiagnosticsStore.record(applicationContext, "aether_ready", "duration_ms=$aetherStartMs")
                android.util.Log.i("VPN13-Startup", "TIMING aether_start_complete_ms=$aetherStartMs")
            }
            ensureCurrentOperation(generation)
            warmStandby = false
            warmAetherLink = null
            startStatsPolling(core)
            val totalReadyMs = android.os.SystemClock.elapsedRealtime() - startupAt
            DiagnosticsStore.record(applicationContext, "connection_ready", "total_ms=$totalReadyMs")
            android.util.Log.i("VPN13-Startup", "TIMING connection_ready_total_ms=$totalReadyMs")
            publish("connected", if (aetherLink.isNullOrBlank()) "هسته Xray فعال شد" else "هسته‌های Xray و Aether فعال شدند")
        } catch (error: Exception) {
            val failedTotalMs = android.os.SystemClock.elapsedRealtime() - startupAt
            DiagnosticsStore.record(applicationContext, "connection_failed", "total_ms=$failedTotalMs error_class=${error.javaClass.simpleName}")
            android.util.Log.e("VPN13-Startup", "TIMING connection_failed_total_ms=$failedTotalMs error_class=${error.javaClass.simpleName}", error)
            if (operationGeneration.get() == generation) {
                publish("error", error.message ?: error.javaClass.simpleName)
                stopCoreAndTunnel()
                stopSelf()
            } else {
                // A user-requested stop superseded this startup; do not overwrite its state.
                stopCoreAndTunnel()
            }
        }
    }

    /**
     * Starts the Aether/Xray data plane on a route-less VPN interface before the
     * user asks to connect. This warms the upstream SOCKS and Psiphon state while
     * keeping ordinary device traffic outside the VPN.
     */
    private fun preconnectTunnel(
        config: String,
        dnsAddress: String,
        excludedApps: List<String>,
        aetherLink: String,
        generation: Long,
        startId: Int,
    ) {
        val startedAt = android.os.SystemClock.elapsedRealtime()
        try {
            ensureCurrentOperation(generation)
            if (currentState in setOf("connected", "disconnecting")) return
            if (warmStandby && warmAetherLink == aetherLink && AetherProcessManager.isRunning()) {
                prewarming = false
                return
            }

            if (warmStandby || AetherProcessManager.isRunning() || controller != null || tunnel != null) {
                stopCoreAndTunnel()
            }
            ensureCurrentOperation(generation)
            activeConfig = config
            activeAetherLink = aetherLink
            publish("connecting", "در حال آماده‌سازی اتصال سریع")
            DiagnosticsStore.record(applicationContext, "preconnect_start", "aether=true")

            val builder = Builder()
                .setSession(profileName)
                .setMtu(1500)
                .addAddress("10.13.0.1", 30)
                .addAddress("fd13:13::1", 126)
                .addDisallowedApplication(packageName)
            excludedApps.filter { it.isNotBlank() && it != packageName }.forEach { app ->
                try { builder.addDisallowedApplication(app) } catch (_: Exception) { /* app may have been uninstalled */ }
            }

            val interfaceStartedAt = android.os.SystemClock.elapsedRealtime()
            val standbyInterface = builder.establish()
                ?: error("ساخت رابط آماده‌سازی VPN ناموفق بود.")
            tunnel = standbyInterface
            DiagnosticsStore.record(
                applicationContext,
                "preconnect_interface_ready",
                "duration_ms=${android.os.SystemClock.elapsedRealtime() - interfaceStartedAt}",
            )

            Seq.setContext(applicationContext)
            Libv2ray.initCoreEnv(filesDir.absolutePath, "")
            val standbyCore = Libv2ray.newCoreController(this)
            controller = standbyCore
            val xrayStartedAt = android.os.SystemClock.elapsedRealtime()
            standbyCore.startLoop(config, standbyInterface.fd)
            check(standbyCore.isRunning) { "هسته Xray برای آماده‌سازی فعال نشد." }
            DiagnosticsStore.record(
                applicationContext,
                "preconnect_xray_ready",
                "duration_ms=${android.os.SystemClock.elapsedRealtime() - xrayStartedAt}",
            )
            ensureCurrentOperation(generation)

            AetherProcessManager.start(
                applicationContext,
                aetherLink,
                onOutput = { line ->
                    if (line.contains("ERROR", ignoreCase = true)) {
                        android.util.Log.w("VPN13-Aether", line)
                    }
                },
                onExit = { exitCode ->
                    mainHandler.post {
                        if (warmStandby && currentState == "disconnected") {
                            publish("disconnected", "آماده‌سازی اتصال متوقف شد (کد $exitCode)")
                            worker.execute {
                                stopCoreAndTunnel()
                                stopForeground(STOP_FOREGROUND_REMOVE)
                                stopSelf()
                            }
                        }
                    }
                },
                startupTimeoutMs = 60_000L,
            )
            ensureCurrentOperation(generation)

            warmStandby = true
            prewarming = false
            warmAetherLink = aetherLink
            currentUploadSpeed = 0L
            currentDownloadSpeed = 0L
            DiagnosticsStore.record(
                applicationContext,
                "preconnect_ready",
                "total_ms=${android.os.SystemClock.elapsedRealtime() - startedAt} aether_running=true routes=none",
            )
            publish("disconnected", "آماده‌باش فعال است؛ اتصال سریع آماده است")
            getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, buildNotification())
        } catch (error: Exception) {
            prewarming = false
            DiagnosticsStore.record(
                applicationContext,
                "preconnect_failed",
                "total_ms=${android.os.SystemClock.elapsedRealtime() - startedAt} error_class=${error.javaClass.simpleName}",
            )
            android.util.Log.w("VPN13-Startup", "Aether preconnect failed", error)
            stopCoreAndTunnel()
            publish("disconnected", "آماده‌سازی اتصال انجام نشد")
            mainHandler.post {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                } else {
                    @Suppress("DEPRECATION")
                    stopForeground(true)
                }
                stopSelfResult(startId)
            }
        }
    }

    private fun ensureCurrentOperation(generation: Long) {
        check(operationGeneration.get() == generation) { "راه‌اندازی به درخواست کاربر لغو شد." }
    }

    /**
     * Replaces the routed VPN interface with a route-less interface. Xray stays
     * alive for its local upstream SOCKS listener, while device traffic is not
     * routed into the VPN. The Aether/Psiphon process is deliberately retained.
     */
    private fun enterWarmStandby(generation: Long, startId: Int) {
        val startedAt = android.os.SystemClock.elapsedRealtime()
        try {
            ensureCurrentOperation(generation)
            val config = activeConfig ?: error("پیکربندی آماده‌باش در دسترس نیست.")
            val aetherLink = activeAetherLink?.takeIf { it.isNotBlank() }
                ?: error("حالت آماده‌باش فقط برای سرورهای Aether پشتیبانی می‌شود.")
            check(AetherProcessManager.isRunning()) { "فرایند Aether فعال نیست؛ آماده‌باش ممکن نیست." }

            stopXrayAndTunnel()
            ensureCurrentOperation(generation)
            val standbyInterface = Builder()
                .setSession(profileName)
                .setMtu(1500)
                .addAddress("10.13.0.1", 30)
                .addAddress("fd13:13::1", 126)
                .addDisallowedApplication(packageName)
                .establish() ?: error("ساخت رابط آماده‌باش VPN ناموفق بود.")
            tunnel = standbyInterface

            Seq.setContext(applicationContext)
            Libv2ray.initCoreEnv(filesDir.absolutePath, "")
            val standbyCore = Libv2ray.newCoreController(this)
            controller = standbyCore
            standbyCore.startLoop(config, standbyInterface.fd)
            check(standbyCore.isRunning) { "هسته Xray در حالت آماده‌باش فعال نشد." }
            ensureCurrentOperation(generation)

            warmStandby = true
            prewarming = false
            warmAetherLink = aetherLink
            currentUploadSpeed = 0L
            currentDownloadSpeed = 0L
            publish("disconnected", "آماده‌باش فعال است؛ Psiphon و Aether روشن مانده‌اند")
            getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, buildNotification())
            DiagnosticsStore.record(applicationContext, "warm_standby_ready", "duration_ms=${android.os.SystemClock.elapsedRealtime() - startedAt} aether_running=true routes=none")
        } catch (error: Exception) {
            DiagnosticsStore.record(applicationContext, "warm_standby_failed", "error_class=${error.javaClass.simpleName}")
            android.util.Log.e("VPN13-Startup", "Warm standby failed", error)
            warmStandby = false
            prewarming = false
            warmAetherLink = null
            stopCoreAndTunnel()
            publish("error", "آماده‌باش برقرار نشد: ${error.message ?: error.javaClass.simpleName}")
            mainHandler.post {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                } else {
                    @Suppress("DEPRECATION")
                    stopForeground(true)
                }
                stopSelfResult(startId)
            }
        }
    }

    /** Stops Xray and its TUN descriptor without stopping Aether/Psiphon. */
    private fun stopXrayAndTunnel() {
        stopStatsPolling()
        try {
            controller?.let { core -> if (core.isRunning) core.stopLoop() }
        } catch (error: Exception) {
            android.util.Log.w("VPN13-Startup", "Could not stop Xray for route transition", error)
        } finally {
            controller = null
            try { tunnel?.close() } catch (_: Exception) {}
            tunnel = null
        }
    }

    private fun stopCoreAndTunnel(preserveAetherSession: Boolean = false) {
        warmStandby = false
        prewarming = false
        warmAetherLink = null
        if (preserveAetherSession) {
            AetherProcessManager.stopAfterUnexpectedExit()
        } else {
            AetherProcessManager.stop()
        }
        stopStatsPolling()
        try {
            controller?.let { core ->
                if (core.isRunning) core.stopLoop()
            }
        } catch (error: Exception) {
            publish("error", "خطا در توقف هسته: ${error.message}")
        } finally {
            controller = null
            currentUploadSpeed = 0L
            currentDownloadSpeed = 0L
            currentUploadTotal = 0L
            currentDownloadTotal = 0L
            try {
                tunnel?.close()
            } catch (_: Exception) {
            }
            tunnel = null
            publish("disconnected", "اتصال قطع شد")
        }
    }

    override fun onRevoke() {
        stopSelf()
        super.onRevoke()
    }

    override fun onDestroy() {
        try {
            if (!worker.isShutdown) {
                worker.execute { stopCoreAndTunnel() }
                worker.shutdown()
                worker.awaitTermination(5, TimeUnit.SECONDS)
            } else {
                stopCoreAndTunnel()
            }
        } catch (_: Exception) {
            AetherProcessManager.cancelStart()
            try {
                controller?.stopLoop()
            } catch (_: Exception) {
            }
            try {
                tunnel?.close()
            } catch (_: Exception) {
            }
        }
        stopWorker.shutdown()
        try { stopWorker.awaitTermination(2, TimeUnit.SECONDS) } catch (_: InterruptedException) { Thread.currentThread().interrupt() }
        statsWorker.shutdownNow()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        instance = null
        super.onDestroy()
    }

    override fun startup(): Long {
        publish("connected", "هسته Xray شروع شد")
        return 0L
    }

    override fun shutdown(): Long {
        publish("disconnected", "هسته Xray متوقف شد")
        return 0L
    }

    override fun onEmitStatus(code: Long, message: String?): Long {
        if (!message.isNullOrBlank()) {
            publish(if (code == 0L) "message" else "error", message)
        }
        return 0L
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "VPN13 connection",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "VPN13 active tunnel status"
                setShowBadge(false)
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    private fun buildNotification(): Notification {
        val openApp = packageManager.getLaunchIntentForPackage(packageName)
        val pending = openApp?.let {
            PendingIntent.getActivity(
                this,
                0,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        // Keep the persistent notification compact: show only live transfer rates.
        // Session totals and detailed counters remain available on the in-app Statistics tab.
        fun isolated(value: String) = "\u2068$value\u2069"
        val notificationText = when {
            prewarming -> "در حال آماده‌سازی اتصال سریع"
            warmStandby -> "آماده‌باش فعال؛ Aether و Psiphon آماده‌اند"
            else -> "↓ ${isolated(formatSpeed(currentDownloadSpeed))}   ↑ ${isolated(formatSpeed(currentUploadSpeed))}"
        }
        return builder
            .setContentTitle(profileName)
            .setContentText(notificationText)
            .setStyle(Notification.BigTextStyle().bigText(notificationText).setBigContentTitle(profileName))
            .setSmallIcon(applicationInfo.icon)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(pending)
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                if (warmStandby) "قطع کامل" else "قطع اتصال",
                PendingIntent.getService(
                    this,
                    1314,
                    Intent(this, XrayVpnService::class.java).setAction(ACTION_STOP),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            )
            .build()
    }

    private fun startStatsPolling(core: CoreController, resetCounters: Boolean = true) {
        stopStatsPolling()
        if (resetCounters) {
            currentUploadSpeed = 0L
            currentDownloadSpeed = 0L
            currentUploadTotal = 0L
            currentDownloadTotal = 0L
            lastUploadSample = 0L
            lastDownloadSample = 0L
        }
        lastStatsSampleNanos = System.nanoTime()
        // Refresh once per second so notification speeds reflect live traffic.
        val intervalSeconds = 1L
        statsTask = statsWorker.scheduleWithFixedDelay({
            if (controller !== core || !core.isRunning) return@scheduleWithFixedDelay
            try {
                var uploaded = 0L
                var downloaded = 0L
                core.queryAllOutboundTrafficStats().split(';').forEach { entry ->
                    if (entry.isBlank()) return@forEach
                    val parts = entry.split(',', limit = 3)
                    if (parts.size != 3 || parts[0] == "blocked") return@forEach
                    val bytes = parts[2].toLongOrNull() ?: return@forEach
                    when (parts[1]) {
                        "uplink" -> uploaded += bytes
                        "downlink" -> downloaded += bytes
                    }
                }
                // QueryAllOutboundTrafficStats atomically READS AND RESETS counters.
                // Values returned here are bytes since the previous poll, not lifetime totals.
                val nowNanos = System.nanoTime()
                val elapsedSeconds = ((nowNanos - lastStatsSampleNanos).coerceAtLeast(1L)) / 1_000_000_000.0
                currentUploadSpeed = (uploaded / elapsedSeconds).toLong()
                currentDownloadSpeed = (downloaded / elapsedSeconds).toLong()
                lastStatsSampleNanos = nowNanos
                currentUploadTotal += uploaded
                currentDownloadTotal += downloaded
                publishEvent(currentState, currentMessage)
                updateNotification()
            } catch (_: Exception) {
                // Stats polling must not interrupt an active VPN session.
            }
        }, intervalSeconds, intervalSeconds, TimeUnit.SECONDS)
    }

    private fun localizedNumber(value: Double, fractionDigits: Int): String {
        return java.text.NumberFormat.getNumberInstance(java.util.Locale("fa")).apply {
            minimumFractionDigits = fractionDigits
            maximumFractionDigits = fractionDigits
        }.format(value)
    }

    private fun formatSpeed(bytesPerSecond: Long): String {
        val speed = bytesPerSecond.coerceAtLeast(0L).toDouble()
        return when {
            speed >= 1_073_741_824.0 -> "${localizedNumber(speed / 1_073_741_824.0, 2)} گیگابایت بر ثانیه"
            speed >= 1_048_576.0 -> "${localizedNumber(speed / 1_048_576.0, 2)} مگابایت بر ثانیه"
            speed >= 1_024.0 -> "${localizedNumber(speed / 1_024.0, 1)} کیلوبایت بر ثانیه"
            else -> "${localizedNumber(speed, 0)} بایت بر ثانیه"
        }
    }

    private fun formatDataSize(bytes: Long): String {
        val size = bytes.coerceAtLeast(0L).toDouble()
        return when {
            size >= 1_073_741_824.0 -> "${localizedNumber(size / 1_073_741_824.0, 2)} گیگابایت"
            size >= 1_048_576.0 -> "${localizedNumber(size / 1_048_576.0, 2)} مگابایت"
            size >= 1_024.0 -> "${localizedNumber(size / 1_024.0, 1)} کیلوبایت"
            else -> "${localizedNumber(size, 0)} بایت"
        }
    }

    private fun updateNotification() {
        if (currentState != "connected" && !warmStandby) return
        getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, buildNotification())
    }

    private fun updateUiVisibility(foreground: Boolean) {
        if (uiForeground == foreground) return
        uiForeground = foreground
        controller?.takeIf { it.isRunning }?.let { startStatsPolling(it, resetCounters = false) }
    }

    private fun stopStatsPolling() {
        statsTask?.cancel(false)
        statsTask = null
    }

    private fun publish(state: String, message: String) {
        publishEvent(state, message)
        if (state == "connected" || state == "disconnecting" || warmStandby || prewarming) {
            val manager = getSystemService(NotificationManager::class.java)
            manager.notify(NOTIFICATION_ID, buildNotification())
        }
    }

    companion object {
        const val ACTION_START = "com.vpn13.vpn13_client.action.START_XRAY"
        const val ACTION_PRECONNECT = "com.vpn13.vpn13_client.action.PRECONNECT_XRAY"
        const val ACTION_STOP = "com.vpn13.vpn13_client.action.STOP_XRAY"
        const val ACTION_UI_FOREGROUND = "com.vpn13.vpn13_client.action.UI_FOREGROUND"
        const val ACTION_UI_BACKGROUND = "com.vpn13.vpn13_client.action.UI_BACKGROUND"
        @Volatile private var instance: XrayVpnService? = null

        fun updateAppVisibility(foreground: Boolean) {
            instance?.updateUiVisibility(foreground)
        }

        fun isSessionActive(): Boolean = currentState in setOf("connecting", "connected", "disconnecting")
        const val EXTRA_CONFIG = "xray_config"
        const val EXTRA_AETHER_LINK = "aether_link"
        const val EXTRA_PROFILE_NAME = "profile_name"
        const val EXTRA_DNS = "dns_address"
        const val EXTRA_EXCLUDED_APPS = "excluded_apps"
        private const val CHANNEL_ID = "vpn13_xray"
        private const val NOTIFICATION_ID = 1313

        @Volatile var eventSink: io.flutter.plugin.common.EventChannel.EventSink? = null
        @Volatile private var currentState = "disconnected"
        @Volatile private var currentMessage = "آماده اتصال"
        @Volatile private var currentUploadSpeed = 0L
        @Volatile private var currentDownloadSpeed = 0L
        @Volatile private var currentUploadTotal = 0L
        @Volatile private var currentDownloadTotal = 0L
        private val mainHandler = Handler(Looper.getMainLooper())

        fun statusSnapshot(): Map<String, Any> = mapOf(
            "state" to currentState,
            "message" to currentMessage,
            "uploadSpeed" to currentUploadSpeed,
            "downloadSpeed" to currentDownloadSpeed,
            "uploadTotal" to currentUploadTotal,
            "downloadTotal" to currentDownloadTotal
        )

        private fun publishEvent(state: String, message: String) {
            currentState = state
            currentMessage = message
            mainHandler.post { eventSink?.success(statusSnapshot()) }
        }
    }
}
