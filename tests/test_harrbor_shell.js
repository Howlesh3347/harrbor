#!/usr/bin/env node
"use strict";

/**
 * Tests for Chromium Harrbor bundle resolution (windows-chromium/bundle.js) and shell wiring.
 * Zero external dependencies.
 */
const assert = require("assert");
const fs = require("fs");
const os = require("os");
const path = require("path");

const KIT = process.env.KIT_ROOT || path.resolve(__dirname, "..");
const bundleMod = require(path.join(KIT, "harrbor", "windows-chromium", "bundle.js"));

function makeFakeBundle(root) {
  fs.mkdirSync(path.join(root, "f"), { recursive: true });
  const hashes = {
    dashFb: "1111111111111111",
    studioJs: "2222222222222222",
    dashImm: "3333333333333333",
    immFb: "4444444444444444",
    immChunk: "5555555555555555",
    fotoJs: "6666666666666666",
  };
  Object.values(hashes).forEach((h) => fs.writeFileSync(path.join(root, "f", h), "blob:" + h));
  const idx = {
    v: 1,
    built: 1796900000,
    dash: "harrbor.com",
    studio_v: "f32bce4e77",
    key: "k0",
    hosts: { immich: "immich", "howlesh-foto-scale": "howlesh-foto-scale" },
    files: {
      "dash/": { h: hashes.dashFb, t: "text/html; charset=utf-8", s: 10, fb: 1 },
      "dash/studio/studio.js": { h: hashes.studioJs, t: "text/javascript", s: 10, sv: 1 },
      "dash/assets/index-Ab12Cd34.js": { h: hashes.dashImm, t: "text/javascript", s: 10, i: 1 },
      "immich/": { h: hashes.immFb, t: "text/html; charset=utf-8", s: 10, fb: 1 },
      "immich/_app/immutable/app.js": { h: hashes.immChunk, t: "text/javascript", s: 10, i: 1 },
      "howlesh-foto-scale/static/app.js": { h: hashes.fotoJs, t: "text/javascript", s: 10 },
    },
  };
  fs.writeFileSync(path.join(root, "bundle.json"), JSON.stringify(idx));
  return hashes;
}

function run() {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "hb-shell-"));
  try {
    assert.strictEqual(bundleMod.load(path.join(tmp, "missing")), null);
    const h = makeFakeBundle(tmp);
    const idx = bundleMod.load(tmp);
    assert(idx && idx.v === 1);

    // kindOf mapping
    assert.strictEqual(bundleMod.kindOf("harrbor.com", idx), "dash");
    assert.strictEqual(bundleMod.kindOf("immich.harrbor.com", idx), "immich");
    assert.strictEqual(bundleMod.kindOf("howlesh-foto-scale.harrbor.com", idx), "howlesh-foto-scale");
    assert.strictEqual(bundleMod.kindOf("urbanscape.space", idx), null);
    assert.strictEqual(bundleMod.kindOf("sub.immich.harrbor.com", idx), null);

    // Immutable hit regardless of live manifest or query string
    const liveMismatch = { files: { "howlesh-foto-scale/static/app.js": { h: "deadbeefdeadbeef" } } };
    const hitImm = bundleMod.resolve(idx, "https://immich.harrbor.com/_app/immutable/app.js?cache=1", liveMismatch, {});
    assert(hitImm && hitImm.file.endsWith(h.immChunk) && hitImm.immutable === true && !hitImm.fb);

    // Studio versioned sv entry requires matching ?v=
    assert.strictEqual(bundleMod.resolve(idx, "https://harrbor.com/studio/studio.js", null, {}), null);
    assert.strictEqual(bundleMod.resolve(idx, "https://harrbor.com/studio/studio.js?v=oldhash", null, {}), null);
    const hitSv = bundleMod.resolve(idx, "https://harrbor.com/studio/studio.js?v=f32bce4e77", liveMismatch, {});
    assert(hitSv && hitSv.file.endsWith(h.studioJs) && hitSv.immutable === true);

    // Mutable entry: served when live manifest not loaded (local-first) or hash matches; skipped on mismatch
    const hitMutNoLive = bundleMod.resolve(idx, "https://howlesh-foto-scale.harrbor.com/static/app.js", null, {});
    assert(hitMutNoLive && hitMutNoLive.file.endsWith(h.fotoJs) && hitMutNoLive.immutable === false);
    const hitMutMatch = bundleMod.resolve(idx, "https://howlesh-foto-scale.harrbor.com/static/app.js",
      { files: { "howlesh-foto-scale/static/app.js": { h: h.fotoJs } } }, {});
    assert(hitMutMatch && hitMutMatch.file.endsWith(h.fotoJs));
    assert.strictEqual(bundleMod.resolve(idx, "https://howlesh-foto-scale.harrbor.com/static/app.js", liveMismatch, {}), null);

    // fb entry only when offline + navigation (also handles extensionless SPA deep links when offline)
    assert.strictEqual(bundleMod.resolve(idx, "https://immich.harrbor.com/", null, { offline: false, navigation: true }), null);
    assert.strictEqual(bundleMod.resolve(idx, "https://immich.harrbor.com/", null, { offline: true, navigation: false }), null);
    const hitFb = bundleMod.resolve(idx, "https://immich.harrbor.com/", null, { offline: true, navigation: true });
    assert(hitFb && hitFb.file.endsWith(h.immFb) && hitFb.fb === true);
    const hitDeepFb = bundleMod.resolve(idx, "https://immich.harrbor.com/photos/123", null, { offline: true, navigation: true });
    assert(hitDeepFb && hitDeepFb.file.endsWith(h.immFb) && hitDeepFb.fb === true);
    const hitErrFb = bundleMod.resolve(idx, "https://harrbor.com/settings", null, { navigation: true, fallbackOnly: true });
    assert(hitErrFb && hitErrFb.file.endsWith(h.dashFb) && hitErrFb.fb === true);

    // Foreign host & non-navigation extension check
    assert.strictEqual(bundleMod.resolve(idx, "https://example.com/_app/immutable/app.js", null, { offline: true, navigation: true }), null);
    assert.strictEqual(bundleMod.isNavigation({ method: "GET", url: "https://harrbor.com/settings", headers: { accept: "text/html" } }), true);
    assert.strictEqual(bundleMod.isNavigation({ method: "POST", url: "https://harrbor.com/settings", headers: { accept: "text/html" } }), false);
    assert.strictEqual(bundleMod.isNavigation({ method: "GET", url: "https://harrbor.com/assets/a.js", headers: { accept: "text/html" } }), false);

    // Static wiring checks on shells, build.sh, and studio.js
    const mainJs = fs.readFileSync(path.join(KIT, "harrbor", "windows-chromium", "main.js"), "utf8");
    for (const tok of ['protocol.handle("https"', "net.fetch", "bypassCustomProtocolHandlers", "no-bundle.txt", "HarrborBundle/"]) {
      assert(mainJs.includes(tok), "main.js missing " + tok);
    }
    const mainJava = fs.readFileSync(path.join(KIT, "harrbor", "android-chromium", "MainActivity.java"), "utf8");
    const bundleJava = fs.readFileSync(path.join(KIT, "harrbor", "android-chromium", "Bundle.java"), "utf8");
    for (const tok of ["shouldInterceptRequest", "ServiceWorkerClient", "HarrborBundle/"]) {
      assert(mainJava.includes(tok), "MainActivity.java missing " + tok);
    }
    for (const tok of ["intercept(", "ConnectivityManager", "bundle/bundle.json", "bundle/f/"]) {
      assert(bundleJava.includes(tok), "Bundle.java missing " + tok);
    }
    const buildSh = fs.readFileSync(path.join(KIT, "harrbor", "build.sh"), "utf8");
    for (const tok of ["/work/bundle", "bundle.js", "Bundle.java"]) {
      assert(buildSh.includes(tok), "build.sh missing " + tok);
    }
    const studioJs = fs.readFileSync(path.join(KIT, "umbrel-studio", "static", "studio.js"), "utf8");
    assert(studioJs.includes("HarrborBundle\\/"), "studio.js missing HarrborBundle prefetch guard");
    assert(!studioJs.includes("Server rebuild kit"), "studio.js still contains legacy Server rebuild kit");
    assert(!studioJs.includes('"/installers"'), "studio.js still calls /installers");
    assert(studioJs.includes("Harrbor Setup for Windows"), "studio.js missing Harrbor Setup for Windows");
    assert(studioJs.includes('"/setup-exe"'), "studio.js missing /setup-exe");
    const serverPy = fs.readFileSync(path.join(KIT, "umbrel-studio", "server.py"), "utf8");
    assert(!serverPy.includes("/studio/api/installers"), "server.py still exposes /studio/api/installers");
    assert(serverPy.includes("/studio/api/setup-exe"), "server.py missing /studio/api/setup-exe");

    console.log("All Harrbor bundle shell tests passed.");
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
}

run();
