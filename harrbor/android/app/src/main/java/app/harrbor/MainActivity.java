package app.harrbor;

import android.Manifest;
import android.app.Activity;
import android.content.ContentValues;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.provider.MediaStore;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.Toast;

import org.mozilla.geckoview.AllowOrDeny;
import org.mozilla.geckoview.GeckoResult;
import org.mozilla.geckoview.GeckoRuntime;
import org.mozilla.geckoview.GeckoRuntimeSettings;
import org.mozilla.geckoview.GeckoSession;
import org.mozilla.geckoview.GeckoSessionSettings;
import org.mozilla.geckoview.GeckoView;
import org.mozilla.geckoview.WebNotification;
import org.mozilla.geckoview.WebNotificationDelegate;
import org.mozilla.geckoview.WebResponse;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;

/**
 * Harrbor's only screen: the dashboard in the Gecko engine. Everything Harrbor-specific about what is kept
 * on the device (the saved copy of program files, the storage limit) is done by Studio inside the page, so
 * this shell stays small and the engine can be swapped (see harrbor/README.md).
 */
public class MainActivity extends Activity {
    static volatile boolean visible;
    private static GeckoRuntime runtime;
    private GeckoSession session;
    private static GeckoSession kept;
    private GeckoView view;
    private ImageView cover;                 // the start picture, until the dashboard has drawn itself
    private View topBar, bottomBar;          // what shows behind Android's status and navigation bars
    private boolean painted;
    private boolean canGoBack;
    private GeckoSession.PromptDelegate.FilePrompt filePrompt;
    private GeckoResult<GeckoSession.PromptDelegate.PromptResponse> fileResult;
    private static final int PICK_FILES = 7;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        view = new GeckoView(this);
        setContentView(layout());
        if (runtime == null) {
            runtime = GeckoRuntime.create(getApplicationContext(), new GeckoRuntimeSettings.Builder()
                    .consoleOutput(false)
                    .build());
            runtime.setWebNotificationDelegate(new WebNotificationDelegate() {
                @Override
                public void onShowNotification(WebNotification n) {
                    Notify.show(getApplicationContext(), Notify.NOTICES, (n.tag == null ? n.title : n.tag).hashCode(),
                            n.title == null ? "Harrbor" : n.title, n.text == null ? "" : n.text, null);
                }
            });
        }
        // Android may close this screen while keeping Harrbor's process (low memory, "don't keep activities"):
        // the page then lives on in the kept session, so coming back does not load the dashboard again
        boolean fresh = kept == null;
        session = fresh ? new GeckoSession(new GeckoSessionSettings.Builder()
                .userAgentOverride(GeckoSession.getDefaultUserAgent() + " Harrbor/" + BuildConfig.VERSION_NAME + insetsTag())
                .build()) : kept;
        kept = session;
        session.setNavigationDelegate(new Nav());
        session.setPermissionDelegate(new GeckoSession.PermissionDelegate() {
            @Override
            public GeckoResult<Integer> onContentPermissionRequest(GeckoSession s, ContentPermission perm) {
                // the saved copy needs storage the engine never clears; Studio's notices need notifications
                if (perm.permission == PERMISSION_PERSISTENT_STORAGE || perm.permission == PERMISSION_DESKTOP_NOTIFICATION
                        || perm.permission == PERMISSION_AUTOPLAY_AUDIBLE || perm.permission == PERMISSION_AUTOPLAY_INAUDIBLE)
                    return GeckoResult.fromValue(ContentPermission.VALUE_ALLOW);
                return GeckoResult.fromValue(ContentPermission.VALUE_PROMPT);
            }
        });
        session.setPromptDelegate(new GeckoSession.PromptDelegate() {
            @Override
            public GeckoResult<PromptResponse> onFilePrompt(GeckoSession s, FilePrompt prompt) {
                filePrompt = prompt;
                fileResult = new GeckoResult<>();
                Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*");
                if (prompt.mimeTypes != null && prompt.mimeTypes.length > 0) i.putExtra(Intent.EXTRA_MIME_TYPES, prompt.mimeTypes);
                if (prompt.type == FilePrompt.Type.MULTIPLE) i.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
                startActivityForResult(i, PICK_FILES);
                return fileResult;
            }
        });
        session.setContentDelegate(new GeckoSession.ContentDelegate() {
            @Override
            public void onExternalResponse(GeckoSession s, WebResponse response) {
                saveDownload(response);
            }

            @Override
            public void onFirstContentfulPaint(GeckoSession s) {
                painted = true;
                hideCover();
            }
        });

        if (!session.isOpen()) session.open(runtime);
        view.setSession(session);
        painted = !fresh;
        if (fresh) {
            // kit 2.18.5: no start picture (it showed an old wallpaper and buttons that did nothing); the dashboard's
            // own opening animation covers the load, the same as in the browser and on Windows
            session.loadUri(Prefs.dashboard(this));
        }
        applyBars(Prefs.p(this).getInt("barTop", Color.BLACK), Prefs.p(this).getInt("barBottom", Color.BLACK));
        KeepAlive.sync(this);
        NoticeJob.sync(this);
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 1);
        Updater.check(this, true);
        backCallback();
    }

    private class Nav implements GeckoSession.NavigationDelegate {
        @Override
        public void onCanGoBack(GeckoSession s, boolean can) {
            canGoBack = can;
        }

        @Override
        public GeckoResult<AllowOrDeny> onLoadRequest(GeckoSession s, LoadRequest req) {
            if (req.uri.startsWith("harrbor:update")) {          // Studio's notice: Update
                updateNow();
                return GeckoResult.fromValue(AllowOrDeny.DENY);
            }
            if (req.uri.startsWith("harrbor:")) {                // Studio talking to the app (kit 2.15)
                fromStudio(Uri.parse(req.uri.replaceFirst("^harrbor:", "harrbor://x/")));
                return GeckoResult.fromValue(AllowOrDeny.DENY);
            }
            Uri u = Uri.parse(req.uri);
            String scheme = u.getScheme() == null ? "" : u.getScheme();
            if ((scheme.equals("https") || scheme.equals("http")) && !Prefs.ours(MainActivity.this, u.getHost())) {
                openOutside(u);                       // other websites open in the phone's browser
                return GeckoResult.fromValue(AllowOrDeny.DENY);
            }
            if (!scheme.equals("https") && !scheme.equals("http") && !scheme.equals("about") && !scheme.equals("blob") && !scheme.equals("data")) {
                openOutside(u);                       // mailto:, tel:, intent: ...
                return GeckoResult.fromValue(AllowOrDeny.DENY);
            }
            return GeckoResult.fromValue(AllowOrDeny.ALLOW);
        }

        @Override
        public GeckoResult<GeckoSession> onNewSession(GeckoSession s, String uri) {
            if (uri.startsWith("harrbor:update")) {
                updateNow();
                return GeckoResult.fromValue(null);
            }
            if (uri.startsWith("harrbor:")) {                    // kit 2.18.24: a harrbor: link opened as a new window
                fromStudio(Uri.parse(uri.replaceFirst("^harrbor:", "harrbor://x/")));
                return GeckoResult.fromValue(null);
            }
            Uri u = Uri.parse(uri);
            if (Prefs.ours(MainActivity.this, u.getHost())) session.loadUri(uri);   // one window: open it here
            else openOutside(u);
            return GeckoResult.fromValue(null);
        }
    }

    // ---- kit 2.15: Studio's settings for this phone, and the colours behind Android's bars
    // harrbor:settings?keepalive=1&updates=1&key=hk_...   harrbor:bars?top=%23rrggbb&bottom=%23rrggbb
    private void fromStudio(Uri u) {
        String what = u.getPath() == null ? "" : u.getPath().replace("/", "");
        if (what.equals("settings")) {
            android.content.SharedPreferences.Editor e = Prefs.p(this).edit();
            String ka = u.getQueryParameter("keepalive"), key = u.getQueryParameter("key"), up = u.getQueryParameter("updates");
            if (ka != null) e.putBoolean("keepAlive", ka.equals("1"));
            if (up != null) e.putBoolean("updateNotes", up.equals("1"));
            if (key != null) {
                if (key.isEmpty()) e.remove("noticeKey");
                else if (key.matches("hk_[0-9a-f]{48}")) e.putString("noticeKey", key);
            }
            e.apply();
            KeepAlive.sync(this);
            NoticeJob.sync(this);
            if (key != null && !key.isEmpty()) new Thread(() -> {     // what is there now counts as seen
                try { NoticeJob.look(getApplicationContext()); } catch (Exception ignored) { }
            }, "harrbor-notices").start();
        } else if (what.equals("fotoscale")) {
            connectFotoScale(u.getQueryParameter("address"), u.getQueryParameter("token"));
        } else if (what.equals("bars")) {
            int top = colour(u.getQueryParameter("top")), bottom = colour(u.getQueryParameter("bottom"));
            if (top == 1 || bottom == 1) return;
            Prefs.p(this).edit().putInt("barTop", top).putInt("barBottom", bottom).apply();
            applyBars(top, bottom);
        }
    }

    // ---- kit 2.18.24: Foto Scale > Devices > Connect Harrbor: harrbor:fotoscale?address=https://...&token=fs_...
    // Only a Foto Scale on this dashboard's own addresses is accepted (the pictures you share go there), and you
    // confirm it once; address "" disconnects.
    private void connectFotoScale(String address, String token) {
        if (address != null && address.isEmpty()) {
            Prefs.p(this).edit().remove("fotoAddress").remove("fotoToken").apply();
            Toast.makeText(this, "Share to Harrbor is off", Toast.LENGTH_SHORT).show();
            return;
        }
        String a = ShareCore.cleanAddress(address);
        if (a == null || !ShareCore.validToken(token) || !Prefs.ours(this, Uri.parse(a).getHost())) {
            Toast.makeText(this, "Harrbor can only connect to Foto Scale on your own dashboard", Toast.LENGTH_LONG).show();
            return;
        }
        String host = Uri.parse(a).getHost();
        new android.app.AlertDialog.Builder(this)
                .setTitle("Share to Harrbor")
                .setMessage("Pictures and links you share to Harrbor will go to Foto Scale at " + host + ".")
                .setNegativeButton("Cancel", null)
                .setPositiveButton("Connect", (d, w) -> {
                    Prefs.p(this).edit().putString("fotoAddress", a).putString("fotoToken", token).apply();
                    new Thread(() -> {
                        ShareCore.Result r = ShareCore.ping(a, token);
                        runOnUiThread(() -> Toast.makeText(this, r.ok() ? "Connected: share pictures and links to Harrbor"
                                : "Saved, but Foto Scale did not answer yet: " + r.error, Toast.LENGTH_LONG).show());
                    }, "harrbor-foto-ping").start();
                })
                .show();
    }

    private static int colour(String s) {
        if (s == null || !s.matches("#[0-9a-fA-F]{6}")) return 1;
        return Color.parseColor(s);
    }

    // kit 2.15.3: the dashboard runs right up to the top of the screen, under the status bar (the wallpaper shows
    // there); Studio learns the status bar's height from this tag and keeps its own bars below it
    private String insetsTag() {
        if (Build.VERSION.SDK_INT < 30) return "";
        int id = getResources().getIdentifier("status_bar_height", "dimen", "android");
        float dp = getResources().getDisplayMetrics().density;
        int top = id > 0 ? Math.round(getResources().getDimensionPixelSize(id) / dp) : 24;
        return " HarrborEdge/" + top;
    }

    private ViewGroup layout() {
        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(0xFF0C0B12);          // the opening animation's colour, so the start is one smooth dark screen
        FrameLayout content = new FrameLayout(this);
        content.addView(view, new FrameLayout.LayoutParams(-1, -1));
        cover = new ImageView(this);
        cover.setScaleType(ImageView.ScaleType.FIT_XY);
        cover.setVisibility(View.GONE);
        content.addView(cover, new FrameLayout.LayoutParams(-1, -1));

        root.addView(content, new FrameLayout.LayoutParams(-1, -1));
        topBar = new View(this);
        bottomBar = new View(this);
        root.addView(topBar, new FrameLayout.LayoutParams(-1, 0, Gravity.TOP));
        root.addView(bottomBar, new FrameLayout.LayoutParams(-1, 0, Gravity.BOTTOM));
        // kit 2.15.3: Android 11+ draws the dashboard edge to edge: the wallpaper runs under the status bar and the
        // navigation bar (their icons turn dark or light to suit it); only the keyboard pushes the page up. Android 8-10
        // keep coloured bars.
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            if (Build.VERSION.SDK_INT < 35) {
                getWindow().setStatusBarColor(Color.TRANSPARENT);
                getWindow().setNavigationBarColor(Color.TRANSPARENT);
            }
            if (Build.VERSION.SDK_INT >= 29) getWindow().setNavigationBarContrastEnforced(false);
        }
        root.setOnApplyWindowInsetsListener((v, in) -> {
            int t = 0, b = 0;
            if (Build.VERSION.SDK_INT >= 30) {
                android.graphics.Insets ime = in.getInsets(WindowInsets.Type.ime());
                android.graphics.Insets side = in.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                b = ime.bottom;
                content.setPadding(side.left, 0, side.right, 0);
            }
            ((FrameLayout.LayoutParams) content.getLayoutParams()).setMargins(0, t, 0, b);
            topBar.getLayoutParams().height = t;
            bottomBar.getLayoutParams().height = b;
            content.requestLayout();
            topBar.requestLayout();
            bottomBar.requestLayout();
            return in;
        });
        return root;
    }

    private void applyBars(int top, int bottom) {
        if (topBar != null) topBar.setBackgroundColor(Color.TRANSPARENT);
        if (bottomBar != null) bottomBar.setBackgroundColor(Color.TRANSPARENT);
        if (Build.VERSION.SDK_INT < 30) {
            getWindow().setStatusBarColor(top);
            getWindow().setNavigationBarColor(bottom);
        }
        boolean lightTop = light(top), lightBottom = light(bottom);
        if (Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController c = getWindow().getInsetsController();
            if (c != null) c.setSystemBarsAppearance(
                    (lightTop ? WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS : 0) | (lightBottom ? WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS : 0),
                    WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS);
        } else {
            int f = getWindow().getDecorView().getSystemUiVisibility() & ~(View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
            if (lightTop) f |= View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
            if (lightBottom) f |= View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
            getWindow().getDecorView().setSystemUiVisibility(f);
        }
    }

    private static boolean light(int c) {
        return 0.299 * Color.red(c) + 0.587 * Color.green(c) + 0.114 * Color.blue(c) > 170;
    }

    // ---- kit 2.15: the start picture. When Harrbor goes to the background it keeps a picture of the dashboard;
    // a fresh start shows it at once, until the dashboard has drawn itself (or 10 seconds at most).
    private File coverFile() {
        boolean portrait = getResources().getConfiguration().orientation != android.content.res.Configuration.ORIENTATION_LANDSCAPE;
        return new File(getCacheDir(), portrait ? "start-portrait.jpg" : "start-landscape.jpg");
    }

    private void showCover() {
        File f = coverFile();
        if (!f.exists() || System.currentTimeMillis() - f.lastModified() > 14L * 86400_000L) return;
        Bitmap b = BitmapFactory.decodeFile(f.getPath());
        if (b == null) return;
        cover.setImageBitmap(b);
        cover.setAlpha(1f);
        cover.setVisibility(View.VISIBLE);
        new Handler(Looper.getMainLooper()).postDelayed(this::hideCover, 10000);
    }

    private void hideCover() {
        runOnUiThread(() -> {
            if (cover == null || cover.getVisibility() != View.VISIBLE) return;
            cover.animate().alpha(0f).setDuration(180).withEndAction(() -> {
                cover.setVisibility(View.GONE);
                cover.setImageDrawable(null);
            });
        });
    }

    private void keepCover() {
        if (!painted || view == null || session == null) return;
        final File f = coverFile();
        try {
            view.capturePixels().accept(bmp -> {
                if (bmp == null) return;
                new Thread(() -> {
                    try (OutputStream o = new FileOutputStream(f)) {
                        // a smaller copy is plenty for a picture shown for a second
                        Bitmap small = Bitmap.createScaledBitmap(bmp, Math.max(1, bmp.getWidth() / 2), Math.max(1, bmp.getHeight() / 2), true);
                        small.compress(Bitmap.CompressFormat.JPEG, 80, o);
                    } catch (Exception ignored) {
                    }
                }, "harrbor-cover").start();
            }, e -> { });
        } catch (Exception ignored) {
        }
    }

    // ---- kit 2.15.2: a panel with a progress bar while an update pressed in Studio downloads and installs
    private View updPanel;
    private android.widget.TextView updText;
    private android.widget.ProgressBar updBar;
    private android.widget.Button updClose;

    private void updateNow() {
        showUpdatePanel();
        Updater.listener = new Updater.Progress() {
            @Override
            public void step(String text, long done, long total) {
                runOnUiThread(() -> {
                    showUpdatePanel();
                    updText.setText(text);
                    updBar.setIndeterminate(total <= 0);
                    if (total > 0) updBar.setProgress((int) Math.min(1000, done * 1000 / total));
                    updClose.setVisibility(View.GONE);
                });
            }

            @Override
            public void done(String text) {
                runOnUiThread(() -> { updText.setText(text); updBar.setIndeterminate(false); updBar.setProgress(1000); updClose.setVisibility(View.VISIBLE); });
            }

            @Override
            public void failed(String why) {
                runOnUiThread(() -> {
                    showUpdatePanel();
                    updText.setText("Harrbor did not update. " + why);
                    updBar.setIndeterminate(false);
                    updBar.setProgress(0);
                    updClose.setVisibility(View.VISIBLE);
                });
            }
        };
        Updater.installNow(this);
    }

    private void showUpdatePanel() {
        if (updPanel != null) { updPanel.setVisibility(View.VISIBLE); return; }
        float dp = getResources().getDisplayMetrics().density;
        FrameLayout scrim = new FrameLayout(this);
        scrim.setBackgroundColor(0xB0000000);
        scrim.setClickable(true);                                   // the page underneath waits
        android.widget.LinearLayout card = new android.widget.LinearLayout(this);
        card.setOrientation(android.widget.LinearLayout.VERTICAL);
        int pad = (int) (20 * dp);
        card.setPadding(pad, pad, pad, pad);
        android.graphics.drawable.GradientDrawable bg = new android.graphics.drawable.GradientDrawable();
        bg.setColor(0xFF1E1E22);
        bg.setCornerRadius(16 * dp);
        card.setBackground(bg);
        android.widget.TextView title = new android.widget.TextView(this);
        title.setText("Updating Harrbor");
        title.setTextColor(Color.WHITE);
        title.setTextSize(18);
        title.setTypeface(android.graphics.Typeface.DEFAULT_BOLD);
        updText = new android.widget.TextView(this);
        updText.setTextColor(0xFFCCCCCC);
        updText.setTextSize(14);
        updText.setPadding(0, (int) (8 * dp), 0, (int) (12 * dp));
        updText.setText("Starting...");
        updBar = new android.widget.ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        updBar.setMax(1000);
        updBar.setIndeterminate(true);
        updClose = new android.widget.Button(this);
        updClose.setText("Close");
        updClose.setVisibility(View.GONE);
        updClose.setOnClickListener(v -> { updPanel.setVisibility(View.GONE); Updater.listener = null; });
        card.addView(title);
        card.addView(updText);
        card.addView(updBar, new android.widget.LinearLayout.LayoutParams(-1, (int) (8 * dp)));
        android.widget.LinearLayout.LayoutParams bl = new android.widget.LinearLayout.LayoutParams(-2, -2);
        bl.gravity = Gravity.END;
        bl.topMargin = (int) (12 * dp);
        card.addView(updClose, bl);
        FrameLayout.LayoutParams cl = new FrameLayout.LayoutParams(Math.min(getResources().getDisplayMetrics().widthPixels - (int) (48 * dp), (int) (420 * dp)), -2, Gravity.CENTER);
        scrim.addView(card, cl);
        updPanel = scrim;
        ((ViewGroup) view.getParent().getParent()).addView(updPanel, new FrameLayout.LayoutParams(-1, -1));
    }

    private void openOutside(Uri u) {
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, u).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        } catch (Exception e) {
            Toast.makeText(this, "No app can open " + u, Toast.LENGTH_SHORT).show();
        }
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (request != PICK_FILES || fileResult == null) return;
        GeckoSession.PromptDelegate.FilePrompt p = filePrompt;
        GeckoResult<GeckoSession.PromptDelegate.PromptResponse> r = fileResult;
        filePrompt = null;
        fileResult = null;
        if (result != RESULT_OK || data == null) {
            r.complete(p.dismiss());
            return;
        }
        ArrayList<Uri> picked = new ArrayList<>();
        if (data.getClipData() != null)
            for (int i = 0; i < data.getClipData().getItemCount(); i++) picked.add(data.getClipData().getItemAt(i).getUri());
        else if (data.getData() != null) picked.add(data.getData());
        // the engine reads files from disk: copy what was picked into Harrbor's own temporary folder
        ArrayList<Uri> files = new ArrayList<>();
        File dir = new File(getCacheDir(), "uploads");
        dir.mkdirs();
        for (Uri u : picked) {
            try (InputStream in = getContentResolver().openInputStream(u)) {
                String name = new File(u.getLastPathSegment() == null ? "file" : u.getLastPathSegment()).getName().replaceAll("[^\\w.\\- ]", "_");
                File f = new File(dir, System.nanoTime() + "-" + name);
                try (OutputStream out = new FileOutputStream(f)) {
                    byte[] buf = new byte[65536];
                    int n;
                    while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
                }
                files.add(Uri.fromFile(f));
            } catch (Exception ignored) {
            }
        }
        r.complete(files.isEmpty() ? p.dismiss() : p.confirm(this, files.toArray(new Uri[0])));
    }

    private void saveDownload(WebResponse resp) {
        if (resp.body == null) return;
        String name = "download";
        String cd = resp.headers == null ? null : resp.headers.get("Content-Disposition");
        if (cd != null && cd.contains("filename=")) name = cd.substring(cd.indexOf("filename=") + 9).replace("\"", "").split(";")[0].trim();
        else if (Uri.parse(resp.uri).getLastPathSegment() != null) name = Uri.parse(resp.uri).getLastPathSegment();
        final String fname = name.replaceAll("[\\\\/:*?\"<>|]", "_");
        final InputStream body = resp.body;
        Toast.makeText(this, "Downloading " + fname, Toast.LENGTH_SHORT).show();
        new Thread(() -> {
            try {
                OutputStream out;
                if (Build.VERSION.SDK_INT >= 29) {
                    ContentValues v = new ContentValues();
                    v.put(MediaStore.Downloads.DISPLAY_NAME, fname);
                    Uri dest = getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v);
                    out = getContentResolver().openOutputStream(dest);
                } else {
                    out = new FileOutputStream(new File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), fname));
                }
                try (InputStream in = body; OutputStream o = out) {
                    byte[] buf = new byte[65536];
                    int n;
                    while ((n = in.read(buf)) > 0) o.write(buf, 0, n);
                }
                Notify.show(getApplicationContext(), Notify.NOTICES, fname.hashCode(), "Downloaded", fname + " is in Downloads.", null);
            } catch (Exception e) {
                Notify.show(getApplicationContext(), Notify.NOTICES, fname.hashCode(), "Download failed", fname, null);
            }
        }, "harrbor-download").start();
    }

    // kit 2.18.24: Android 13+ hands back presses and gestures to a callback (on Android 16 with Harrbor's target
    // version, onBackPressed is no longer called for the back gesture, so back would have left Harrbor)
    private void backCallback() {
        if (Build.VERSION.SDK_INT >= 33)
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, this::back);
    }

    @android.annotation.SuppressLint("GestureBackNavigation")
    @Override
    public void onBackPressed() { back(); }               // Android 8 to 12

    private void back() {
        if (canGoBack) { session.goBack(); return; }      // the page closes its panels first (kit 2.18.12)
        // kit 2.18.12: on the home screen one back does not leave; a second one within 2 seconds does
        long now = android.os.SystemClock.uptimeMillis();
        if (now - lastBack < 2000) { lastBack = 0; moveTaskToBack(true); }   // keep running: reopening is instant
        else { lastBack = now; Toast.makeText(this, "Press back again to exit", Toast.LENGTH_SHORT).show(); }
    }
    private long lastBack = 0;

    @Override
    protected void onResume() {
        super.onResume();
        visible = true;
        Updater.check(this, false);
    }

    @Override
    protected void onDestroy() {
        if (view != null) view.releaseSession();     // the session (and the page in it) stays for the next screen
        super.onDestroy();
    }

    @Override
    protected void onPause() {
        visible = false;
        super.onPause();          // (kit 2.18.4: no start picture any more; the opening animation covers the load)
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        Uri u = intent.getData();
        if (u != null && Prefs.ours(this, u.getHost())) session.loadUri(u.toString());
    }
}
