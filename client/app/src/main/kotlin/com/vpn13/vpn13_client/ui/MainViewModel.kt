package com.vpn13.vpn13_client.ui

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.vpn13.vpn13_client.VpnStatus
import com.vpn13.vpn13_client.core.InstalledApp
import com.vpn13.vpn13_client.core.PermissionBroker
import com.vpn13.vpn13_client.core.VpnEngine
import com.vpn13.vpn13_client.data.AccessRevokedException
import com.vpn13.vpn13_client.data.AccessStore
import com.vpn13.vpn13_client.data.Keys
import com.vpn13.vpn13_client.data.ServerItem
import com.vpn13.vpn13_client.data.ServerRepository
import com.vpn13.vpn13_client.data.SettingsStore
import com.vpn13.vpn13_client.engine.ConnectionDiagnostics
import com.vpn13.vpn13_client.engine.AmneziaWireGuardParser
import com.vpn13.vpn13_client.engine.EngineRouter
import kotlinx.coroutines.Job
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeout

enum class Gate { Checking, Login, Home }
enum class VpnPhase { Disconnected, Connecting, Connected, Disconnecting }

data class UiState(
    val gate: Gate = Gate.Checking,
    val gateMessage: String? = null,
    val dark: Boolean = true,
    val servers: List<ServerItem> = emptyList(),
    val selectedId: Int? = null,
    val loading: Boolean = true,
    val refreshing: Boolean = false,
    val busy: Boolean = false,
    val listError: String? = null,
    val connectionError: String? = null,
    val phase: VpnPhase = VpnPhase.Disconnected,
    val status: VpnStatus = VpnStatus(),
    val speedHistory: List<Float> = emptyList(),
    val uploadHistory: List<Float> = emptyList(),
    val connectedAt: Long? = null,
    val checkingHandshake: Boolean = false,
    val connectionPingMs: Int? = null,
    val pingResults: Map<Int, Int> = emptyMap(),
    val pingTesting: Set<Int> = emptySet(),
    val testingAll: Boolean = false,
    val dnsAddress: String = "1.1.1.1",
    val excludedApps: Set<String> = emptySet(),
    val installedApps: List<InstalledApp> = emptyList(),
    val appsLoading: Boolean = false,
) {
    val connected get() = phase == VpnPhase.Connected
    val selected get() = servers.firstOrNull { it.id == selectedId }
    val canCancel get() = checkingHandshake || phase == VpnPhase.Connecting || (busy && phase == VpnPhase.Disconnected)
    val waiting get() = phase == VpnPhase.Disconnecting || (busy && !canCancel)
    val canSelectServer get() = !busy && phase != VpnPhase.Connecting && phase != VpnPhase.Disconnecting
}

class MainViewModel(app: Application) : AndroidViewModel(app) {
    private val ctx get() = getApplication<Application>()
    private val settings = SettingsStore(app)
    private val access = AccessStore(app)
    private val repo = ServerRepository(app)

    private val _state = MutableStateFlow(UiState())
    val state: StateFlow<UiState> = _state.asStateFlow()
    private val _messages = MutableSharedFlow<String>(extraBufferCapacity = 8)
    val messages = _messages.asSharedFlow()

    private var cancelConnectRequested = false
    private var pingJob: Job? = null
    private var pingInFlight = false
    private var foreground = true
    private var homeStarted = false

    init {
        viewModelScope.launch {
            settings.migrateLegacy()
            val p = settings.prefs()
            _state.update {
                it.copy(
                    dark = p[Keys.dark] ?: true,
                    dnsAddress = p[Keys.dns] ?: "1.1.1.1",
                    excludedApps = p[Keys.excluded] ?: emptySet(),
                )
            }
            restoreAccess()
        }
    }

    private fun message(text: String) { _messages.tryEmit(text) }

    // ───────────── Access gate ─────────────

    private fun reasonText(reason: String): String = when (reason) {
        "disabled" -> "حساب شما غیرفعال شده است."
        "expired" -> "اعتبار حساب شما تمام شده است."
        "device_limit" -> "این حساب روی دستگاه دیگری فعال است و سقف دستگاه پر شده."
        "empty" -> "نام کاربری و رمز را وارد کنید."
        else -> "نام کاربری یا رمز عبور اشتباه است."
    }

    private suspend fun restoreAccess() {
        var authorized = false
        var msg: String? = null
        try {
            val user = access.username()
            val pass = access.password()
            if (!user.isNullOrEmpty() && !pass.isNullOrEmpty()) {
                val checkedAt = settings.prefs()[Keys.accessCheckedAt]
                val now = System.currentTimeMillis()
                if (checkedAt != null && now - checkedAt < ACCESS_INTERVAL_MS && !access.token().isNullOrEmpty()) {
                    authorized = true // reuse the local authorization for seven days
                } else try {
                    val r = access.login(user, pass)
                    if (r.valid) {
                        access.saveLogin(user, pass, r.token!!)
                        settings.set(Keys.accessCheckedAt, now); authorized = true
                    } else {
                        access.delete(); settings.remove(Keys.accessCheckedAt)
                        msg = reasonText(r.reason)
                    }
                } catch (_: Exception) {
                    authorized = true // network failure must not lock out a known user
                    msg = "بررسی دوره‌ای حساب به اینترنت دسترسی نداشت؛ از ورود ذخیره‌شده استفاده شد."
                }
            } else if (!access.read().isNullOrEmpty()) {
                access.delete(); settings.remove(Keys.accessCheckedAt)
                msg = "ورود با کد قدیمی برداشته شد؛ با نام کاربری و رمز وارد شوید."
            }
        } catch (_: Exception) {
            msg = "بازیابی اطلاعات ورود انجام نشد؛ دوباره برنامه را باز کنید."
        }
        _state.update { it.copy(gate = if (authorized) Gate.Home else Gate.Login, gateMessage = msg) }
        if (authorized) startHome()
    }

    /** Called when the script refuses the server list: the account was disabled or expired. */
    private fun revokeAccess(reason: String) {
        access.delete()
        viewModelScope.launch { settings.remove(Keys.accessCheckedAt) }
        if (_state.value.connected) disconnect()
        _state.update { it.copy(gate = Gate.Login, gateMessage = reasonText(reason)) }
    }

    /** User-initiated sign out: drop saved login, stop the tunnel, back to the login card. */
    fun logout() {
        if (_state.value.connected) disconnect()
        access.delete()
        viewModelScope.launch { settings.remove(Keys.accessCheckedAt) }
        _state.update { it.copy(gate = Gate.Login, gateMessage = "از حساب کاربری خارج شدید.") }
    }

    fun currentUsername(): String = access.username().orEmpty()

    /** Returns null on success, otherwise the error text shown on the login card. */
    suspend fun login(username: String, password: String): String? {
        val user = username.trim().lowercase()
        if (user.isEmpty() || password.isEmpty()) return reasonText("empty")
        val r = try {
            access.login(user, password)
        } catch (e: java.io.InterruptedIOException) {
            return "پاسخ سرور دریافت نشد؛ اتصال اینترنت را بررسی کنید."
        } catch (e: Exception) {
            return "ارتباط با سرور برقرار نشد؛ اینترنت را بررسی و دوباره تلاش کنید. (${e.javaClass.simpleName})"
        }
        if (!r.valid) return reasonText(r.reason)
        // Server accepted the login. Local storage problems must not look like a network error
        // or block the user: keep going even if saving fails (they'll just log in again next time).
        runCatching { access.saveLogin(user, password, r.token!!) }
        runCatching { settings.set(Keys.accessCheckedAt, System.currentTimeMillis()) }
        _state.update { it.copy(gate = Gate.Home, gateMessage = null) }
        if (homeStarted) viewModelScope.launch { loadServers(force = true) } else startHome()
        return null
    }

    fun toggleDark() {
        val next = !_state.value.dark
        _state.update { it.copy(dark = next) }
        viewModelScope.launch { settings.set(Keys.dark, next) }
    }

    // ───────────── Home ─────────────

    private fun startHome() {
        if (homeStarted) return
        homeStarted = true
        viewModelScope.launch { VpnEngine.status.collect(::handleStatus) }
        viewModelScope.launch { loadServers() }
        viewModelScope.launch {
            while (isActive) {
                delay(SERVERS_REFRESH_MS)
                if (foreground) loadServers()
            }
        }
    }

    fun onForeground(value: Boolean) { foreground = value }

    private fun handleStatus(event: VpnStatus) {
        if (event.state == "error") {
            _state.update { it.copy(connectionPingMs = null, connectionError = event.message.ifEmpty { "خطا در هسته Xray" }) }
            setPhase(VpnPhase.Disconnected)
            return
        }
        val next = when (event.state) {
            "connected" -> VpnPhase.Connected
            "connecting" -> VpnPhase.Connecting
            "disconnecting" -> VpnPhase.Disconnecting
            "disconnected" -> VpnPhase.Disconnected
            else -> _state.value.phase
        }
        setPhase(next)
        _state.update { s ->
            if (event.state == "connected") s.copy(
                status = event, connectionError = null,
                speedHistory = (s.speedHistory + event.downloadSpeed.toFloat()).takeLast(HISTORY),
                uploadHistory = (s.uploadHistory + event.uploadSpeed.toFloat()).takeLast(HISTORY),
            ) else s.copy(status = event)
        }
    }

    private fun setPhase(value: VpnPhase) {
        val before = _state.value.phase
        val became = value == VpnPhase.Connected && before != VpnPhase.Connected
        if (became) {
            _state.update { it.copy(phase = value, connectedAt = System.currentTimeMillis(), connectionError = null, speedHistory = emptyList(), uploadHistory = emptyList()) }
            startConnectionPingMonitor()
        } else if (value != VpnPhase.Connected) {
            pingJob?.cancel(); pingJob = null
            _state.update { it.copy(phase = value, connectedAt = null) }
        } else _state.update { it.copy(phase = value) }
    }

    private suspend fun showServers(list: List<ServerItem>) {
        var id = settings.prefs()[Keys.selected]
        if (id == null || list.none { it.id == id }) {
            id = list.firstOrNull()?.id
            if (id == null) settings.remove(Keys.selected) else settings.set(Keys.selected, id)
        }
        _state.update { it.copy(servers = list, selectedId = id, loading = false) }
    }

    private val serversLock = Mutex()

    fun refreshServers() {
        if (_state.value.refreshing) return
        viewModelScope.launch { loadServers(force = true) }
    }

    /** One load at a time: startup, the hourly timer and the user's refresh used to race each other. */
    private suspend fun loadServers(force: Boolean = false) = serversLock.withLock {
        val p = settings.prefs()
        val cached = p[Keys.serversCache]?.let { runCatching { repo.parse(it) }.getOrNull() }
        val cachedAt = p[Keys.serversFetchedAt]
        if (!force && cached != null) {
            showServers(cached)
            if (cachedAt != null && System.currentTimeMillis() - cachedAt < SERVERS_REFRESH_MS) {
                _state.update { it.copy(listError = null) }; return@withLock
            }
        }
        _state.update { it.copy(loading = cached == null && it.servers.isEmpty(), refreshing = force, listError = null) }
        try {
            val body = fetchWithRetry(force)
            val list = repo.parse(body)
            if (list.isEmpty()) throw java.io.IOException("empty list")
            settings.set(Keys.serversCache, body)
            settings.set(Keys.serversFetchedAt, System.currentTimeMillis())
            val before = _state.value.servers.size
            showServers(list)
            _state.update { it.copy(listError = null, refreshing = false) }
            if (force) message(if (list.size == before) "فهرست به‌روز است · ${list.size} سرور" else "سرورها به‌روز شدند · ${list.size} سرور")
        } catch (e: kotlinx.coroutines.CancellationException) {
            _state.update { it.copy(loading = false, refreshing = false) }; throw e
        } catch (e: AccessRevokedException) {
            _state.update { it.copy(loading = false, refreshing = false) }
            revokeAccess(e.reason)
        } catch (e: Exception) {
            if (_state.value.servers.isEmpty()) {
                (cached ?: repo.bundled())?.takeIf { it.isNotEmpty() }?.let { showServers(it) }
            }
            val reason = friendlyNetError(e)
            _state.update {
                it.copy(
                    loading = false, refreshing = false,
                    listError = if (it.servers.isNotEmpty()) "به‌روزرسانی انجام نشد ($reason)؛ فهرست ذخیره‌شده نمایش داده می‌شود."
                    else "دریافت فهرست سرورها ناموفق بود ($reason).",
                )
            }
            if (force) message("به‌روزرسانی ناموفق: $reason")
        }
    }

    private suspend fun fetchWithRetry(force: Boolean): String = try {
        repo.fetch(force)
    } catch (e: kotlinx.coroutines.CancellationException) { throw e
    } catch (e: AccessRevokedException) { throw e
    } catch (first: Exception) {
        delay(1500)
        repo.fetch(true)
    }

    private fun friendlyNetError(e: Exception): String = when (e) {
        is java.net.SocketTimeoutException, is java.io.InterruptedIOException -> "پاسخ سرور دیر رسید"
        is java.net.UnknownHostException -> "اینترنت در دسترس نیست"
        is javax.net.ssl.SSLException -> "خطای اتصال امن"
        is kotlinx.serialization.SerializationException -> "فایل سرورها نامعتبر است"
        else -> e.message?.takeIf { it.startsWith("HTTP") } ?: "خطای شبکه"
    }

    fun onPowerTap() {
        val s = _state.value
        if (s.waiting || s.selected == null) return
        if (s.connected || s.canCancel) disconnect() else connect()
    }

    fun connect() {
        val s = _state.value
        val server = s.selected ?: return
        if (s.busy) return
        val isAether = EngineRouter.isAether(server.config)
        val isAmnezia = AmneziaWireGuardParser.looksLikeConfig(server.config)
        cancelConnectRequested = false
        _state.update { it.copy(busy = true, checkingHandshake = true, connectionPingMs = null, connectionError = null) }
        viewModelScope.launch {
            var stage = "parse"
            VpnEngine.record(ctx, "connect_attempt", ConnectionDiagnostics.describeProfile(server.config))
            try {
                val dns = _state.value.dnsAddress
                val xrayConfig = if (isAmnezia) "" else EngineRouter.toXrayConfiguration(server.config, dns)
                VpnEngine.record(ctx, "profile_parsed", if (isAmnezia) "engine=amneziawg-native" else ConnectionDiagnostics.describeXrayConfig(xrayConfig))
                stage = "notification_permission"
                try {
                    val granted = PermissionBroker.requestNotifications()
                    VpnEngine.record(ctx, "notification_permission", "granted=$granted")
                } catch (e: Exception) {
                    VpnEngine.record(ctx, "notification_permission_error", ConnectionDiagnostics.sanitize(e))
                }
                if (cancelConnectRequested) { VpnEngine.record(ctx, "connect_cancelled", "stage=$stage"); return@launch }
                stage = "vpn_permission"
                val granted = PermissionBroker.requestVpn()
                VpnEngine.record(ctx, "vpn_permission", "granted=$granted")
                if (cancelConnectRequested) { VpnEngine.record(ctx, "connect_cancelled", "stage=$stage"); return@launch }
                if (!granted) throw IllegalStateException("مجوز VPN صادر نشد.")

                // Aether's SOCKS listener exists only after the native process starts.
                if (!isAether && !isAmnezia) {
                    stage = "preconnect_test"
                    try {
                        val d = withTimeout(30_000) { VpnEngine.measureOutboundDelay(ctx, xrayConfig) }
                        VpnEngine.record(ctx, "preconnect_test_ok", "delay_ms=$d")
                        if (cancelConnectRequested) { VpnEngine.record(ctx, "connect_cancelled", "stage=$stage"); return@launch }
                        _state.update { it.copy(connectionPingMs = d) }
                    } catch (e: Exception) {
                        val detail = if (e is TimeoutCancellationException) "timeout_s=30" else ConnectionDiagnostics.sanitize(e)
                        VpnEngine.record(ctx, "preconnect_test_failed", "$detail continuing=true")
                        if (!cancelConnectRequested) message("آزمایش اولیه سرور پاسخ نداد؛ اتصال ادامه می‌یابد.")
                    }
                }
                if (cancelConnectRequested) { VpnEngine.record(ctx, "connect_cancelled", "stage=$stage"); return@launch }
                _state.update { it.copy(checkingHandshake = false) }
                stage = "start_service"
                VpnEngine.record(ctx, "service_start_requested", "aether=$isAether amneziawg=$isAmnezia")
                VpnEngine.connect(
                    ctx, xrayConfig, server.name, dns, _state.value.excludedApps.toList(),
                    if (isAether) server.config else null,
                    if (isAmnezia) server.config else null,
                )
            } catch (e: Exception) {
                VpnEngine.record(ctx, "connect_failed", "stage=$stage error_type=${e.javaClass.simpleName} error=${ConnectionDiagnostics.sanitize(e)}")
                _state.update { it.copy(checkingHandshake = false, connectionPingMs = null, connectionError = "اتصال برقرار نشد.\n${e.message ?: e}") }
                message("اتصال برقرار نشد.")
            } finally {
                _state.update { it.copy(busy = false, checkingHandshake = false) }
            }
        }
    }

    fun disconnect() {
        val s = _state.value
        val cancelling = s.checkingHandshake || s.phase == VpnPhase.Connecting || (s.busy && s.phase == VpnPhase.Disconnected)
        if (s.busy && !cancelling) return
        if (cancelling) cancelConnectRequested = true
        _state.update { it.copy(busy = !cancelling || it.busy, connectionPingMs = null, checkingHandshake = false) }
        try { VpnEngine.disconnect(ctx) } catch (e: Exception) { _state.update { it.copy(connectionError = e.toString()) } }
        if (!cancelling) _state.update { it.copy(busy = false) }
    }

    fun selectServer(server: ServerItem) {
        val s = _state.value
        if (!s.canSelectServer || server.id == s.selectedId) return
        val wasConnected = s.connected
        viewModelScope.launch {
            settings.set(Keys.selected, server.id)
            _state.update { it.copy(selectedId = server.id, connectionError = null, connectionPingMs = null) }
            if (wasConnected) connect()
        }
    }

    private fun startConnectionPingMonitor() {
        pingJob?.cancel()
        val server = _state.value.selected ?: return
        if (!EngineRouter.isAether(server.config)) return
        pingJob = viewModelScope.launch {
            while (isActive) { refreshConnectionPing(); delay(30_000) }
        }
    }

    private suspend fun refreshConnectionPing() {
        val server = _state.value.selected ?: return
        if (!_state.value.connected || !EngineRouter.isAether(server.config) || pingInFlight) return
        pingInFlight = true
        try {
            val d = VpnEngine.measureAetherPing(ctx, server.config)
            if (_state.value.connected && _state.value.selectedId == server.id) _state.update { it.copy(connectionPingMs = d) }
        } catch (_: Exception) { // keep the last value; next probe retries
        } finally { pingInFlight = false }
    }

    private suspend fun runPingTest(server: ServerItem) {
        _state.update { it.copy(pingTesting = it.pingTesting + server.id) }
        try {
            val d = if (EngineRouter.isAether(server.config)) VpnEngine.measureAetherPing(ctx, server.config)
            else VpnEngine.measureOutboundDelay(ctx, EngineRouter.toXrayConfiguration(server.config, _state.value.dnsAddress))
            _state.update {
                it.copy(pingResults = it.pingResults + (server.id to d),
                    connectionPingMs = if (it.selectedId == server.id && it.connected) d else it.connectionPingMs)
            }
        } catch (e: Exception) {
            VpnEngine.record(ctx, "ping_test_failed", "${ConnectionDiagnostics.describeProfile(server.config)} error_type=${e.javaClass.simpleName} error=${ConnectionDiagnostics.sanitize(e)}")
            _state.update { it.copy(pingResults = it.pingResults + (server.id to -1)) }
        } finally {
            _state.update { it.copy(pingTesting = it.pingTesting - server.id) }
        }
    }

    fun testServer(server: ServerItem) {
        val s = _state.value
        if (s.testingAll || server.id in s.pingTesting) return
        viewModelScope.launch { runPingTest(server) }
    }

    fun testAll() {
        if (_state.value.testingAll || _state.value.servers.isEmpty()) return
        _state.update { it.copy(testingAll = true) }
        viewModelScope.launch {
            try { for (s in _state.value.servers) runPingTest(s) } finally { _state.update { it.copy(testingAll = false) } }
        }
    }

    // ───────────── Settings ─────────────

    /** Returns an error message, or null when saved. */
    fun saveDns(input: String): String? {
        val value = input.trim()
        val unbracketed = value.removePrefix("[").removeSuffix("]")
        val isIp = com.vpn13.vpn13_client.engine.ShareUri.isIpv4Literal(value) || com.vpn13.vpn13_client.engine.ShareUri.isIpv6Literal(unbracketed)
        val host = value.removeSuffix(".")
        val labels = host.split('.')
        val validHost = host.length <= 253 && labels.isNotEmpty() && labels.all { l ->
            l.isNotEmpty() && l.length <= 63 && Regex("^[a-zA-Z0-9](?:[a-zA-Z0-9-]*[a-zA-Z0-9])?$").matches(l)
        }
        if (value.isEmpty() || (!isIp && !validHost)) return "آدرس DNS معتبر نیست؛ IP یا نام میزبان وارد کنید."
        val normalized = if (com.vpn13.vpn13_client.engine.ShareUri.isIpv6Literal(unbracketed)) unbracketed else value
        _state.update { it.copy(dnsAddress = normalized) }
        viewModelScope.launch { settings.set(Keys.dns, normalized) }
        return null
    }

    fun loadInstalledApps() {
        if (_state.value.appsLoading) return
        _state.update { it.copy(appsLoading = true) }
        viewModelScope.launch {
            try { _state.update { it.copy(installedApps = VpnEngine.installedApps(ctx)) } }
            catch (e: Exception) { message("دریافت برنامه‌ها ناموفق بود: $e") }
            finally { _state.update { it.copy(appsLoading = false) } }
        }
    }

    fun saveExcluded(apps: Set<String>) {
        _state.update { it.copy(excludedApps = apps) }
        viewModelScope.launch { settings.set(Keys.excluded, apps) }
    }

    fun shareDiagnostics(context: android.content.Context) {
        try { VpnEngine.shareDiagnostics(context) } catch (e: Exception) { message("ساخت گزارش عیب‌یابی ناموفق بود: $e") }
    }

    companion object {
        private const val ACCESS_INTERVAL_MS = 7L * 24 * 3600 * 1000
        private const val SERVERS_REFRESH_MS = 3600_000L
        private const val HISTORY = 60
    }
}
