package com.harrbor.harrbor_app

import android.content.Context
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import org.json.JSONObject

/** Your server, asked without opening Harrbor. Null from [of] when signed out. */
class HarrborServer private constructor(private val base: String, private val token: String) {
    fun json(path: String, method: String = "GET"): JSONObject =
        JSONObject(String(bytes(path, method), Charsets.UTF_8))

    fun bytes(path: String, method: String = "GET"): ByteArray {
        val connection = URL("$base$path").openConnection() as HttpURLConnection
        connection.requestMethod = method
        connection.connectTimeout = 15_000
        connection.readTimeout = 20_000
        connection.instanceFollowRedirects = false
        connection.setRequestProperty("Authorization", "Bearer $token")
        try {
            if (method == "POST") {
                connection.doOutput = true
                connection.setRequestProperty("Content-Type", "application/json")
                connection.outputStream.use { it.write("{}".toByteArray()) }
            }
            if (connection.responseCode !in 200..299) throw IOException("HTTP ${connection.responseCode}")
            return connection.inputStream.use { it.readBytes() }
        } finally {
            connection.disconnect()
        }
    }

    /** The server answered, but not with yes. */
    class Refused(val status: Int) : IOException("HTTP $status")

    /** Sends a file of any size without holding it in memory. */
    fun send(path: String, file: File): JSONObject {
        val connection = URL("$base$path").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = 15_000
            connection.readTimeout = 120_000
            connection.instanceFollowRedirects = false
            connection.setRequestProperty("Authorization", "Bearer $token")
            connection.setRequestProperty("Content-Type", "application/octet-stream")
            connection.doOutput = true
            connection.setFixedLengthStreamingMode(file.length())
            connection.outputStream.use { to -> file.inputStream().use { it.copyTo(to, 256 * 1024) } }
            if (connection.responseCode != 201) throw Refused(connection.responseCode)
            return JSONObject(connection.inputStream.use { it.readBytes() }.toString(Charsets.UTF_8))
        } finally {
            connection.disconnect()
        }
    }

    companion object {
        fun of(context: Context): HarrborServer? {
            val file = File(context.filesDir, "session.json")
            if (!file.exists()) return null
            val session = JSONObject(file.readText())
            val base = session.optString("base_url").trimEnd('/')
            val token = session.optString("token")
            // Plain http only in a build for testing.
            val safe = base.startsWith("https://") || (BuildConfig.DEBUG && base.startsWith("http://"))
            return if (safe && token.isNotEmpty()) HarrborServer(base, token) else null
        }
    }
}
