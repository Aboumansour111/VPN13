package com.vpn13.vpn13_client.engine

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull

/**
 * Dart-style dynamic JSON for a faithful port of the former Dart parser:
 * objects are insertion-ordered [MutableMap]s, arrays are [MutableList]s,
 * numbers are [Long]/[Double], plus [String], [Boolean] and null.
 */
typealias JMap = MutableMap<String, Any?>
typealias JList = MutableList<Any?>

class JsonFormatException(message: String) : IllegalArgumentException(message)

@OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)
object JsonAny {
    private val strict = Json { isLenient = false }
    private val pretty = Json { prettyPrint = true; prettyPrintIndent = "  " }

    fun decode(text: String): Any? = try {
        fromElement(strict.parseToJsonElement(text))
    } catch (e: Exception) {
        throw JsonFormatException("FormatException: ${e.message}")
    }

    fun tryDecode(text: String): Any? = try { decode(text) } catch (_: Exception) { null }

    fun encode(value: Any?): String = toElement(value).toString()
    fun encodePretty(value: Any?): String = pretty.encodeToString(JsonElement.serializer(), toElement(value))

    fun fromElement(element: JsonElement): Any? = when (element) {
        is JsonNull -> null
        is JsonObject -> LinkedHashMap<String, Any?>().also { m -> element.forEach { (k, v) -> m[k] = fromElement(v) } }
        is JsonArray -> element.mapTo(ArrayList()) { fromElement(it) }
        is JsonPrimitive -> when {
            element.isString -> element.content
            element.booleanOrNull != null -> element.booleanOrNull
            element.longOrNull != null -> element.longOrNull
            else -> element.doubleOrNull
        }
    }

    fun toElement(value: Any?): JsonElement = when (value) {
        null -> JsonNull
        is JsonElement -> value
        is String -> JsonPrimitive(value)
        is Boolean -> JsonPrimitive(value)
        is Int -> JsonPrimitive(value.toLong())
        is Long -> JsonPrimitive(value)
        is Number -> JsonPrimitive(value)
        is Map<*, *> -> JsonObject(LinkedHashMap<String, JsonElement>().also { m -> value.forEach { (k, v) -> m[k.toString()] = toElement(v) } })
        is Iterable<*> -> JsonArray(value.map { toElement(it) })
        is Array<*> -> JsonArray(value.map { toElement(it) })
        else -> JsonPrimitive(value.toString())
    }
}

/** Mutable deep copy of a decoded map/list tree. */
@Suppress("UNCHECKED_CAST")
fun deepCopy(value: Any?): Any? = when (value) {
    is Map<*, *> -> LinkedHashMap<String, Any?>().also { m -> value.forEach { (k, v) -> m[k.toString()] = deepCopy(v) } }
    is Iterable<*> -> value.mapTo(ArrayList()) { deepCopy(it) }
    else -> value
}

@Suppress("UNCHECKED_CAST")
fun Any?.asJMap(): JMap? = this as? MutableMap<String, Any?>

@Suppress("UNCHECKED_CAST")
fun Any?.asJList(): JList? = this as? MutableList<Any?>

fun jmap(vararg pairs: Pair<String, Any?>): JMap = linkedMapOf(*pairs)
fun jlist(vararg items: Any?): JList = arrayListOf(*items)

/** Dart `int` check: integral JSON numbers only. */
fun Any?.dartInt(): Int? = when (this) {
    is Int -> this
    is Long -> if (this in Int.MIN_VALUE..Int.MAX_VALUE) toInt() else null
    is Short -> toInt()
    is Byte -> toInt()
    else -> null
}

/** Dart `value.toString()` for scalars (integers print without decimals). */
fun Any?.dartString(): String = when (this) {
    null -> "null"
    is Double -> if (this == Math.floor(this) && !isInfinite()) "${toLong()}.0" else toString()
    is Iterable<*> -> joinToString(", ", "[", "]") { it.dartString() }
    else -> toString()
}
