/* Umbrel Studio service worker: keeps a copy of the dashboard on this device so it opens instantly.
 *
 *   the dashboard page      shown from the saved copy at once, refreshed in the background
 *                           (Studio offers a reload when Umbrel itself was updated)
 *   /assets/*               Umbrel's code files: their names change with every version, so saved for good
 *   Studio's own files      shown from the saved copy, refreshed in the background
 *   wallpapers (/studio/media/*)   saved for good (each upload gets a new name)
 *   fonts, translations, icons, the App Store list   shown from the saved copy, refreshed in the background
 *
 * The page is refreshed straight from the server (past Cloudflare's own saved copy, which answers new devices),
 * so this device notices a new dashboard or Studio at once; Studio's Reload button refreshes it before reloading.
 *
 * Inside the Harrbor app (its engine says "Harrbor/" in its user agent) the copy has no size cap, and Studio asks
 * it to download every file of Umbrel's dashboard code ahead of time ("harrbor-prefetch"), so no screen waits.
 *
 * "Are you signed in?" (user.isLoggedIn, kit 2.15): the dashboard asks this before it draws anything. A "yes"
 * for this device's login is saved (as a fingerprint of the login, never the login itself) and answered at once
 * for up to 7 days, while the real answer is fetched alongside; if that says no (signed out, login expired),
 * the saved yes is dropped and the page reloads to the login screen. Signing out drops it too.
 *
 * Everything else (logins, settings, files, app data) always goes to the server.
 * Opening the dashboard with ?studio=off skips the copy (and Studio removes this worker).
 */
var VERSION = "2.38.1";
var CACHE = "umbrel-studio-v1";
var HARRBOR = /Harrbor\//.test((self.navigator && self.navigator.userAgent) || "");
var MAX_ASSETS = HARRBOR ? 50000 : 400;
var prefetching = false;
var saving = {};      // url -> the copy being saved right now, so a second request waits for it instead of downloading again

self.addEventListener("install", function () { self.skipWaiting(); });
self.addEventListener("activate", function (e) {
  e.waitUntil(caches.keys().then(function (names) {
    return Promise.all(names.filter(function (n) { return n.indexOf("umbrel-studio-") === 0 && n !== CACHE; })
      .map(function (n) { return caches.delete(n); }));
  }).then(function () { return self.clients.claim(); }));
});

self.addEventListener("message", function (e) {
  var d = e.data || {};
  if (d.type === "studio-sw-clear") {
    e.waitUntil(caches.delete(CACHE).then(function () { if (e.source) e.source.postMessage({ type: "studio-sw-cleared" }); }));
  } else if (d.type === "studio-sw-refresh") {
    // Studio's Reload button: save the newest page first, so the reload shows it
    e.waitUntil(freshPage().then(function (res) {
      if (!okToKeep(res)) return;
      return caches.open(CACHE).then(function (cache) { return cache.put(new Request(self.location.origin + "/"), res); });
    }).catch(function () {}).then(function () { if (e.source) e.source.postMessage({ type: "studio-sw-refreshed" }); }));
  } else if (d.type === "harrbor-prefetch" && Array.isArray(d.files)) {
    e.waitUntil(prefetch(d.files));
  } else if (d.type === "studio-sw-version" && e.source) {
    e.source.postMessage({ type: "studio-sw-version", version: VERSION });
  }
});

function isPage(url, req) {
  if (req.mode !== "navigate") return false;
  if (url.searchParams.get("studio") === "off") return false;
  var p = url.pathname;
  if (/^\/(studio|trpc|api|__studio|manifest)/.test(p)) return false;
  if (/\.[a-z0-9]{1,8}$/i.test(p)) return false;     // a file, not a dashboard page
  return true;
}

function kind(url, req) {
  if (url.origin !== self.location.origin || req.method !== "GET") return null;
  var p = url.pathname;
  if (isPage(url, req)) return "page";
  if (req.mode === "navigate") return null;
  if (p.indexOf("/assets/") === 0) return "forever";
  if (p.indexOf("/generated-tabler-icons/") === 0) return "forever";
  if (p.indexOf("/studio/media/") === 0) return "forever";
  if (p.indexOf("/studio/api/app-icon/") === 0) return "fresh";
  if (p === "/studio/studio.js" || p === "/studio/studio.css") return "fresh";
  if (/^\/(locales|fonts|favicon|figma-exports)\//.test(p)) return "fresh";
  if (p === "/trpc/appStore.registry" || p === "/trpc/system.status") return "fresh";
  return null;
}

// the dashboard page, straight from the server: an address with a ?query is never answered from Cloudflare's copy
function freshPage() {
  return fetch(new Request(self.location.origin + "/?studio-sw=" + Date.now().toString(36), { credentials: "same-origin", cache: "no-store" }));
}

function okToKeep(res) { return res && res.ok && res.type === "basic"; }

function trim(cache) {
  return cache.keys().then(function (keys) {
    var assets = keys.filter(function (k) { return new URL(k.url).pathname.indexOf("/assets/") === 0; });
    var extra = assets.length - MAX_ASSETS;
    return Promise.all(assets.slice(0, extra > 0 ? extra : 0).map(function (k) { return cache.delete(k); }));
  });
}

// Harrbor: download the files this device does not have yet, three at a time, telling the page how far it got
function prefetch(files) {
  if (prefetching) return Promise.resolve();
  prefetching = true;
  return caches.open(CACHE).then(function (cache) {
    return cache.keys().then(function (keys) {
      var have = {};
      keys.forEach(function (k) { have[new URL(k.url).pathname] = true; });
      var todo = files.filter(function (f) { return typeof f === "string" && f.charAt(0) === "/" && !have[f] && f.indexOf("/studio/studio.") !== 0; });
      var total = todo.length, done = 0, failed = 0;
      function one() {
        var f = todo.shift();
        if (!f) return Promise.resolve();
        var req = new Request(self.location.origin + f, { credentials: "same-origin" });
        return fetch(req).then(function (res) {
          if (okToKeep(res)) return cache.put(req, res);
          failed++;
        }).catch(function () { failed++; }).then(function () {
          done++;
          if (done % 25 === 0 || done === total) tellPages({ type: "harrbor-prefetch", done: done, total: total, failed: failed });
          return one();
        });
      }
      if (!total) return tellPages({ type: "harrbor-prefetch", done: 0, total: 0, failed: 0 });
      return Promise.all([one(), one(), one()]);
    });
  }).catch(function () {}).then(function () { prefetching = false; });
}

function tellPages(msg) {
  return self.clients.matchAll({ type: "window" }).then(function (list) {
    list.forEach(function (c) { c.postMessage(msg); });
  });
}

// ---- "are you signed in?" answered from this device (see the top)
var LOGIN_DAYS = 7;
function loginKey(auth) {
  var data = new TextEncoder().encode("studio-login:" + auth);
  return crypto.subtle.digest("SHA-256", data).then(function (h) {
    var hex = Array.prototype.map.call(new Uint8Array(h), function (b) { return ("0" + b.toString(16)).slice(-2); }).join("");
    return new Request(self.location.origin + "/__studio-sw/login/" + hex);
  });
}
function forgetLogins() {
  return caches.open(CACHE).then(function (cache) {
    return cache.keys().then(function (keys) {
      return Promise.all(keys.filter(function (k) { return new URL(k.url).pathname.indexOf("/__studio-sw/login/") === 0; })
        .map(function (k) { return cache.delete(k); }));
    });
  });
}
function saysYes(text) {
  try { var d = JSON.parse(text).result.data; return d === true || (d && d.json === true); } catch (e) { return false; }
}
function loginAnswer(e, req) {
  var auth = req.headers.get("Authorization") || "";
  if (!/^Bearer \S{20,}/.test(auth) || !self.crypto || !crypto.subtle) return null;
  return caches.open(CACHE).then(function (cache) {
    return loginKey(auth).then(function (key) {
      var check = fetch(req).then(function (res) {
        if (!res.ok) return { res: res, yes: false, sure: false };
        return res.clone().text().then(function (t) { return { res: res, yes: saysYes(t), sure: true, text: t }; });
      });
      var settle = check.then(function (c) {
        if (c.yes) return cache.put(key, new Response(c.text, { headers: { "Content-Type": "application/json", "X-Studio-Saved": String(Date.now()) } })).then(function () { return false; });
        if (c.sure) return cache.delete(key);     // a definite "no": forget the saved yes (true = there was one)
        return false;
      });
      return cache.match(key).then(function (hit) {
        var at = hit ? +(hit.headers.get("X-Studio-Saved") || 0) : 0;
        if (hit && Date.now() - at < LOGIN_DAYS * 86400000) {
          e.waitUntil(settle.then(function (dropped) { if (dropped) return tellPages({ type: "studio-sw-loggedout" }); }).catch(function () {}));
          return hit;
        }
        e.waitUntil(settle.catch(function () {}));
        return check.then(function (c) {
          if (hit && !c.sure && c.res && c.res.status >= 500) return hit;
          return c.res;
        }).catch(function (err) {
          if (hit) return hit;
          throw err;
        });
      });
    });
  }).catch(function () { return fetch(req); });
}

self.addEventListener("fetch", function (e) {
  var req = e.request, url = new URL(req.url);
  if (url.origin === self.location.origin && url.pathname.indexOf("/trpc/") === 0 && /(^|,)user\.logout(,|$)/.test(url.pathname.slice(6))) {
    e.waitUntil(forgetLogins().catch(function () {}));     // signing out: the saved "yes" goes too
    return;
  }
  if (url.origin === self.location.origin && req.method === "GET" && url.pathname === "/trpc/user.isLoggedIn" && !url.search) {
    var a = loginAnswer(e, req);
    if (a) e.respondWith(a);
    return;
  }
  var k = kind(url, req);
  if (!k) return;                                       // straight to the server

  if (k === "forever") {
    e.respondWith(caches.open(CACHE).then(function (cache) {
      return cache.match(req).then(function (hit) {
        if (hit) return hit;
        if (saving[req.url]) return saving[req.url].then(function () { return cache.match(req); }).then(function (h) { return h || fetch(req); });
        return fetch(req).then(function (res) {
          if (okToKeep(res)) {
            var done = saving[req.url] = cache.put(req, res.clone()).then(function () { return trim(cache); })
              .catch(function () {}).then(function () { delete saving[req.url]; });
            e.waitUntil(done);
          }
          return res;
        });
      });
    }));
    return;
  }

  // "page" and "fresh": answer from the saved copy, then refresh it
  var key = k === "page" ? new Request(self.location.origin + "/") : req;
  // Studio's own files carry ?v=<fingerprint>: a saved copy of that exact version never needs asking about again
  var pinned = (url.pathname === "/studio/studio.js" || url.pathname === "/studio/studio.css") && url.searchParams.get("v");
  e.respondWith(caches.open(CACHE).then(function (cache) {
    return cache.match(key).then(function (hit) {
      if (pinned && hit) return hit;
      var before = (k === "page" && hit) ? hit.clone() : null;   // the page reads `hit` itself; compare against a copy
      var update = (k === "page" ? freshPage() : fetch(req))
        .then(function (res) {
          if (!okToKeep(res)) return res;
          var forCache = res.clone();
          var job = before
            ? Promise.all([before.text(), res.clone().text()]).then(function (t) {
                return cache.put(key, forCache).then(function () {
                  if (t[0] !== t[1]) return tellPages({ type: "studio-sw-updated" });
                });
              })
            : cache.put(key, forCache);
          if (url.pathname === "/studio/studio.js" || url.pathname === "/studio/studio.css") {
            // Studio's files come with ?v=<version>: drop the copies of older versions
            job = job.then(function () { return cache.keys(); }).then(function (keys) {
              return Promise.all(keys.filter(function (r) { var u = new URL(r.url); return u.pathname === url.pathname && r.url !== req.url; })
                .map(function (r) { return cache.delete(r); }));
            });
          }
          e.waitUntil(job.catch(function () {}));
          return res;
        });
      if (hit) {
        e.waitUntil(update.catch(function () {}));
        return hit;
      }
      return update.catch(function () {
        return new Response(JSON.stringify({ error: "Offline and not yet cached" }), { status: 503, headers: { "Content-Type": "application/json" } });
      });
    });
  }));
});
