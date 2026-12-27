package com.harrbor.harrbor_app

import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import org.json.JSONObject

/**
 * Notifications about pictures: those sent from this phone from the first
 * moment on, and every other one when Foto Scale is done with it.
 */
object PictureNews {
    /** Final states, after which there is nothing more to say. */
    private val ENDED = setOf("finished", "failed", "gone")
    private const val MOST = 4
    private const val SUMMARY = 0x50495800

    private fun kept(context: Context) = context.getSharedPreferences("pictures", Context.MODE_PRIVATE)

    private fun idOf(job: Int) = 0x50490000 + job % 0xffff

    /** Just sent from this phone. */
    @Synchronized
    fun follow(context: Context, jobs: List<Int>) {
        val kept = kept(context)
        kept.edit().apply { jobs.forEach { putString("job$it", "") } }.commit()
    }

    /** Those still on their way, with the state shown last. */
    private fun followed(kept: SharedPreferences) = kept.all
        .filterKeys { it.startsWith("job") }
        .map { (key, state) -> key.removePrefix("job").toInt() to "$state" }
        .toMap()

    /** Shows what changed. True while a picture is being worked on right now. */
    @Synchronized
    fun check(context: Context, server: HarrborServer): Boolean {
        val kept = kept(context)
        val followed = followed(kept)
        val since = kept.getString("since", null)
        val ask = "/api/v1/news/pictures?ids=${followed.keys.joinToString(",")}" +
            (since?.let { "&since=$it" } ?: "")
        val answer = server.json(ask)
        val pictures = answer.getJSONArray("pictures")
        val all = (0 until pictures.length()).map { pictures.getJSONObject(it) }
        val edit = kept.edit().putString("since", answer.getDouble("now").toBigDecimal().toPlainString())
        val changed = all.filter { it.getString("state") != followed[it.getInt("id")] }
        for (p in all) {
            val key = "job${p.getInt("id")}"
            if (p.getString("state") in ENDED) edit.remove(key)
            else if (p.getInt("id") in followed) edit.putString(key, p.getString("state"))
        }
        // Remembered first: better missed once than said again and again.
        edit.commit()
        val news = changed.filter { it.getString("state") != "gone" }
        if (news.size > MOST) {
            // One line for a whole lot instead of a wall of them.
            news.forEach { Notifications.cancel(context, idOf(it.getInt("id"))) }
            val done = news.count { it.getString("state") == "finished" }
            Notifications.show(
                context,
                Notifications.Kind.PICTURES,
                SUMMARY,
                if (done == news.size) "$done pictures are in Immich" else "${news.size} pictures sent",
                if (done == news.size) "Tap to see them." else "$done of ${news.size} are in Immich.",
                Notifications.opens(context, "immich"),
                preview(server, news.first()),
            )
        } else {
            news.forEach { show(context, server, it) }
        }
        return all.any { it.getInt("id") in followed && it.getString("state") !in ENDED + "waiting" }
    }

    private fun preview(server: HarrborServer, picture: JSONObject): Bitmap? = try {
        val raw = server.bytes("/api/v1/news/pictures/${picture.getInt("id")}/preview")
        BitmapFactory.decodeByteArray(raw, 0, raw.size)
    } catch (_: Exception) {
        null
    }

    private fun show(context: Context, server: HarrborServer, picture: JSONObject) {
        val album = picture.optString("album").ifEmpty { "your library" }
        val upscaled = picture.optString("mode").startsWith("upscale")
        val (title, message) = when (picture.getString("state")) {
            "queued" -> "Sending to Immich" to picture.optString("name")
            "waiting" -> "Waiting for Gigapixel" to "The original is in $album. Harrbor on your PC upscales it."
            "upscaling" -> "Upscaling in Gigapixel" to picture.optString("name")
            "upscaled" -> "Saving to Immich" to picture.optString("name")
            "finished" ->
                (if (upscaled) "Upscaled" else if (picture.optString("mode") == "reduce") "Size reduced" else "Saved in Immich") to
                    "In $album."
            else -> "Something went wrong" to picture.optString("problem").ifEmpty { "Open Foto Scale to see why." }
        }
        val state = picture.getString("state")
        Notifications.show(
            context,
            Notifications.Kind.PICTURES,
            idOf(picture.getInt("id")),
            title,
            message,
            Notifications.opens(context, if (state == "failed") "foto-scale" else "immich"),
            preview(server, picture),
            working = state == "queued" || state == "upscaling" || state == "upscaled",
        )
    }
}
