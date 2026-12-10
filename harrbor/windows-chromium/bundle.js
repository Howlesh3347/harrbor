// Kit 2.35: resolve dashboard, Studio, Immich, and Foto Scale requests from the built-in bundle.
"use strict";
const fs = require("fs");
const path = require("path");

function load(dir) {
  try {
    if (!dir) return null;
    const raw = fs.readFileSync(path.join(dir, "bundle.json"), "utf8");
    const idx = JSON.parse(raw);
    if (!idx || idx.v !== 1 || !idx.files || typeof idx.files !== "object") return null;
    idx._dir = dir;
    return idx;
  } catch (e) {
    return null;
  }
}

function kindOf(host, idx, dashHost) {
  if (!host || !idx) return null;
  const h = String(host).toLowerCase();
  const dash = String(dashHost || idx.dash || "").toLowerCase();
  if (!dash) return null;
  if (h === dash) return "dash";
  if (h.endsWith("." + dash)) {
    const sub = h.slice(0, -(dash.length + 1));
    if (!sub || sub.includes(".")) return null;
    return (idx.hosts && idx.hosts[sub]) || null;
  }
  return null;
}

function headerGet(headers, name) {
  if (!headers) return "";
  if (typeof headers.get === "function") return String(headers.get(name) || "");
  const want = name.toLowerCase();
  for (const k of Object.keys(headers)) {
    if (k.toLowerCase() === want) return String(headers[k] || "");
  }
  return "";
}

function isNavigation(req) {
  if (!req) return false;
  if (String(req.method || "GET").toUpperCase() !== "GET") return false;
  let pathname = "/";
  try { pathname = new URL(req.url).pathname || "/"; } catch (e) { return false; }
  const tail = pathname.split("/").pop() || "";
  if (tail && tail.includes(".")) return false;
  if (req.mode === "navigate") return true;
  const acc = headerGet(req.headers, "accept").toLowerCase();
  return acc.includes("text/html");
}

function makeHit(idx, key, entry, isFb) {
  if (!entry || !/^[0-9a-f]{16}$/i.test(String(entry.h || ""))) return null;
  return {
    key,
    file: path.join(idx._dir, "f", entry.h),
    type: entry.t || "application/octet-stream",
    immutable: !isFb && Boolean(entry.i || entry.sv),
    fb: Boolean(isFb),
  };
}

function resolve(idx, urlString, live, opts) {
  if (!idx || !idx._dir || !idx.files) return null;
  opts = opts || {};
  let u;
  try { u = new URL(urlString); } catch (e) { return null; }
  if (u.protocol !== "https:" && u.protocol !== "http:") return null;
  const kind = kindOf(u.hostname, idx, opts.dashHost);
  if (!kind) return null;
  const rel = (u.pathname || "/").replace(/^\/+/, "");
  const key = kind + "/" + rel;
  const offline = Boolean(opts.offline);
  const nav = Boolean(opts.navigation);

  if (opts.fallbackOnly) {
    if (!nav) return null;
    const fb = idx.files[kind + "/"];
    return fb && fb.fb ? makeHit(idx, kind + "/", fb, true) : null;
  }

  const entry = idx.files[key];
  if (!entry) {
    if (offline && nav) {
      const fb = idx.files[kind + "/"];
      return fb && fb.fb ? makeHit(idx, kind + "/", fb, true) : null;
    }
    return null;
  }

  if (entry.fb) {
    return (offline && nav) ? makeHit(idx, key, entry, true) : null;
  }
  if (entry.sv) {
    const qv = u.searchParams.get("v") || "";
    if (!qv || !idx.studio_v || qv !== idx.studio_v) return null;
    return makeHit(idx, key, entry, false);
  }
  if (entry.i) {
    return makeHit(idx, key, entry, false);
  }
  if (live && live.files && typeof live.files === "object") {
    const le = live.files[key];
    if (!le || le.h !== entry.h) return null;
  }
  return makeHit(idx, key, entry, false);
}

module.exports = { load, kindOf, isNavigation, resolve };
