package app.harrbor;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInstaller;

/** Result of an update install: if Android wants a confirmation, show it (or a notification to tap). */
public class InstallReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent intent) {
        int status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -999);
        String v = intent.getStringExtra("version");
        Notify.cancelUpdate(c);
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            Intent confirm = intent.getParcelableExtra(Intent.EXTRA_INTENT);
            if (confirm == null) return;
            confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            if (MainActivity.visible) {
                try {
                    c.startActivity(confirm);
                    return;
                } catch (Exception ignored) {
                }
            }
            Notify.show(c, Notify.UPDATES, 2, "Harrbor update ready", "Tap to install " + (v == null ? "the new version" : v) + ". Your data stays.", confirm);
        } else if (status != PackageInstaller.STATUS_SUCCESS) {
            String msg = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE);
            Updater.Progress p = Updater.listener;
            if (p != null) p.failed("Android did not install it" + (msg == null ? "." : ": " + msg));
            if (status == PackageInstaller.STATUS_FAILURE_ABORTED) return;     // you pressed Cancel
            Notify.show(c, Notify.UPDATES, 3, "Harrbor update did not install", msg == null ? "It will try again later." : msg, null);
        }
    }
}
