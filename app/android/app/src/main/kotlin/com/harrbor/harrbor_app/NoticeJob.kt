package com.harrbor.harrbor_app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import org.json.JSONObject

/**
 * Asks Harrbor's server for new messages every 15 minutes, the shortest Android
 * allows, and shows them. Runs with Harrbor closed and after a restart. Android
 * may wait longer to save battery.
 */
class NoticeJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        thread {
            try {
                check(this)
            } catch (_: Exception) {
                // No connection. The next turn tries again.
            }
            jobFinished(params, false)
        }
        return true
    }

    override fun onStopJob(params: JobParameters) = true

    companion object {
        const val EXTRA_APP = "harrbor_notice_app"
        private const val JOB = 4801
        private const val CHANNEL = "server_apps"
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

        private fun check(context: Context) {
            val file = File(context.filesDir, "session.json")
            // Signed out: nothing to ask.
            if (!file.exists()) return
            val session = JSONObject(file.readText())
            val base = session.optString("base_url").trimEnd('/')
            if (!base.startsWith("https://")) return
            val connection = URL("$base/api/v1/notices").openConnection() as HttpURLConnection
            connection.connectTimeout = 15_000
            connection.readTimeout = 20_000
            connection.instanceFollowRedirects = false
            connection.setRequestProperty("Authorization", "Bearer ${session.optString("token")}")
            val notices = try {
                if (connection.responseCode != 200) return
                JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
                    .getJSONArray("notices")
            } finally {
                connection.disconnect()
            }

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

        private fun show(context: Context, notice: JSONObject) {
            val manager = context.getSystemService(NotificationManager::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                manager.createNotificationChannel(
                    NotificationChannel(
                        CHANNEL,
                        "Messages from server apps",
                        NotificationManager.IMPORTANCE_DEFAULT,
                    ),
                )
            }
            val id = notice.getString("id").hashCode()
            val open = Intent(context, MainActivity::class.java)
                .putExtra(EXTRA_APP, notice.optString("app"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            val message = notice.optString("message")
            manager.notify(
                id,
                NotificationCompat.Builder(context, CHANNEL)
                    .setSmallIcon(R.drawable.ic_notice)
                    .setContentTitle(notice.optString("title"))
                    .setContentText(message)
                    .setStyle(NotificationCompat.BigTextStyle().bigText(message))
                    .setAutoCancel(true)
                    .setContentIntent(
                        PendingIntent.getActivity(
                            context,
                            id,
                            open,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                        ),
                    )
                    .build(),
            )
        }
    }
}
