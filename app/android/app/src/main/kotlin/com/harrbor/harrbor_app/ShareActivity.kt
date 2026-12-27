package com.harrbor.harrbor_app

import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.util.Log
import android.widget.Toast
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID
import kotlin.concurrent.thread

/**
 * Harrbor in Android's share menu: a small sheet over the app that shares, drawn
 * by `shareMain` in main.dart. Harrbor itself stays as it is, open or closed.
 *
 * What was shared is copied first, because only this screen may read it.
 */
class ShareActivity : FlutterActivity() {
    private var files: List<Map<String, String>>? = null
    private var asked: MethodChannel.Result? = null
    private var told = false

    override fun getDartEntrypointFunctionName() = "shareMain"

    override fun getBackgroundMode() = BackgroundMode.transparent

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // The app behind keeps its own bars.
        @Suppress("DEPRECATION")
        window.statusBarColor = Color.TRANSPARENT
        if (intent.action == PICK) {
            if (savedInstanceState == null) pick()
        } else {
            take(sharedUris(intent))
        }
    }

    /** Opened from the icon's own menu: choose the pictures first. */
    private fun pick() {
        val choose = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Intent(MediaStore.ACTION_PICK_IMAGES)
                .putExtra(MediaStore.EXTRA_PICK_IMAGES_MAX, minOf(MOST, MediaStore.getPickImagesMaxLimit()))
        } else {
            Intent(Intent.ACTION_GET_CONTENT).putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        }
        @Suppress("DEPRECATION")
        startActivityForResult(choose.setType("image/*"), PICKED)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PICKED) {
            @Suppress("DEPRECATION")
            return super.onActivityResult(requestCode, resultCode, data)
        }
        val many = data?.clipData
        val picked = when {
            many != null -> (0 until many.itemCount).mapNotNull { many.getItemAt(it).uri }
            else -> listOfNotNull(data?.data)
        }
        if (picked.isEmpty()) finish() else take(ours(picked))
    }

    private fun take(shared: List<Uri>) {
        thread {
            val copied = shared.mapNotNull(::copy)
            runOnUiThread {
                files = copied
                asked?.success(copied)
                asked = null
            }
        }
    }

    override fun onDestroy() {
        val copied = files.orEmpty()
        thread { copied.forEach { File(it.getValue("path")).parentFile?.deleteRecursively() } }
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "com.harrbor.harrbor_app/updater")
            .setMethodCallHandler { call, result ->
                if (call.method == "getPrivateDir") result.success(filesDir.absolutePath)
                else result.notImplemented()
            }
        MethodChannel(messenger, "com.harrbor.harrbor_app/share")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "take" -> files.let { if (it == null) asked = result else result.success(it) }
                    "choice" -> result.success(
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            intent.getStringExtra(Intent.EXTRA_SHORTCUT_ID)
                        } else {
                            null
                        },
                    )
                    "used" -> {
                        ShareShortcuts.used(applicationContext, call.argument<String>("choice"))
                        result.success(null)
                    }
                    "sent" -> {
                        // Their notifications say more than a short message.
                        val jobs = call.argument<List<Int>>("jobs").orEmpty()
                        told = jobs.isNotEmpty() && Notifications.allowed(this)
                        if (told) {
                            PictureNews.follow(applicationContext, jobs)
                            NoticeJob.follow(applicationContext)
                        }
                        result.success(null)
                    }
                    "openHarrbor" -> {
                        packageManager.getLaunchIntentForPackage(packageName)
                            ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            ?.let(::startActivity)
                        result.success(null)
                    }
                    "close" -> {
                        result.success(null)
                        call.argument<String>("say")?.takeUnless { told }?.let {
                            Toast.makeText(applicationContext, it, Toast.LENGTH_LONG).show()
                        }
                        finish()
                        @Suppress("DEPRECATION")
                        overridePendingTransition(0, android.R.anim.fade_out)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun sharedUris(intent: Intent): List<Uri> {
        val all = when (intent.action) {
            Intent.ACTION_SEND -> listOfNotNull(intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
            Intent.ACTION_SEND_MULTIPLE ->
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM).orEmpty()
            else -> emptyList()
        }
        return ours(all)
    }

    /** Never Harrbor's own private files, which another app could name here. */
    private fun ours(all: List<Uri>) = all
        .filter { it.scheme == "content" && it.authority?.startsWith(packageName) == false }
        .take(MOST)

    private fun copy(uri: Uri): Map<String, String>? = try {
        val root = File(cacheDir, "shared")
        val old = System.currentTimeMillis() - 24 * 60 * 60 * 1000L
        root.listFiles()?.filter { it.lastModified() < old }?.forEach { it.deleteRecursively() }
        val type = contentResolver.getType(uri) ?: intent.type ?: ""
        val name = (nameOf(uri) ?: "Shared file")
            .replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), "_")
            .takeLast(120)
            .ifBlank { "Shared file" }
        val folder = File(root, UUID.randomUUID().toString()).apply { mkdirs() }
        // A fixed name on disk; the real one goes along as text.
        val target = File(folder, "file")
        contentResolver.openInputStream(uri)!!.use { from ->
            target.outputStream().use { from.copyTo(it, 256 * 1024) }
        }
        mapOf("path" to target.absolutePath, "name" to name, "type" to type)
    } catch (e: Exception) {
        Log.w("HarrborShare", "Could not copy a shared file", e)
        null
    }

    private fun nameOf(uri: Uri): String? =
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }

    companion object {
        const val PICK = "com.harrbor.harrbor_app.PICK"
        private const val MOST = 100
        private const val PICKED = 7
    }
}
