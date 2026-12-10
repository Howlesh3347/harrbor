package app.harrbor;

import android.app.Activity;
import android.content.ClipData;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.OpenableColumns;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.Spinner;
import android.widget.TextView;
import android.widget.Toast;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.List;

/**
 * kit 2.18.24: "Share to Harrbor". Share pictures (one or many) or a link from any app (X, Pixiv, Gallery, a
 * browser) and choose, in a small sheet over that app:
 *   Send to Immich        the picture goes in as it is
 *   Process with Topaz    Foto Scale upscales it, saves it as WebP and stacks it on the original
 * and an album ("Library" = none). The pictures are copied into Harrbor first (the sharing app's permission ends
 * when this sheet closes), then ShareService sends them in the background and says when they are in.
 */
public class ShareActivity extends Activity {
    private final List<Uri> uris = new ArrayList<>();
    private String link;
    private final List<ShareCore.Item> copied = new ArrayList<>();
    private volatile boolean copying, closed;
    private final List<String[]> albums = new ArrayList<>();
    private Spinner albumPick;
    private RadioGroup modePick;
    private Button send;
    private TextView status;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        readIntent(getIntent());
        if (uris.isEmpty() && link == null) {
            Toast.makeText(this, "Harrbor can take pictures and links", Toast.LENGTH_LONG).show();
            finish();
            return;
        }
        if (Build.VERSION.SDK_INT >= 33)
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, this::close);
        if (!Prefs.fotoReady(this)) { notConnected(); return; }
        build();
        if (!uris.isEmpty()) copyIn();
        loadAlbums();
    }

    private void readIntent(Intent i) {
        String action = i.getAction();
        if (Intent.ACTION_SEND_MULTIPLE.equals(action)) {
            ArrayList<Uri> l = i.getParcelableArrayListExtra(Intent.EXTRA_STREAM);
            if (l != null) for (Uri u : l) if (u != null && uris.size() < ShareCore.MAX_ITEMS) uris.add(u);
        } else if (Intent.ACTION_SEND.equals(action)) {
            Uri u = i.getParcelableExtra(Intent.EXTRA_STREAM);
            if (u != null) uris.add(u);
            else link = ShareCore.firstLink(String.valueOf(i.getCharSequenceExtra(Intent.EXTRA_TEXT)));
        }
        if (uris.isEmpty() && link == null && i.getClipData() != null) {       // some apps only fill ClipData
            ClipData cd = i.getClipData();
            for (int k = 0; k < cd.getItemCount() && uris.size() < ShareCore.MAX_ITEMS; k++) {
                if (cd.getItemAt(k).getUri() != null) uris.add(cd.getItemAt(k).getUri());
                else if (link == null && cd.getItemAt(k).getText() != null) link = ShareCore.firstLink(cd.getItemAt(k).getText().toString());
            }
            if (!uris.isEmpty()) link = null;
        }
        // only content the sharing app hands over: never Harrbor's own files
        uris.removeIf(u -> !"content".equals(u.getScheme()));
    }

    // ---- the sheet

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }

    private void build() {
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(22), dp(18), dp(22), dp(10));

        TextView title = new TextView(this);
        title.setText("Send to Immich");
        title.setTextSize(20);
        title.setTextColor(Color.WHITE);
        root.addView(title);

        TextView what = new TextView(this);
        what.setText(link != null ? "Link: " + shortLink(link)
                : uris.size() == 1 ? "1 picture" : uris.size() + " pictures");
        what.setPadding(0, dp(4), 0, dp(10));
        root.addView(what);

        modePick = new RadioGroup(this);
        RadioButton a = new RadioButton(this), b = new RadioButton(this);
        a.setId(View.generateViewId());
        b.setId(View.generateViewId());
        a.setText("Send to Immich (as it is)");
        b.setText("Process (upscale with Topaz)");
        modePick.addView(a);
        modePick.addView(b);
        modePick.check(a.getId());
        modePick.setVisibility(View.GONE);
        root.addView(modePick);

        TextView al = new TextView(this);
        al.setText("Album");
        al.setPadding(0, dp(12), 0, dp(2));
        root.addView(al);
        albumPick = new Spinner(this);
        albumPick.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, new String[]{"Loading albums…"}));
        albumPick.setEnabled(false);
        root.addView(albumPick, new LinearLayout.LayoutParams(-1, -2));

        status = new TextView(this);
        status.setPadding(0, dp(8), 0, 0);
        status.setTextSize(13);
        root.addView(status);

        LinearLayout row = new LinearLayout(this);
        row.setGravity(Gravity.END);
        row.setPadding(0, dp(10), 0, 0);
        Button cancel = new Button(this, null, android.R.attr.borderlessButtonStyle);
        cancel.setText("Cancel");
        cancel.setOnClickListener(v -> close());
        send = new Button(this, null, android.R.attr.borderlessButtonStyle);
        send.setText("Send");
        send.setOnClickListener(v -> sendNow());
        row.addView(cancel);
        row.addView(send);
        root.addView(row, new LinearLayout.LayoutParams(-1, -2));
        setContentView(root, new ViewGroup.LayoutParams(-1, -2));
        refreshSend();
    }

    private static String shortLink(String l) {
        String s = l.replaceFirst("^https?://(www\\.)?", "");
        return s.length() > 60 ? s.substring(0, 57) + "…" : s;
    }

    private void refreshSend() {
        if (send == null) return;
        send.setEnabled(!copying);
        if (copying) status.setText("Getting the pictures ready…");
    }

    private void notConnected() {
        new android.app.AlertDialog.Builder(this)
                .setTitle("Connect Foto Scale first")
                .setMessage("Open Foto Scale in Harrbor, go to Devices and press Connect Harrbor. Then share again.")
                .setNegativeButton("Close", (d, w) -> finish())
                .setPositiveButton("Open Harrbor", (d, w) -> {
                    startActivity(new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
                    finish();
                })
                .setOnCancelListener(d -> finish())
                .show();
    }

    // ---- albums (Foto Scale reads them from Immich; the last one used is picked again)

    private void loadAlbums() {
        String address = Prefs.fotoAddress(this), token = Prefs.fotoToken(this);
        new Thread(() -> {
            ShareCore.Result r = ShareCore.albums(address, token);
            List<String[]> list = r.ok() ? ShareCore.parseAlbums(r.body) : new ArrayList<>();
            runOnUiThread(() -> {
                if (closed) return;
                albums.clear();
                albums.add(new String[]{"", "Library (no album)"});
                albums.addAll(list);
                String[] names = new String[albums.size()];
                int pick = 0;
                String last = Prefs.p(this).getString("shareAlbum", "");
                for (int k = 0; k < albums.size(); k++) {
                    names[k] = albums.get(k)[1];
                    if (albums.get(k)[0].equals(last)) pick = k;
                }
                albumPick.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, names));
                albumPick.setSelection(pick);
                albumPick.setEnabled(true);
                if (!r.ok()) status.setText("Albums could not be read (" + r.error + "). It can still go to the Library.");
            });
        }, "harrbor-share-albums").start();
    }

    // ---- copying the pictures into Harrbor

    private void copyIn() {
        copying = true;
        refreshSend();
        File dir = ShareService.folder(this);
        new Thread(() -> {
            int skipped = 0;
            String why = null;
            for (Uri u : uris) {
                if (closed) break;
                String name = null, mime = getContentResolver().getType(u);
                long size = -1;
                try (Cursor c = getContentResolver().query(u, new String[]{OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE}, null, null, null)) {
                    if (c != null && c.moveToFirst()) {
                        name = c.isNull(0) ? null : c.getString(0);
                        size = c.isNull(1) ? -1 : c.getLong(1);
                    }
                } catch (Exception ignored) { }
                if (size > ShareCore.MAX_BYTES) { skipped++; why = "larger than 100 MB"; continue; }
                if (mime != null && !mime.startsWith("image/")) { skipped++; why = "not a picture"; continue; }
                ShareCore.Item it = new ShareCore.Item();
                File f = new File(dir, it.id);
                long n = 0;
                boolean ok = false;
                try (InputStream in = getContentResolver().openInputStream(u); OutputStream o = new FileOutputStream(f)) {
                    if (in == null) throw new java.io.IOException("no data");
                    byte[] buf = new byte[64 * 1024];
                    for (int r; (r = in.read(buf)) > 0; ) {
                        n += r;
                        if (n > ShareCore.MAX_BYTES) throw new java.io.IOException("larger than 100 MB");
                        o.write(buf, 0, r);
                    }
                    ok = n > 0;
                    if (!ok) why = "empty";
                } catch (Exception e) {
                    why = e.getMessage() == null ? "could not be read" : e.getMessage();
                }
                if (!ok) { f.delete(); skipped++; continue; }
                it.file = f.getAbsolutePath();
                it.thumb = makeThumb(f, new File(dir, it.id + ".thumb.jpg"));     // kit 2.18.25: the notification's preview
                it.mime = mime;
                it.name = ShareCore.fileName(name, mime);
                synchronized (copied) { copied.add(it); }
            }
            final int sk = skipped;
            final String w = why;
            runOnUiThread(() -> {
                copying = false;
                if (closed) { discard(); return; }
                refreshSend();
                if (copied.isEmpty()) {
                    status.setText("Nothing to send: the picture" + (uris.size() == 1 ? " " : "s ") + (w == null ? "could not be read" : w) + ".");
                    send.setEnabled(false);
                } else {
                    status.setText(sk == 0 ? "" : sk + " of " + uris.size() + " left out (" + w + ").");
                }
            });
        }, "harrbor-share-copy").start();
    }

    /** A small upright JPEG of the picture (longest side 480) for its notification; null when it cannot be read. */
    static String makeThumb(File src, File dst) {
        try {
            android.graphics.BitmapFactory.Options o = new android.graphics.BitmapFactory.Options();
            o.inJustDecodeBounds = true;
            android.graphics.BitmapFactory.decodeFile(src.getPath(), o);
            if (o.outWidth <= 0 || o.outHeight <= 0) return null;
            int sample = 1;
            while (Math.max(o.outWidth, o.outHeight) / (sample * 2) >= 480) sample *= 2;
            o = new android.graphics.BitmapFactory.Options();
            o.inSampleSize = sample;
            android.graphics.Bitmap b = android.graphics.BitmapFactory.decodeFile(src.getPath(), o);
            if (b == null) return null;
            float k = 480f / Math.max(b.getWidth(), b.getHeight());
            android.graphics.Matrix m = new android.graphics.Matrix();
            if (k < 1) m.postScale(k, k);
            int turn = 0;
            try {
                int or = new android.media.ExifInterface(src.getPath()).getAttributeInt(
                        android.media.ExifInterface.TAG_ORIENTATION, android.media.ExifInterface.ORIENTATION_NORMAL);
                turn = or == android.media.ExifInterface.ORIENTATION_ROTATE_90 ? 90
                        : or == android.media.ExifInterface.ORIENTATION_ROTATE_180 ? 180
                        : or == android.media.ExifInterface.ORIENTATION_ROTATE_270 ? 270 : 0;
            } catch (Exception ignored) { }
            if (turn != 0) m.postRotate(turn);
            android.graphics.Bitmap t = android.graphics.Bitmap.createBitmap(b, 0, 0, b.getWidth(), b.getHeight(), m, true);
            try (OutputStream out = new FileOutputStream(dst)) {
                t.compress(android.graphics.Bitmap.CompressFormat.JPEG, 80, out);
            }
            return dst.getPath();
        } catch (Throwable e) {                 // a preview is a nice extra: never stop a share for it
            dst.delete();
            return null;
        }
    }

    private void sendNow() {
        if (copying) return;
        boolean process = modePick.getCheckedRadioButtonId() == modePick.getChildAt(1).getId();
        String mode = process ? ShareCore.MODE_PROCESS : ShareCore.MODE_SEND;
        int pos = albumPick.isEnabled() ? albumPick.getSelectedItemPosition() : 0;
        String[] album = pos >= 0 && pos < albums.size() ? albums.get(pos) : new String[]{"", ""};
        Prefs.p(this).edit().putString("shareMode", mode).putString("shareAlbum", album[0]).apply();
        List<ShareCore.Item> items = new ArrayList<>();
        if (link != null) {
            ShareCore.Item it = new ShareCore.Item();
            it.link = link;
            items.add(it);
        } else {
            synchronized (copied) { items.addAll(copied); copied.clear(); }
        }
        if (items.isEmpty()) { close(); return; }
        for (ShareCore.Item it : items) {
            it.mode = mode;
            it.album = album[0];
            it.albumName = album[0].isEmpty() ? "" : album[1];
        }
        ShareService.enqueue(this, items);
        Toast.makeText(this, (items.size() == 1 ? (link != null ? "The link" : "The picture") : items.size() + " pictures")
                + " will go to Foto Scale", Toast.LENGTH_SHORT).show();
        closed = true;
        finish();
    }

    private void discard() {
        synchronized (copied) {
            for (ShareCore.Item it : copied) {
                if (it.file != null) new File(it.file).delete();
                if (it.thumb != null) new File(it.thumb).delete();
            }
            copied.clear();
        }
    }

    private void close() {
        closed = true;
        if (!copying) discard();          // still copying: the copy thread cleans up when it ends
        finish();
    }

    @android.annotation.SuppressLint("GestureBackNavigation")
    @Override
    public void onBackPressed() { close(); }              // Android 8 to 12; 13+: the callback in onCreate

    @Override
    protected void onDestroy() {
        if (!closed && !isChangingConfigurations()) { closed = true; if (!copying) discard(); }
        super.onDestroy();
    }
}
