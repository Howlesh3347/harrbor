/* Server Kit edge Worker: answers a few things from the Cloudflare server nearest the visitor
 * (Karachi for Pakistan) instead of sending every request to the server in Germany.
 *
 * It only runs on the addresses the kit routes to it (see EDGE_ROUTES in cloudflare.py):
 *
 *   dashboard pages (/, /app-store, /settings, ...)
 *       The page is the same small file for every visitor and holds no personal data, so a copy is kept
 *       at the edge and handed out at once; every visit also fetches a fresh copy in the background, so the
 *       saved copy is never more than one visit old. Addresses with a ?query go straight to the server.
 *   /trpc/appStore.registry  (the App Store list, about 1 MB)
 *       Needs a login. Umbrel 2.0 accepts a login only as its token AND its login cookie together, so the
 *       Worker asks the server about exactly that pair (user.isLoggedIn, a 24-byte answer) and, if the server
 *       says yes, hands out its saved copy; that pair is then trusted for 15 minutes. Anyone else goes
 *       straight to the server, which checks them as usual. Logins are never stored: only a SHA-256
 *       fingerprint of the pair, for 15 minutes.
 *   /trpc/user.logout
 *       Passed to the server unchanged; the Worker forgets that login here.
 *   POST /__edge/clear  (signed in: the Umbrel login (token and cookie), checked with the server;
 *                        or header x-edge-key: CLEAR_KEY, if that optional setting is used)
 *       Retires the saved page and App Store list in every Cloudflare data centre; the Updates tab calls it
 *       after an update. (Saved copies sit in each data centre's own cache, so clearing works by bumping a
 *       "generation" number kept in Workers KV, which every data centre reads; old copies are simply ignored.)
 *
 * Saved copies use Cloudflare's Cache API and Workers KV, both free on every plan at this size.
 * Everything else, and anything unexpected (errors, odd responses), simply goes to the server.
 */
const VERSION = "2.38.0";
const TOKEN_TTL = 900;                       // seconds a server-accepted token is trusted here
const PAGE_MAX_AGE = 7 * 86400;              // a saved page older than this is not used (fetched fresh instead)
const CACHE_BASE = "https://edge-cache.server-kit.invalid/";   // not a real address: nobody can fetch these copies
const TOKEN_PREFIX = CACHE_BASE + "token/";
const PAGE_SKIP = /^\/(studio|trpc|api|assets|locales|fonts|favicon|figma-exports|manifest|__)/;

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const p = url.pathname;
    try {
      if (p === "/__edge/clear") return await clear(request, url, env);
      if (p === "/__edge/version") return json({ version: VERSION, generation: await generation(env) });
      if (p.startsWith("/trpc/")) return await trpc(request, url, env, ctx);
      if (isPage(request, url)) return await page(request, url, env, ctx);
    } catch (e) {
      // never let the Worker itself break the dashboard: hand the request to the server untouched
      if (request.bodyUsed) return new Response("Temporary problem, please retry", { status: 503 });
    }
    return fetch(request);
  },
};

/* ------------------------------------------------------------------ helpers */
function json(obj, status = 200, extra = {}) {
  return new Response(JSON.stringify(obj), {
    status, headers: Object.assign({ "content-type": "application/json", "cache-control": "no-store" }, extra),
  });
}

async function generation(env) {
  if (!env.EDGE_KV) return "0";
  return (await env.EDGE_KV.get("generation", { cacheTtl: 60 })) || "0";
}

async function keys(env) {
  const g = encodeURIComponent(await generation(env));
  return { page: CACHE_BASE + "page?g=" + g, registry: CACHE_BASE + "appStore.registry?g=" + g };
}

async function sha256(s) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

function bearer(request) {
  const h = request.headers.get("authorization") || "";
  const m = h.match(/^Bearer\s+(\S+)$/i);
  return m ? m[1] : "";
}

function login(request) {
  // what Umbrel checks: the token plus the cookies (Cloudflare's own cookies left out, they come and go)
  const tok = bearer(request);
  if (!tok) return null;
  const cookies = (request.headers.get("cookie") || "").split(";").map((c) => c.trim())
    .filter((c) => c && !/^(__cf|_cf|cf_)/i.test(c)).sort();
  return { tok, cookie: cookies.join("; "), id: tok + "\n" + cookies.join("; ") };
}

async function serverSaysYes(url, who) {
  const h = { authorization: "Bearer " + who.tok, accept: "application/json" };
  if (who.cookie) h.cookie = who.cookie;
  const check = await fetch(new Request(url.origin + "/trpc/user.isLoggedIn", { headers: h }));
  return check.ok && (await check.text()).includes('"data":true');
}

async function trustToken(tok, ctx) {
  if (!tok) return;
  try {
    const key = TOKEN_PREFIX + (await sha256(tok));
    const res = new Response("1", { headers: { "cache-control": "max-age=" + TOKEN_TTL } });
    ctx.waitUntil(caches.default.put(key, res).catch(() => {}));
  } catch (e) { /* the server still checks every request the edge does not answer */ }
}

async function forgetToken(tok, ctx) {
  if (!tok) return;
  try {
    ctx.waitUntil(caches.default.delete(TOKEN_PREFIX + (await sha256(tok))).catch(() => {}));
  } catch (e) { /* worst case the token stays known here for up to 15 minutes */ }
}

async function isTrusted(tok) {
  if (!tok) return false;
  return !!(await caches.default.match(TOKEN_PREFIX + (await sha256(tok))));
}

function stamp(res, key, maxAge) {
  // a copy of a server response that the Cache API will keep, with the time it was saved
  const h = new Headers(res.headers);
  h.delete("set-cookie");
  h.set("cache-control", "max-age=" + maxAge);
  h.set("x-edge-saved", String(Date.now()));
  return caches.default.put(key, new Response(res.body, { status: res.status, headers: h }));
}

function deliver(hit, how) {
  const h = new Headers(hit.headers);
  const saved = Number(h.get("x-edge-saved") || 0);
  h.delete("x-edge-saved");
  h.set("cache-control", "no-cache");          // browsers ask again next time (Studio's own copy handles speed there)
  h.set("x-edge", how + (saved ? "; age=" + Math.round((Date.now() - saved) / 1000) : ""));
  return new Response(hit.body, { status: hit.status, headers: h });
}

/* ------------------------------------------------------------------ dashboard page */
function isPage(request, url) {
  if (request.method !== "GET" || url.search) return false;
  if (PAGE_SKIP.test(url.pathname) || /\.[a-z0-9]{1,8}$/i.test(url.pathname)) return false;
  const accept = request.headers.get("accept") || "";
  return accept.includes("text/html");
}

async function freshPage(url) {
  // ask the server for the page without browser hints, so the saved copy is the plain page
  const res = await fetch(new Request(url.origin + "/", { headers: { accept: "*/*", "user-agent": "server-kit-edge/" + VERSION } }));
  const ct = res.headers.get("content-type") || "";
  if (res.status !== 200 || !ct.includes("text/html") || res.headers.has("set-cookie")) return null;
  return res;
}

async function page(request, url, env, ctx) {
  const PAGE_KEY = (await keys(env)).page;
  const hit = await caches.default.match(PAGE_KEY);
  const age = hit ? Date.now() - Number(hit.headers.get("x-edge-saved") || 0) : Infinity;
  const refresh = (async () => {
    const res = await freshPage(url);
    if (res) await stamp(res, PAGE_KEY, PAGE_MAX_AGE);
  })().catch(() => {});
  if (hit && age < PAGE_MAX_AGE * 1000) {
    ctx.waitUntil(refresh);
    return deliver(hit, "page");
  }
  // nothing saved yet (or very old): the visitor waits for the server, and the answer is saved
  const res = await fetch(request);
  const ct = res.headers.get("content-type") || "";
  if (res.status === 200 && ct.includes("text/html") && !res.headers.has("set-cookie")) ctx.waitUntil(refresh);
  return res;
}

/* ------------------------------------------------------------------ App Store list and logins */
function procs(url) {
  return decodeURIComponent(url.pathname.slice("/trpc/".length)).split(",");
}

async function trpc(request, url, env, ctx) {
  const names = procs(url);
  const who = login(request);

  if (names.length === 1 && names[0] === "appStore.registry" && request.method === "GET" && !url.search && who) {
    return registry(request, url, who, (await keys(env)).registry, ctx);
  }

  const res = await fetch(request);
  if (who && names.some((n) => n === "user.logout")) await forgetToken(who.id, ctx);
  return res;
}

async function registry(request, url, who, REGISTRY_KEY, ctx) {
  const tok = who.id;                        // the login: token and cookie together
  const [hit, trusted] = await Promise.all([caches.default.match(REGISTRY_KEY), isTrusted(tok)]);
  const refresh = () => fetch(request).then(async (res) => {
    if (res.status === 200 && (res.headers.get("content-type") || "").includes("json")) {
      await trustToken(tok, ctx);
      await stamp(res, REGISTRY_KEY, 30 * 86400);
    }
  }).catch(() => {});

  if (hit && trusted) {
    ctx.waitUntil(refresh());                // keep the saved list current
    return deliver(hit, "registry");
  }
  if (hit) {
    // an unfamiliar login: let the server judge it (a quick yes/no), then hand out the saved list
    if (await serverSaysYes(url, who)) {
      await trustToken(tok, ctx);
      ctx.waitUntil(refresh());
      return deliver(hit, "registry; checked");
    }
    return fetch(request);                   // the server answers (401) exactly as it would without the Worker
  }
  // nothing saved yet: the server answers, and a good answer is saved for next time
  const res = await fetch(request);
  if (res.status === 200 && (res.headers.get("content-type") || "").includes("json")) {
    const [a, b] = res.body.tee();
    const keep = new Response(b, res);
    ctx.waitUntil((async () => { await trustToken(tok, ctx); await stamp(keep, REGISTRY_KEY, 30 * 86400); })().catch(() => {}));
    return new Response(a, res);
  }
  return res;
}

/* ------------------------------------------------------------------ clearing */
async function mayChange(request, url, env) {
  const key = request.headers.get("x-edge-key") || "";
  if (env.CLEAR_KEY && key.length === env.CLEAR_KEY.length && key === env.CLEAR_KEY) return true;
  const who = login(request);
  // a signed-in Umbrel user: the server confirms the login (never the edge's 15-minute memory)
  return !!who && await serverSaysYes(url, who);
}

async function clear(request, url, env) {
  if (request.method !== "POST") return json({ ok: false }, 405);
  if (!(await mayChange(request, url, env))) return json({ ok: false }, 403);
  if (!env.EDGE_KV) return json({ ok: false, error: "no EDGE_KV binding" }, 500);
  const g = String(Date.now());
  await env.EDGE_KV.put("generation", g);
  return json({ ok: true, generation: g, note: "every data centre stops using its old copies within about a minute" });
}
