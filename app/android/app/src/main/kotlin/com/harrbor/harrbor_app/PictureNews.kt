package com.harrbor.harrbor_app

import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import org.json.JSONObject

/**
 * Notifications about pictures: those sent from this phone from the first
 * moment on, and every other one when Automation is done with it.
 */
object PictureNews {
    /** Final states, after which there is nothing more to say. */
    private val ENDED = setOf("finished", "failed", "gone")
    private const val MOST = 4
    private const val SUMMARY = 0x50495800
    private const val LEFT = 0x50495801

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
        val left = answer.optJSONObject("left")
        val remind = left != null && isDue(left, kept.getLong("reminded", 0))
        if (remind) edit.putLong("reminded", System.currentTimeMillis())
        // Remembered first: better missed once than said again and again.
        edit.commit()
        if (left != null) remind(context, left, remind)
        val news = changed.filter { it.getString("state") != "gone" }
        if (news.size > MOST) {
            // One line for a whole lot instead of a wall of them.
            news.forEach { Notifications.cancel(context, idOf(it.getInt("id"))) }
            val done = news.count { it.getString("state") == "finished" }
            val failed = news.count { it.getString("state") == "failed" }
            Notifications.show(
                context,
                Notifications.Kind.PICTURES,
                SUMMARY,
                if (done == news.size) "$done pictures are in Photos" else "${news.size} pictures sent",
                when {
                    failed > 0 -> "$done of ${news.size} are in Photos, $failed failed. They are in Automation, under Failed."
                    done == news.size -> "Tap to see them."
                    else -> "$done of ${news.size} are in Photos."
                },
                Notifications.opens(context, if (failed > 0) "harrbor:automation" else "harrbor:photos"),
                preview(server, news.first()),
            )
        } else {
            news.forEach { show(context, server, it) }
        }
        return all.any { it.getInt("id") in followed && it.getString("state") !in ENDED + "waiting" }
    }

    /** Pictures are left, nothing moved for the time set in Automation, and it was not said that long either. */
    private fun isDue(left: JSONObject, reminded: Long): Boolean {
        val every = left.optLong("hours") * 3_600_000
        return every > 0 && left.optInt("waiting") + left.optInt("gigapixel") > 0 &&
            left.optLong("still") * 1000 >= every && System.currentTimeMillis() - reminded >= every
    }

    private fun remind(context: Context, left: JSONObject, now: Boolean) {
        val waiting = left.optInt("waiting")
        val inside = left.optInt("gigapixel")
        val moving = left.optLong("still") < left.optLong("hours") * 3_600
        if (waiting + inside == 0 || moving) return Notifications.cancel(context, LEFT)
        if (!now) return
        val parts = listOfNotNull(
            "$inside in Gigapixel's queue".takeIf { inside > 0 },
            "$waiting still to be queued".takeIf { waiting > 0 },
        ).joinToString(", ")
        Notifications.show(
            context,
            Notifications.Kind.PICTURES,
            LEFT,
            if (waiting + inside == 1) "1 picture is not upscaled yet" else "${waiting + inside} pictures are not upscaled yet",
            "$parts. " + if (left.optBoolean("paused")) "Automation is paused." else "Open Harrbor on your PC to go on.",
            Notifications.opens(context, "harrbor:automation"),
            again = true,
        )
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
            "queued" -> "Adding to Photos" to picture.optString("name")
            "waiting" -> "Waiting for Gigapixel" to "The original is in $album. Harrbor on your PC upscales it."
            "upscaling" -> "Upscaling in Gigapixel" to picture.optString("name")
            "upscaled" -> "Saving to Photos" to picture.optString("name")
            "finished" ->
                (if (upscaled) "Upscaled" else if (picture.optString("mode") == "reduce") "Size reduced" else "Added to Photos") to
                    "In $album."
            else -> (if (upscaled) "Not upscaled" else "Something went wrong") to picture.optString("problem").ifEmpty { "Open it to see why." }
        }
        val state = picture.getString("state")
        Notifications.show(
            context,
            Notifications.Kind.PICTURES,
            idOf(picture.getInt("id")),
            title,
            message,
            Notifications.opens(context, if (state == "failed") "harrbor:automation" else "harrbor:photos"),
            preview(server, picture),
            working = state == "queued" || state == "upscaling" || state == "upscaled",
        )
    }
}
