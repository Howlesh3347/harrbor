package app.harrbor;

import android.content.Context;
import android.content.SharedPreferences;

/** Settings the update feed can change (so a new dashboard address reaches installed apps on its own). */
final class Prefs {
    static SharedPreferences p(Context c) { return c.getSharedPreferences("harrbor", Context.MODE_PRIVATE); }
    static String dashboard(Context c) { return p(c).getString("dashboard", BuildConfig.DASHBOARD); }
    static String hosts(Context c) { return p(c).getString("hosts", BuildConfig.HOSTS); }
    static String feed(Context c) { return p(c).getString("feed", BuildConfig.FEED); }
    static long lastCheck(Context c) { return p(c).getLong("lastCheck", 0); }
    /** kit 2.15, set from Studio > Apps > This device (harrbor:settings?...) */
    static boolean keepAlive(Context c) { return p(c).getBoolean("keepAlive", true); }
    static String noticeKey(Context c) { return p(c).getString("noticeKey", ""); }
    /** kit 2.16.4: a notification when a newer Harrbor is on the server (Download, Install, Ignore) */
    static boolean updateNotes(Context c) { return p(c).getBoolean("updateNotes", true); }
    static int ignoredBuild(Context c) { return p(c).getInt("ignoredBuild", 0); }
    /** kit 2.18.24: Share to Harrbor goes to Foto Scale (set by Foto Scale > Devices > Connect Harrbor) */
    static String fotoAddress(Context c) { return p(c).getString("fotoAddress", ""); }
    static String fotoToken(Context c) { return p(c).getString("fotoToken", ""); }
    static boolean fotoReady(Context c) { return !fotoAddress(c).isEmpty() && !fotoToken(c).isEmpty(); }

    /** true for addresses that open inside Harrbor (the dashboard, its app addresses, the team sites). */
    static boolean ours(Context c, String host) {
        if (host == null) return false;
        host = host.toLowerCase();
        for (String h : (hosts(c) + "," + android.net.Uri.parse(dashboard(c)).getHost()).split(",")) {
            h = h.trim().toLowerCase();
            if (h.isEmpty()) continue;
            if (host.equals(h) || host.endsWith("." + h)) return true;
        }
        return false;
    }
}
