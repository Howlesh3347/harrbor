package com.harrbor.harrbor_app

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.util.Log
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import org.json.JSONObject

/**
 * Asks Harrbor's server for news every 15 minutes, the shortest Android allows,
 * and shows it. Runs with Harrbor closed and after a restart. Android may wait
 * longer to save battery.
 *
 * Right after you sent a picture or started an update it looks every few seconds
 * for a while, see [follow].
 */
class NoticeJob : JobService() {
    @Volatile
    private var stopped = false

    override fun onStartJob(params: JobParameters): Boolean {
        thread {
            try {
                HarrborServer.of(this)?.let {
                    if (params.jobId == FOLLOW) keepLooking(it) else lookOnce(it)
                }
            } catch (e: Exception) {
                // No connection. The next turn tries again.
                Log.i("HarrborNews", "Not now: ${e.message}")
            }
            jobFinished(params, false)
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        stopped = true
        return params.jobId != FOLLOW
    }

    private fun lookOnce(server: HarrborServer) {
        // One that fails does not keep the others from being shown.
        for (look in listOf<() -> Unit>(
            { messages(this, server) },
            { Outbox.refresh(this, server) },
            { sendWhatWaits() },
            { PictureNews.check(this, server) },
            { UpdateNews.checkApps(this, server) },
            { UpdateNews.check(this, server) },
        )) {
            try {
                look()
            } catch (e: Exception) {
                Log.i("HarrborNews", "Not now: ${e.message}")
            }
        }
    }

    private fun sendWhatWaits() {
        Outbox.tidy(this)
        if (Outbox.waiting(this).isNotEmpty()) SendJob.start(this)
    }

    private fun keepLooking(server: HarrborServer) {
        val end = System.currentTimeMillis() + TimeUnit.MINUTES.toMillis(5)
        var misses = 0
        while (!stopped && System.currentTimeMillis() < end) {
            val busy = try {
                val pictures = PictureNews.check(this, server)
                UpdateNews.checkApps(this, server) || pictures
            } catch (e: Exception) {
                if (++misses > 5) throw e
                true
            }
            if (!busy) return
            Thread.sleep(3_000)
        }
    }

    companion object {
        const val EXTRA_APP = "harrbor_notice_app"
        private const val JOB = 4801
        private const val FOLLOW = 4802
        private const val MOST = 3

        fun schedule(context: Context) {
            val jobs = context.getSystemService(JobScheduler::class.java)
            // Scheduling again would start the wait over.
            if (jobs.getPendingJob(JOB) != null) return
            jobs.schedule(
                JobInfo.Builder(JOB, ComponentName(context, NoticeJob::class.java))
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPeriodic(TimeUnit.MINUTES.toMillis(15))
                    .setPersisted(true)
                    .build(),
            )
        }

        /** Looks now, and again until what you started is done. */
        fun follow(context: Context) {
            val job = JobInfo.Builder(FOLLOW, ComponentName(context, NoticeJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) job.setExpedited(true)
            else job.setOverrideDeadline(1_000)
            val jobs = context.getSystemService(JobScheduler::class.java)
            if (jobs.schedule(job.build()) != JobScheduler.RESULT_SUCCESS) {
                // Used up for now: an ordinary one is a little later.
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) job.setExpedited(false)
                jobs.schedule(job.build())
            }
        }

        private fun messages(context: Context, server: HarrborServer) {
            val notices = server.json("/api/v1/notices").getJSONArray("notices")
            val saved = context.getSharedPreferences("notices", Context.MODE_PRIVATE)
            val seen = saved.getString("until", null)
            val all = (0 until notices.length()).map { notices.getJSONObject(it) }
            val newest = all.maxOfOrNull { it.getString("at") } ?: "0"
            if (seen != null && newest <= seen) return
            // Remembered first: a message is better missed once than repeated.
            saved.edit().putString("until", newest).commit()
            // The first time, what happened before is not news.
            if (seen == null) return
            all.filter { it.getString("at") > seen }.take(MOST).reversed().forEach {
                show(context, it)
            }
        }

        private fun show(context: Context, notice: JSONObject) = Notifications.show(
            context,
            Notifications.Kind.MESSAGES,
            notice.getString("id").hashCode(),
            notice.optString("title"),
            notice.optString("message"),
            Notifications.opens(context, notice.optString("app")),
        )
    }
}
