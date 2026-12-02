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
            val safeDetails = details
                .replace(Regex("(?i)(password|token|secret|uuid|public.?key|private.?key)=?[^\\s,;]+"), "$1=[redacted]")
                .replace(Regex("[\\r\\n]"), " ")
                .take(500)
            file.appendText("$timestamp | $safeEvent | $safeDetails\n")
        } catch (_: Exception) {
            // Diagnostics must never interfere with VPN startup or shutdown.
        }
    }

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
                appendLine("App version: ${info.versionName} (${info.longVersionCode})")
            } catch (_: Exception) { }
            appendLine("Profiles, server addresses, credentials and access codes are not included.")
            appendLine("--- events ---")
        }
        file.writeText(header)
        if (source.isFile) file.appendText(source.readText()) else file.appendText("No connection events recorded yet.\n")
        return file
    }
}
