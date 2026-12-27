package com.harrbor.harrbor_app

import android.app.DownloadManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.Log
import androidx.core.content.FileProvider
import java.io.File
import java.security.MessageDigest
import kotlin.concurrent.thread

/**
 * Notifications about updates, with buttons that do them: a new Harrbor for this
 * phone, and new versions of the apps on the server.
 */
object UpdateNews {
    private const val HARRBOR = 0x55500000
    private const val EVERY = 60 * 60 * 1000L

    fun kept(context: Context) = context.getSharedPreferences("updates", Context.MODE_PRIVATE)

    private fun idOf(urn: String) = 0x55510000 + (urn.hashCode() and 0xffff)

    fun folder(context: Context) = File(context.getExternalFilesDir(null), "updates")

    private fun installed(context: Context) =
        context.packageManager.getPackageInfo(context.packageName, 0).versionName.orEmpty()

    fun isNewer(version: String, than: String): Boolean {
        val (a, b) = listOf(version, than).map { v ->
            Regex("\\d+").findAll(v).map { it.value.toInt() }.take(3).toList()
        }
        for (i in 0 until 3) {
            val d = a.getOrElse(i) { 0 } - b.getOrElse(i) { 0 }
            if (d != 0) return d > 0
        }
        return false
    }

    fun button(context: Context, action: String, extra: String = ""): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            (action + extra).hashCode(),
            Intent(context, UpdateButtons::class.java).setAction(action).putExtra("urn", extra),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    fun check(context: Context, server: HarrborServer, now: Boolean = false) {
        val kept = kept(context)
        if (!now && System.currentTimeMillis() - kept.getLong("at", 0) < EVERY) return
        val news = server.json("/api/v1/news/updates")
        val edit = kept.edit().putLong("at", System.currentTimeMillis())
        news.optJSONObject("harrbor")?.let { harrbor ->
            val version = harrbor.getString("version")
            if (!isNewer(version, installed(context))) {
                // Installed: its file is not needed any more.
                folder(context).listFiles()?.forEach { it.delete() }
                Notifications.cancel(context, HARRBOR)
            } else if (kept.getString("told", "") != version) {
                edit.putString("told", version)
                    .putString("version", version)
                    .putString("url", harrbor.getString("url"))
                    .putString("sha256", harrbor.getString("sha256"))
                Notifications.show(
                    context,
                    Notifications.Kind.UPDATES,
                    HARRBOR,
                    "Harrbor $version is ready",
                    "You have ${installed(context)}.",
                    Notifications.opens(context, "harrbor:update"),
                    actions = listOf(
                        "Download" to button(context, UpdateButtons.DOWNLOAD),
                        "Download and install" to Notifications.opens(context, "harrbor:install"),
                    ),
                )
            }
        }
        val apps = news.getJSONArray("apps")
        for (i in 0 until apps.length()) {
            val app = apps.getJSONObject(i)
            val urn = app.getString("urn")
            val version = app.getString("version")
            if (kept.getString("app:$urn", "") == version) continue
            edit.putString("app:$urn", version)
            Notifications.show(
                context,
                Notifications.Kind.UPDATES,
                idOf(urn),
                "Update for ${app.getString("name")}",
                "Version $version. A backup of the app is made first.",
                Notifications.opens(context, "harrbor:store"),
                actions = listOf("Update" to button(context, UpdateButtons.APP, "$urn|${app.getString("name")}")),
            )
        }
        edit.commit()
    }

    /** In the background, with Android's own progress. */
    fun download(context: Context) {
        val kept = kept(context)
        val version = kept.getString("version", null) ?: return
        val url = kept.getString("url", "").orEmpty()
        if (!url.startsWith("https://") && !BuildConfig.DEBUG) return
        folder(context).listFiles()?.forEach { it.delete() }
        val request = DownloadManager.Request(Uri.parse(url))
            .setTitle("Harrbor $version")
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
            .setDestinationInExternalFilesDir(context, null, "updates/harrbor-$version.apk")
        val id = context.getSystemService(DownloadManager::class.java).enqueue(request)
        kept.edit().putLong("download", id).commit()
        Notifications.cancel(context, HARRBOR)
    }

    /** Only the file that was published gets an Install button. */
    fun downloaded(context: Context) {
        val kept = kept(context)
        val version = kept.getString("version", "").orEmpty()
        val file = File(folder(context), "harrbor-$version.apk")
        val whole = file.exists() && sha256(file) == kept.getString("sha256", "")
        if (!whole) file.delete()
        val install = if (!whole) {
            Notifications.opens(context, "harrbor:update")
        } else {
            PendingIntent.getActivity(
                context,
                HARRBOR,
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(
                        FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file),
                        "application/vnd.android.package-archive",
                    )
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        Notifications.show(
            context,
            Notifications.Kind.UPDATES,
            HARRBOR,
            if (whole) "Harrbor $version is downloaded" else "Harrbor $version was not downloaded",
            if (whole) "Tap to install it." else "Tap to try again in Harrbor.",
            install,
            actions = if (whole) listOf("Install" to install) else emptyList(),
        )
    }

    private fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { from ->
            val part = ByteArray(1 shl 20)
            while (true) {
                val n = from.read(part)
                if (n < 0) break
                digest.update(part, 0, n)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    /** Starts it on the server. FollowJob says when it is done. */
    fun updateApp(context: Context, server: HarrborServer, urn: String, name: String) {
        val operation = server.json("/api/v1/apps/$urn/update", "POST").getString("operation")
        kept(context).edit().putString("doing:$urn", "$operation|$name").commit()
        sayApp(context, urn, "Updating $name", "This can take a few minutes.", working = true)
        NoticeJob.follow(context)
    }

    fun sayApp(context: Context, urn: String, title: String, message: String, working: Boolean = false) =
        Notifications.show(
            context,
            Notifications.Kind.UPDATES,
            idOf(urn),
            title,
            message,
            Notifications.opens(context, "harrbor:store"),
            working = working,
        )

    /** True while an update is still running on the server. */
    fun checkApps(context: Context, server: HarrborServer): Boolean {
        var running = false
        val kept = kept(context)
        for ((key, value) in kept.all.filterKeys { it.startsWith("doing:") }) {
            val urn = key.removePrefix("doing:")
            val (operation, name) = "$value".split("|", limit = 2)
            val now = server.json("/api/v1/apps/operations/$operation")
            when (now.optString("status")) {
                "succeeded" -> sayApp(context, urn, "$name is updated", "It is running again.")
                "failed", "cancelled", "unknown" ->
                    sayApp(context, urn, "$name was not updated", now.optString("message").ifEmpty { "Try again in the App store." })
                else -> {
                    running = true
                    continue
                }
            }
            kept.edit().remove(key).commit()
        }
        return running
    }
}

/** The buttons under those notifications, and Android's word that a download ended. */
class UpdateButtons : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val done = goAsync()
        val app = context.applicationContext
        thread {
            try {
                when (intent.action) {
                    DOWNLOAD -> UpdateNews.download(app)
                    DownloadManager.ACTION_DOWNLOAD_COMPLETE -> {
                        val id = intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1)
                        if (id == UpdateNews.kept(app).getLong("download", -2)) UpdateNews.downloaded(app)
                    }
                    APP -> {
                        val (urn, name) = intent.getStringExtra("urn").orEmpty().split("|", limit = 2)
                        try {
                            UpdateNews.updateApp(app, HarrborServer.of(app)!!, urn, name)
                        } catch (e: Exception) {
                            UpdateNews.sayApp(app, urn, "$name was not updated", "Your server did not answer. Try again in the App store.")
                        }
                    }
                }
            } catch (e: Exception) {
                Log.w("HarrborNews", "A button did not work", e)
            } finally {
                done.finish()
            }
        }
    }

    companion object {
        const val DOWNLOAD = "com.harrbor.harrbor_app.DOWNLOAD"
        const val APP = "com.harrbor.harrbor_app.UPDATE_APP"
    }
}
