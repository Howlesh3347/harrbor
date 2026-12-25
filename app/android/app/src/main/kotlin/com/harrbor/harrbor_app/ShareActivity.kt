package com.harrbor.harrbor_app

import android.app.Activity
import android.app.ActivityManager
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.util.Log
import android.view.Gravity
import android.widget.FrameLayout
import android.widget.ProgressBar
import android.widget.Toast
import java.io.File
import java.util.UUID
import kotlin.concurrent.thread

/** Files waiting for Harrbor to ask for them. */
object SharedFiles {
    private val waiting = mutableListOf<Map<String, String>>()

    @Synchronized
    fun add(files: List<Map<String, String>>) {
        waiting += files
    }

    @Synchronized
    fun take(): List<Map<String, String>> = waiting.toList().also { waiting.clear() }
}

/**
 * Harrbor in Android's share menu. Copies what was shared, because only this
 * screen may read it, and brings the one Harrbor there is to the front.
 */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(
            FrameLayout(this).apply {
                addView(
                    ProgressBar(context),
                    FrameLayout.LayoutParams(
                        FrameLayout.LayoutParams.WRAP_CONTENT,
                        FrameLayout.LayoutParams.WRAP_CONTENT,
                        Gravity.CENTER,
                    ),
                )
            },
        )
        val shared = sharedUris(intent)
        thread {
            val files = shared.mapNotNull(::copy)
            runOnUiThread {
                if (files.isEmpty()) {
                    Toast.makeText(
                        applicationContext,
                        "Harrbor can take pictures and files, not links.",
                        Toast.LENGTH_LONG,
                    ).show()
                } else {
                    SharedFiles.add(files)
                    openHarrbor()
                }
                finish()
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
        // Never Harrbor's own private files, which another app could name here.
        return all
            .filter { it.scheme == "content" && it.authority?.startsWith(packageName) == false }
            .take(MOST)
    }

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

    private fun openHarrbor() {
        val open = getSystemService(ActivityManager::class.java).appTasks.firstOrNull {
            val top = it.taskInfo.baseIntent.component?.className.orEmpty()
            top.endsWith(".MainActivity") || top.contains(".Logo_")
        }
        Log.i("HarrborShare", "Handing over; Harrbor is ${if (open == null) "closed" else "open"}")
        if (open != null) {
            open.moveToFront()
            MainActivity.live?.sharedArrived()
        } else {
            packageManager.getLaunchIntentForPackage(packageName)
                ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                ?.let(::startActivity)
        }
    }

    private companion object {
        const val MOST = 100
    }
}
