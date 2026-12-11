// Harrbor for Windows with the Chromium engine (kit 2.33): Electron's main process.
// Does what the Gecko build's engine settings (harrbor.cfg, userChrome.css) do: one app window on the dashboard,
// no tabs or address bar, the slide-down translucent bar (preload.js draws it inside the page so it can blur the
// page behind it), other sites in the default browser, a "save where?" box for downloads, Studio's update and
// notification hooks (/studio/harrbor/update-now, /studio/harrbor/desktop-settings), its own profile and cache
// size, notifications under Harrbor's taskbar id. @...@ values are filled in by harrbor/build.sh.
"use strict";
const { app, BrowserWindow, session, shell, dialog, Menu, ipcMain, nativeTheme, net } = require("electron");
const path = require("path");
const fs = require("fs");
const { spawn, execFile } = require("child_process");
const B = require("./bundle.js");

const VERSION = "@VERSION@";
const DASH_DEFAULT = "@DASH@";
const HOSTS = "@HOSTS@".split(",").filter(Boolean);
const CACHE_KB = parseInt("@CACHE_KB@", 10) || 4718592;
const DATA = path.join(process.env.LOCALAPPDATA || app.getPath("appData"), "Harrbor");
const SHELL_DIR = path.join(path.dirname(process.execPath), "..", "shell");
const BIDX = fs.existsSync(path.join(DATA, "no-bundle.txt")) ? null : B.load(path.join(process.resourcesPath, "bundle"));
let bundleLive = null;

app.setPath("userData", path.join(DATA, "chromium"));
app.setAppUserModelId("Harrbor.App");
nativeTheme.themeSource = "dark";
// the storage limit (Studio > Apps): the updater writes the cache size the saved copy of program files leaves free
let cacheKb = CACHE_KB;
try { cacheKb = Math.max(262144, parseInt(fs.readFileSync(path.join(DATA, "chromium-cache-kb.txt"), "utf8"), 10) || CACHE_KB); } catch (e) {}
app.commandLine.appendSwitch("disk-cache-size", String(cacheKb * 1024));
// speed: GPU rasterisation and zero-copy uploads; no background throttling of the one window
app.commandLine.appendSwitch("enable-gpu-rasterization");
app.commandLine.appendSwitch("enable-zero-copy");
app.commandLine.appendSwitch("disable-renderer-backgrounding");

function dashboard() {
  const arg = process.argv.slice(1).find(a => /^https?:\/\//i.test(a));
  if (arg) return arg;
  try { const d = fs.readFileSync(path.join(DATA, "dashboard.txt"), "utf8").trim(); if (/^https?:\/\//.test(d)) return d; } catch (e) {}
  return DASH_DEFAULT;
}
function ours(u) {
  try {
    const h = new URL(u).hostname.toLowerCase();
    return HOSTS.some(x => h === x || h.endsWith("." + x)) || h === new URL(dashboard()).hostname;
  } catch (e) { return false; }
}

if (!app.requestSingleInstanceLock()) { app.quit(); }

let win = null;
const stateFile = path.join(DATA, "chromium-window.json");
function loadState() { try { return JSON.parse(fs.readFileSync(stateFile, "utf8")); } catch (e) { return {}; } }
function saveState() {
  if (!win) return;
  const s = loadState();
  if (!win.isMaximized() && !win.isMinimized()) s.b = win.getBounds();
  s.max = win.isMaximized();
  try { fs.mkdirSync(DATA, { recursive: true }); fs.writeFileSync(stateFile, JSON.stringify(s)); } catch (e) {}
}

// Update pressed (kit 2.33.0-26): start the updater straight from here, the way the Gecko build's update.ps1 hop did
// it, without that hop (a PowerShell started from Electron could die before saying anything): the token goes into
// update-token.txt and the installer's "Harrbor update" task runs update.ps1 -Install -Detached in your Windows
// session, apart from Harrbor; if the task is missing, wscript hidden.vbs update. Each step is written to update.log
// and sent to the server, so the page shows the real reason when the updater cannot start.
function updLog(m) {
  try { fs.mkdirSync(DATA, { recursive: true }); fs.appendFileSync(path.join(DATA, "update.log"), new Date().toISOString().slice(0, 19).replace("T", " ") + " [engine] " + m + "\r\n"); } catch (e) {}
}
function updReport(origin, tok, step, text) {
  if (!tok) return;
  try {
    net.fetch(origin + "/studio/harrbor/report", { method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ token: tok, step: step, text: text, part: -1 }) }).catch(() => {});
  } catch (e) {}
}
function startUpdate(origin, tok) {
  const sys = path.join(process.env.SystemRoot || "C:\\Windows", "System32");
  updLog("Update pressed: starting the updater outside Harrbor");
  try { fs.mkdirSync(DATA, { recursive: true }); if (tok) fs.writeFileSync(path.join(DATA, "update-token.txt"), tok); } catch (e) { updLog("token: " + e.message); }
  updReport(origin, tok, "started", "Starting the updater...");
  const viaScript = why => {
    updLog("the Harrbor update task did not start (" + why + "); trying hidden.vbs");
    const fail = e => { updLog("FAILED: " + e); updReport(origin, tok, "failed", "The updater did not start: " + e); };
    try {
      const vbs = path.join(SHELL_DIR, "hidden.vbs");
      if (!fs.existsSync(vbs)) return fail(vbs + " is missing (reinstall Harrbor)");
      const p = spawn(path.join(sys, "wscript.exe"), [vbs, "update"], { detached: true, stdio: "ignore", windowsHide: true });
      p.on("error", e => fail(e.message));
      p.unref();
    } catch (e) { fail(e.message); }
  };
  try {
    execFile(path.join(sys, "schtasks.exe"), ["/Run", "/TN", "Harrbor update"], { windowsHide: true, timeout: 15000 }, (err, out, er) => {
      if (err) return viaScript(String((er || "").trim() || err.message).slice(0, 200));
      updLog("started through the Harrbor update task");
    });
  } catch (e) { viaScript(e.message); }
}

function dashHost() {
  try { return new URL(dashboard()).hostname.toLowerCase(); } catch (e) { return (BIDX && BIDX.dash) || ""; }
}
async function refreshBundleLive(ses) {
  if (!BIDX) return;
  try {
    const u = new URL("/studio/harrbor/bundle.json", dashboard()).toString();
    const res = await net.fetch(u, { session: ses, bypassCustomProtocolHandlers: true, cache: "no-store" });
    if (!res || !res.ok) return;
    const j = await res.json();
    if (j && j.v === 1 && j.files && typeof j.files === "object") bundleLive = j;
  } catch (e) {}
}

function hooks(ses) {
  ses.setUserAgent(ses.getUserAgent().replace(/ Electron\/\S+/, "").replace(/ harrbor\/\S+/i, "") + " Harrbor/" + VERSION + (BIDX ? " HarrborBundle/" + (BIDX.built || 1) : ""));
  if (BIDX) {
    ses.protocol.handle("https", async req => {
      const isGet = String(req.method || "GET").toUpperCase() === "GET";
      const nav = isGet && B.isNavigation(req);
      const dh = dashHost();
      if (isGet) {
        const hit = B.resolve(BIDX, req.url, bundleLive, { offline: !net.isOnline(), navigation: nav, dashHost: dh });
        if (hit) {
          try {
            const body = await fs.promises.readFile(hit.file);
            return new Response(body, {
              status: 200,
              headers: {
                "Content-Type": hit.type,
                "Cache-Control": hit.immutable ? "public, max-age=31536000, immutable" : "no-cache",
                "Access-Control-Allow-Origin": "*",
                "X-Harrbor-Bundle": hit.fb ? "fallback" : "1"
              }
            });
          } catch (e) {}
        }
      }
      try {
        return await net.fetch(req, { session: ses, bypassCustomProtocolHandlers: true });
      } catch (err) {
        if (isGet && nav) {
          const fb = B.resolve(BIDX, req.url, bundleLive, { offline: true, navigation: true, dashHost: dh, fallbackOnly: true });
          if (fb) {
            try {
              const body = await fs.promises.readFile(fb.file);
              return new Response(body, { status: 200, headers: { "Content-Type": fb.type, "Cache-Control": "no-store", "X-Harrbor-Bundle": "fallback" } });
            } catch (e2) {}
          }
        }
        throw err;
      }
    });
    refreshBundleLive(ses);
    setInterval(() => refreshBundleLive(ses), 600000);
  }
  // Studio's Update button asks for /studio/harrbor/update-now?token=...: start the updater with -Install
  // Studio > Apps > This device sends notification settings as /studio/harrbor/desktop-settings (kept for notify.ps1)
  ses.webRequest.onBeforeSendHeaders({ urls: ["*://*/studio/harrbor/update-now*", "*://*/studio/harrbor/desktop-settings*"] }, (d, cb) => {
    try {
      const u = new URL(d.url);
      if (!ours(d.url)) return cb({ requestHeaders: d.requestHeaders });
      if (u.pathname === "/studio/harrbor/update-now") {
        const tok = (u.searchParams.get("token") || "").match(/^[a-z0-9]{8,40}$/) ? u.searchParams.get("token") : "";
        startUpdate(u.origin, tok);
        return cb({ requestHeaders: d.requestHeaders });
      }
      if (u.pathname === "/studio/harrbor/desktop-settings") {
        let key = d.requestHeaders["X-Harrbor-Key"] || d.requestHeaders["x-harrbor-key"] || "";
        if (!/^hk_[0-9a-f]{48}$/.test(key)) key = "";
        const on = k => u.searchParams.get(k) === "1";
        fs.mkdirSync(DATA, { recursive: true });
        fs.writeFileSync(path.join(DATA, "notify.json"), JSON.stringify({ updates: on("updates"), notices: on("notices") && !!key, key: key }));
        return cb({ cancel: true });
      }
    } catch (e) {}
    cb({ requestHeaders: d.requestHeaders });
  });
  // notifications, storage that is never cleared, autoplay: allowed for the dashboard's own sites only
  ses.setPermissionRequestHandler((wc, perm, cb, details) => {
    const okPerms = ["notifications", "persistent-storage", "fullscreen", "clipboard-sanitized-write", "clipboard-read", "media"];
    cb(ours(details.requestingUrl || wc.getURL()) && okPerms.includes(perm));
  });
  ses.setPermissionCheckHandler((wc, perm, origin) => ours(origin) && ["notifications", "persistent-storage", "clipboard-sanitized-write"].includes(perm));
  // "save where?": the Windows save window, starting in the folder used last (or Downloads)
  ses.on("will-download", (e, item) => {
    let last = "";
    try { last = fs.readFileSync(path.join(DATA, "chromium-lastdir.txt"), "utf8").trim(); } catch (er) {}
    const dir = last && fs.existsSync(last) ? last : app.getPath("downloads");
    item.setSaveDialogOptions({ title: "Save " + item.getFilename(), defaultPath: path.join(dir, item.getFilename()) });
    item.once("done", (ev, state) => {
      if (state === "completed") try { fs.writeFileSync(path.join(DATA, "chromium-lastdir.txt"), path.dirname(item.getSavePath())); } catch (er) {}
    });
  });
}

function createWindow() {
  const st = loadState();
  win = new BrowserWindow(Object.assign({ width: 1280, height: 820 }, st.b || {}, {
    minWidth: 480, minHeight: 360, frame: false, show: false, backgroundColor: "#0c0b12", title: "@NAME@",
    icon: path.join(SHELL_DIR, "harrbor.ico"),
    webPreferences: { preload: path.join(__dirname, "preload.js"), contextIsolation: true, sandbox: false, spellcheck: true,
                      backgroundThrottling: false }
  }));
  if (st.max || !st.b) win.maximize();      // the first time it opens maximised, then as you left it
  win.once("ready-to-show", () => win.show());
  win.on("close", saveState);
  win.on("maximize", () => win.webContents.send("hb-max", true));
  win.on("unmaximize", () => win.webContents.send("hb-max", false));
  const wc = win.webContents;
  wc.setWindowOpenHandler(({ url }) => {
    if (ours(url)) { wc.loadURL(url); return { action: "deny" }; }      // one window: open it here
    if (/^(https?|mailto|tel|harrbor-worker):/i.test(url)) shell.openExternal(url);
    return { action: "deny" };
  });
  wc.on("will-navigate", (e, url) => {
    if (/^https?:/i.test(url) && !ours(url)) { e.preventDefault(); shell.openExternal(url); }
    else if (!/^(https?|about|blob|data):/i.test(url)) { e.preventDefault(); shell.openExternal(url).catch(() => {}); }
  });
  wc.on("page-title-updated", (e, t) => { e.preventDefault(); win.setTitle("@NAME@"); });
  // keys a browser has: reload, zoom, back/forward, full screen, the engine's tools
  wc.on("before-input-event", (e, i) => {
    if (i.type !== "keyDown") return;
    const k = i.key.toLowerCase(), c = i.control || i.meta;
    if (k === "f5" || (c && k === "r")) { e.preventDefault(); i.shift ? wc.reloadIgnoringCache() : wc.reload(); }
    else if (c && (k === "=" || k === "+")) { e.preventDefault(); wc.setZoomLevel(wc.getZoomLevel() + 0.5); }
    else if (c && k === "-") { e.preventDefault(); wc.setZoomLevel(wc.getZoomLevel() - 0.5); }
    else if (c && k === "0") { e.preventDefault(); wc.setZoomLevel(0); }
    else if (i.alt && k === "arrowleft" && wc.navigationHistory.canGoBack()) { e.preventDefault(); wc.navigationHistory.goBack(); }
    else if (i.alt && k === "arrowright" && wc.navigationHistory.canGoForward()) { e.preventDefault(); wc.navigationHistory.goForward(); }
    else if (k === "f11") { e.preventDefault(); win.setFullScreen(!win.isFullScreen()); }
    else if (k === "f12" || (c && i.shift && k === "i")) { e.preventDefault(); wc.toggleDevTools(); }
  });
  win.on("app-command", (e, cmd) => {
    if (cmd === "browser-backward" && wc.navigationHistory.canGoBack()) wc.navigationHistory.goBack();
    if (cmd === "browser-forward" && wc.navigationHistory.canGoForward()) wc.navigationHistory.goForward();
  });
  // the right-click menu a browser has: copy, paste, spelling, save picture, open a link outside
  wc.on("context-menu", (e, p) => {
    const m = [];
    for (const s of (p.dictionarySuggestions || []).slice(0, 5)) m.push({ label: s, click: () => wc.replaceMisspelling(s) });
    if (m.length) m.push({ type: "separator" });
    if (p.linkURL) m.push({ label: "Open link in your browser", click: () => shell.openExternal(p.linkURL) },
                          { label: "Copy link", click: () => require("electron").clipboard.writeText(p.linkURL) }, { type: "separator" });
    if (p.mediaType === "image") m.push({ label: "Save picture as...", click: () => wc.downloadURL(p.srcURL) },
                                       { label: "Copy picture", click: () => wc.copyImageAt(p.x, p.y) }, { type: "separator" });
    if (p.isEditable) m.push({ role: "undo" }, { role: "redo" }, { type: "separator" }, { role: "cut" }, { role: "copy" }, { role: "paste" }, { role: "selectAll" });
    else if (p.selectionText) m.push({ role: "copy" });
    else m.push({ label: "Back", enabled: wc.navigationHistory.canGoBack(), click: () => wc.navigationHistory.goBack() }, { label: "Reload", click: () => wc.reload() });
    Menu.buildFromTemplate(m).popup({ window: win });
  });
  wc.loadURL(dashboard());
}

ipcMain.on("hb-win", (e, what) => {
  if (!win) return;
  if (what === "min") win.minimize();
  else if (what === "max") win.isMaximized() ? win.unmaximize() : win.maximize();
  else if (what === "close") win.close();
});
ipcMain.handle("hb-info", () => ({ version: VERSION, engine: "Chromium " + process.versions.chrome, electron: process.versions.electron,
                                   max: !!(win && win.isMaximized()), name: "@NAME@" }));

app.on("second-instance", (e, argv) => {
  if (!win) return;
  if (win.isMinimized()) win.restore();
  win.focus();
  const u = argv.find(a => /^https?:\/\//i.test(a));
  if (u && ours(u)) win.loadURL(u);
});

function maybeLaunchGigapixelWorker() {
  try {
    const appData = process.env.APPDATA || "";
    const localAppData = process.env.LOCALAPPDATA || "";
    if (!appData || !localAppData) return;
    const cfgPath = path.join(appData, "HarrborGigapixelWorker", "config.json");
    if (!fs.existsSync(cfgPath)) return;
    const cfg = JSON.parse(fs.readFileSync(cfgPath, "utf8") || "{}");
    if (cfg.run_mode !== "harrbor_startup") return;
    const pyw = path.join(localAppData, "HarrborGigapixelWorker", "venv", "Scripts", "pythonw.exe");
    const wrk = path.join(localAppData, "HarrborGigapixelWorker", "worker.py");
    if (fs.existsSync(pyw) && fs.existsSync(wrk)) {
      const child = spawn(pyw, [wrk, "--if-queued"], { detached: true, stdio: "ignore", windowsHide: true });
      child.unref();
    }
  } catch (e) {}
}

app.whenReady().then(() => { Menu.setApplicationMenu(null); hooks(session.defaultSession); createWindow(); maybeLaunchGigapixelWorker(); });
app.on("window-all-closed", () => app.quit());
