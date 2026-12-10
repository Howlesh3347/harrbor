package app.harrbor;

import android.content.Context;
import android.net.ConnectivityManager;
import android.net.Uri;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;

import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Iterator;
import java.util.Locale;
import java.util.Map;

/**
 * Kit 2.35: serves dashboard, Studio, Immich, and Foto Scale UI assets from assets/bundle/.
 * Falls back transparently to the network when a mutable file changed on the server or is unbundled.
 */
final class Bundle {
    private static final class Entry {
        final String h;
        final String t;
        final boolean i;
        final boolean sv;
        final boolean fb;

        Entry(String h, String t, boolean i, boolean sv, boolean fb) {
            this.h = h;
            this.t = t;
            this.i = i;
            this.sv = sv;
            this.fb = fb;
        }
    }

    private static volatile boolean loaded;
    private static volatile boolean hasBundle;
    private static volatile long builtAt;
    private static volatile String bundleDash = "";
    private static volatile String studioV = "";
    private static final Map<String, String> hosts = new HashMap<>();
    private static final Map<String, Entry> files = new HashMap<>();
    private static volatile Map<String, String> liveHashes;
    private static volatile boolean syncStarted;

    private static synchronized void init(Context c) {
        if (loaded || c == null) return;
        loaded = true;
        try (InputStream in = c.getAssets().open("bundle/bundle.json")) {
            byte[] raw = readAll(in);
            JSONObject obj = new JSONObject(new String(raw, StandardCharsets.UTF_8));
            if (obj.optInt("v", 0) != 1) return;
            builtAt = obj.optLong("built", 1);
            bundleDash = obj.optString("dash", "").toLowerCase(Locale.US);
            studioV = obj.optString("studio_v", "");
            JSONObject hObj = obj.optJSONObject("hosts");
            if (hObj != null) {
                Iterator<String> hk = hObj.keys();
                while (hk.hasNext()) {
                    String k = hk.next();
                    hosts.put(k.toLowerCase(Locale.US), hObj.optString(k, k));
                }
            }
            JSONObject fObj = obj.optJSONObject("files");
            if (fObj == null) return;
            Iterator<String> fk = fObj.keys();
            while (fk.hasNext()) {
                String key = fk.next();
                JSONObject e = fObj.optJSONObject(key);
                if (e == null) continue;
                String h = e.optString("h", "");
                if (!h.matches("^[0-9a-fA-F]{16}$")) continue;
                files.put(key, new Entry(
                        h,
                        e.optString("t", "application/octet-stream"),
                        e.optInt("i", 0) == 1,
                        e.optInt("sv", 0) == 1,
                        e.optInt("fb", 0) == 1
                ));
            }
            hasBundle = !files.isEmpty();
        } catch (Exception ignored) {
            hasBundle = false;
        }
    }

    static boolean present(Context c) {
        init(c);
        return hasBundle;
    }

    static long built(Context c) {
        init(c);
        return builtAt > 0 ? builtAt : 1L;
    }

    static synchronized void startLiveSync(Context c) {
        if (syncStarted || !present(c)) return;
        syncStarted = true;
        final Context appCtx = c.getApplicationContext();
        Thread t = new Thread(() -> {
            while (true) {
                refreshLive(appCtx);
                try {
                    Thread.sleep(600_000L);
                } catch (InterruptedException e) {
                    return;
                }
            }
        }, "harrbor-bundle-sync");
        t.setDaemon(true);
        t.start();
    }

    private static void refreshLive(Context c) {
        HttpURLConnection conn = null;
        try {
            Uri dash = Uri.parse(Prefs.dashboard(c));
            String origin = dash.getScheme() + "://" + dash.getAuthority();
            conn = (HttpURLConnection) new URL(origin + "/studio/harrbor/bundle.json").openConnection();
            conn.setConnectTimeout(10_000);
            conn.setReadTimeout(10_000);
            conn.setUseCaches(false);
            conn.setRequestProperty("Cache-Control", "no-cache");
            if (conn.getResponseCode() != 200) return;
            byte[] raw;
            try (InputStream in = conn.getInputStream()) {
                raw = readAll(in);
            }
            JSONObject obj = new JSONObject(new String(raw, StandardCharsets.UTF_8));
            if (obj.optInt("v", 0) != 1) return;
            JSONObject fObj = obj.optJSONObject("files");
            if (fObj == null) return;
            Map<String, String> next = new HashMap<>();
            Iterator<String> fk = fObj.keys();
            while (fk.hasNext()) {
                String key = fk.next();
                JSONObject e = fObj.optJSONObject(key);
                if (e != null) {
                    String h = e.optString("h", "");
                    if (!h.isEmpty()) next.put(key, h);
                }
            }
            liveHashes = next;
        } catch (Exception ignored) {
        } finally {
            if (conn != null) conn.disconnect();
        }
    }

    private static boolean isOffline(Context c) {
        try {
            ConnectivityManager cm = (ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE);
            return cm != null && cm.getActiveNetwork() == null;
        } catch (Exception ignored) {
            return false;
        }
    }

    private static String kindOf(Context c, String host) {
        if (host == null) return null;
        String h = host.toLowerCase(Locale.US);
        String dash = null;
        try {
            dash = Uri.parse(Prefs.dashboard(c)).getHost();
        } catch (Exception ignored) { }
        if (dash == null || dash.isEmpty()) dash = bundleDash;
        else dash = dash.toLowerCase(Locale.US);
        if (dash.isEmpty()) return null;
        if (h.equals(dash)) return "dash";
        if (h.endsWith("." + dash)) {
            String sub = h.substring(0, h.length() - dash.length() - 1);
            if (sub.isEmpty() || sub.indexOf('.') >= 0) return null;
            return hosts.get(sub);
        }
        return null;
    }

    static WebResourceResponse intercept(Context c, WebResourceRequest req) {
        init(c);
        if (!hasBundle || req == null || !"GET".equalsIgnoreCase(req.getMethod())) return null;
        Uri u = req.getUrl();
        if (u == null) return null;
        String scheme = u.getScheme();
        if (!"https".equals(scheme) && !"http".equals(scheme)) return null;
        String kind = kindOf(c, u.getHost());
        if (kind == null) return null;

        String rawPath = u.getPath();
        String rel = rawPath == null ? "" : rawPath.replaceFirst("^/+", "");
        String key = kind + "/" + rel;
        boolean offline = isOffline(c);
        boolean nav = req.isForMainFrame();

        Entry e = files.get(key);
        boolean isFallback = false;
        if (e == null) {
            if (offline && nav) {
                Entry fb = files.get(kind + "/");
                if (fb != null && fb.fb) {
                    e = fb;
                    isFallback = true;
                }
            }
            if (e == null) return null;
        } else if (e.fb) {
            if (!offline || !nav) return null;
            isFallback = true;
        } else if (e.sv) {
            String qv = u.getQueryParameter("v");
            if (studioV == null || studioV.isEmpty() || !studioV.equals(qv)) return null;
        } else if (!e.i) {
            Map<String, String> lh = liveHashes;
            if (lh != null) {
                String cur = lh.get(key);
                if (cur == null || !cur.equals(e.h)) return null;
            }
        }

        try {
            InputStream in = c.getAssets().open("bundle/f/" + e.h);
            String mime = e.t;
            String enc = null;
            int semi = mime.indexOf(';');
            if (semi >= 0) {
                mime = mime.substring(0, semi).trim();
                enc = "UTF-8";
            }
            Map<String, String> hdrs = new HashMap<>();
            hdrs.put("Cache-Control", (!isFallback && (e.i || e.sv)) ? "public, max-age=31536000, immutable" : "no-cache");
            hdrs.put("Access-Control-Allow-Origin", "*");
            hdrs.put("X-Harrbor-Bundle", isFallback ? "fallback" : "1");
            return new WebResourceResponse(mime, enc, 200, "OK", hdrs, in);
        } catch (Exception ignored) {
            return null;
        }
    }

    private static byte[] readAll(InputStream in) throws java.io.IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buf = new byte[16384];
        int n;
        while ((n = in.read(buf)) >= 0) out.write(buf, 0, n);
        return out.toByteArray();
    }
}
