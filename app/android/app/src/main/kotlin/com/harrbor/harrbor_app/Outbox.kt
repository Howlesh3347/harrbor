package com.harrbor.harrbor_app

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.util.Log
import java.io.File
import java.util.UUID
import kotlin.concurrent.thread
import org.json.JSONObject

/** Pictures on their way to the server. They wait here while there is no connection. */
object Outbox {
    class Plan(val choice: String, val album: String, val albumName: String)

    private fun folder(context: Context) = File(context.filesDir, "outbox")

    /** Written by the share sheet as well, see `ShareInbox`. */
    private fun answerFile(context: Context) = File(context.filesDir, "share.json")

    /** What the server says about sharing now, so pressing Harrbor needs no question. */
    fun refresh(context: Context, server: HarrborServer) {
        val answer = server.json("/api/v1/share")
        if (!answer.optBoolean("ready")) return
        val next = File(context.filesDir, "share.json.new")
        next.writeText(answer.toString())
        next.renameTo(answerFile(context))
    }

    /**
     * How to send without asking. Null when Automation is set to ask, when it is not
     * known yet, or for a choice that is not offered.
     */
    fun plan(context: Context, chosen: String?): Plan? = try {
        val answer = JSONObject(answerFile(context).readText())
        val direct = answer.optJSONObject("direct")
        val choices = answer.getJSONArray("choices")
        val offered = (0 until choices.length()).map { choices.getJSONObject(it).getString("id") }
        val choice = chosen ?: direct?.getString("choice")
        if (direct == null || choice !in offered || HarrborServer.of(context) == null) {
            null
        } else {
            val album = direct.optString("album").let {
                if (it == "last") File(context.filesDir, "share_album").takeIf(File::exists)?.readText()?.trim().orEmpty()
                else it
            }
            val albums = answer.getJSONArray("albums")
            val found = (0 until albums.length()).map { albums.getJSONObject(it) }
                .firstOrNull { it.getString("id") == album }
            // An album that is gone: no album.
            Plan(choice!!, found?.getString("id").orEmpty(), found?.getString("name").orEmpty())
        }
    } catch (_: Exception) {
        null
    }

    /** Copied at once: the app that shares may take it away again. */
    fun add(context: Context, uri: Uri, intent: Intent, plan: Plan, chosen: String?): Boolean {
        val place = File(folder(context), "${System.currentTimeMillis()}-${UUID.randomUUID()}")
        return try {
            place.mkdirs()
            SharedFiles.copy(context, uri, File(place, "file"))
            val about = JSONObject()
                .put("name", SharedFiles.name(context, uri))
                .put("choice", plan.choice)
                .put("album", plan.album)
                .put("chosen", chosen)
            // Last: only with it is the picture complete.
            File(place, "about.json").writeText(about.toString())
            true
        } catch (e: Exception) {
            Log.w("HarrborShare", "Could not copy a shared picture", e)
            place.deleteRecursively()
            false
        }
    }

    /** In the order they were shared. */
    fun waiting(context: Context): List<File> = folder(context).listFiles().orEmpty()
        .filter { File(it, "about.json").exists() }
        .sortedBy { it.name }

    /** Copies that were cut off, for example by a restart. */
    fun tidy(context: Context) {
        val old = System.currentTimeMillis() - 24 * 60 * 60 * 1000L
        folder(context).listFiles().orEmpty()
            .filter { !File(it, "about.json").exists() && it.lastModified() < old }
            .forEach { it.deleteRecursively() }
    }
}

/** Sends what is in the [Outbox], also after the app that shared was closed. */
class SendJob : JobService() {
    @Volatile
    private var stopped = false

    override fun onStartJob(params: JobParameters): Boolean {
        thread {
            // One at a time: a newer turn waits until this one let go.
            val again = try {
                synchronized(TURN) { !send() }
            } catch (e: Exception) {
                Log.i("HarrborShare", "Not now: ${e.message}")
                val left = Outbox.waiting(this).size
                if (left > 0 && !stopped) {
                    say(if (left == 1) "1 picture waits" else "$left pictures wait", "Sent when your server answers.")
                }
                left > 0
            }
            if (!stopped) jobFinished(params, again)
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        stopped = true
        return true
    }

    private fun say(title: String, message: String, working: Boolean = false) = Notifications.show(
        this,
        Notifications.Kind.PICTURES,
        NOTICE,
        title,
        message,
        Notifications.opens(this, "harrbor:photos"),
        working = working,
    )

    /** False when it was stopped half-way. */
    private fun send(): Boolean {
        val jobs = mutableListOf<Int>()
        val refused = mutableListOf<String>()
        val asked = HarrborServer.of(this) ?: return true
        // What was changed in Automation a moment ago counts.
        Outbox.refresh(this, asked)
        try {
            var sent = 0
            while (true) {
                val waiting = Outbox.waiting(this)
                if (waiting.isEmpty()) break
                if (stopped) return false
                // Signed out: they go along after the next sign-in.
                val server = HarrborServer.of(this) ?: break
                val total = sent + waiting.size
                say("Adding to Photos", if (total == 1) "1 picture" else "${sent + 1} of $total", working = true)
                val place = waiting.first()
                val about = JSONObject(File(place, "about.json").readText())
                val now = Outbox.plan(this, about.optString("chosen").ifEmpty { null })
                val ask = Uri.Builder().path("/api/v1/share/pictures")
                    .appendQueryParameter("name", about.getString("name"))
                    .appendQueryParameter("mode", now?.choice ?: about.getString("choice"))
                    .appendQueryParameter("album", now?.album ?: about.getString("album"))
                    .build().toString()
                try {
                    server.send(ask, File(place, "file")).optInt("job").takeIf { it > 0 }?.let(jobs::add)
                } catch (e: HarrborServer.Refused) {
                    // Would be refused again: too large, or no picture.
                    if (e.status !in listOf(400, 413)) throw e
                    refused += about.getString("name")
                }
                place.deleteRecursively()
                sent++
            }
        } finally {
            // From here each has its own notification, with a preview.
            Notifications.cancel(this, NOTICE)
            if (jobs.isNotEmpty()) {
                PictureNews.follow(this, jobs)
                NoticeJob.follow(this)
            }
        }
        if (refused.isNotEmpty()) {
            say(
                if (refused.size == 1) "1 picture was not sent" else "${refused.size} pictures were not sent",
                "Photos cannot take ${refused.joinToString()}.",
            )
        }
        return true
    }

    companion object {
        private const val JOB = 4803
        private const val NOTICE = 0x50495900
        private val TURN = Any()

        fun start(context: Context) {
            val jobs = context.getSystemService(JobScheduler::class.java)
            val job = JobInfo.Builder(JOB, ComponentName(context, SendJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) job.setExpedited(true)
            else job.setOverrideDeadline(1_000)
            if (jobs.schedule(job.build()) != JobScheduler.RESULT_SUCCESS) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) job.setExpedited(false)
                jobs.schedule(job.build())
            }
        }
    }
}
