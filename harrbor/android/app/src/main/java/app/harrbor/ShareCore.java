package app.harrbor;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URI;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * kit 2.18.24: "Share to Harrbor" — the parts that do not need Android (so they are tested on the server and on a
 * computer, rtest/test_harrbor_share.py): reading what was shared, talking to Foto Scale (/api/ext/albums,
 * /api/ext/capture with the device token), the waiting list of shares, when to try again.
 * Foto Scale's address and token come from Foto Scale > Devices > "Connect Harrbor" (harrbor:fotoscale?...).
 */
final class ShareCore {
    static final long MAX_BYTES = 100L * 1024 * 1024;             // Foto Scale's own upload limit
    static final int MAX_ITEMS = 50;                              // one share
    static final long[] BACKOFF_MS = {2000, 6000, 15000};         // tries after the first: then it waits for Retry
    static final String MODE_SEND = "send", MODE_PROCESS = "process";

    private ShareCore() { }

    // ---- what was shared

    private static final Pattern LINK = Pattern.compile("https?://[^\\s<>\"']+", Pattern.CASE_INSENSITIVE);

    /** The first web link in shared text ("Look at this https://x.com/a/status/1 via @app" -> the link). */
    static String firstLink(String text) {
        if (text == null) return null;
        Matcher m = LINK.matcher(text);
        while (m.find()) {
            String u = m.group().replaceAll("[).,;:!?\\]]+$", "");   // a sentence's own punctuation is not the link's
            try {
                URI p = new URI(u);
                if (p.getHost() != null && !p.getHost().isEmpty()) return u;
            } catch (Exception ignored) { }
        }
        return null;
    }

    /** A safe file name for Foto Scale (letters kept, path parts and odd characters dropped). */
    static String fileName(String name, String mime) {
        String n = name == null ? "" : name.replace('\\', '/');
        n = n.substring(n.lastIndexOf('/') + 1).replaceAll("[\\x00-\\x1f\"<>|:*?]", "").trim();
        if (n.startsWith(".")) n = n.replaceFirst("^\\.+", "");
        if (n.length() > 120) {
            int dot = n.lastIndexOf('.');
            String ext = dot > 0 && n.length() - dot <= 6 ? n.substring(dot) : "";
            n = n.substring(0, 120 - ext.length()) + ext;
        }
        if (n.isEmpty()) n = "shared";
        if (n.indexOf('.') < 0) n += extension(mime);
        return n;
    }

    static String extension(String mime) {
        if (mime == null) return ".jpg";
        switch (mime.toLowerCase(java.util.Locale.ROOT)) {
            case "image/png": return ".png";
            case "image/webp": return ".webp";
            case "image/gif": return ".gif";
            case "image/heic": return ".heic";
            case "image/heif": return ".heif";
            case "image/avif": return ".avif";
            case "image/bmp": return ".bmp";
            case "image/tiff": return ".tif";
            default: return ".jpg";
        }
    }

    /** Foto Scale's address as Devices gives it: https only (the token travels with every request). */
    static String cleanAddress(String a) {
        if (a == null) return null;
        a = a.trim().replaceAll("/+$", "");
        try {
            URI u = new URI(a);
            if (!"https".equalsIgnoreCase(u.getScheme()) || u.getHost() == null || u.getHost().isEmpty()) return null;
            if (u.getRawQuery() != null || u.getRawFragment() != null || u.getUserInfo() != null) return null;
            return a;
        } catch (Exception e) {
            return null;
        }
    }

    static boolean validToken(String t) {
        return t != null && t.matches("[A-Za-z0-9_\\-]{16,128}");
    }

    // ---- talking to Foto Scale

    static final class Result {
        final int status;            // 0 = no answer (network)
        final String body, error;
        Result(int status, String body, String error) { this.status = status; this.body = body; this.error = error; }
        boolean ok() { return status >= 200 && status < 300; }
        /** worth trying again later: no answer, Foto Scale busy or restarting */
        boolean retry() { return status == 0 || status == 408 || status == 429 || status >= 500; }
    }

    interface Progress { void at(long done, long total); }

    static int connectTimeout = 15000, readTimeout = 120000;

    static Result albums(String address, String token) {
        return request(address + "/api/ext/albums", token, "GET", null, null, null);
    }

    static Result ping(String address, String token) {
        return request(address + "/api/ext/ping", token, "GET", null, null, null);
    }

    /** {id, name} of each album, in Foto Scale's order; empty when the answer is not readable. */
    static List<String[]> parseAlbums(String body) {
        List<String[]> out = new ArrayList<>();
        try {
            Object j = Json.parse(body);
            Object list = j instanceof Map ? ((Map<?, ?>) j).get("albums") : null;
            if (!(list instanceof List)) return out;
            for (Object a : (List<?>) list) {
                if (!(a instanceof Map)) continue;
                Object id = ((Map<?, ?>) a).get("id"), name = ((Map<?, ?>) a).get("name");
                if (id instanceof String && name instanceof String && !((String) id).isEmpty())
                    out.add(new String[]{(String) id, (String) name});
            }
        } catch (Exception ignored) { }
        return out;
    }

    /** One link: Foto Scale fetches the picture itself (X and Pixiv originals included). */
    static Result sendLink(String address, String token, String mode, String album, String link) {
        Map<String, Object> j = new LinkedHashMap<>();
        j.put("mode", mode);
        j.put("album", album == null ? "" : album);
        j.put("url", link);
        j.put("page", link);
        return request(address + "/api/ext/capture", token, "POST", "application/json",
                Json.write(j).getBytes(StandardCharsets.UTF_8), null);
    }

    /** One picture, uploaded as a form (the same as the browser extension does). */
    static Result sendFile(String address, String token, String mode, String album, File file, String name, String mime,
                           Progress progress) {
        if (!file.isFile()) return new Result(-1, null, "the shared picture is gone");
        if (file.length() > MAX_BYTES) return new Result(413, null, "the picture is larger than 100 MB");
        String b = "----harrbor" + UUID.randomUUID().toString().replace("-", "");
        byte[] head = (field(b, "mode", mode) + field(b, "album", album == null ? "" : album) + field(b, "filename", name)
                + "--" + b + "\r\nContent-Disposition: form-data; name=\"file\"; filename=\"" + quote(name) + "\"\r\n"
                + "Content-Type: " + (mime == null || !mime.contains("/") ? "application/octet-stream" : mime) + "\r\n\r\n")
                .getBytes(StandardCharsets.UTF_8);
        byte[] tail = ("\r\n--" + b + "--\r\n").getBytes(StandardCharsets.UTF_8);
        return request(address + "/api/ext/capture", token, "POST", "multipart/form-data; boundary=" + b,
                new Body(head, file, tail), progress);
    }

    private static String field(String b, String name, String value) {
        return "--" + b + "\r\nContent-Disposition: form-data; name=\"" + name + "\"\r\n\r\n" + value + "\r\n";
    }

    private static String quote(String s) { return s.replace("\"", "").replace("\r", "").replace("\n", ""); }

    private static final class Body {
        final byte[] head, tail;
        final File file;
        Body(byte[] head, File file, byte[] tail) { this.head = head; this.file = file; this.tail = tail; }
        long length() { return head.length + file.length() + tail.length; }
    }

    private static Result request(String url, String token, String method, String type, Object body, Progress progress) {
        HttpURLConnection c = null;
        try {
            c = (HttpURLConnection) new URL(url).openConnection();
            c.setInstanceFollowRedirects(false);              // the token goes to this address only
            c.setConnectTimeout(connectTimeout);
            c.setReadTimeout(readTimeout);
            c.setUseCaches(false);
            c.setRequestMethod(method);
            c.setRequestProperty("X-Foto-Scale-Token", token);
            c.setRequestProperty("Accept", "application/json");
            if (body != null) {
                c.setDoOutput(true);
                c.setRequestProperty("Content-Type", type);
                long total = body instanceof Body ? ((Body) body).length() : ((byte[]) body).length;
                c.setFixedLengthStreamingMode(total);
                try (OutputStream o = c.getOutputStream()) {
                    if (body instanceof Body) {
                        Body bb = (Body) body;
                        long done = 0;
                        o.write(bb.head);
                        done += bb.head.length;
                        byte[] buf = new byte[64 * 1024];
                        long lastTick = 0;
                        try (InputStream in = new FileInputStream(bb.file)) {
                            for (int n; (n = in.read(buf)) > 0; ) {
                                o.write(buf, 0, n);
                                done += n;
                                if (progress != null && done - lastTick > 256 * 1024) { progress.at(done, total); lastTick = done; }
                            }
                        }
                        o.write(bb.tail);
                        if (progress != null) progress.at(total, total);
                    } else {
                        o.write((byte[]) body);
                    }
                }
            }
            int status = c.getResponseCode();
            String text = readAll(status >= 400 ? c.getErrorStream() : c.getInputStream());
            return new Result(status, text, status >= 200 && status < 300 ? null : explain(status, text));
        } catch (IOException e) {
            return new Result(0, null, "Foto Scale could not be reached (" + (e.getMessage() == null ? e.getClass().getSimpleName() : e.getMessage()) + ")");
        } finally {
            if (c != null) c.disconnect();
        }
    }

    static String explain(int status, String body) {
        if (status == 401) return "Foto Scale did not accept Harrbor's token: open Foto Scale > Devices and press Connect Harrbor again";
        if (status >= 300 && status < 400) return "Foto Scale's address answered with a redirect: connect Harrbor again from Foto Scale > Devices";
        try {
            Object j = Json.parse(body);
            if (j instanceof Map && ((Map<?, ?>) j).get("error") instanceof String) return (String) ((Map<?, ?>) j).get("error");
        } catch (Exception ignored) { }
        if (status == 413) return "the picture is too large for Foto Scale";
        return "Foto Scale answered " + status;
    }

    private static String readAll(InputStream in) throws IOException {
        if (in == null) return "";
        try (InputStream i = in) {
            ByteArrayOutputStream b = new ByteArrayOutputStream();
            byte[] buf = new byte[8192];
            for (int n; (n = i.read(buf)) > 0 && b.size() < 1 << 20; ) b.write(buf, 0, n);
            return b.toString("UTF-8");
        }
    }

    // ---- the waiting list: one line of JSON per share, kept in Harrbor's own files so nothing is lost when Android
    // stops the app mid-way; a picture's copy is deleted once Foto Scale has it

    static final class Item {
        String id = UUID.randomUUID().toString();
        String mode = MODE_SEND, album = "", albumName = "", file, name, mime, link;
        int tries;
        String error;
        long job;                 // kit 2.18.25: Foto Scale's job number once it took the picture (then it is followed)
        String thumb;             // a small JPEG of the picture (made on the phone, or Foto Scale's for links)
        long since;               // when following began (ms), so it is not followed for ever
        String stage = "";        // the last state shown, so finished/failed is announced once

        Map<String, Object> toMap() {
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("id", id); m.put("mode", mode); m.put("album", album); m.put("albumName", albumName);
            if (file != null) m.put("file", file);
            if (name != null) m.put("name", name);
            if (mime != null) m.put("mime", mime);
            if (link != null) m.put("link", link);
            m.put("tries", (long) tries);
            if (error != null) m.put("error", error);
            if (job > 0) m.put("job", job);
            if (thumb != null) m.put("thumb", thumb);
            if (since > 0) m.put("since", since);
            if (!stage.isEmpty()) m.put("stage", stage);
            return m;
        }

        static Item from(Map<?, ?> m) {
            Item i = new Item();
            i.id = str(m.get("id"), i.id);
            i.mode = MODE_PROCESS.equals(m.get("mode")) ? MODE_PROCESS : MODE_SEND;
            i.album = str(m.get("album"), "");
            i.albumName = str(m.get("albumName"), "");
            i.file = str(m.get("file"), null);
            i.name = str(m.get("name"), null);
            i.mime = str(m.get("mime"), null);
            i.link = str(m.get("link"), null);
            i.tries = m.get("tries") instanceof Number ? ((Number) m.get("tries")).intValue() : 0;
            i.error = str(m.get("error"), null);
            i.job = m.get("job") instanceof Number ? ((Number) m.get("job")).longValue() : 0;
            i.thumb = str(m.get("thumb"), null);
            i.since = m.get("since") instanceof Number ? ((Number) m.get("since")).longValue() : 0;
            i.stage = str(m.get("stage"), "");
            return i;
        }

        private static String str(Object o, String d) { return o instanceof String ? (String) o : d; }
    }

    static String writeQueue(List<Item> items) {
        StringBuilder b = new StringBuilder();
        for (Item i : items) b.append(Json.write(i.toMap())).append('\n');
        return b.toString();
    }

    /** Lines that cannot be read (a half-written file) are skipped, never fatal. */
    static List<Item> readQueue(String text) {
        List<Item> out = new ArrayList<>();
        if (text == null) return out;
        for (String line : text.split("\n")) {
            line = line.trim();
            if (line.isEmpty()) continue;
            try {
                Object j = Json.parse(line);
                if (!(j instanceof Map)) continue;
                Item i = Item.from((Map<?, ?>) j);
                if (i.file != null || i.link != null || i.job > 0) out.add(i);
            } catch (Exception ignored) { }
        }
        return out;
    }

    enum Outcome { SENT, DROP, RETRY, WAIT }

    /** What an answer means for the item: SENT; DROP = Foto Scale refused this one (its error says why);
     *  RETRY = no answer or Foto Scale busy, try again soon; WAIT = Harrbor's connection is wrong (token, address):
     *  keep it until connected again and Retry is pressed. */
    static Outcome outcome(Result r) {
        if (r.ok()) return Outcome.SENT;
        if (r.status == 401 || r.status == 403 || (r.status >= 300 && r.status < 400) || r.status == 404 && r.body != null && !r.body.contains("album")) return Outcome.WAIT;
        if (r.retry()) return Outcome.RETRY;
        return Outcome.DROP;
    }

    /** Send one item now. */
    static Outcome deliver(String address, String token, Item i, Progress p) {
        Result r = i.link != null ? sendLink(address, token, i.mode, i.album, i.link)
                : sendFile(address, token, i.mode, i.album, new File(i.file), i.name, i.mime, p);
        i.tries++;
        i.error = r.ok() ? null : r.error;
        if (r.ok()) i.job = jobId(r.body);
        return outcome(r);
    }

    // ---- kit 2.18.25: following a picture through Foto Scale (the notification shows where it is, with a preview)

    /** Foto Scale's answer to a capture: {"ok": true, "job": 12, ...} -> 12 (0 when missing). */
    static long jobId(String body) {
        try {
            Object j = Json.parse(body);
            Object v = j instanceof Map ? ((Map<?, ?>) j).get("job") : null;
            return v instanceof Number ? ((Number) v).longValue() : 0;
        } catch (Exception e) {
            return 0;
        }
    }

    static Result jobs(String address, String token, List<Long> ids) {
        StringBuilder q = new StringBuilder();
        for (Long id : ids) { if (q.length() > 0) q.append(','); q.append(id); }
        return request(address + "/api/ext/jobs?ids=" + q, token, "GET", null, null, null);
    }

    /** id -> {state, mode, note, error, album, filename, thumb} from Foto Scale's answer; unreadable entries skipped. */
    static Map<Long, Map<String, Object>> parseJobs(String body) {
        Map<Long, Map<String, Object>> out = new LinkedHashMap<>();
        try {
            Object j = Json.parse(body);
            Object list = j instanceof Map ? ((Map<?, ?>) j).get("jobs") : null;
            if (!(list instanceof List)) return out;
            for (Object o : (List<?>) list) {
                if (!(o instanceof Map) || !(((Map<?, ?>) o).get("id") instanceof Number)) continue;
                Map<String, Object> m = new LinkedHashMap<>();
                for (Map.Entry<?, ?> e : ((Map<?, ?>) o).entrySet()) m.put(String.valueOf(e.getKey()), e.getValue());
                out.put(((Number) m.get("id")).longValue(), m);
            }
        } catch (Exception ignored) { }
        return out;
    }

    /** The picture's preview from Foto Scale (JPEG bytes), or null. */
    static byte[] thumb(String address, String token, long job) {
        HttpURLConnection c = null;
        try {
            c = (HttpURLConnection) new URL(address + "/api/ext/jobs/" + job + "/thumb").openConnection();
            c.setInstanceFollowRedirects(false);
            c.setConnectTimeout(connectTimeout);
            c.setReadTimeout(30000);
            c.setRequestProperty("X-Foto-Scale-Token", token);
            if (c.getResponseCode() != 200) return null;
            try (InputStream in = c.getInputStream()) {
                ByteArrayOutputStream b = new ByteArrayOutputStream();
                byte[] buf = new byte[16384];
                for (int n; (n = in.read(buf)) > 0; ) {
                    if (b.size() > 4 << 20) return null;         // a preview is small; anything else is not one
                    b.write(buf, 0, n);
                }
                return b.size() > 0 ? b.toByteArray() : null;
            }
        } catch (IOException e) {
            return null;
        } finally {
            if (c != null) c.disconnect();
        }
    }

    static final class Stage {
        final String text;
        final int percent;         // 0..100, or -1 when there is no telling (waiting)
        final boolean done, failed, gone;
        Stage(String text, int percent, boolean done, boolean failed, boolean gone) {
            this.text = text; this.percent = percent; this.done = done; this.failed = failed; this.gone = gone;
        }
        boolean over() { return done || failed || gone; }
    }

    private static final Pattern TOPAZ_PCT = Pattern.compile("(\\d{1,3})\\s*%");

    /** What to show for a job's state. The bar moves forward only: Immich (to 15%), shrinking (25%), Topaz (25 to 85%,
     *  from Topaz's own percent), saving the finished picture (90%), done (100%). */
    static Stage stage(String state, String note, String error, String mode) {
        note = note == null ? "" : note;
        error = error == null ? "" : error;
        boolean send = MODE_SEND.equals(mode);
        String retry = error.isEmpty() ? "" : " (trying again: " + error + ")";
        if (state == null) state = "";
        switch (state) {
            case "queued":
                if (note.toLowerCase(java.util.Locale.ROOT).contains("sign")) return new Stage("Waiting: " + note, 5, false, false, false);
                return new Stage((send ? "Saving to Immich" : "Waiting in Foto Scale") + retry, 5, false, false, false);
            case "downloaded": return new Stage("Saved the original, shrinking it for Topaz" + retry, 15, false, false, false);
            case "downscaled":
                if (note.toLowerCase(java.util.Locale.ROOT).contains("sign")) return new Stage("Waiting: " + note, 25, false, false, false);
                return new Stage("Waiting for its turn in Topaz" + retry, 25, false, false, false);
            case "upscaling": {
                Matcher m = TOPAZ_PCT.matcher(note);
                int p = m.find() ? Math.min(100, Integer.parseInt(m.group(1))) : 0;
                return new Stage("Upscaling in Topaz" + (p > 0 ? " " + p + "%" : "") + retry, 25 + p * 60 / 100, false, false, false);
            }
            case "upscaled": return new Stage("Upscaled, saving the finished picture" + retry, 90, false, false, false);
            case "finished": return new Stage(send ? "In Immich" : "Finished: upscaled and in Immich", 100, true, false, false);
            case "failed": return new Stage("Failed: " + (error.isEmpty() ? "see Foto Scale" : error), -1, false, true, false);
            case "gone": return new Stage("Removed in Foto Scale", -1, false, false, true);
            default: return new Stage("In Foto Scale", -1, false, false, false);
        }
    }

    static final long FOLLOW_MS = 3L * 60 * 60 * 1000;       // stop following after 3 hours (it carries on in Foto Scale)

    /** How long to wait before asking Foto Scale again: often while it moves, less often while it waits. */
    static long pollDelay(List<Stage> stages) {
        for (Stage s : stages) if (!s.over() && s.percent > 5 && s.percent != 25) return 3000;
        return 6000;
    }

    // ---- a small JSON reader and writer (Foto Scale's answers and the waiting list; org.json is Android-only)

    static final class Json {
        private final String s;
        private int i;
        private Json(String s) { this.s = s; }

        static Object parse(String s) {
            if (s == null) throw new IllegalArgumentException("no text");
            Json j = new Json(s);
            Object v = j.value();
            j.ws();
            if (j.i != s.length()) throw new IllegalArgumentException("text after the value");
            return v;
        }

        private void ws() { while (i < s.length() && Character.isWhitespace(s.charAt(i))) i++; }

        private Object value() {
            ws();
            if (i >= s.length()) throw new IllegalArgumentException("end of text");
            char ch = s.charAt(i);
            if (ch == '{') {
                Map<String, Object> m = new LinkedHashMap<>();
                i++; ws();
                if (peek('}')) { i++; return m; }
                while (true) {
                    ws();
                    String k = string();
                    ws(); expect(':');
                    m.put(k, value());
                    ws();
                    if (peek(',')) { i++; continue; }
                    expect('}');
                    return m;
                }
            }
            if (ch == '[') {
                List<Object> l = new ArrayList<>();
                i++; ws();
                if (peek(']')) { i++; return l; }
                while (true) {
                    l.add(value());
                    ws();
                    if (peek(',')) { i++; continue; }
                    expect(']');
                    return l;
                }
            }
            if (ch == '"') return string();
            if (s.startsWith("true", i)) { i += 4; return Boolean.TRUE; }
            if (s.startsWith("false", i)) { i += 5; return Boolean.FALSE; }
            if (s.startsWith("null", i)) { i += 4; return null; }
            int st = i;
            while (i < s.length() && "+-0123456789.eE".indexOf(s.charAt(i)) >= 0) i++;
            if (st == i) throw new IllegalArgumentException("unexpected " + ch);
            String n = s.substring(st, i);
            if (n.contains(".") || n.contains("e") || n.contains("E")) return Double.parseDouble(n);
            return Long.parseLong(n);
        }

        private boolean peek(char c) { return i < s.length() && s.charAt(i) == c; }

        private void expect(char c) {
            if (!peek(c)) throw new IllegalArgumentException("expected " + c);
            i++;
        }

        private String string() {
            expect('"');
            StringBuilder b = new StringBuilder();
            while (true) {
                if (i >= s.length()) throw new IllegalArgumentException("unfinished text");
                char c = s.charAt(i++);
                if (c == '"') return b.toString();
                if (c != '\\') { b.append(c); continue; }
                char e = s.charAt(i++);
                switch (e) {
                    case 'n': b.append('\n'); break;
                    case 't': b.append('\t'); break;
                    case 'r': b.append('\r'); break;
                    case 'b': b.append('\b'); break;
                    case 'f': b.append('\f'); break;
                    case 'u': b.append((char) Integer.parseInt(s.substring(i, i + 4), 16)); i += 4; break;
                    default: b.append(e);
                }
            }
        }

        static String write(Object v) {
            StringBuilder b = new StringBuilder();
            out(b, v);
            return b.toString();
        }

        private static void out(StringBuilder b, Object v) {
            if (v == null) { b.append("null"); return; }
            if (v instanceof Boolean || v instanceof Number) { b.append(v); return; }
            if (v instanceof Map) {
                b.append('{');
                boolean first = true;
                for (Map.Entry<?, ?> e : ((Map<?, ?>) v).entrySet()) {
                    if (!first) b.append(',');
                    first = false;
                    out(b, String.valueOf(e.getKey()));
                    b.append(':');
                    out(b, e.getValue());
                }
                b.append('}');
                return;
            }
            if (v instanceof List) {
                b.append('[');
                boolean first = true;
                for (Object o : (List<?>) v) {
                    if (!first) b.append(',');
                    first = false;
                    out(b, o);
                }
                b.append(']');
                return;
            }
            String s = v.toString();
            b.append('"');
            for (int k = 0; k < s.length(); k++) {
                char c = s.charAt(k);
                switch (c) {
                    case '"': b.append("\\\""); break;
                    case '\\': b.append("\\\\"); break;
                    case '\n': b.append("\\n"); break;
                    case '\r': b.append("\\r"); break;
                    case '\t': b.append("\\t"); break;
                    default:
                        if (c < 0x20) b.append(String.format(java.util.Locale.ROOT, "\\u%04x", (int) c));
                        else b.append(c);
                }
            }
            b.append('"');
        }
    }
}
