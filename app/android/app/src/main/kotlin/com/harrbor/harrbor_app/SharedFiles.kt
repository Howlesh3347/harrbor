package com.harrbor.harrbor_app

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import java.io.File

/** What another app shared. */
object SharedFiles {
    const val MOST = 100

    @Suppress("DEPRECATION")
    fun of(context: Context, intent: Intent): List<Uri> = ours(
        context,
        when (intent.action) {
            Intent.ACTION_SEND -> listOfNotNull(intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
            Intent.ACTION_SEND_MULTIPLE ->
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM).orEmpty()
            else -> emptyList()
        },
    )

    /** Never Harrbor's own private files, which another app could name here. */
    fun ours(context: Context, all: List<Uri>) = all
        .filter { it.scheme == "content" && it.authority?.startsWith(context.packageName) == false }
        .take(MOST)

    fun type(context: Context, uri: Uri, intent: Intent) =
        context.contentResolver.getType(uri) ?: intent.type ?: ""

    fun isPicture(context: Context, uri: Uri, intent: Intent) =
        type(context, uri, intent).startsWith("image/")

    fun name(context: Context, uri: Uri): String = (
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null } ?: "Shared file"
        )
        .replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), "_")
        .takeLast(120)
        .ifBlank { "Shared file" }

    fun copy(context: Context, uri: Uri, target: File) {
        context.contentResolver.openInputStream(uri)!!.use { from ->
            target.outputStream().use { from.copyTo(it, 256 * 1024) }
        }
    }
}
