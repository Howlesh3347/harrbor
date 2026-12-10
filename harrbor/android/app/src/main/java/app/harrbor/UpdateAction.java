package app.harrbor;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * kit 2.16.4: the buttons on the "Harrbor update" notification. Ignore skips that version (the next one is offered
 * again); Download and Install hand the work to a background job, which shows its progress as a notification.
 */
public class UpdateAction extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent intent) {
        String a = intent.getAction() == null ? "" : intent.getAction();
        int build = intent.getIntExtra("build", 0);
        if (a.endsWith(".ignore")) {
            Prefs.p(c).edit().putInt("ignoredBuild", build).apply();
            Notify.cancelUpdate(c);
            return;
        }
        String mode = a.endsWith(".install") ? "install" : "download";
        Notify.progress(c, mode.equals("install") ? "Updating Harrbor..." : "Downloading the Harrbor update...", 0, -1);
        NoticeJob.now(c, mode);
    }
}
