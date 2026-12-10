package app.harrbor;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** Runs after Harrbor itself was updated: says so. */
public class UpdatedReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent intent) {
        if (!Intent.ACTION_MY_PACKAGE_REPLACED.equals(intent.getAction())) return;
        Notify.cancelUpdate(c);
        java.io.File[] old = new java.io.File(c.getFilesDir(), "update").listFiles();
        if (old != null) for (java.io.File f : old) f.delete();
        Notify.show(c, Notify.UPDATES, 4, "Harrbor updated", "Now on " + BuildConfig.VERSION_NAME + " (" + BuildConfig.ENGINE + ").", null);
    }
}
