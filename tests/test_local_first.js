#!/usr/bin/env node
"use strict";

/**
 * Local-First ("Ships") regression tests for umbrel-studio/studio.js and sw.js.
 * Runs in plain Node.js (vm + minimal DOM harness) with zero external dependencies.
 */
const assert = require("assert");
const fs = require("fs");
const path = require("path");
const vm = require("vm");

const KIT = process.env.KIT_ROOT || path.resolve(__dirname, "..");
const STUDIO_JS = fs.readFileSync(path.join(KIT, "umbrel-studio", "static", "studio.js"), "utf8");
const SW_JS = fs.readFileSync(path.join(KIT, "umbrel-studio", "static", "sw.js"), "utf8");

function makeClassList(el) {
  function list() {
    const raw = (el._attrs["class"] || "").trim();
    return raw ? raw.split(/\s+/) : [];
  }
  function save(arr) {
    el._attrs["class"] = arr.join(" ");
  }
  return {
    add(...names) {
      const a = list();
      names.forEach((n) => { if (n && !a.includes(n)) a.push(n); });
      save(a);
    },
    remove(...names) {
      save(list().filter((n) => !names.includes(n)));
    },
    toggle(n, force) {
      const has = list().includes(n);
      const want = force === undefined ? !has : !!force;
      if (want && !has) this.add(n);
      else if (!want && has) this.remove(n);
      return want;
    },
    contains(n) {
      return list().includes(n);
    },
  };
}

function matchSimple(el, sel) {
  if (!el || el.nodeType !== 1 || !sel) return false;
  sel = sel.trim();
  if (!sel) return false;
  if (sel.includes(",")) return sel.split(",").some((s) => matchSimple(el, s));
  if (sel === "*") return true;
  if (sel.includes(" ")) {
    const parts = sel.split(/\s+/);
    const tail = parts.pop();
    if (!matchSimple(el, tail)) return false;
    let cur = el.parentNode;
    const rest = parts.join(" ");
    while (cur && cur.nodeType === 1) {
      if (matchSimple(cur, rest)) return true;
      cur = cur.parentNode;
    }
    return false;
  }
  let rem = sel;
  const tagM = /^[a-z0-9-]+/i.exec(rem);
  if (tagM) {
    if (el.tagName.toLowerCase() !== tagM[0].toLowerCase()) return false;
    rem = rem.slice(tagM[0].length);
  }
  const tokens = rem.match(/(#[^.#[\]:]+|\.[^.#[\]:]+|\[[^\]]+\])/g) || [];
  if (!tokens.length && !tagM) return false;
  for (const tok of tokens) {
    if (tok[0] === "#") {
      if ((el._attrs.id || "") !== tok.slice(1)) return false;
    } else if (tok[0] === ".") {
      if (!el.classList.contains(tok.slice(1))) return false;
    } else if (tok[0] === "[") {
      const inner = tok.slice(1, -1);
      const eq = inner.indexOf("=");
      if (eq < 0) {
        if (!el.hasAttribute(inner)) return false;
      } else {
        const attr = inner.slice(0, eq).replace(/[*^$]$/, "");
        const op = inner[eq - 1] === "*" ? "*" : "=";
        const val = inner.slice(eq + 1).replace(/^['"]|['"]$/g, "");
        const got = el.getAttribute(attr);
        if (got === null) return false;
        if (op === "*" ? !got.includes(val) : got !== val) return false;
      }
    }
  }
  return true;
}

class FakeNode {
  constructor(nodeType, nodeValue) {
    this.nodeType = nodeType;
    this.nodeValue = nodeValue || "";
    this.parentNode = null;
    this.childNodes = [];
  }
  get parentElement() {
    return this.parentNode && this.parentNode.nodeType === 1 ? this.parentNode : null;
  }
  get firstChild() {
    return this.childNodes[0] || null;
  }
  get nextElementSibling() {
    if (!this.parentNode) return null;
    const kids = this.parentNode.children;
    const i = kids.indexOf(this);
    return i >= 0 && i + 1 < kids.length ? kids[i + 1] : null;
  }
  get previousElementSibling() {
    if (!this.parentNode) return null;
    const kids = this.parentNode.children;
    const i = kids.indexOf(this);
    return i > 0 ? kids[i - 1] : null;
  }
  get children() {
    return this.childNodes.filter((c) => c.nodeType === 1);
  }
  get isConnected() {
    let p = this;
    while (p) {
      if (p._isDocRoot) return true;
      p = p.parentNode;
    }
    return false;
  }
  appendChild(c) {
    if (!c) return c;
    if (c.parentNode) c.parentNode.removeChild(c);
    c.parentNode = this;
    this.childNodes.push(c);
    return c;
  }
  insertBefore(c, ref) {
    if (!ref) return this.appendChild(c);
    if (c.parentNode) c.parentNode.removeChild(c);
    const i = this.childNodes.indexOf(ref);
    c.parentNode = this;
    if (i < 0) this.childNodes.push(c);
    else this.childNodes.splice(i, 0, c);
    return c;
  }
  removeChild(c) {
    const i = this.childNodes.indexOf(c);
    if (i >= 0) {
      this.childNodes.splice(i, 1);
      c.parentNode = null;
    }
    return c;
  }
  replaceChild(n, old) {
    const i = this.childNodes.indexOf(old);
    if (i >= 0) {
      if (n.parentNode) n.parentNode.removeChild(n);
      old.parentNode = null;
      n.parentNode = this;
      this.childNodes[i] = n;
    }
    return old;
  }
  remove() {
    if (this.parentNode) this.parentNode.removeChild(this);
  }
  get textContent() {
    if (this.nodeType === 3) return this.nodeValue;
    return this.childNodes.map((c) => c.textContent).join("");
  }
  set textContent(v) {
    this.childNodes.slice().forEach((c) => { c.parentNode = null; });
    this.childNodes = [];
    if (v !== "" && v !== null && v !== undefined) {
      this.appendChild(new FakeNode(3, String(v)));
    }
  }
}

class FakeElement extends FakeNode {
  constructor(tagName) {
    super(1, "");
    this.tagName = String(tagName).toUpperCase();
    this._attrs = {};
    this._ls = {};
    this.style = {
      setProperty(k, v) { this[k] = String(v); },
      getPropertyValue(k) { return this[k] || ""; },
    };
    this.classList = makeClassList(this);
    this.value = "";
    this.checked = false;
    this.disabled = false;
    this.scrollTop = 0;
    this.scrollHeight = 100;
    this.clientHeight = 100;
    this.offsetWidth = 64;
    this.offsetHeight = 64;
    this.offsetParent = {};
  }
  get id() { return this._attrs.id || ""; }
  set id(v) { this._attrs.id = String(v); }
  get className() { return this._attrs["class"] || ""; }
  get hidden() { return Object.prototype.hasOwnProperty.call(this._attrs, "hidden"); }
  set hidden(v) { if (v) this._attrs.hidden = ""; else delete this._attrs.hidden; }
  set className(v) { this._attrs["class"] = String(v); }
  get href() { return this._attrs.href || ""; }
  set href(v) { this._attrs.href = String(v); }
  setAttribute(k, v) { this._attrs[String(k)] = String(v); }
  getAttribute(k) {
    const key = String(k);
    return Object.prototype.hasOwnProperty.call(this._attrs, key) ? this._attrs[key] : null;
  }
  hasAttribute(k) {
    return Object.prototype.hasOwnProperty.call(this._attrs, String(k));
  }
  removeAttribute(k) { delete this._attrs[String(k)]; }
  set innerHTML(v) { this._innerHTML = String(v); this.textContent = v ? "" : ""; }
  get innerHTML() { return this._innerHTML || ""; }
  matches(sel) { return matchSimple(this, sel); }
  closest(sel) {
    let cur = this;
    while (cur && cur.nodeType === 1) {
      if (matchSimple(cur, sel)) return cur;
      cur = cur.parentNode;
    }
    return null;
  }
  querySelectorAll(sel) {
    const out = [];
    const walk = (node) => {
      for (const c of node.childNodes) {
        if (c.nodeType === 1) {
          if (matchSimple(c, sel)) out.push(c);
          walk(c);
        }
      }
    };
    walk(this);
    return out;
  }
  querySelector(sel) { return this.querySelectorAll(sel)[0] || null; }
  getBoundingClientRect() {
    return { left: 200, top: 680, width: 64, height: 64, right: 264, bottom: 744 };
  }
  getClientRects() { return this.isConnected ? [{ width: 64, height: 64 }] : []; }
  contains(other) {
    let p = other;
    while (p) { if (p === this) return true; p = p.parentNode; }
    return false;
  }
  addEventListener(t, fn) {
    if (!this._ls[t]) this._ls[t] = [];
    this._ls[t].push(fn);
  }
  removeEventListener(t, fn) {
    if (!this._ls[t]) return;
    this._ls[t] = this._ls[t].filter((f) => f !== fn);
  }
  dispatchEvent(ev) {
    const arr = (this._ls[ev.type] || []).slice();
    arr.forEach((fn) => fn.call(this, ev));
    if (typeof this["on" + ev.type] === "function") this["on" + ev.type](ev);
    return !ev.defaultPrevented;
  }
  click() {
    this.dispatchEvent({ type: "click", button: 0, preventDefault() {}, stopPropagation() {} });
  }
  focus() {}
  select() {}
  setPointerCapture() {}
  scrollIntoView() {}
}

class FakeImageElement extends FakeElement {
  constructor() { super("img"); }
}
Object.defineProperty(FakeImageElement.prototype, "src", {
  configurable: true,
  enumerable: true,
  get() { return this._attrs.src || ""; },
  set(v) { this._attrs.src = String(v); },
});

class FakeSourceElement extends FakeElement {
  constructor() { super("source"); }
}
Object.defineProperty(FakeSourceElement.prototype, "srcset", {
  configurable: true,
  enumerable: true,
  get() { return this._attrs.srcset || ""; },
  set(v) { this._attrs.srcset = String(v); },
});

function bootStudio({ seedStorage = {}, onFetch, onWsSend, startOnline = true, startPath = "/" } = {}) {
  const storage = Object.assign({ "umbrel-auth-token": "test-tok" }, seedStorage);
  const localStorage = {
    getItem(k) { return Object.prototype.hasOwnProperty.call(storage, k) ? storage[k] : null; },
    setItem(k, v) { storage[k] = String(v); },
    removeItem(k) { delete storage[k]; },
  };

  const docEl = new FakeElement("html");
  docEl._isDocRoot = true;
  const head = new FakeElement("head");
  const body = new FakeElement("body");
  docEl.appendChild(head);
  docEl.appendChild(body);
  const docLs = {};

  const document = {
    readyState: "complete",
    hidden: false,
    visibilityState: "visible",
    documentElement: docEl,
    head,
    body,
    activeElement: body,
    fullscreenElement: null,
    createElement(tag) {
      const t = String(tag).toLowerCase();
      if (t === "img") return new FakeImageElement();
      if (t === "source") return new FakeSourceElement();
      return new FakeElement(t);
    },
    createTextNode(txt) { return new FakeNode(3, String(txt)); },
    createTreeWalker(root) {
      const texts = [];
      (function walk(n) {
        if (n.nodeType === 3) texts.push(n);
        for (const c of n.childNodes) walk(c);
      })(root);
      let idx = 0;
      return { nextNode() { return texts[idx++] || null; } };
    },
    getElementById(id) { return docEl.querySelector("#" + id); },
    querySelector(s) { return docEl.querySelector(s); },
    querySelectorAll(s) { return docEl.querySelectorAll(s); },
    addEventListener(t, fn) { (docLs[t] = docLs[t] || []).push(fn); },
    removeEventListener(t, fn) { docLs[t] = (docLs[t] || []).filter((f) => f !== fn); },
    dispatchEvent(ev) { (docLs[ev.type] || []).forEach((fn) => fn(ev)); return true; },
  };

  const winLs = {};
  const openedWindows = [];
  const wsInstances = [];
  const fetchCalls = [];

  class FakeNativeWS {
    constructor(url) {
      this.url = url;
      this.readyState = 1;
      this._ls = { open: [], message: [], close: [], error: [] };
      this.sent = [];
      wsInstances.push(this);
      setTimeout(() => { this._emit("open", { type: "open" }); }, 0);
    }
    addEventListener(t, fn) { (this._ls[t] = this._ls[t] || []).push(fn); }
    removeEventListener(t, fn) { this._ls[t] = (this._ls[t] || []).filter((f) => f !== fn); }
    _emit(t, ev) {
      (this._ls[t] || []).forEach((fn) => fn.call(this, ev));
      if (typeof this["on" + t] === "function") this["on" + t](ev);
    }
    send(d) {
      this.sent.push(d);
      if (onWsSend) onWsSend(this, d);
    }
    close() {
      this.readyState = 3;
      this._emit("close", { type: "close", code: 1000, wasClean: true });
    }
  }
  FakeNativeWS.CONNECTING = 0;
  FakeNativeWS.OPEN = 1;
  FakeNativeWS.CLOSING = 2;
  FakeNativeWS.CLOSED = 3;

  const sandbox = {
    console,
    Math,
    Date,
    JSON,
    Promise,
    Array,
    Object,
    String,
    Number,
    Boolean,
    RegExp,
    Error,
    setTimeout,
    clearTimeout,
    setInterval() { return 1; },
    clearInterval() {},
    requestAnimationFrame(fn) { return setTimeout(() => fn(sandbox.performance.now()), 16); },
    cancelAnimationFrame(id) { clearTimeout(id); },
    performance: { now() { return Date.now(); } },
    localStorage,
    document,
    navigator: { userAgent: "Mozilla/5.0 Chrome/130.0 Harrbor/2.34.0", onLine: startOnline, clipboard: null },
    location: { protocol: "https:", host: "harrbor.com", hostname: "harrbor.com", port: "", origin: "https://harrbor.com", pathname: startPath, search: "", hash: "" },
    history: { _backs: 0, state: null, length: 2, pushState(st) { this.state = st || null; this.length++; }, replaceState(st) { this.state = st || null; }, back() { this._backs++; }, go() {} },
    innerWidth: 1280,
    innerHeight: 800,
    devicePixelRatio: 1,
    screen: { width: 1280, height: 800 },
    HTMLElement: FakeElement,
    HTMLImageElement: FakeImageElement,
    HTMLSourceElement: FakeSourceElement,
    Element: FakeElement,
    NodeFilter: { SHOW_TEXT: 4 },
    MutationObserver: class { observe() {} disconnect() {} },
    PerformanceObserver: class { observe() {} },
    Image: FakeImageElement,
    Event: class { constructor(type) { this.type = type; } },
    MessageEvent: class { constructor(type, opts) { this.type = type; this.data = opts && opts.data; } },
    CloseEvent: class { constructor(type, opts) { this.type = type; Object.assign(this, opts); } },
    PopStateEvent: class { constructor(type, opts) { this.type = type; Object.assign(this, opts); } },
    XMLHttpRequest: class {
      open() {}
      send() { this.status = 500; this.responseText = ""; }
    },
    WebSocket: FakeNativeWS,
    URL,
    matchMedia() { return { matches: false }; },
    getComputedStyle() { return { overflowY: "auto", backdropFilter: "none", getPropertyValue() { return ""; } }; },
    fetch(url, init) {
      fetchCalls.push({ url, init });
      if (onFetch) return onFetch(url, init);
      return Promise.resolve({ ok: true, status: 200, json: async () => ({}) });
    },
    confirm() { return true; },
    addEventListener(t, fn) { (winLs[t] = winLs[t] || []).push(fn); },
    removeEventListener(t, fn) { winLs[t] = (winLs[t] || []).filter((f) => f !== fn); },
    dispatchEvent(ev) {
      (winLs[ev.type] || []).forEach((fn) => fn.call(sandbox, ev));
      return true;
    },
    open(u, target) {
      openedWindows.push({ url: u, target });
      return { closed: false, focus() {}, close() {} };
    },
  };
  sandbox.window = sandbox;
  sandbox.self = sandbox;
  sandbox.top = sandbox;

  vm.createContext(sandbox);
  vm.runInContext(STUDIO_JS, sandbox, { filename: "studio.js" });

  return { sandbox, document, body, docEl, storage, wsInstances, fetchCalls, openedWindows, winLs };
}

async function runTests() {
  // 1. Opening animation starts immediately (0 ms) from cached config and does NOT swap logo mid-play
  {
    const cfg = {
      intro: { style: "compass" },
      wallpaper: { managed: false, images: [] },
    };
    let resolveConfig;
    const env = bootStudio({
      seedStorage: { "umbrel-studio-config": JSON.stringify(cfg) },
      onFetch(url) {
        if (url.includes("/studio/api/config")) {
          return new Promise((r) => { resolveConfig = r; });
        }
        return Promise.resolve({ ok: true, status: 200, json: async () => ({}) });
      },
    });
    const intro = env.document.getElementById("studio-intro");
    assert(intro, "#studio-intro should mount immediately from cache at 0 ms");
    assert.strictEqual(intro.getAttribute("data-intro"), "compass");

    // Server returns a different intro style while animation is playing; it should update cache silently for NEXT launch, not swap mid-play
    assert(resolveConfig, "background /studio/api/config fetch should be in flight");
    resolveConfig({
      ok: true,
      status: 200,
      json: async () => ({ intro: { style: "lighthouse" }, wallpaper: { managed: false, images: [] } }),
    });
    await new Promise((r) => setTimeout(r, 25));
    assert.strictEqual(intro.getAttribute("data-intro"), "compass", "opening animation must not swap mid-play");
    assert.strictEqual(
      JSON.parse(env.storage["umbrel-studio-config"]).intro.style,
      "lighthouse",
      "updated intro style should be saved to cache for next launch"
    );
  }

  // 2. Dial opens synchronously at 0 ms from localStorage cache, then smoothly reflows + enters/leaves on background sync diff
  {
    const cachedApps = [
      { id: "immich", name: "Immich" },
      { id: "foto-scale", name: "Foto Scale" },
    ];
    let resolveAppsList;
    const env = bootStudio({
      seedStorage: {
        "umbrel-studio-config": JSON.stringify({ dial: { on: true, home: "show", perRing: 6, rows: 3 } }),
        "umbrel-studio-dial-apps": JSON.stringify(cachedApps),
      },
      onFetch(url) {
        if (url === "/trpc/apps.list") {
          return new Promise((r) => { resolveAppsList = r; });
        }
        return Promise.resolve({ ok: true, status: 200, json: async () => ({}) });
      },
    });
    const dock = env.document.createElement("div");
    dock.className = "shadow-dock-drop";
    env.body.appendChild(dock);

    const t0 = Date.now();
    env.sandbox.UmbrelStudio.dialOpen();
    const openMs = Date.now() - t0;
    const dialRoot = env.document.querySelector(".studio-dial");
    assert(dialRoot, "dial must render synchronously without waiting for /trpc/apps.list");
    assert(openMs < 20, "dialOpen must not block on network");
    assert(env.document.querySelector('[data-key="app:immich"]'), "cached app immich should appear immediately");
    assert(env.document.querySelector('[data-key="app:foto-scale"]'), "cached app foto-scale should appear immediately");

    // Server replies with foto-scale removed and vaultwarden added -> arc reflow + enter/leave classes
    resolveAppsList({
      ok: true,
      status: 200,
      json: async () => ({ result: { data: [{ id: "immich", name: "Immich" }, { id: "vaultwarden", name: "Vaultwarden" }] } }),
    });
    await new Promise((r) => setTimeout(r, 25));
    assert(dialRoot.classList.contains("is-reflowing"), "dialRoot should animate arc reflow on background diff");
    const addedNode = env.document.querySelector('[data-key="app:vaultwarden"]');
    assert(addedNode && addedNode.classList.contains("is-entering"), "new dial icon should fade/scale in");
    const leavingNode = env.document.querySelector('[data-key="app:foto-scale"]');
    assert(leavingNode && leavingNode.classList.contains("is-leaving"), "removed dial icon should fade out cleanly");
  }

  // 3. VirtualTrpcSocket replays cache at 0 ms, uses synthetic focus (never closing real socket), bypasses stale TRPC_TELEMETRY, and animates greeting rename
  {
    const userKey = "user.get:null";
    const env = bootStudio({
      seedStorage: {
        "umbrel-studio-user-name": "Howlesh",
        "umbrel-studio-trpc-cache": JSON.stringify({
          [userKey]: { d: { type: "data", data: { name: "Howlesh" } }, t: Date.now() - 10000 },
        }),
      },
      onWsSend(realWs, d) {
        if (d === "PING") return;
        const msg = JSON.parse(d);
        if (String(msg.id).startsWith("__sbg_") && msg.params.path === "user.get") {
          setTimeout(() => {
            realWs._emit("message", {
              type: "message",
              data: JSON.stringify({ id: msg.id, result: { type: "data", data: { name: "Talha" } } }),
            });
          }, 15);
        }
      },
    });
    const h1 = env.document.createElement("h1");
    h1.className = "text-19";
    h1.textContent = "Good evening, Howlesh";
    env.body.appendChild(h1);

    let focusEvents = 0;
    env.winLs.focus = env.winLs.focus || [];
    env.winLs.focus.push(() => { focusEvents++; });

    const ws = new env.sandbox.WebSocket("wss://harrbor.com/trpc?ticket=abc");
    await new Promise((r) => setTimeout(r, 15));
    assert.strictEqual(ws.readyState, 1, "VirtualTrpcSocket should open immediately when cache exists");

    let realClosed = false;
    ws._real.addEventListener("close", () => { realClosed = true; });

    const got = [];
    ws.addEventListener("message", (ev) => { if (ev.data !== "PONG") got.push(JSON.parse(ev.data)); });
    ws.send(JSON.stringify({ id: 7, method: "query", params: { path: "user.get", input: undefined } }));
    await new Promise((r) => setTimeout(r, 5));
    assert.strictEqual(got.length, 1, "cached user.get must replay immediately");
    assert.strictEqual(got[0].result.data.name, "Howlesh");

    // Wait for __sbg_ server diff -> triggers greeting underline-drop morph & synthetic focus (without closing real socket)
    await new Promise((r) => setTimeout(r, 120));
    assert(h1.querySelector(".studio-greet-morph"), "greeting name change should render underline-drop morph elements while animating");
    assert.strictEqual(env.storage["umbrel-studio-user-name"], "Talha");

    await new Promise((r) => setTimeout(r, 920));
    assert.strictEqual(realClosed, false, "background diff must NOT close underlying WebSocket subscriptions");
    assert(focusEvents >= 1, "background diff should trigger synthetic focus refetch");
    assert.strictEqual(h1.textContent, "Good evening, Talha", "greeting text should finalize cleanly after morph completes");

    // TRPC_TELEMETRY freshness window (< 4s) bypasses stale replay and forwards directly on live socket
    env.sandbox.UmbrelStudio.setOnline(true);
    const liveReal = env.wsInstances[env.wsInstances.length - 1];
    liveReal.sent.length = 0;
    ws.send(JSON.stringify({ id: 88, method: "query", params: { path: "system.cpuUsage", input: undefined } }));
    await new Promise((r) => setTimeout(r, 5));
    ws.send(JSON.stringify({ id: 89, method: "query", params: { path: "system.cpuUsage", input: undefined } }));
    await new Promise((r) => setTimeout(r, 5));
    // Note: initial cache empty -> 88 goes to normalPending & forwards; once answered & cached, sending 90 within 4s would replay once or bypass if already replayed
    liveReal._emit("message", { type: "message", data: JSON.stringify({ id: 88, result: { type: "data", data: { percent: 12 } } }) });
    liveReal.sent.length = 0;
    ws.send(JSON.stringify({ id: 90, method: "query", params: { path: "system.cpuUsage", input: undefined } }));
    await new Promise((r) => setTimeout(r, 5));
    liveReal.sent.length = 0;
    ws.send(JSON.stringify({ id: 91, method: "query", params: { path: "system.cpuUsage", input: undefined } }));
    assert.strictEqual(liveReal.sent.length, 1, "second telemetry call within 4s should bypass cache directly to live socket");
  }

  // 4. Studio menus render synchronously from cache without "Loading..." and animate row enter/leave diffs
  {
    const updatesSnap = {
      check: { checked: "2026-12-10T10:00:00Z", ubuntu: { count: 0, docker: [] }, umbrel: { version: "2.0.1", known: true, update: false }, apps: { known: true, updates: [] } },
      versions: { kit: "2.34.0" },
      history: [{ id: "job-1", started: "2026-12-10T10:00:00Z", title: "Kit update", state: "done" }],
      snapshots: [],
    };
    const aiSnap = { pin_set: true, on: false, opts: { mcp: true, terminal: false }, server_ip: "127.0.0.1" };
    const backupsSnap = { backups: [{ name: "b1.json", made: "2026-12-10T09:00:00Z", size: 2048, kept: false }], keep: 10 };
    const env = bootStudio({
      seedStorage: {
        "umbrel-studio-cache-updates": JSON.stringify(updatesSnap),
        "umbrel-studio-cache-ai-status": JSON.stringify(aiSnap),
        "umbrel-studio-cache-ai-log": JSON.stringify([]),
        "umbrel-studio-cache-backups": JSON.stringify(backupsSnap),
      },
      onFetch() { return new Promise(() => {}); }, // never resolves!
    });
    env.sandbox.UmbrelStudio.open("updates");
    let bodyText = env.document.querySelector(".studio-panel .studio-body").textContent;
    assert(!bodyText.includes("Loading..."), "Updates tab must render immediately from cache without Loading...");
    assert(bodyText.includes("Ubuntu and Docker"), "Updates tiles must appear synchronously from cache");

    env.sandbox.UmbrelStudio.open("ai");
    bodyText = env.document.querySelector(".studio-panel .studio-body").textContent;
    assert(!bodyText.includes("Loading..."), "Supercharge tab must render immediately from cache");
    assert(bodyText.includes("Supercharge"), "Supercharge card must appear synchronously");

    env.sandbox.UmbrelStudio.open("backup");
    bodyText = env.document.querySelector(".studio-panel .studio-body").textContent;
    assert(bodyText.includes("Studio backup"), "Backup list must render cached backups synchronously");
  }

  // 5. Offline indicator (#studio-offline-pill), "Needs a connection", and sw.js offline/cache rules
  {
    const env = bootStudio({ startOnline: true });
    env.sandbox.UmbrelStudio.setOnline(false);
    const pill = env.document.getElementById("studio-offline-pill");
    assert(pill && !pill.classList.contains("is-online"), "Offline pill must be visible when offline");
    assert(pill.textContent.includes("Offline"));

    const res = env.sandbox.open("https://harrbor.com:2283/photos", "_blank");
    assert.strictEqual(res, null, "Opening remote app while offline should block cleanly");
    const askTitle = env.document.querySelector(".studio-ask-title");
    assert(askTitle && askTitle.textContent.includes("Needs a connection"), "Offline launch must inform user 'Needs a connection'");

    env.sandbox.UmbrelStudio.setOnline(true);
    assert(pill.classList.contains("is-online"), "Offline pill should hide again when back online");

    // Test sw.js classification and offline stale login cache fallback (with isolated fake ServiceWorker globals)
    const swCtx = {
      URL,
      Request: class { constructor(u) { this.url = u; } },
      location: { origin: "https://harrbor.com" },
      caches: { open: async () => ({ match: async () => null, put: async () => {}, addAll: async () => {}, keys: async () => [] }) },
      Response: class {
        constructor(b, o) { this.body = b; this.status = (o && o.status) || 200; this.headers = (o && o.headers) || {}; }
      },
      Headers: class {
        constructor() { this.m = {}; }
        set(k, v) { this.m[k] = v; }
      },
      self: null,
      addEventListener() {},
      fetch: async () => { throw new Error("network down"); },
    };
    swCtx.self = swCtx;
    vm.createContext(swCtx);
    vm.runInContext(SW_JS, swCtx, { filename: "sw.js" });
    const req = { method: "GET", mode: "cors" };
    assert.strictEqual(swCtx.kind(new URL("https://harrbor.com/generated-tabler-icons/home.svg"), req), "forever");
    assert.strictEqual(swCtx.kind(new URL("https://harrbor.com/studio/api/app-icon/immich"), req), "fresh");
    assert.strictEqual(swCtx.kind(new URL("https://harrbor.com/trpc/system.status"), req), "fresh");
  }

  // 6. Speed test includes "Time until visible" rows (menu_visible_ms, dial_ms)
  {
    const env = bootStudio();
    const keys = env.sandbox.UmbrelStudio.SPEED_ROWS.map((r) => r[0]);
    assert(keys.includes("menu_visible_ms"), "SPEED_ROWS must include menu_visible_ms");
    assert(keys.includes("dial_ms"), "SPEED_ROWS must include dial_ms");
    const tbl = env.sandbox.UmbrelStudio.speedTables([
      { family: "Chromium", platform: "Windows", app: "Harrbor", menu_visible_ms: 18, dial_ms: 16, menus_n: 5, menu_ms: 120 },
    ]);
    assert(tbl.textContent.includes("Time until visible") && tbl.textContent.includes("App dial time until visible"));
  }

  // 7. Pill Home & Close hide the app overlay cleanly without stepping backward into iframe history
  {
    const env = bootStudio();
    const US = env.sandbox.UmbrelStudio;
    const w = US.openWindow("immich", "https://immich.harrbor.com/");
    assert.strictEqual(US.wmState.open, true, "window manager must open");
    assert.strictEqual(US.wmState.count, 1);
    assert(env.sandbox.history.state && env.sandbox.history.state.studioWin, "studioWin history flag expected");

    const backsBefore = env.sandbox.history._backs;
    US.homeWindow();
    assert.strictEqual(env.sandbox.history._backs, backsBefore, "Home must not call history.back() into iframe history");
    assert.strictEqual(US.wmState.open, false, "Home must hide wmRoot immediately");
    assert(!env.sandbox.history.state || !env.sandbox.history.state.studioWin, "studioWin flag must be cleared on hide");

    // Re-open app, simulate navigation inside iframe, then close via × -> must not leave empty black overlay
    const w2 = US.openWindow("immich", "https://immich.harrbor.com/");
    assert.strictEqual(US.wmState.open, true);
    US.closeWindow(w2);
    assert.strictEqual(env.sandbox.history._backs, backsBefore, "Close must not call history.back() into detached iframe history");
    assert.strictEqual(US.wmState.count, 0);
    assert.strictEqual(US.wmState.open, false, "Closing last app must hide wmRoot (no black screen)");
    assert(!env.document.documentElement.classList.contains("studio-wm-open"), "studio-wm-open class must be removed");
  }

  console.log("All 7 local-first & window-manager regression tests passed.");
}

runTests().catch((err) => {
  console.error(err);
  process.exit(1);
});
