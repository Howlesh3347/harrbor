package app.harrbor;

import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInstaller;
import android.os.Build;

import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;

/**
 * The server's update feed (Studio > Apps publishes it). check() only refreshes settings the feed carries (the
 * dashboard's address, its sites); Studio's notice in the dashboard tells you when a newer Harrbor exists, and
 * installNow() runs only when you press its Update button. The update installs over this one: the app's data
 * (logins, the saved copy, cached photos) is kept. Android asks once to confirm; after Harrbor has installed one of
 * its own updates, Android 12+ lets later ones through without that extra tap.
 */
final class Updater {
    private static volatile boolean running;

    /** kit 2.15.2: what an update pressed in Studio is doing, for the progress panel in MainActivity */
    interface Progress {
        void step(String text, long done, long total);     // total < 0: no bar, just "working"
        void done(String text);                           // finished without installing (already newest)
        void failed(String why);
    }
    static volatile Progress listener;

    private static void say(String text, long done, long total) {
        Progress p = listener;
        if (p != null) p.step(text, done, total);
    }

    static void check(Context ctx, boolean force) {
        start(ctx, force, false);
    }

    /** The Update button in Studio's notice: download the newer Harrbor, check it, install it over this one. */
    static void installNow(Context ctx) {
        start(ctx, true, true);
    }

    private static void start(Context ctx, boolean force, boolean install) {
        final Context c = ctx.getApplicationContext();
        if (running) return;
        if (!force && System.currentTimeMillis() - Prefs.lastCheck(c) < 3600_000L) return;
        running = true;
        new Thread(() -> {
            try {
                run(c, install);
            } catch (Exception e) {
                if (install) {
                    Progress p = listener;
                    if (p != null) p.failed("Could not download it: " + e.getMessage());
                    else Notify.show(c, Notify.UPDATES, 3, "Harrbor update did not install", "Could not download it: " + e.getMessage(), null);
                }
            } finally {
                running = false;
            }
        }, "harrbor-update").start();
    }

    private static JSONObject feed(Context c) throws Exception {
        JSONObject feed = new JSONObject(new String(get(Prefs.feed(c) + "?build=" + BuildConfig.VERSION_CODE), "UTF-8"));
        Prefs.p(c).edit().putLong("lastCheck", System.currentTimeMillis())
                .putString("dashboard", feed.optString("dashboard", Prefs.dashboard(c)))
                .putString("hosts", feed.optString("hosts", Prefs.hosts(c)))
                .putString("feed", feed.optString("feed", Prefs.feed(c)))
                .apply();
        return feed;
    }

    private static void run(Context c, boolean install) throws Exception {
        if (install) say("Asking the server for the new version...", 0, -1);
        JSONObject a = feed(c).optJSONObject("android");
        if (!install) return;
        if (a == null || a.optInt("build") <= BuildConfig.VERSION_CODE) {
            Progress p = listener;
            if (p != null) p.done("This Harrbor is already the newest version.");
            return;
        }
        File apk = fetch(c, a, (done, total) -> say("Downloading: " + (done >> 20) + (total > 0 ? " of " + (total >> 20) : "") + " MB", done, total));
        say("Installing " + a.optString("version", "") + "... Android may ask you to confirm. Harrbor closes and opens again.", 0, -1);
        install(c, apk, a.optString("version", ""));
    }

    // ---- kit 2.16.4: updates from the notification, in the background
    interface Tick { void tick(long done, long total); }

    private static File dir(Context c) {
        File d = new File(c.getFilesDir(), "update");
        d.mkdirs();
        return d;
    }

    /** the newer Harrbor, downloaded and checked: kept from an earlier Download, or fetched now */
    private static File fetch(Context c, JSONObject a, Tick tick) throws Exception {
        File apk = new File(dir(c), "harrbor-" + a.optInt("build") + ".apk");
        if (apk.isFile() && sha256(apk).equalsIgnoreCase(a.optString("sha256"))) return apk;
        File[] old = dir(c).listFiles();
        if (old != null) for (File f : old) f.delete();
        File part = new File(dir(c), "download.part");
        download(a.getString("url"), part, tick);
        if (!sha256(part).equalsIgnoreCase(a.optString("sha256"))) {
            part.delete();
            throw new Exception("the download was damaged; try again");
        }
        if (!part.renameTo(apk)) throw new Exception("could not keep the download");
        return apk;
    }

    private static boolean ready(Context c, JSONObject a) {
        return new File(dir(c), "harrbor-" + a.optInt("build") + ".apk").isFile();
    }

    /** the 30-minute job: a newer Harrbor on the server becomes a notification (once a day at most, per version) */
    static void background(Context c) throws Exception {
        JSONObject a = feed(c).optJSONObject("android");
        if (a == null || a.optInt("build") <= BuildConfig.VERSION_CODE) {
            File[] old = dir(c).listFiles();
            if (old != null) for (File f : old) f.delete();
            return;
        }
        int build = a.optInt("build");
        if (!Prefs.updateNotes(c) || Prefs.ignoredBuild(c) == build || MainActivity.visible) return;
        long now = System.currentTimeMillis();
        if (Prefs.p(c).getInt("notedBuild", 0) == build && now - Prefs.p(c).getLong("notedAt", 0) < 24 * 3600_000L) return;
        Notify.update(c, a.optString("version", ""), build, ready(c, a));
        Prefs.p(c).edit().putInt("notedBuild", build).putLong("notedAt", now).apply();
    }

    /** the notification's Download ("download") or Install ("install") */
    static void act(Context c, String mode) throws Exception {
        JSONObject a = feed(c).optJSONObject("android");
        if (a == null || a.optInt("build") <= BuildConfig.VERSION_CODE) {
            Notify.cancelUpdate(c);
            return;
        }
        String v = a.optString("version", "");
        File apk = fetch(c, a, (done, total) -> Notify.progress(c, "Downloading Harrbor " + v, done, total));
        if (!mode.equals("install")) {
            Notify.update(c, v, a.optInt("build"), true);
            return;
        }
        Notify.progress(c, "Installing Harrbor " + v + "...", 0, -1);
        install(c, apk, v);
    }

    private static HttpURLConnection open(String url) throws Exception {
        HttpURLConnection h = (HttpURLConnection) new URL(url).openConnection();
        h.setConnectTimeout(15000);
        h.setReadTimeout(60000);
        h.setRequestProperty("Cache-Control", "no-cache");
        h.setRequestProperty("User-Agent", "Harrbor/" + BuildConfig.VERSION_NAME + " (Android updater)");
        return h;
    }

    private static byte[] get(String url) throws Exception {
        HttpURLConnection h = open(url);
        try (InputStream in = h.getInputStream()) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buf = new byte[16384];
            int n;
            while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
            return out.toByteArray();
        } finally {
            h.disconnect();
        }
    }

    private static void download(String url, File to, Tick tick) throws Exception {
        HttpURLConnection h = open(url);
        long total = h.getContentLengthLong(), done = 0, last = 0;
        try (InputStream in = h.getInputStream(); OutputStream out = new FileOutputStream(to)) {
            byte[] buf = new byte[65536];
            int n;
            while ((n = in.read(buf)) > 0) {
                out.write(buf, 0, n);
                done += n;
                long now = System.currentTimeMillis();
                if (now - last > 200) {
                    last = now;
                    tick.tick(done, total);
                }
            }
        } finally {
            h.disconnect();
        }
    }

    private static String sha256(File f) throws Exception {
        MessageDigest md = MessageDigest.getInstance("SHA-256");
        try (InputStream in = new FileInputStream(f)) {
            byte[] buf = new byte[65536];
            int n;
            while ((n = in.read(buf)) > 0) md.update(buf, 0, n);
        }
        StringBuilder s = new StringBuilder();
        for (byte b : md.digest()) s.append(String.format("%02x", b));
        return s.toString();
    }

    private static void install(Context c, File apk, String version) throws Exception {
        PackageInstaller pi = c.getPackageManager().getPackageInstaller();
        PackageInstaller.SessionParams p = new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
        p.setAppPackageName(c.getPackageName());
        if (Build.VERSION.SDK_INT >= 31) p.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED);
        int id = pi.createSession(p);
        try (PackageInstaller.Session s = pi.openSession(id)) {
            try (InputStream in = new FileInputStream(apk); OutputStream out = s.openWrite("harrbor.apk", 0, apk.length())) {
                byte[] buf = new byte[65536];
                int n;
                while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
                s.fsync(out);
            }
            Intent i = new Intent(c, InstallReceiver.class).putExtra("version", version);
            int flags = PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 31 ? PendingIntent.FLAG_MUTABLE : 0);
            s.commit(PendingIntent.getBroadcast(c, id, i, flags).getIntentSender());
        }
    }
}
