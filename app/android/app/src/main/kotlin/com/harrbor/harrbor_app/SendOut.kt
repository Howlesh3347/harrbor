package com.harrbor.harrbor_app

import android.app.Activity
import android.content.ClipData
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import kotlin.concurrent.thread

/** Pictures out of Harrbor: to another app, or into the phone's gallery. */
object SendOut {
    private const val ALBUM = "Harrbor"

    fun listen(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.harrbor.harrbor_app/send").setMethodCallHandler { call, result ->
            val files = call.argument<List<String>>("paths").orEmpty().map(::File)
            when (call.method) {
                "folder" -> result.success(folder(activity).path)

                "share" -> try {
                    share(activity, files)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("share", e.message, null)
                }

                // Large files: not while the screen waits.
                "save" -> thread {
                    try {
                        files.forEach { save(activity, it) }
                        activity.runOnUiThread { result.success(null) }
                    } catch (e: Exception) {
                        activity.runOnUiThread { result.error("save", e.message, null) }
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun folder(context: Context) = File(context.cacheDir, "shared").apply { mkdirs() }

    private fun typeOf(file: File) =
        MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension.lowercase()) ?: "image/*"

    private fun share(activity: Activity, files: List<File>) {
        val uris = files.map {
            FileProvider.getUriForFile(activity, "${activity.packageName}.fileprovider", it)
        }
        val types = files.map(::typeOf).distinct()
        val intent = if (uris.size == 1) {
            Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris.first())
        } else {
            Intent(Intent.ACTION_SEND_MULTIPLE)
                .putParcelableArrayListExtra(Intent.EXTRA_STREAM, ArrayList<Uri>(uris))
        }
        intent.type = types.singleOrNull() ?: "image/*"
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        // Lets the list show the picture, and read it.
        intent.clipData = ClipData.newRawUri(null, uris.first()).apply {
            uris.drop(1).forEach { addItem(ClipData.Item(it)) }
        }
        activity.startActivity(Intent.createChooser(intent, null))
    }

    private fun save(context: Context, file: File) {
        val video = typeOf(file).startsWith("video/")
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            @Suppress("DEPRECATION")
            val folder = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), ALBUM)
            folder.mkdirs()
            val copy = file.copyTo(File(folder, file.name), overwrite = true)
            MediaScannerConnection.scanFile(context, arrayOf(copy.path), null, null)
            return
        }
        val where = if (video) {
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        } else {
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        }
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
            put(MediaStore.MediaColumns.MIME_TYPE, typeOf(file))
            put(
                MediaStore.MediaColumns.RELATIVE_PATH,
                (if (video) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES) + "/" + ALBUM,
            )
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(where, values) ?: throw IOException("No room for it")
        try {
            resolver.openOutputStream(uri)!!.use { out -> file.inputStream().use { it.copyTo(out) } }
            resolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            // Nothing half stays behind.
            resolver.delete(uri, null, null)
            throw e
        }
    }
}
