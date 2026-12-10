package app.harrbor;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.IBinder;

/**
 * Keeps Harrbor ready in the background (kit 2.15): while this runs, Android keeps Harrbor's process, so the
 * dashboard stays loaded and reopening it is instant instead of a fresh start. It shows a quiet notification
 * ("Harrbor is ready"; Android requires one) in its own channel, which can be hidden in Android's settings.
 * Swiping Harrbor away in the recent apps stops it. Studio > Apps > This device turns it off.
 */
public class KeepAlive extends Service {
    static final String CHANNEL = "ready";

    static void sync(Context c) {
        Intent i = new Intent(c, KeepAlive.class);
        try {
            if (Prefs.keepAlive(c)) {
                if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i);
                else c.startService(i);
            } else {
                c.stopService(i);
            }
        } catch (Exception ignored) {      // Android refused to start it now (in the background): next time
        }
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int id) {
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationChannel ch = new NotificationChannel(CHANNEL, "Harrbor ready in the background", NotificationManager.IMPORTANCE_MIN);
            ch.setShowBadge(false);
            getSystemService(NotificationManager.class).createNotificationChannel(ch);
        }
        PendingIntent open = PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder b = Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(this, CHANNEL) : new Notification.Builder(this);
        Notification n = b.setSmallIcon(getApplicationInfo().icon).setContentTitle("Harrbor is ready")
                .setContentText("Kept open in the background so the dashboard opens at once.")
                .setOngoing(true).setShowWhen(false).setContentIntent(open).build();
        try {
            if (Build.VERSION.SDK_INT >= 34) startForeground(1, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
            else startForeground(1, n);
        } catch (Exception e) {
            stopSelf();
            return START_NOT_STICKY;
        }
        return START_STICKY;
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
