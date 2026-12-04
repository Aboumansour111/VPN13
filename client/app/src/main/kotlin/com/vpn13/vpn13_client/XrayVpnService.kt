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
    @Volatile private var warmAetherLink: String? = null
    @Volatile private var activeAetherLink: String? = null
    @Volatile private var activeConfig: String? = null
    /** Wall-clock start of the current routed session; drives the notification chronometer. */
    @Volatile private var connectedSinceMillis = 0L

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
                    DiagnosticsStore.record(applicationContext, "connection_failed", "error=empty_config")
                    publish("error", "کانفیگ Xray خالی است")
                    stopSelf()
                    return START_NOT_STICKY
                }
                profileName = intent.getStringExtra(EXTRA_PROFILE_NAME)?.takeIf { it.isNotBlank() } ?: "VPN13"
                connectedSinceMillis = 0L
                startForeground(NOTIFICATION_ID, buildNotification(stateOverride = "connecting"))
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
            DiagnosticsStore.record(applicationContext, "connection_failed", "total_ms=$failedTotalMs error_class=${error.javaClass.simpleName} error=${error.message ?: ""}")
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
            warmAetherLink = aetherLink
            connectedSinceMillis = 0L
            currentUploadSpeed = 0L
            currentDownloadSpeed = 0L
            publish("disconnected", "آماده‌باش فعال است؛ Psiphon و Aether روشن مانده‌اند")
            getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, buildNotification())
            DiagnosticsStore.record(applicationContext, "warm_standby_ready", "duration_ms=${android.os.SystemClock.elapsedRealtime() - startedAt} aether_running=true routes=none")
        } catch (error: Exception) {
            DiagnosticsStore.record(applicationContext, "warm_standby_failed", "error_class=${error.javaClass.simpleName}")
            android.util.Log.e("VPN13-Startup", "Warm standby failed", error)
            warmStandby = false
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
            connectedSinceMillis = 0L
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
            if (code != 0L) {
                DiagnosticsStore.record(applicationContext, "core_status_error", "code=$code error=$message")
            }
            publish(if (code == 0L) "message" else "error", message)
        }
        return 0L
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // Name/description updates apply to the existing channel; importance
            // stays LOW (silent, no heads-up, no vibration).
            val channel = NotificationChannel(
                CHANNEL_ID,
                "وضعیت اتصال VPN13",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "نمایش وضعیت اتصال، سرور فعال، سرعت لحظه‌ای و دکمه قطع اتصال"
                setShowBadge(false)
                setSound(null, null)
                enableVibration(false)
                enableLights(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    /**
     * Foreground-service notification in the «ترنج و لچک» style: white woven
     * shamseh glyph in the status bar, gold accent, Persian status title, the
     * server name in the header, live ↓/↑ rates, a system chronometer for the
     * session length and a «قطع اتصال» action that stops (or, for Aether,
     * parks in warm standby) exactly like the in-app button.
     */
    private fun buildNotification(stateOverride: String? = null): Notification {
        val state = stateOverride ?: currentState
        val openApp = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        }
        val pending = openApp?.let {
            PendingIntent.getActivity(
                this,
                0,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }
        val stopPending = PendingIntent.getService(
            this,
            1314,
            Intent(this, XrayVpnService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
                .setPriority(Notification.PRIORITY_LOW)
                .setSound(null)
        }
        // First-strong isolates keep Persian numerals/units from reordering the arrows.
        fun isolated(value: String) = "\u2068$value\u2069"
        val server = isolated(profileName)
        val connected = state == "connected" && !warmStandby
        val title: String
        val text: String
        val details: String
        when {
            warmStandby -> {
                title = "VPN13 • آماده‌باش"
                text = "ترافیک دستگاه آزاد است؛ Psiphon و Aether روشن مانده‌اند"
                details = "$text\nبرای اتصال دوباره برنامه را باز کنید یا «قطع کامل» را بزنید."
            }
            connected -> {
                val rates = "↓ ${isolated(formatSpeed(currentDownloadSpeed))}   ↑ ${isolated(formatSpeed(currentUploadSpeed))}"
                title = "VPN13 • متصل"
                text = rates
                details = "سرور: $server\n$rates\nمصرف این نشست: ↓ ${isolated(formatDataSize(currentDownloadTotal))}   ↑ ${isolated(formatDataSize(currentUploadTotal))}"
            }
            state == "disconnecting" -> {
                title = "VPN13 • در حال قطع اتصال…"
                text = server
                details = text
            }
            else -> {
                title = "VPN13 • در حال اتصال…"
                text = "در حال برقراری تونل امن با $server"
                details = text
            }
        }
        builder
            .setSmallIcon(R.drawable.ic_stat_vpn13)
            .setColor(if (connected) ACCENT_TEAL else ACCENT_INDIGO)
            .setContentTitle(title)
            .setContentText(text)
            .setSubText(profileName)
            .setStyle(Notification.BigTextStyle().bigText(details).setBigContentTitle(title))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setLocalOnly(true)
            .setContentIntent(pending)
            .addAction(
                Notification.Action.Builder(
                    android.graphics.drawable.Icon.createWithResource(this, R.drawable.ic_stat_vpn13),
                    if (warmStandby) "قطع کامل" else "قطع اتصال",
                    stopPending
                ).build()
            )
        if (connected && connectedSinceMillis > 0L) {
            builder.setShowWhen(true).setWhen(connectedSinceMillis).setUsesChronometer(true)
        } else {
            builder.setShowWhen(false).setUsesChronometer(false)
        }
        if (state == "connecting" || state == "disconnecting") {
            builder.setProgress(0, 0, true)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return builder.build()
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
        if (state == "connected" && connectedSinceMillis == 0L && !warmStandby) {
            connectedSinceMillis = System.currentTimeMillis()
        }
        publishEvent(state, message)
        if (state == "connected" || state == "connecting" || state == "disconnecting" || warmStandby) {
            val manager = getSystemService(NotificationManager::class.java)
            manager.notify(NOTIFICATION_ID, buildNotification())
        }
    }

    companion object {
        const val ACTION_START = "com.vpn13.vpn13_client.action.START_XRAY"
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
        /** «ترنج و لچک» accents: gold when connected, deep turquoise otherwise. */
        private const val ACCENT_INDIGO = 0xFF7C8CFF.toInt()
        private const val ACCENT_TEAL = 0xFF3DDCCB.toInt()

        private val statusFlow = kotlinx.coroutines.flow.MutableStateFlow(VpnStatus())
        /** Live service status, replacing the former Flutter EventChannel. */
        val status: kotlinx.coroutines.flow.StateFlow<VpnStatus> get() = statusFlow
        @Volatile private var currentState = "disconnected"
        @Volatile private var currentMessage = "آماده اتصال"
        @Volatile private var currentUploadSpeed = 0L
        @Volatile private var currentDownloadSpeed = 0L
        @Volatile private var currentUploadTotal = 0L
        @Volatile private var currentDownloadTotal = 0L
        private val mainHandler = Handler(Looper.getMainLooper())

        fun statusSnapshot(): VpnStatus = VpnStatus(
            state = currentState,
            message = currentMessage,
            uploadSpeed = currentUploadSpeed,
            downloadSpeed = currentDownloadSpeed,
            uploadTotal = currentUploadTotal,
            downloadTotal = currentDownloadTotal,
        )

        private fun publishEvent(state: String, message: String) {
            currentState = state
            currentMessage = message
            statusFlow.value = statusSnapshot()
        }
    }
}

/** One status event from the VPN service (same fields the Flutter event map carried). */
data class VpnStatus(
    val state: String = "disconnected",
    val message: String = "آماده اتصال",
    val uploadSpeed: Long = 0L,
    val downloadSpeed: Long = 0L,
    val uploadTotal: Long = 0L,
    val downloadTotal: Long = 0L,
)
