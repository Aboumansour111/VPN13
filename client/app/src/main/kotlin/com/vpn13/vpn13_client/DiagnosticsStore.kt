package com.vpn13.vpn13_client

import android.content.Context
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Small private diagnostic log containing timing markers, never raw profile/config data. */
object DiagnosticsStore {
    private const val FILE_NAME = "vpn13-diagnostics.log"
    private const val MAX_BYTES = 256 * 1024

    @Synchronized
    fun record(context: Context, event: String, details: String = "") {
        try {
            val file = File(context.filesDir, FILE_NAME)
            if (file.exists() && file.length() > MAX_BYTES) {
                val previous = file.readLines().takeLast(300)
                file.writeText(previous.joinToString("\n", postfix = "\n"))
            }
            val timestamp = SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS", Locale.US).format(Date())
            val safeEvent = event.replace(Regex("[\\r\\n]"), " ").take(100)
            val safeDetails = scrub(details)
                .replace(Regex("[\\r\\n]"), " ")
                .take(500)
            file.appendText("$timestamp | $safeEvent | $safeDetails\n")
        } catch (_: Exception) {
            // Diagnostics must never interfere with VPN startup or shutdown.
        }
    }

    private val linkPattern = Regex("\\b[a-zA-Z][a-zA-Z0-9+.\\-]*://\\S+")
    private val jsonSecretPattern = Regex(
        "(?i)\"(password|pass|id|uuid|psk|key|publicKey|privateKey|secretKey|auth|shortId)\"\\s*:\\s*\"[^\"]*\""
    )
    private val bracketedIpPattern = Regex("\\[[0-9a-fA-F:.%a-zA-Z]+\\]")
    private val ipv6Pattern = Regex("\\b(?:[0-9a-fA-F]{1,4}:){2,7}(?::?[0-9a-fA-F]{1,4})?")
    private val ipv4Pattern = Regex("\\b\\d{1,3}(?:\\.\\d{1,3}){3}\\b")
    private val tokenPattern = Regex(
        "(?=[A-Za-z0-9+/_\\-]*\\d)(?=[A-Za-z0-9+/_\\-]*[A-Za-z])[A-Za-z0-9+/_\\-]{16,}={0,2}"
    )

    /** Removes credentials, share links, server addresses and key-like tokens. */
    fun scrub(details: String): String = details
        .replace(linkPattern, "<link>")
        .replace(jsonSecretPattern) { "\"${it.groupValues[1]}\":\"<redacted>\"" }
        .replace(Regex("(?i)(password|token|secret|uuid|public.?key|private.?key)=?[^\\s,;]+"), "[redacted]")
        .replace(bracketedIpPattern, "<ip>")
        .replace(ipv6Pattern, "<ip>")
        .replace(ipv4Pattern, "<ip>")
        .replace(tokenPattern, "<redacted>")

    fun reportFile(context: Context): File {
        val file = File(context.cacheDir, FILE_NAME)
        val source = File(context.filesDir, FILE_NAME)
        val header = buildString {
            appendLine("VPN13 connection diagnostics")
            appendLine("Generated: ${Date()}")
            appendLine("Android: ${android.os.Build.VERSION.RELEASE} (SDK ${android.os.Build.VERSION.SDK_INT})")
            appendLine("Device: ${android.os.Build.MANUFACTURER} ${android.os.Build.MODEL}")
            try {
                val info = context.packageManager.getPackageInfo(context.packageName, 0)
                appendLine("App version: ${info.versionName} ")
            } catch (_: Exception) { }
            appendLine("Profiles, server addresses, credentials and access codes are not included.")
            appendLine("--- events ---")
        }
        file.writeText(header)
        if (source.isFile) file.appendText(source.readText()) else file.appendText("No connection events recorded yet.\n")
        return file
    }

    fun readLog(context: Context): String {
        val source = File(context.filesDir, FILE_NAME)
        return if (source.isFile) source.readText() else ""
    }

    @Synchronized
    fun clear(context: Context) {
        try { File(context.filesDir, FILE_NAME).delete() } catch (_: Exception) { }
    }
}
