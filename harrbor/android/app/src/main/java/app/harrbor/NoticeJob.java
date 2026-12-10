package app.harrbor;

import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;
import android.os.PersistableBundle;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.util.HashSet;
import java.util.Set;

/**
 * Studio's notices as phone notifications while Harrbor is closed (kit 2.15). About every 30 minutes Android lets
 * this ask the server for the notices with this phone's own key (Studio gives Harrbor one; it can only read the
 * notices). A notice that is new since the last look becomes a notification; while the dashboard is on screen its
 * own cards show them, so the job only notes what is there.
 * Kit 2.16.4: the same job also asks the update feed whether a newer Harrbor is on the server (a notification with
 * Download / Install / Ignore), so it runs on every phone, not only those that get the notices; and now(...) runs a
 * one-off job for the notification's Download or Install, which works in the background.
 */
public class NoticeJob extends JobService {
    private static final int JOB = 42, NOW = 43;

    static void sync(Context c) {
        JobScheduler js = c.getSystemService(JobScheduler.class);
        if (js == null) return;
        if (Prefs.noticeKey(c).isEmpty() && !Prefs.updateNotes(c)) {
            js.cancel(JOB);
            return;
        }
        if (js.getPendingJob(JOB) != null) return;
        js.schedule(new JobInfo.Builder(JOB, new ComponentName(c, NoticeJob.class))
                .setPeriodic(30 * 60 * 1000L)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPersisted(true)
                .build());
    }

    /** the update notification's Download or Install: a one-off job (it may take a few minutes) */
    static void now(Context c, String mode) {
        JobScheduler js = c.getSystemService(JobScheduler.class);
        if (js == null) return;
        PersistableBundle x = new PersistableBundle();
        x.putString("mode", mode);
        js.schedule(new JobInfo.Builder(NOW, new ComponentName(c, NoticeJob.class))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setExtras(x)
                .build());
    }

    @Override
    public boolean onStartJob(JobParameters params) {
        final Context c = getApplicationContext();
        final String mode = params.getExtras() == null ? "" : params.getExtras().getString("mode", "");
        new Thread(() -> {
            if (!mode.isEmpty()) {
                try {
                    Updater.act(c, mode);
                } catch (Exception e) {
                    Notify.cancelUpdate(c);
                    Notify.show(c, Notify.UPDATES, 3, "Harrbor update did not finish", "Could not " + mode + " it: " + e.getMessage(), null);
                }
            } else {
                try {
                    look(c);
                } catch (Exception ignored) {
                }
                try {
                    Updater.background(c);
                } catch (Exception ignored) {
                }
            }
            jobFinished(params, false);
        }, "harrbor-notices").start();
        return true;
    }

    @Override
    public boolean onStopJob(JobParameters params) {
        return true;
    }

    static void look(Context c) throws Exception {
        String key = Prefs.noticeKey(c);
        if (key.isEmpty()) return;
        String base = Prefs.dashboard(c);
        if (!base.endsWith("/")) base += "/";
        HttpURLConnection h = (HttpURLConnection) new URL(base + "studio/api/notices/phone?key=" + URLEncoder.encode(key, "UTF-8")).openConnection();
        h.setConnectTimeout(15000);
        h.setReadTimeout(20000);
        h.setRequestProperty("User-Agent", "Harrbor/" + BuildConfig.VERSION_NAME);
        if (h.getResponseCode() == 403) {          // the key was dropped in Studio: stop asking
            Prefs.p(c).edit().remove("noticeKey").apply();
            sync(c);
            return;
        }
        if (h.getResponseCode() != 200) return;
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (InputStream in = h.getInputStream()) {
            byte[] buf = new byte[16384];
            int n;
            while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
        }
        JSONArray list = new JSONObject(out.toString("UTF-8")).optJSONArray("notices");
        if (list == null) return;
        Set<String> seen = Prefs.p(c).getStringSet("noticesSeen", new HashSet<>());
        Set<String> now = new HashSet<>();
        for (int i = 0; i < list.length(); i++) {
            JSONObject n = list.getJSONObject(i);
            String id = n.optString("id");
            now.add(id);
            if (seen.contains(id) || MainActivity.visible) continue;
            Notify.show(c, Notify.NOTICES, id.hashCode(), n.optString("title", "Harrbor"), n.optString("text", ""), null);
        }
        Prefs.p(c).edit().putStringSet("noticesSeen", now).apply();
    }
}
