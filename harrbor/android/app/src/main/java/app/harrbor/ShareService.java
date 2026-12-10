package app.harrbor;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.drawable.Icon;
import android.os.Build;
import android.os.IBinder;

import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * kit 2.18.24: sends what was shared to Harrbor (ShareActivity) to Foto Scale, one at a time, in the background.
 * The waiting list is a file in Harrbor's own storage, so a share survives Android stopping the app; each item is
 * tried a few times (ShareCore.BACKOFF_MS) and what still cannot go waits for the Retry button on a notification.
 *
 * kit 2.18.25: then it follows each picture through Foto Scale. Every picture has a notification of its own with a
 * small preview (the picture itself, like a video's preview), a progress bar and where it is: sending, saved to Immich,
 * shrinking, waiting for Topaz, upscaling (Topaz's own percent), saving, finished. Followed pictures stay in the same
 * list (with Foto Scale's job number), for at most ShareCore.FOLLOW_MS.
 */
public class ShareService extends Service {
    static final String CHANNEL = "share";
    static final String GROUP = "app.harrbor.share";
    static final int NOTE_WAITING = 22, NOTE_START = 23;
    private static final Object LOCK = new Object();
    private static Thread worker;
    private volatile int fgId;                         // the notification Android shows as "running" right now
    private volatile Notification fgNote;              // and what it says

    static File folder(Context c) {
        File d = new File(c.getFilesDir(), "share");
        d.mkdirs();
        return d;
    }

    private static File queueFile(Context c) { return new File(folder(c), "queue.jsonl"); }

    static List<ShareCore.Item> load(Context c) {
        synchronized (LOCK) {
            try {
                File f = queueFile(c);
                return f.isFile() ? ShareCore.readQueue(new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8)) : new ArrayList<>();
            } catch (Exception e) {
                return new ArrayList<>();
            }
        }
    }

    private static void save(Context c, List<ShareCore.Item> items) {
        synchronized (LOCK) {
            File f = queueFile(c), tmp = new File(f.getPath() + ".tmp");
            try (FileOutputStream o = new FileOutputStream(tmp)) {
                o.write(ShareCore.writeQueue(items).getBytes(StandardCharsets.UTF_8));
                o.getFD().sync();
            } catch (Exception e) {
                return;
            }
            tmp.renameTo(f);                 // whole file or the old one: never half a list
        }
    }

    /** Change one item in the saved list (by id), or remove it. */
    private static void put(Context c, ShareCore.Item it, boolean remove) {
        synchronized (LOCK) {
            List<ShareCore.Item> now = load(c);
            for (int k = 0; k < now.size(); k++) {
                if (!now.get(k).id.equals(it.id)) continue;
                if (remove) now.remove(k); else now.set(k, it);
                save(c, now);
                return;
            }
        }
    }

    static void enqueue(Context c, List<ShareCore.Item> add) {
        synchronized (LOCK) {
            List<ShareCore.Item> all = load(c);
            all.addAll(add);
            save(c, all);
        }
        start(c);
    }

    static void start(Context c) {
        Intent i = new Intent(c, ShareService.class);
        try {
            if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i);
            else c.startService(i);
        } catch (Exception e) {                 // not allowed right now: the list waits for Retry
            waiting(c, unsent(load(c)), "Android did not let Harrbor start sending");
        }
    }

    private static int unsent(List<ShareCore.Item> all) {
        int n = 0;
        for (ShareCore.Item it : all) if (it.job <= 0) n++;
        return n;
    }

    /** The notification's Retry button. */
    public static class Retry extends BroadcastReceiver {
        @Override
        public void onReceive(Context c, Intent i) {
            List<ShareCore.Item> all = load(c);
            for (ShareCore.Item it : all) it.tries = 0;
            save(c, all);
            start(c);
        }
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int id) {
        channel(this);
        Notification n = base(this).setSmallIcon(android.R.drawable.stat_sys_upload).setContentTitle("Sending to Foto Scale…")
                .setOngoing(true).setOnlyAlertOnce(true).setShowWhen(false).setGroup(GROUP).build();
        boolean busy;
        synchronized (LOCK) { busy = worker != null && worker.isAlive(); }
        try {
            // Android wants startForeground after every start, also when the work is already going: then the
            // notification it shows stays the picture being worked on
            int fid = busy && fgId != 0 && fgNote != null ? fgId : NOTE_START;
            Notification show = fid == NOTE_START ? n : fgNote;
            if (Build.VERSION.SDK_INT >= 34) startForeground(fid, show, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC);
            else startForeground(fid, show);
            fgId = fid;
            if (fid == NOTE_START) fgNote = n;
            if (busy) return START_STICKY;
        } catch (Exception e) {
            if (busy) return START_STICKY;
            waiting(this, unsent(load(this)), "Android did not let Harrbor send in the background");
            stopSelf();
            return START_NOT_STICKY;
        }
        synchronized (LOCK) {
            worker = new Thread(this::work, "harrbor-share");
            worker.start();
        }
        return START_STICKY;
    }

    // ---- the work: send what is waiting, follow what was sent

    private void work() {
        String waitWhy = null;
        Set<String> later = new HashSet<>();           // tried enough for now: waits for Retry
        long nextPoll = 0;
        try {
            while (true) {
                String address = Prefs.fotoAddress(this), token = Prefs.fotoToken(this);
                List<ShareCore.Item> all = load(this);
                ShareCore.Item next = null;
                List<ShareCore.Item> following = new ArrayList<>();
                for (ShareCore.Item x : all) {
                    if (x.job > 0) following.add(x);
                    else if (next == null && !later.contains(x.id)) next = x;
                }
                if (next == null && following.isEmpty()) break;
                if (address.isEmpty() || token.isEmpty()) {
                    waitWhy = "Harrbor is not connected to Foto Scale: open Foto Scale > Devices and press Connect Harrbor.";
                    break;
                }
                if (next != null) {
                    String why = send(address, token, next, later);
                    if (why != null) waitWhy = why;
                    continue;                          // send everything first; the followed ones are looked at between
                }
                long wait = nextPoll - System.currentTimeMillis();
                if (wait > 0) { sleep(Math.min(wait, 1000)); continue; }
                nextPoll = System.currentTimeMillis() + follow(address, token, following);
            }
        } finally {
            int left = unsent(load(this));
            if (left > 0) waiting(this, left, waitWhy);
            synchronized (LOCK) { worker = null; }
            if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_DETACH);   // the last notification stays
            else stopForeground(false);
            if (fgId == NOTE_START) cancel(this, NOTE_START);
            stopSelf();
        }
    }

    /** Send one item; returns why it has to wait (or null). */
    private String send(String address, String token, ShareCore.Item it, Set<String> later) {
        Bitmap pic = preview(it);
        final ShareCore.Item cur = it;
        show(it, pic, "Sending to Foto Scale", -1);
        ShareCore.Outcome out = ShareCore.Outcome.RETRY;
        for (int attempt = 0; attempt <= ShareCore.BACKOFF_MS.length && out == ShareCore.Outcome.RETRY; attempt++) {
            if (attempt > 0) {
                show(it, pic, "Foto Scale is busy, trying again", -1);
                sleep(ShareCore.BACKOFF_MS[attempt - 1]);
            }
            out = ShareCore.deliver(address, token, it, (d, t) -> sendProgress(cur, pic, d, t));
        }
        if (it.file != null && (out == ShareCore.Outcome.SENT || out == ShareCore.Outcome.DROP)) {
            new File(it.file).delete();                    // Foto Scale has it (or will never take it)
            it.file = null;
        }
        if (out == ShareCore.Outcome.SENT && it.job > 0) {
            it.since = System.currentTimeMillis();
            it.stage = "queued";
            put(this, it, false);                          // from now on it is followed
            show(it, pic, ShareCore.stage("queued", "", "", it.mode).text, 5);
            return null;
        }
        if (out == ShareCore.Outcome.SENT) {                 // a Foto Scale without job numbers: done here
            put(this, it, true);
            dropThumb(it);
            finish(it, pic, "Sent to Foto Scale", false);
            return null;
        }
        if (out == ShareCore.Outcome.DROP) {
            put(this, it, true);
            dropThumb(it);
            finish(it, pic, "Foto Scale did not take it: " + it.error, true);
            return null;
        }
        put(this, it, false);                              // waits for Retry (kept, with its copy)
        later.add(it.id);
        shown.remove(noteId(it));
        if (fgId == noteId(it)) handOver(it);
        cancel(this, noteId(it));
        return it.error;
    }

    private long lastNote;

    private void sendProgress(ShareCore.Item it, Bitmap pic, long done, long total) {
        long now = System.currentTimeMillis();
        if (done < total && now - lastNote < 700) return;          // Android drops fast updates anyway
        lastNote = now;
        // sending is the first 5% of the whole way
        show(it, pic, String.format(java.util.Locale.ROOT, "Sending: %.1f of %.1f MB", done / 1048576.0, total / 1048576.0),
                total > 0 ? (int) (done * 5 / total) : -1);
    }

    /** Ask Foto Scale how the followed pictures are getting on and show it. Returns how long to wait before the next look. */
    private long follow(String address, String token, List<ShareCore.Item> items) {
        List<Long> ids = new ArrayList<>();
        Map<Long, ShareCore.Item> byJob = new HashMap<>();
        for (ShareCore.Item it : items) { ids.add(it.job); byJob.put(it.job, it); }
        ShareCore.Result r = ShareCore.jobs(address, token, ids);
        long now = System.currentTimeMillis();
        if (!r.ok()) {
            boolean lost = r.status == 401;                 // not connected any more: stop following, say so once
            for (ShareCore.Item it : items) {
                if (lost || now - it.since > ShareCore.FOLLOW_MS) {
                    put(this, it, true);
                    dropThumb(it);
                    finish(it, preview(it), lost ? "Harrbor is no longer connected to Foto Scale"
                            : "Still in Foto Scale: open it there to see how it is getting on", lost);
                }
            }
            return 10000;                                    // not reachable for now: look again later
        }
        Map<Long, Map<String, Object>> got = ShareCore.parseJobs(r.body);
        List<ShareCore.Stage> stages = new ArrayList<>();
        for (Long id : ids) {
            ShareCore.Item it = byJob.get(id);
            Map<String, Object> j = got.get(id);
            String state = j == null ? "gone" : str(j.get("state"));
            ShareCore.Stage st = ShareCore.stage(state, j == null ? "" : str(j.get("note")), j == null ? "" : str(j.get("error")), it.mode);
            stages.add(st);
            if (it.thumb == null && j != null && Boolean.TRUE.equals(j.get("thumb"))) fetchThumb(address, token, it);
            if (it.name == null && j != null && !str(j.get("filename")).isEmpty()) { it.name = str(j.get("filename")); put(this, it, false); }
            Bitmap pic = preview(it);
            if (st.over() || now - it.since > ShareCore.FOLLOW_MS) {
                put(this, it, true);
                String text = st.over() ? st.text : "Still in Foto Scale: open it there to see how it is getting on";
                finish(it, pic, text, st.failed);
                dropThumb(it);
            } else {
                if (!state.equals(it.stage)) { it.stage = state; put(this, it, false); }
                show(it, pic, st.text, st.percent);
            }
        }
        return ShareCore.pollDelay(stages);
    }

    private static String str(Object o) { return o instanceof String ? (String) o : ""; }

    private void fetchThumb(String address, String token, ShareCore.Item it) {
        byte[] b = ShareCore.thumb(address, token, it.job);
        if (b == null) return;
        File f = new File(folder(this), it.id + ".thumb.jpg");
        try (FileOutputStream o = new FileOutputStream(f)) {
            o.write(b);
            it.thumb = f.getPath();
            put(this, it, false);
        } catch (Exception ignored) { }
    }

    private void dropThumb(ShareCore.Item it) {
        if (it.thumb != null) new File(it.thumb).delete();
    }

    private final Map<String, Bitmap> previews = new HashMap<>();

    /** The picture's small preview (kept in memory while it is shown). */
    private Bitmap preview(ShareCore.Item it) {
        Bitmap b = previews.get(it.id);
        if (b == null && it.thumb != null && new File(it.thumb).isFile()) {
            b = BitmapFactory.decodeFile(it.thumb);
            if (b != null) {
                if (previews.size() > 20) previews.clear();
                previews.put(it.id, b);
            }
        }
        return b;
    }

    // ---- notifications: one per picture

    static int noteId(ShareCore.Item it) { return 1000 + (it.id.hashCode() & 0x3fffffff) % 1000000; }

    static void channel(Context c) {
        if (Build.VERSION.SDK_INT < 26) return;
        NotificationChannel ch = new NotificationChannel(CHANNEL, "Sharing to Foto Scale", NotificationManager.IMPORTANCE_LOW);
        ch.setShowBadge(false);
        c.getSystemService(NotificationManager.class).createNotificationChannel(ch);
    }

    private static Notification.Builder base(Context c) {
        return Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(c, CHANNEL) : new Notification.Builder(c);
    }

    static String title(ShareCore.Item it) {
        if (it.name != null && !it.name.isEmpty()) return it.name;
        if (it.link != null) return it.link.replaceFirst("^https?://(www\\.)?", "");
        return "Picture";
    }

    private Notification.Builder card(ShareCore.Item it, Bitmap pic, String text, boolean working) {
        String sub = (ShareCore.MODE_PROCESS.equals(it.mode) ? "Process" : "Send") + (it.albumName.isEmpty() ? "" : " · " + it.albumName);
        Notification.Builder b = base(this)
                .setSmallIcon(working ? android.R.drawable.stat_sys_upload : getApplicationInfo().icon)
                .setContentTitle(title(it)).setContentText(text).setSubText(sub)
                .setGroup(GROUP).setOnlyAlertOnce(true).setContentIntent(open(this));
        if (pic != null) {
            b.setLargeIcon(pic);                              // the small preview at the side, like a video's
            b.setStyle(new Notification.BigPictureStyle().bigPicture(pic).setSummaryText(text).bigLargeIcon((Icon) null));
        } else {
            b.setStyle(new Notification.BigTextStyle().bigText(text));
        }
        return b;
    }

    /** A picture on its way: ongoing, with the bar (percent -1 = a moving bar while there is no telling). */
    private void show(ShareCore.Item it, Bitmap pic, String text, int percent) {
        Notification.Builder b = card(it, pic, text, true).setOngoing(true).setShowWhen(false)
                .setProgress(100, Math.max(0, percent), percent < 0);
        int id = noteId(it);
        Notification n = b.build();
        shown.put(id, n);
        if (fgId == id) { fgNote = n; post(this, id, b); return; }
        try {                                               // Android shows this one as Harrbor's running work
            if (Build.VERSION.SDK_INT >= 34) startForeground(id, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC);
            else startForeground(id, n);
            if (fgId == NOTE_START) cancel(this, NOTE_START);
            fgId = id;
            fgNote = n;
        } catch (Exception e) {
            post(this, id, b);
        }
    }

    /** Where it ended: the notification stays (not ongoing) until swiped away. */
    private void finish(ShareCore.Item it, Bitmap pic, String text, boolean bad) {
        int id = noteId(it);
        shown.remove(id);
        if (fgId == id) handOver(it);                       // let go of it as the running notification first
        post(this, id, card(it, pic, text, false).setOngoing(false).setAutoCancel(true).setShowWhen(true)
                .setWhen(System.currentTimeMillis()));
        previews.remove(it.id);
    }

    private final Map<Integer, Notification> shown = new HashMap<>();   // pictures on their way (ongoing notifications)

    /** The running notification is about to end: another picture on its way takes over, or, with more to do but
     *  nothing shown, a plain "working" one (Android may refuse to start the foreground again from the background);
     *  nothing left: let go, keeping the notification. */
    private void handOver(ShareCore.Item ending) {
        Integer next = null;
        for (Integer k : shown.keySet()) if (k != fgId) { next = k; break; }
        boolean more = false;
        for (ShareCore.Item x : load(this)) if (!x.id.equals(ending.id)) { more = true; break; }
        try {
            if (next != null) {
                Notification n = shown.get(next);
                if (Build.VERSION.SDK_INT >= 34) startForeground(next, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC);
                else startForeground(next, n);
                fgId = next; fgNote = n;
                return;
            }
            if (more) {
                Notification n = base(this).setSmallIcon(android.R.drawable.stat_sys_upload).setContentTitle("Foto Scale: working…")
                        .setOngoing(true).setOnlyAlertOnce(true).setShowWhen(false).setGroup(GROUP).build();
                if (Build.VERSION.SDK_INT >= 34) startForeground(NOTE_START, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC);
                else startForeground(NOTE_START, n);
                fgId = NOTE_START; fgNote = n;
                return;
            }
        } catch (Exception ignored) { }
        if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_DETACH);
        fgId = 0;
        fgNote = null;
    }

    private static void cancel(Context c, int id) {
        try { c.getSystemService(NotificationManager.class).cancel(id); } catch (Exception ignored) { }
    }

    static void waiting(Context c, int left, String why) {
        if (left <= 0) return;
        channel(c);
        String text = (why == null ? "Foto Scale could not be reached." : why) + " They stay in Harrbor until sent.";
        Intent retry = new Intent(c, Retry.class).setAction("app.harrbor.share.retry");
        PendingIntent pi = PendingIntent.getBroadcast(c, 31, retry, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        post(c, NOTE_WAITING, base(c).setSmallIcon(c.getApplicationInfo().icon)
                .setContentTitle(left == 1 ? "1 share is waiting to be sent" : left + " shares are waiting to be sent")
                .setContentText(text).setStyle(new Notification.BigTextStyle().bigText(text)).setAutoCancel(false)
                .setContentIntent(open(c))
                .addAction(new Notification.Action.Builder(Icon.createWithResource(c, c.getApplicationInfo().icon), "Retry", pi).build()));
    }

    private static PendingIntent open(Context c) {
        return PendingIntent.getActivity(c, 32, new Intent(c, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    private static void post(Context c, int id, Notification.Builder b) {
        try {
            c.getSystemService(NotificationManager.class).notify(id, b.build());
        } catch (SecurityException ignored) { /* notifications not allowed */ }
    }

    private static void sleep(long ms) {
        try { Thread.sleep(ms); } catch (InterruptedException ignored) { }
    }

    @Override
    public IBinder onBind(Intent intent) { return null; }
}
