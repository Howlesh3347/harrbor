package app.harrbor;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.graphics.drawable.Icon;
import android.os.Build;

/** Android notifications: Studio's notices (from the dashboard) and Harrbor's own update messages. */
final class Notify {
    static final String NOTICES = "notices", UPDATES = "updates";

    static void channels(Context c) {
        if (Build.VERSION.SDK_INT < 26) return;
        NotificationManager nm = c.getSystemService(NotificationManager.class);
        nm.createNotificationChannel(new NotificationChannel(NOTICES, "Dashboard notices", NotificationManager.IMPORTANCE_DEFAULT));
        nm.createNotificationChannel(new NotificationChannel(UPDATES, "Harrbor updates", NotificationManager.IMPORTANCE_LOW));
    }

    static void show(Context c, String channel, int id, String title, String text, Intent tap) {
        channels(c);
        if (tap == null) tap = new Intent(c, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        PendingIntent pi = PendingIntent.getActivity(c, id, tap, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder b = Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(c, channel) : new Notification.Builder(c);
        b.setSmallIcon(c.getApplicationInfo().icon).setContentTitle(title).setContentText(text)
                .setStyle(new Notification.BigTextStyle().bigText(text)).setAutoCancel(true).setContentIntent(pi);
        try {
            c.getSystemService(NotificationManager.class).notify(id, b.build());
        } catch (SecurityException e) { /* notifications not allowed */ }
    }

    // ---- kit 2.16.4: "a newer Harrbor is on the server", with Download / Install / Ignore, and a progress
    // notification while it downloads or installs in the background
    static final int UPDATE_ID = 5;

    static void update(Context c, String version, int build, boolean ready) {
        channels(c);
        String v = version == null || version.isEmpty() ? "" : " " + version;
        Notification.Builder b = new Notification.Builder(c, UPDATES)
                .setSmallIcon(c.getApplicationInfo().icon)
                .setContentTitle(ready ? "Harrbor" + v + " is ready to install" : "Harrbor" + v + " is available")
                .setAutoCancel(true)
                .setContentIntent(PendingIntent.getActivity(c, UPDATE_ID, new Intent(c, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        String text = ready ? "Downloaded and checked. Install puts it in place in the background; your logins and saved files stay."
                : "Download gets it in the background so it is ready; Install downloads and installs it. Your logins and saved files stay.";
        b.setContentText(text).setStyle(new Notification.BigTextStyle().bigText(text));
        if (!ready) b.addAction(action(c, "Download", "download", build));
        b.addAction(action(c, "Install", "install", build));
        b.addAction(action(c, "Ignore", "ignore", build));
        post(c, b);
    }

    static void progress(Context c, String title, long done, long total) {
        channels(c);
        Notification.Builder b = new Notification.Builder(c, UPDATES)
                .setSmallIcon(android.R.drawable.stat_sys_download)
                .setContentTitle(title)
                .setOngoing(true).setOnlyAlertOnce(true)
                .setProgress(total > 0 ? 1000 : 0, total > 0 ? (int) (done * 1000 / total) : 0, total <= 0);
        if (total > 0) b.setContentText((done >> 20) + " of " + (total >> 20) + " MB");
        post(c, b);
    }

    static void cancelUpdate(Context c) {
        try { c.getSystemService(NotificationManager.class).cancel(UPDATE_ID); } catch (Exception ignored) { }
    }

    private static Notification.Action action(Context c, String label, String what, int build) {
        Intent i = new Intent(c, UpdateAction.class).setAction("app.harrbor.update." + what).putExtra("build", build);
        PendingIntent pi = PendingIntent.getBroadcast(c, what.hashCode(), i, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        return new Notification.Action.Builder(Icon.createWithResource(c, c.getApplicationInfo().icon), label, pi).build();
    }

    private static void post(Context c, Notification.Builder b) {
        try {
            c.getSystemService(NotificationManager.class).notify(UPDATE_ID, b.build());
        } catch (SecurityException e) { /* notifications not allowed */ }
    }
}
