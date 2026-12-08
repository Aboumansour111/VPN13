package com.vpn13.vpn13_client.data

import android.content.Context
import android.util.Base64
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.core.stringSetPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import com.vpn13.vpn13_client.BuildConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.security.KeyStore
import java.security.PrivateKey
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

object AppConfig {
    const val APP_NAME = "VPN13"
    val version: String get() = BuildConfig.VERSION_NAME
    val serversJsonUrl: String get() = BuildConfig.SERVERS_URL
}

@Serializable
data class ServerItem(val id: Int, val name: String, val config: String, val description: String? = null)

@Serializable
private data class ServersDocument(val servers: List<ServerItem>)

private val Context.dataStore by preferencesDataStore("vpn13_settings")

object Keys {
    val dns = stringPreferencesKey("dnsAddress")
    val dark = booleanPreferencesKey("vpn13_dark_mode")
    val selected = intPreferencesKey("selectedServer")
    val excluded = stringSetPreferencesKey("excludedApps")
    val serversCache = stringPreferencesKey("vpn13_servers_cache_json")
    val serversFetchedAt = longPreferencesKey("vpn13_servers_fetched_at")
    val accessCheckedAt = longPreferencesKey("vpn13_access_checked_at")
    val migrated = booleanPreferencesKey("legacy_flutter_migrated")
}

private val json = Json { ignoreUnknownKeys = true; isLenient = true }

val http: OkHttpClient = OkHttpClient.Builder()
    .connectTimeout(15, TimeUnit.SECONDS).readTimeout(25, TimeUnit.SECONDS).callTimeout(40, TimeUnit.SECONDS)
    .retryOnConnectionFailure(true)
    .build()

class SettingsStore(private val context: Context) {
    private val store get() = context.dataStore
    suspend fun prefs(): Preferences = store.data.first()
    suspend fun <T> set(key: Preferences.Key<T>, value: T) { store.edit { it[key] = value } }
    suspend fun <T> remove(key: Preferences.Key<T>) { store.edit { it.remove(key) } }

    /**
     * One-shot import of the Flutter app's shared_preferences so an in-place
     * update keeps DNS, theme, selected server, excluded apps and server cache.
     */
    suspend fun migrateLegacy() = withContext(Dispatchers.IO) {
        if (prefs()[Keys.migrated] == true) return@withContext
        try {
            val all = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).all
            store.edit { p ->
                (all["flutter.dnsAddress"] as? String)?.let { p[Keys.dns] = it }
                (all["flutter.vpn13_dark_mode"] as? Boolean)?.let { p[Keys.dark] = it }
                (all["flutter.selectedServer"] as? Number)?.let { p[Keys.selected] = it.toInt() }
                (all["flutter.vpn13_servers_cache_json"] as? String)?.let { p[Keys.serversCache] = it }
                (all["flutter.vpn13_servers_fetched_at"] as? Number)?.let { p[Keys.serversFetchedAt] = it.toLong() }
                (all["flutter.vpn13_access_checked_at"] as? Number)?.let { p[Keys.accessCheckedAt] = it.toLong() }
                decodeFlutterList(all["flutter.excludedApps"])?.let { p[Keys.excluded] = it.toSet() }
            }
        } catch (_: Exception) { }
        set(Keys.migrated, true)
    }

    private fun decodeFlutterList(value: Any?): List<String>? {
        if (value is Set<*>) return value.map { it.toString() }
        val s = value as? String ?: return null
        val prefix = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu"
        if (!s.startsWith(prefix)) return null
        val body = s.removePrefix(prefix)
        return try {
            if (body.startsWith("!")) json.decodeFromString<List<String>>(body.substring(1))
            else java.io.ObjectInputStream(Base64.decode(body, Base64.DEFAULT).inputStream()).use { input ->
                (input.readObject() as List<*>).map { it.toString() }
            }
        } catch (_: Exception) { null }
    }
}

/** Encrypted access-code storage (replaces flutter_secure_storage). */
class AccessStore(private val context: Context) {
    private val prefs by lazy {
        EncryptedSharedPreferences.create(
            context, "vpn13_secure",
            MasterKey.Builder(context).setKeyScheme(MasterKey.KeyScheme.AES256_GCM).build(),
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
        )
    }

    fun read(): String? = prefs.getString(KEY, null) ?: migrateFlutterSecureStorage()?.also { write(it) }
    fun write(code: String) = prefs.edit().putString(KEY, code).apply()
    fun delete() = prefs.edit().remove(KEY).apply()

    /** Best-effort read of the flutter_secure_storage v9 default (RSA-wrapped AES/CBC) entry. */
    private fun migrateFlutterSecureStorage(): String? = try {
        val data = context.getSharedPreferences("FlutterSecureStorage", Context.MODE_PRIVATE)
        val raw = data.getString("VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIHNlY3VyZSBzdG9yYWdlCg_$KEY", null)
        val wrapped = context.getSharedPreferences("FlutterSecureKeyStorage", Context.MODE_PRIVATE)
            .getString("VGhpcyBpcyB0aGUga2V5IGZvciBhIHNlY3VyZSBzdG9yYWdlCg", null)
        if (raw == null || wrapped == null) null else {
            val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            val privateKey = ks.getKey("${context.packageName}.FlutterSecureStoragePluginKey", null) as PrivateKey
            val rsa = Cipher.getInstance("RSA/ECB/PKCS1Padding").apply { init(Cipher.UNWRAP_MODE, privateKey) }
            val aes = rsa.unwrap(Base64.decode(wrapped, Base64.DEFAULT), "AES", Cipher.SECRET_KEY) as javax.crypto.SecretKey
            val bytes = Base64.decode(raw, Base64.DEFAULT)
            val cipher = Cipher.getInstance("AES/CBC/PKCS7Padding")
            cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(aes.encoded, "AES"), IvParameterSpec(bytes.copyOfRange(0, 16)))
            String(cipher.doFinal(bytes, 16, bytes.size - 16), Charsets.UTF_8).takeIf { it.isNotEmpty() }
        }
    } catch (_: Throwable) { null }

    /** POST {action: validate, code} to the Apps Script; follow its redirect with GET. */
    suspend fun validate(code: String): Boolean = withContext(Dispatchers.IO) {
        val body = buildString {
            append("{\"action\":\"validate\",\"code\":")
            append(kotlinx.serialization.json.JsonPrimitive(code).toString())
            append('}')
        }.toRequestBody("application/json; charset=UTF-8".toMediaType())
        val noRedirect = http.newBuilder().followRedirects(false).followSslRedirects(false).build()
        val post = Request.Builder().url(AppConfig.serversJsonUrl).post(body).header("Accept", "application/json").build()
        var response = noRedirect.newCall(post).execute()
        if (response.code in setOf(301, 302, 303, 307, 308)) {
            val location = response.header("Location")
            response.close()
            if (location.isNullOrEmpty()) error("Validation redirect did not include a Location header")
            val target = post.url.resolve(location) ?: error("Invalid redirect")
            response = http.newCall(Request.Builder().url(target).get().build()).execute()
        }
        response.use { r ->
            if (r.code != 200) error("Validation server returned HTTP ${r.code}")
            val obj = json.parseToJsonElement(r.body?.string().orEmpty()) as? kotlinx.serialization.json.JsonObject
                ?: error("Invalid validation response")
            val success = (obj["success"] as? kotlinx.serialization.json.JsonPrimitive)?.content
            val valid = (obj["valid"] as? kotlinx.serialization.json.JsonPrimitive)
            if (success != "true" || valid == null || valid.isString || valid.content !in setOf("true", "false")) error("Invalid validation response")
            valid.content == "true"
        }
    }

    companion object { const val KEY = "vpn13_access_code" }
}

class ServerRepository(private val context: Context) {
    fun parse(raw: String): List<ServerItem> = json.decodeFromString<ServersDocument>(raw).servers

    fun bundled(): List<ServerItem>? = try {
        parse(context.assets.open("servers.json").bufferedReader().use { it.readText() })
    } catch (_: Exception) { null }

    /** Same request as before: no-cache headers, optional cache-busting `_refresh`. */
    suspend fun fetch(force: Boolean): String = withContext(Dispatchers.IO) {
        val base = AppConfig.serversJsonUrl
        val url = if (force) "$base${if (base.contains('?')) "&" else "?"}_refresh=${System.nanoTime() / 1000}" else base
        val request = Request.Builder().url(url)
            .header("Cache-Control", "no-cache, no-store, max-age=0").header("Pragma", "no-cache").get().build()
        http.newCall(request).execute().use { r ->
            if (r.code != 200) throw java.io.IOException("HTTP ${r.code}")
            val text = r.body?.string().orEmpty()
            parse(text) // validate before caching
            text
        }
    }
}
