package app.harrbor;

import android.Manifest;
import android.annotation.SuppressLint;
import android.app.Activity;
import android.app.DownloadManager;
import android.content.ContentValues;
import android.content.Intent;
import android.content.MutableContextWrapper;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import android.util.Base64;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.webkit.CookieManager;
import android.webkit.JavascriptInterface;
import android.webkit.PermissionRequest;
import android.webkit.ServiceWorkerClient;
import android.webkit.ServiceWorkerController;
import android.webkit.URLUtil;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.Toast;

import java.io.File;
import java.io.FileOutputStream;
import java.io.OutputStream;
import java.util.ArrayList;

/**
 * Kit 2.33: Harrbor's only screen with the Chromium engine: the dashboard in Android System WebView (Chromium,
 * kept up to date by Google Play). It does what the Gecko screen (MainActivity in android/) does, with WebView's
 * own ways: Studio's harrbor: links, other sites in the phone's browser, file picking, downloads (blob: ones too),
 * Studio's notices as Android notifications (WebView has no web notifications, so a small bridge stands in for
 * them), edge-to-edge bars, back closing the page's panels first, and the update panel.
 * harrbor/build.sh puts this file in place of the Gecko one when Studio > Apps > Engine is Chromium.
 */
public class MainActivity extends Activity {
    static volatile boolean visible;
    private static WebView kept;                 // the page lives on if Android recreates this screen
    private static MutableContextWrapper keptContext;
    private WebView view;
    private View topBar, bottomBar;
    private ValueCallback<Uri[]> fileCallback;
    private static final int PICK_FILES = 7;

    static String engineLabel(android.content.Context c) {
        String v = "";
        try {
            PackageInfo p = WebView.getCurrentWebViewPackage();
            if (p != null) v = " " + p.versionName;
        } catch (Exception ignored) { }
        return "Chromium (System WebView" + v + ")";
    }

    @SuppressLint("SetJavaScriptEnabled")
    @Override
    protected void onCreate(android.os.Bundle state) {
        super.onCreate(state);
        boolean fresh = kept == null;
        if (fresh) {
            keptContext = new MutableContextWrapper(this);
            kept = new WebView(keptContext);
            WebSettings w = kept.getSettings();
            w.setJavaScriptEnabled(true);
            w.setDomStorageEnabled(true);
            w.setDatabaseEnabled(true);
            w.setMediaPlaybackRequiresUserGesture(false);
            w.setSupportMultipleWindows(false);          // window.open and target=_blank come through shouldOverride...
            w.setJavaScriptCanOpenWindowsAutomatically(true);
            w.setLoadWithOverviewMode(true);
            w.setUseWideViewPort(true);
            w.setBuiltInZoomControls(false);
            w.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
            String bundleTag = Bundle.present(this) ? " HarrborBundle/" + Bundle.built(this) : "";
            w.setUserAgentString(w.getUserAgentString() + " Harrbor/" + BuildConfig.VERSION_NAME + insetsTag() + bundleTag);
            CookieManager.getInstance().setAcceptCookie(true);
            CookieManager.getInstance().setAcceptThirdPartyCookies(kept, true);
            kept.setBackgroundColor(0xFF0C0B12);
            kept.addJavascriptInterface(new Bridge(), "HarrborNative");
            if (Bundle.present(this)) {
                final android.content.Context appCtx = getApplicationContext();
                try {
                    ServiceWorkerController.getInstance().setServiceWorkerClient(new ServiceWorkerClient() {
                        @Override
                        public WebResourceResponse shouldInterceptRequest(WebResourceRequest request) {
                            return Bundle.intercept(appCtx, request);
                        }
                    });
                } catch (Exception ignored) { }
                Bundle.startLiveSync(appCtx);
            }
        } else {
            keptContext.setBaseContext(this);
            if (kept.getParent() != null) ((ViewGroup) kept.getParent()).removeView(kept);
        }
        view = kept;
        view.setWebViewClient(new Client());
        view.setWebChromeClient(new Chrome());
        view.setDownloadListener(this::download);
        setContentView(layout());
        if (fresh) view.loadUrl(Prefs.dashboard(this));
        applyBars(Prefs.p(this).getInt("barTop", Color.BLACK), Prefs.p(this).getInt("barBottom", Color.BLACK));
        KeepAlive.sync(this);
        NoticeJob.sync(this);
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 1);
        Updater.check(this, true);
        backCallback();
    }

    // ---- what the page may open
    private boolean route(String url) {
        if (url.startsWith("harrbor:update")) { updateNow(); return true; }          // Studio's notice: Update
        if (url.startsWith("harrbor:")) {                                             // Studio talking to the app
            fromStudio(Uri.parse(url.replaceFirst("^harrbor:", "harrbor://x/")));
            return true;
        }
        Uri u = Uri.parse(url);
        String scheme = u.getScheme() == null ? "" : u.getScheme();
        if ((scheme.equals("https") || scheme.equals("http")) && !Prefs.ours(this, u.getHost())) { openOutside(u); return true; }
        if (!scheme.equals("https") && !scheme.equals("http") && !scheme.equals("about") && !scheme.equals("blob") && !scheme.equals("data")) {
            openOutside(u);                                                            // mailto:, tel:, intent: ...
            return true;
        }
        return false;
    }

    private class Client extends WebViewClient {
        @Override
        public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest req) {
            return Bundle.intercept(getApplicationContext(), req);
        }

        @Override
        public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest req) { return route(req.getUrl().toString()); }

        @Override
        public void onPageStarted(WebView v, String url, android.graphics.Bitmap icon) { shim(v); }

        @Override
        public void onPageFinished(WebView v, String url) { shim(v); }
    }

    // WebView has no web notifications: Studio's notices reach Android through this stand-in (our sites only)
    private static final String SHIM = "(function(){if(window.__hbShim)return;window.__hbShim=1;" +
            "function N(t,o){o=o||{};try{HarrborNative.notify(String(t||''),String(o.body||''),String(o.tag||''));}catch(e){}" +
            "this.title=t;this.body=o.body;this.tag=o.tag;this.close=function(){};}" +
            "N.permission='granted';N.requestPermission=function(cb){if(cb)cb('granted');return Promise.resolve('granted');};" +
            "try{Object.defineProperty(window,'Notification',{value:N,configurable:true,writable:true});}catch(e){window.Notification=N;}})();";

    private void shim(WebView v) {
        String url = v.getUrl();
        if (url != null && Prefs.ours(this, Uri.parse(url).getHost())) v.evaluateJavascript(SHIM, null);
    }

    private class Bridge {
        private boolean ok() {
            final String[] u = {null};
            java.util.concurrent.CountDownLatch l = new java.util.concurrent.CountDownLatch(1);
            runOnUiThread(() -> { u[0] = view == null ? null : view.getUrl(); l.countDown(); });
            try { l.await(2, java.util.concurrent.TimeUnit.SECONDS); } catch (InterruptedException ignored) { }
            return u[0] != null && Prefs.ours(MainActivity.this, Uri.parse(u[0]).getHost());
        }

        @JavascriptInterface
        public void notify(String title, String body, String tag) {
            if (!ok()) return;
            Notify.show(getApplicationContext(), Notify.NOTICES, (tag == null || tag.isEmpty() ? title : tag).hashCode(),
                    title == null || title.isEmpty() ? "Harrbor" : title, body == null ? "" : body, null);
        }

        @JavascriptInterface
        public void saveBase64(String name, String mime, String data) {
            if (!ok()) return;
            try { writeDownload(name, Base64.decode(data, Base64.DEFAULT)); }
            catch (Exception e) { Notify.show(getApplicationContext(), Notify.NOTICES, String.valueOf(name).hashCode(), "Download failed", String.valueOf(name), null); }
        }

        @JavascriptInterface
        public String engine() { return engineLabel(MainActivity.this); }
    }

    private class Chrome extends WebChromeClient {
        @Override
        public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> cb, FileChooserParams params) {
            if (fileCallback != null) fileCallback.onReceiveValue(null);
            fileCallback = cb;
            Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*");
            String[] types = params.getAcceptTypes();
            ArrayList<String> mimes = new ArrayList<>();
            if (types != null) for (String t : types) if (t != null && t.contains("/")) mimes.add(t);
            if (!mimes.isEmpty()) i.putExtra(Intent.EXTRA_MIME_TYPES, mimes.toArray(new String[0]));
            if (params.getMode() == FileChooserParams.MODE_OPEN_MULTIPLE) i.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
            try { startActivityForResult(i, PICK_FILES); } catch (Exception e) { fileCallback = null; return false; }
            return true;
        }

        @Override
        public void onPermissionRequest(PermissionRequest r) {
            String o = r.getOrigin() == null ? null : r.getOrigin().getHost();
            if (o != null && Prefs.ours(MainActivity.this, o)) {
                ArrayList<String> ok = new ArrayList<>();
                for (String res : r.getResources()) if (PermissionRequest.RESOURCE_PROTECTED_MEDIA_ID.equals(res)) ok.add(res);
                if (!ok.isEmpty()) { r.grant(ok.toArray(new String[0])); return; }
            }
            r.deny();
        }
    }

    // ---- Studio's settings for this phone, and the colours behind Android's bars (same as the Gecko screen)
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
            if (key != null && !key.isEmpty()) new Thread(() -> {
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

    private String insetsTag() {
        if (Build.VERSION.SDK_INT < 30) return "";
        int id = getResources().getIdentifier("status_bar_height", "dimen", "android");
        float dp = getResources().getDisplayMetrics().density;
        int top = id > 0 ? Math.round(getResources().getDimensionPixelSize(id) / dp) : 24;
        return " HarrborEdge/" + top;
    }

    private ViewGroup layout() {
        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(0xFF0C0B12);
        FrameLayout content = new FrameLayout(this);
        content.addView(view, new FrameLayout.LayoutParams(-1, -1));
        root.addView(content, new FrameLayout.LayoutParams(-1, -1));
        topBar = new View(this);
        bottomBar = new View(this);
        root.addView(topBar, new FrameLayout.LayoutParams(-1, 0, android.view.Gravity.TOP));
        root.addView(bottomBar, new FrameLayout.LayoutParams(-1, 0, android.view.Gravity.BOTTOM));
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            if (Build.VERSION.SDK_INT < 35) {
                getWindow().setStatusBarColor(Color.TRANSPARENT);
                getWindow().setNavigationBarColor(Color.TRANSPARENT);
            }
            getWindow().setNavigationBarContrastEnforced(false);
        }
        root.setOnApplyWindowInsetsListener((v, in) -> {
            int b = 0;
            if (Build.VERSION.SDK_INT >= 30) {
                android.graphics.Insets ime = in.getInsets(WindowInsets.Type.ime());
                android.graphics.Insets side = in.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                b = ime.bottom;
                content.setPadding(side.left, 0, side.right, 0);
            }
            ((FrameLayout.LayoutParams) content.getLayoutParams()).setMargins(0, 0, 0, b);
            bottomBar.getLayoutParams().height = b;
            content.requestLayout();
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

    // ---- the update panel (same as the Gecko screen)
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
        scrim.setClickable(true);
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
        bl.gravity = android.view.Gravity.END;
        bl.topMargin = (int) (12 * dp);
        card.addView(updClose, bl);
        FrameLayout.LayoutParams cl = new FrameLayout.LayoutParams(Math.min(getResources().getDisplayMetrics().widthPixels - (int) (48 * dp), (int) (420 * dp)), -2, android.view.Gravity.CENTER);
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
        if (request != PICK_FILES || fileCallback == null) return;
        ValueCallback<Uri[]> cb = fileCallback;
        fileCallback = null;
        if (result != RESULT_OK || data == null) { cb.onReceiveValue(null); return; }
        ArrayList<Uri> picked = new ArrayList<>();
        if (data.getClipData() != null)
            for (int i = 0; i < data.getClipData().getItemCount(); i++) picked.add(data.getClipData().getItemAt(i).getUri());
        else if (data.getData() != null) picked.add(data.getData());
        cb.onReceiveValue(picked.isEmpty() ? null : picked.toArray(new Uri[0]));    // WebView reads content: links itself
    }

    // ---- downloads: http(s) through Android's download manager (with the page's cookies), blob: through the page
    private void download(String url, String ua, String disposition, String mime, long length) {
        String name = URLUtil.guessFileName(url, disposition, mime).replaceAll("[\\\\/:*?\"<>|]", "_");
        if (url.startsWith("blob:") || url.startsWith("data:")) {
            String js = "(function(){var x=new XMLHttpRequest();x.open('GET'," + jsString(url) + ");x.responseType='blob';" +
                    "x.onload=function(){var r=new FileReader();r.onloadend=function(){var s=String(r.result);" +
                    "HarrborNative.saveBase64(" + jsString(name) + "," + jsString(mime == null ? "" : mime) + ",s.slice(s.indexOf(',')+1));};" +
                    "r.readAsDataURL(x.response);};x.send();})();";
            view.evaluateJavascript(js, null);
            return;
        }
        try {
            DownloadManager.Request r = new DownloadManager.Request(Uri.parse(url));
            String cookies = CookieManager.getInstance().getCookie(url);
            if (cookies != null) r.addRequestHeader("Cookie", cookies);
            r.addRequestHeader("User-Agent", ua);
            r.setTitle(name);
            r.setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED);
            r.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, name);
            ((DownloadManager) getSystemService(DOWNLOAD_SERVICE)).enqueue(r);
            Toast.makeText(this, "Downloading " + name, Toast.LENGTH_SHORT).show();
        } catch (Exception e) {
            Toast.makeText(this, "Could not download " + name, Toast.LENGTH_SHORT).show();
        }
    }

    private static String jsString(String s) {
        return "'" + s.replace("\\", "\\\\").replace("'", "\\'").replace("\n", "\\n").replace("\r", "") + "'";
    }

    private void writeDownload(String name, byte[] bytes) throws Exception {
        String fname = (name == null || name.isEmpty() ? "download" : name).replaceAll("[\\\\/:*?\"<>|]", "_");
        OutputStream out;
        if (Build.VERSION.SDK_INT >= 29) {
            ContentValues v = new ContentValues();
            v.put(MediaStore.Downloads.DISPLAY_NAME, fname);
            Uri dest = getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v);
            out = getContentResolver().openOutputStream(dest);
        } else {
            out = new FileOutputStream(new File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), fname));
        }
        try (OutputStream o = out) { o.write(bytes); }
        Notify.show(getApplicationContext(), Notify.NOTICES, fname.hashCode(), "Downloaded", fname + " is in Downloads.", null);
    }

    // ---- back: the page's own history first (Studio closes its panels that way), then press twice to leave
    private void backCallback() {
        if (Build.VERSION.SDK_INT >= 33)
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, this::back);
    }

    @SuppressLint("GestureBackNavigation")
    @Override
    public void onBackPressed() { back(); }

    private void back() {
        if (view != null && view.canGoBack()) { view.goBack(); return; }
        long now = android.os.SystemClock.uptimeMillis();
        if (now - lastBack < 2000) { lastBack = 0; moveTaskToBack(true); }
        else { lastBack = now; Toast.makeText(this, "Press back again to exit", Toast.LENGTH_SHORT).show(); }
    }
    private long lastBack = 0;

    @Override
    protected void onResume() {
        super.onResume();
        visible = true;
        if (view != null) view.onResume();
        Updater.check(this, false);
    }

    @Override
    protected void onPause() {
        visible = false;
        CookieManager.getInstance().flush();
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        if (view != null && view.getParent() != null) ((ViewGroup) view.getParent()).removeView(view);
        if (keptContext != null) keptContext.setBaseContext(getApplicationContext());   // the page stays for the next screen
        super.onDestroy();
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        Uri u = intent.getData();
        if (u != null && Prefs.ours(this, u.getHost())) view.loadUrl(u.toString());
    }
}
