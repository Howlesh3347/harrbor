package com.harrbor.harrbor_app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/** Every notification of Harrbor looks and opens the same way. */
object Notifications {
    enum class Kind(val id: String, val title: String) {
        MESSAGES("server_apps", "Messages from server apps"),
        PICTURES("pictures", "Pictures"),
        UPDATES("updates", "Updates"),
    }

    fun allowed(context: Context) = NotificationManagerCompat.from(context).areNotificationsEnabled()

    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

    fun cancel(context: Context, id: Int) = manager(context).cancel(id)

    /** Opens Harrbor on [target], as `_openNoticeApp` in main.dart knows it. */
    fun opens(context: Context, target: String): PendingIntent {
        // Pictures are looked at in Immich's own app where there is one.
        val phoneApp = if (target == "immich") {
            context.packageManager.getLaunchIntentForPackage("app.alextran.immich")
        } else {
            null
        }
        val open = phoneApp ?: Intent(context, MainActivity::class.java)
            .setAction("open:$target")
            .putExtra(NoticeJob.EXTRA_APP, target)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(
            context,
            target.hashCode(),
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun show(
        context: Context,
        kind: Kind,
        id: Int,
        title: String,
        message: String,
        opens: PendingIntent,
        picture: Bitmap? = null,
        working: Boolean = false,
        actions: List<Pair<String, PendingIntent>> = emptyList(),
        again: Boolean = false,
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager(context).createNotificationChannel(
                NotificationChannel(kind.id, kind.title, NotificationManager.IMPORTANCE_DEFAULT),
            )
        }
        val notification = NotificationCompat.Builder(context, kind.id)
            .setSmallIcon(R.drawable.ic_notice)
            .setContentTitle(title)
            .setContentText(message)
            .setContentIntent(opens)
            .setAutoCancel(!working)
            // The same picture gets on: no second sound.
            .setOnlyAlertOnce(!again)
            .setGroup(if (kind == Kind.PICTURES) kind.id else null)
        if (picture != null) {
            notification.setLargeIcon(picture).setStyle(
                NotificationCompat.BigPictureStyle().bigPicture(picture).bigLargeIcon(null as Bitmap?),
            )
        } else {
            notification.setStyle(NotificationCompat.BigTextStyle().bigText(message))
        }
        if (working) notification.setProgress(0, 0, true)
        for ((label, does) in actions) notification.addAction(0, label, does)
        manager(context).notify(id, notification.build())
    }
}
