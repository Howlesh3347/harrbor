/* Harrbor Studio — Immich Extras
   1) Gigapixel Cloud Upscale button & modal (single photo viewer + multi-select toolbar)
   2) Original-resolution Stack Comparison Slider (before/after split with synchronized zoom/pan) */
(function () {
  "use strict";
  if (window.__harrborImmichExtras) return;
  window.__harrborImmichExtras = 1;

  var UUID_RE = /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i;
  var PHOTO_URL_RE = /\/(?:photos|assets)\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})(?:$|[/?#])/i;

  var state = {
    currentAssetId: null,
    currentAsset: null,
    stackAssets: [],
    modelsCache: null,
    pollTimer: null,
    queueExpanded: false,
    lastJobs: [],
    lastWorkerOnline: false
  };

  function apiJson(url, opts) {
    return fetch(url, Object.assign({ credentials: "include" }, opts || {})).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (j) {
        if (!r.ok) throw new Error(j.error || j.message || ("HTTP " + r.status));
        return j;
      });
    });
  }

  function el(tag, attrs, kids) {
    var e = document.createElement(tag);
    Object.keys(attrs || {}).forEach(function (k) {
      if (k === "text") e.textContent = attrs[k];
      else if (k === "class") e.className = attrs[k];
      else if (k.slice(0, 2) === "on") e.addEventListener(k.slice(2), attrs[k]);
      else e.setAttribute(k, attrs[k]);
    });
    (kids || []).forEach(function (c) {
      if (c) e.appendChild(typeof c === "string" ? document.createTextNode(c) : c);
    });
    return e;
  }

  function svgIcon(pathD) {
    var s = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    s.setAttribute("viewBox", "0 0 24 24");
    s.setAttribute("fill", "none");
    s.setAttribute("stroke", "currentColor");
    s.setAttribute("stroke-width", "2");
    s.setAttribute("stroke-linecap", "round");
    s.setAttribute("stroke-linejoin", "round");
    var p = document.createElementNS("http://www.w3.org/2000/svg", "path");
    p.setAttribute("d", pathD);
    s.appendChild(p);
    return s;
  }

  function fmtBytes(n) {
    n = Number(n || 0);
    if (!n) return "";
    if (n >= 1024 * 1024) return (n / (1024 * 1024)).toFixed(1) + " MB";
    if (n >= 1024) return Math.round(n / 1024) + " KB";
    return n + " B";
  }

  function fmtAssetDims(a) {
    if (!a) return "";
    var ex = a.exifInfo || {};
    var w = ex.exifImageWidth || a.width || 0;
    var h = ex.exifImageHeight || a.height || 0;
    var sz = fmtBytes(ex.fileSizeInByte || 0);
    var parts = [];
    if (w && h) parts.push(w + "×" + h);
    if (sz) parts.push(sz);
    return parts.join(" · ");
  }

  function currentViewerAssetId() {
    var m = PHOTO_URL_RE.exec(location.pathname || "");
    if (m) return m[1];
    try {
      var sp = new URLSearchParams(location.search || "");
      var qp = sp.get("assetId") || sp.get("photoId");
      if (qp && UUID_RE.test(qp)) return UUID_RE.exec(qp)[0];
    } catch (e) {}
    var viewer = document.getElementById("immich-asset-viewer");
    if (viewer) {
      var direct = viewer.getAttribute("data-asset-id") || "";
      if (UUID_RE.test(direct)) return UUID_RE.exec(direct)[0];
      var node = viewer.querySelector('[data-asset-id], img[src*="/assets/"], video[src*="/assets/"]');
      if (node) {
        var raw = node.getAttribute("data-asset-id") || node.getAttribute("src") || "";
        var dm = UUID_RE.exec(raw);
        if (dm) return dm[0];
      }
    }
    return null;
  }

  function selectedGridAssetIds() {
    var ids = {}, out = [];
    function add(val) {
      if (!val) return;
      var m = UUID_RE.exec(val);
      if (m && !ids[m[0]]) { ids[m[0]] = 1; out.push(m[0]); }
    }
    var boxes = document.querySelectorAll('input[type="checkbox"]:checked, [role="checkbox"][aria-checked="true"], button[aria-checked="true"]');
    for (var i = 0; i < boxes.length; i++) {
      var b = boxes[i];
      if (b.closest("#hb-modal-root") || b.closest("#hb-cmp-overlay")) continue;
      var node = b.closest("[data-asset-id], article, a, [role='listitem'], [class*='thumbnail']") || b.parentElement;
      for (var step = 0; step < 5 && node; step++) {
        if (node.getAttribute && node.getAttribute("data-asset-id")) { add(node.getAttribute("data-asset-id")); break; }
        var link = node.matches && node.matches('a[href*="/photos/"]') ? node : (node.querySelector && node.querySelector('a[href*="/photos/"]'));
        if (link) { add(link.getAttribute("href")); break; }
        var img = node.querySelector && node.querySelector('img[src*="/assets/"]');
        if (img) { add(img.getAttribute("src")); break; }
        node = node.parentElement;
      }
    }
    return out;
  }

  // ---- Stack detection ----
  function resolveStackAssets(asset) {
    if (!asset || !asset.stack) return Promise.resolve([]);
    var st = asset.stack;
    var list = Array.isArray(st.assets) ? st.assets.slice() : [];
    if (list.length >= 2) {
      return Promise.resolve(list);
    }
    if (st.id) {
      return apiJson("/api/stacks/" + encodeURIComponent(st.id)).then(function (full) {
        return Array.isArray(full.assets) ? full.assets : list;
      }).catch(function () { return list; });
    }
    return Promise.resolve(list);
  }

  // ---- Docks (Viewer Toolbar + Menu Injection + Multi-Select) ----
  function makeViewerButtons(vid, compact) {
    var btns = [];
    var sm = compact ? " hb-immich-btn-sm" : "";
    if (state.stackAssets.length >= 2) {
      btns.push(el("button", {
        type: "button",
        class: "hb-immich-btn" + sm,
        "data-testid": "hb-compare-btn",
        title: "Compare images in stack (original resolution)",
        onclick: function (e) { e.stopPropagation(); openCompare(state.stackAssets, vid); }
      }, [svgIcon("M12 3v18M4 6h5a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2zm11 0h5a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2h-5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2z"), el("span", { text: "Compare" })]));
    }
    btns.push(el("button", {
      type: "button",
      class: "hb-immich-btn" + sm,
      "data-testid": "hb-compress-btn",
      title: "Compress and convert to WebP on server (reduces file size)",
      onclick: function (e) { e.stopPropagation(); openCompressModal([vid]); }
    }, [svgIcon("M4 14v6h6M20 10V4h-6M4 20l6-6M20 4l-6 6"), el("span", { text: "Compress WebP" })]));
    btns.push(el("button", {
      type: "button",
      class: "hb-immich-btn hb-immich-btn-primary" + sm,
      "data-testid": "hb-upscale-btn",
      title: "Queue for Topaz Gigapixel Cloud Upscale",
      onclick: function (e) { e.stopPropagation(); openUpscaleModal([vid]); }
    }, [svgIcon("M12 3l1.9 5.8L20 10.7l-5.1 3.6L16.8 20 12 16.5 7.2 20l1.9-5.7L4 10.7l6.1-1.9z"), el("span", { text: "Upscale" })]));
    return btns;
  }

  function injectViewerMenu(vid) {
    if (!vid) return;
    var candidates = document.querySelectorAll('[role="menu"], ul, [role="dialog"], div');
    for (var i = 0; i < candidates.length; i++) {
      var box = candidates[i];
      if (!box || box.id === "hb-modal-root" || box.closest("#hb-modal-root") || box.closest("#hb-cmp-overlay")) continue;
      if (box.children.length < 4 || box.children.length > 25) continue;
      var txt = (box.textContent || "");
      if (!/Refresh thumbnails|Move to locked folder|Upload and create stack/i.test(txt)) continue;
      if (!/Download|Slideshow|Archive/i.test(txt)) continue;
      if (box.querySelector('[data-hb-menu="1"]')) continue;
      box.appendChild(el("div", { class: "hb-menu-divider", "data-hb-menu": "1" }));
      box.appendChild(el("button", {
        type: "button",
        class: "hb-menu-item hb-menu-item-accent",
        "data-hb-menu": "1",
        "data-testid": "hb-menu-upscale",
        onclick: function (e) { e.stopPropagation(); openUpscaleModal([vid]); }
      }, [el("span", { text: "Upscale with Gigapixel" })]));
      box.appendChild(el("button", {
        type: "button",
        class: "hb-menu-item",
        "data-hb-menu": "1",
        "data-testid": "hb-menu-compress",
        onclick: function (e) { e.stopPropagation(); openCompressModal([vid]); }
      }, [el("span", { text: "Compress to WebP" })]));
      if (state.stackAssets.length >= 2) {
        box.appendChild(el("button", {
          type: "button",
          class: "hb-menu-item",
          "data-hb-menu": "1",
          "data-testid": "hb-menu-compare",
          onclick: function (e) { e.stopPropagation(); openCompare(state.stackAssets, vid); }
        }, [el("span", { text: "Compare stack images" })]));
      }
      break;
    }
  }

  function renderDocks() {
    var vid = currentViewerAssetId();
    var vBar = document.getElementById("hb-viewer-toolbar");
    var vDock = document.getElementById("hb-viewer-dock");
    var hostActions = vid ? document.querySelector('[data-testid="asset-viewer-navbar-actions"]') : null;

    if (vid && hostActions) {
      if (vDock) vDock.remove();
      if (!vBar || vBar.parentElement !== hostActions) {
        if (vBar) vBar.remove();
        vBar = el("div", { id: "hb-viewer-toolbar", class: "hb-immich-toolbar-group" });
        hostActions.insertBefore(vBar, hostActions.firstChild);
      }
      vBar.textContent = "";
      makeViewerButtons(vid, true).forEach(function (b) { vBar.appendChild(b); });
    } else if (vid) {
      if (vBar) vBar.remove();
      if (!vDock) {
        vDock = el("div", { id: "hb-viewer-dock", class: "hb-immich-dock" });
        document.body.appendChild(vDock);
      }
      vDock.textContent = "";
      makeViewerButtons(vid, false).forEach(function (b) { vDock.appendChild(b); });
    } else {
      if (vBar) vBar.remove();
      if (vDock) vDock.remove();
    }
    injectViewerMenu(vid);

    var sDock = document.getElementById("hb-select-dock");
    var sel = !vid ? selectedGridAssetIds() : [];
    if (sel.length > 0) {
      if (!sDock) {
        sDock = el("div", { id: "hb-select-dock", class: "hb-immich-select-dock" });
        document.body.appendChild(sDock);
      }
      sDock.textContent = "";
      sDock.appendChild(el("button", {
        class: "hb-immich-btn",
        "data-testid": "hb-compress-batch-btn",
        onclick: function () { openCompressModal(sel); }
      }, [svgIcon("M4 14v6h6M20 10V4h-6M4 20l6-6M20 4l-6 6"),
          el("span", { text: "Compress WebP (" + sel.length + ")" })]));
      sDock.appendChild(el("button", {
        class: "hb-immich-btn hb-immich-btn-primary",
        "data-testid": "hb-upscale-batch-btn",
        onclick: function () { openUpscaleModal(sel); }
      }, [svgIcon("M12 3l1.9 5.8L20 10.7l-5.1 3.6L16.8 20 12 16.5 7.2 20l1.9-5.7L4 10.7l6.1-1.9z"),
          el("span", { text: "Upscale (" + sel.length + ")" })]));
    } else if (sDock) {
      sDock.remove();
    }
  }

  function refreshViewerAsset() {
    var vid = currentViewerAssetId();
    if (vid === state.currentAssetId) { renderDocks(); return; }
    state.currentAssetId = vid;
    state.currentAsset = null;
    state.stackAssets = [];
    renderDocks();
    if (!vid) return;
    apiJson("/api/assets/" + encodeURIComponent(vid)).then(function (asset) {
      if (state.currentAssetId !== vid) return;
      state.currentAsset = asset;
      return resolveStackAssets(asset).then(function (list) {
        if (state.currentAssetId !== vid) return;
        state.stackAssets = list || [];
        renderDocks();
      });
    }).catch(function () {});
  }

  // ---- Upscale Modal + Queue Pill ----
  function openUpscaleModal(assetIds) {
    var old = document.getElementById("hb-modal-root");
    if (old) old.remove();

    var pickedScale = "6x";
    var badge = el("div", { class: "hb-worker-badge" }, [el("span", { class: "hb-worker-dot" }), el("span", { text: "Checking PC worker…" })]);
    var modelSel = el("select", { class: "hb-select" });
    var scaleWrap = el("div", { class: "hb-scale-group" });
    var errBox = el("div", { class: "hb-modal-err", hidden: "hidden" });
    var submitBtn = el("button", { class: "hb-btn hb-btn-accent", text: "Queue Upscale" });

    var backdrop = el("div", { id: "hb-modal-root", class: "hb-modal-backdrop" }, [
      el("div", { class: "hb-modal", role: "dialog", "aria-modal": "true" }, [
        el("div", { class: "hb-modal-head" }, [
          el("h3", { class: "hb-modal-title", text: "Gigapixel Cloud Upscale (" + assetIds.length + (assetIds.length === 1 ? " photo)" : " photos)") }),
          el("button", { class: "hb-icon-close", text: "×", onclick: close })
        ]),
        badge,
        el("label", { class: "hb-field" }, [
          el("span", { class: "hb-field-label", text: "AI Model" }),
          modelSel
        ]),
        el("div", { class: "hb-field" }, [
          el("span", { class: "hb-field-label", text: "Scale Factor" }),
          scaleWrap
        ]),
        el("p", { class: "hb-modal-note", text: "Saved as WebP (q90) and stacked on top of the original." }),
        errBox,
        el("div", { class: "hb-modal-actions" }, [
          el("button", { class: "hb-btn", text: "Cancel", onclick: close }),
          submitBtn
        ])
      ])
    ]);

    function close() { backdrop.remove(); }
    backdrop.addEventListener("click", function (e) { if (e.target === backdrop) close(); });

    function paintConfig(cfg) {
      state.modelsCache = cfg;
      state.lastWorkerOnline = !!cfg.worker_online;
      badge.className = "hb-worker-badge" + (cfg.worker_online ? " is-online" : "");
      badge.lastChild.textContent = cfg.worker_online
        ? "PC Worker online"
        : "PC Worker offline — queued for next sync";
      modelSel.textContent = "";
      (cfg.models || ["Wonder 4"]).forEach(function (m) {
        modelSel.appendChild(el("option", { value: m, text: m }));
      });
      modelSel.value = cfg.default_model || "Wonder 4";
      pickedScale = cfg.default_scale || "6x";
      scaleWrap.textContent = "";
      (cfg.scales || ["6x", "4x", "2x", "1x"]).forEach(function (sc) {
        var b = el("button", {
          type: "button",
          class: "hb-scale-btn" + (sc === pickedScale ? " is-active" : ""),
          text: sc,
          onclick: function () {
            pickedScale = sc;
            Array.prototype.forEach.call(scaleWrap.children, function (x) {
              x.classList.toggle("is-active", x.textContent === pickedScale);
            });
          }
        });
        scaleWrap.appendChild(b);
      });
    }

    if (state.modelsCache) paintConfig(state.modelsCache);
    apiJson("/__studio_router/upscale/models").then(paintConfig).catch(function (e) {
      badge.lastChild.textContent = "Could not load models: " + e.message;
    });

    submitBtn.addEventListener("click", function () {
      submitBtn.disabled = true;
      errBox.setAttribute("hidden", "hidden");
      apiJson("/__studio_router/upscale/jobs", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ assetIds: assetIds, model: modelSel.value || "Wonder 4", scale: pickedScale })
      }).then(function () {
        close();
        state.queueExpanded = true;
        pollUpscaleQueue(true);
      }).catch(function (e) {
        errBox.textContent = e.message;
        errBox.removeAttribute("hidden");
        submitBtn.disabled = false;
      });
    });

    document.body.appendChild(backdrop);
  }

  function openCompressModal(assetIds) {
    var old = document.getElementById("hb-modal-root");
    if (old) old.remove();

    var qSlider = el("input", { type: "range", min: "50", max: "100", step: "1", value: "90" });
    var qVal = el("span", { class: "hb-range-val", text: "90" });
    qSlider.addEventListener("input", function () { qVal.textContent = qSlider.value; });
    var stackChk = el("input", { type: "checkbox", checked: "checked" });
    var errBox = el("div", { class: "hb-modal-err", hidden: "hidden" });
    var submitBtn = el("button", { class: "hb-btn hb-btn-accent", text: "Compress to WebP" });

    var backdrop = el("div", { id: "hb-modal-root", class: "hb-modal-backdrop" }, [
      el("div", { class: "hb-modal", role: "dialog", "aria-modal": "true" }, [
        el("div", { class: "hb-modal-head" }, [
          el("h3", { class: "hb-modal-title", text: "Compress & Convert to WebP (" + assetIds.length + (assetIds.length === 1 ? " photo)" : " photos)") }),
          el("button", { class: "hb-icon-close", text: "×", onclick: close })
        ]),
        el("div", { class: "hb-worker-badge is-online" }, [
          el("span", { class: "hb-worker-dot" }),
          el("span", { text: "Processed on server" })
        ]),
        el("label", { class: "hb-field" }, [
          el("span", { class: "hb-field-label", text: "WebP Quality (90 recommended)" }),
          el("div", { class: "hb-range-row" }, [qSlider, qVal])
        ]),
        el("label", { class: "hb-check-row" }, [
          stackChk,
          el("span", { text: "Stack compressed WebP on top of original" })
        ]),
        el("p", { class: "hb-modal-note", text: "Converts to WebP at original resolution." }),
        errBox,
        el("div", { class: "hb-modal-actions" }, [
          el("button", { class: "hb-btn", text: "Cancel", onclick: close }),
          submitBtn
        ])
      ])
    ]);

    function close() { backdrop.remove(); }
    backdrop.addEventListener("click", function (e) { if (e.target === backdrop) close(); });

    submitBtn.addEventListener("click", function () {
      submitBtn.disabled = true;
      errBox.setAttribute("hidden", "hidden");
      apiJson("/__studio_router/upscale/compress", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          assetIds: assetIds,
          quality: Number(qSlider.value || 90),
          stack: !!stackChk.checked
        })
      }).then(function () {
        close();
        state.queueExpanded = true;
        pollUpscaleQueue(true);
      }).catch(function (e) {
        errBox.textContent = e.message;
        errBox.removeAttribute("hidden");
        submitBtn.disabled = false;
      });
    });

    document.body.appendChild(backdrop);
  }

  function renderQueuePill(jobs, workerOnline) {
    var active = jobs.filter(function (j) { return j.status === "pending" || j.status === "claimed" || j.status === "upscaling" || j.status === "compressing" || j.status === "uploading"; });
    var existing = document.getElementById("hb-queue-pill");
    if (!jobs.length) {
      if (existing) existing.remove();
      return;
    }
    if (!existing) {
      existing = el("div", { id: "hb-queue-pill", class: "hb-queue-pill" });
      document.body.appendChild(existing);
    }
    existing.textContent = "";
    var summary = active.length
      ? ("Processing " + active.length + (workerOnline ? " · PC Online" : " · Waiting for PC"))
      : ("Gigapixel Queue: " + jobs.length + " recent");
    existing.appendChild(el("div", {
      class: "hb-queue-head",
      onclick: function () { state.queueExpanded = !state.queueExpanded; renderQueuePill(state.lastJobs, state.lastWorkerOnline); }
    }, [
      el("span", { text: summary }),
      el("span", { text: state.queueExpanded ? "▾" : "▴" })
    ]));
    if (state.queueExpanded) {
      var list = el("div", { class: "hb-queue-list" });
      jobs.slice(0, 12).forEach(function (j) {
        var stCls = "hb-queue-status" + (j.status === "done" ? " is-done" : (j.status === "failed" ? " is-failed" : ""));
        list.appendChild(el("div", { class: "hb-queue-item" }, [
          el("span", { class: "hb-queue-item-name", text: (j.original_filename || j.immich_asset_id) + " (" + j.model + " " + j.scale + ")" }),
          el("span", { class: stCls, text: j.status })
        ]));
      });
      existing.appendChild(list);
    }
  }

  function pollUpscaleQueue(forceShow) {
    apiJson("/__studio_router/upscale/jobs?limit=20").then(function (res) {
      state.lastJobs = res.jobs || [];
      state.lastWorkerOnline = !!res.worker_online;
      var hasActive = state.lastJobs.some(function (j) {
        return j.status === "pending" || j.status === "claimed" || j.status === "upscaling" || j.status === "compressing" || j.status === "uploading";
      });
      if (hasActive || forceShow || document.getElementById("hb-queue-pill")) {
        renderQueuePill(state.lastJobs, state.lastWorkerOnline);
      }
      if (hasActive && !state.pollTimer) {
        state.pollTimer = setInterval(function () { if (!document.hidden) pollUpscaleQueue(false); }, 3500);
      } else if (!hasActive && state.pollTimer) {
        clearInterval(state.pollTimer);
        state.pollTimer = null;
        if (currentViewerAssetId()) {
          state.currentAssetId = null;
          refreshViewerAsset();
        }
      }
    }).catch(function () {});
  }

  // ---- Stack Comparison Slider (Original / Maximum Quality) ----
  function openCompare(stackAssets, currentId) {
    var prev = document.getElementById("hb-cmp-overlay");
    if (prev) prev.remove();

    // Ensure full asset metadata for all items
    Promise.all(stackAssets.map(function (a) {
      if (a && a.exifInfo && (a.exifInfo.exifImageWidth || a.width)) return Promise.resolve(a);
      return apiJson("/api/assets/" + encodeURIComponent(a.id)).catch(function () { return a; });
    })).then(function (assets) {
      if (!assets || assets.length < 2) return;
      mountCompare(assets, currentId);
    });
  }

  function mountCompare(assets, currentId) {
    var leftIdx = 1 < assets.length ? 1 : 0;
    var rightIdx = 0;
    var primaryId = (state.currentAsset && state.currentAsset.stack && state.currentAsset.stack.primaryAssetId) || assets[0].id;
    assets.forEach(function (a, i) { if (a.id === primaryId) rightIdx = i; });
    for (var i = 0; i < assets.length; i++) {
      if (i !== rightIdx) { leftIdx = i; break; }
    }

    var splitPct = 50;
    var zoom = 1;
    var tx = 0;
    var ty = 0;
    var blobCache = {};
    var naturalDims = {};

    var selL = el("select", { "aria-label": "Left image" });
    var selR = el("select", { "aria-label": "Right image" });
    var metaL = el("span", { class: "hb-cmp-meta" });
    var metaR = el("span", { class: "hb-cmp-meta" });
    var zoomLabel = el("span", { class: "hb-cmp-meta", text: "100%" });

    assets.forEach(function (a, i) {
      var label = (a.originalFileName || a.id) + (a.id === primaryId ? " (Top)" : "");
      selL.appendChild(el("option", { value: String(i), text: label }));
      selR.appendChild(el("option", { value: String(i), text: label }));
    });
    selL.value = String(leftIdx);
    selR.value = String(rightIdx);

    var imgR = el("img", { class: "hb-cmp-img hb-cmp-right", alt: "Right comparison" });
    var imgL = el("img", { class: "hb-cmp-img hb-cmp-left", alt: "Left comparison" });
    var stage = el("div", { class: "hb-cmp-stage" }, [imgR, imgL]);
    var divider = el("div", { class: "hb-cmp-divider" }, [el("div", { class: "hb-cmp-handle", text: "⇄" })]);
    var tagL = el("div", { class: "hb-cmp-tag hb-cmp-tag-l" });
    var tagR = el("div", { class: "hb-cmp-tag hb-cmp-tag-r" });
    var loading = el("div", { class: "hb-cmp-loading" }, [el("div", { class: "hb-spinner" }), el("span", { text: "Loading original resolution images…" })]);
    var viewport = el("div", { class: "hb-cmp-viewport" }, [stage, divider, tagL, tagR, loading]);

    function updateStageBox() {
      var vw = viewport.clientWidth || window.innerWidth;
      var vh = viewport.clientHeight || (window.innerHeight - 60);
      var aR = naturalDims[assets[rightIdx].id] || naturalDims[assets[leftIdx].id];
      var ar = (aR && aR.w && aR.h) ? (aR.w / aR.h) : 1;
      var w = vw, h = vw / ar;
      if (h > vh) { h = vh; w = vh * ar; }
      stage.style.width = Math.round(w) + "px";
      stage.style.height = Math.round(h) + "px";
      stage.style.transform = "translate(" + tx + "px, " + ty + "px) scale(" + zoom + ")";
      viewport.style.setProperty("--hb-split", splitPct.toFixed(3) + "%");
      viewport.classList.toggle("is-zoomed", zoom > 1.01);
      zoomLabel.textContent = Math.round(zoom * 100) + "%";
    }

    function loadOriginalBlob(asset) {
      if (blobCache[asset.id]) return Promise.resolve(blobCache[asset.id]);
      return fetch("/api/assets/" + encodeURIComponent(asset.id) + "/original", { credentials: "include" })
        .then(function (r) {
          if (!r.ok) throw new Error("HTTP " + r.status);
          return r.blob();
        })
        .then(function (blob) {
          var url = URL.createObjectURL(blob);
          blobCache[asset.id] = url;
          return new Promise(function (resolve) {
            var probe = new Image();
            probe.onload = function () {
              naturalDims[asset.id] = { w: probe.naturalWidth, h: probe.naturalHeight, size: blob.size };
              resolve(url);
            };
            probe.onerror = function () { resolve(url); };
            probe.src = url;
          });
        });
    }

    function sideLabel(a) {
      var nd = naturalDims[a.id];
      if (nd && nd.w && nd.h) return nd.w + "×" + nd.h + " · " + fmtBytes(nd.size);
      return fmtAssetDims(a);
    }

    function loadPair() {
      var aL = assets[leftIdx], aR = assets[rightIdx];
      loading.style.display = "flex";
      metaL.textContent = fmtAssetDims(aL);
      metaR.textContent = fmtAssetDims(aR);
      tagL.textContent = "Left: " + (aL.originalFileName || "Original");
      tagR.textContent = "Right: " + (aR.originalFileName || "Upscaled");
      Promise.all([loadOriginalBlob(aL), loadOriginalBlob(aR)]).then(function (urls) {
        imgL.src = urls[0];
        imgR.src = urls[1];
        metaL.textContent = sideLabel(aL);
        metaR.textContent = sideLabel(aR);
        tagL.textContent = "Left: " + (aL.originalFileName || "") + (sideLabel(aL) ? " (" + sideLabel(aL) + ")" : "");
        tagR.textContent = "Right: " + (aR.originalFileName || "") + (sideLabel(aR) ? " (" + sideLabel(aR) + ")" : "");
        loading.style.display = "none";
        updateStageBox();
      }).catch(function (e) {
        loading.lastChild.textContent = "Could not load original: " + e.message;
      });
    }

    function setSplitFromClientX(cx) {
      var rect = viewport.getBoundingClientRect();
      if (!rect.width) return;
      splitPct = Math.max(0, Math.min(100, ((cx - rect.left) / rect.width) * 100));
      viewport.style.setProperty("--hb-split", splitPct.toFixed(3) + "%");
    }

    var dragMode = null, panStart = null;
    viewport.addEventListener("pointerdown", function (e) {
      if (e.target.closest(".hb-cmp-handle") || zoom <= 1.01) {
        dragMode = "split";
        setSplitFromClientX(e.clientX);
      } else {
        dragMode = "pan";
        panStart = { x: e.clientX - tx, y: e.clientY - ty };
        viewport.classList.add("is-panning");
      }
      viewport.setPointerCapture(e.pointerId);
    });
    viewport.addEventListener("pointermove", function (e) {
      if (dragMode === "split") setSplitFromClientX(e.clientX);
      else if (dragMode === "pan" && panStart) {
        tx = e.clientX - panStart.x;
        ty = e.clientY - panStart.y;
        updateStageBox();
      }
    });
    function endDrag(e) {
      if (dragMode) {
        dragMode = null;
        panStart = null;
        viewport.classList.remove("is-panning");
        try { viewport.releasePointerCapture(e.pointerId); } catch (err) {}
      }
    }
    viewport.addEventListener("pointerup", endDrag);
    viewport.addEventListener("pointercancel", endDrag);
    viewport.addEventListener("wheel", function (e) {
      e.preventDefault();
      var factor = e.deltaY < 0 ? 1.18 : (1 / 1.18);
      zoom = Math.max(1, Math.min(10, zoom * factor));
      if (zoom <= 1.01) { zoom = 1; tx = 0; ty = 0; }
      updateStageBox();
    }, { passive: false });
    viewport.addEventListener("dblclick", function () { zoom = 1; tx = 0; ty = 0; updateStageBox(); });

    selL.addEventListener("change", function () { leftIdx = Number(selL.value); loadPair(); });
    selR.addEventListener("change", function () { rightIdx = Number(selR.value); loadPair(); });

    function close() {
      document.removeEventListener("keydown", onKey, true);
      window.removeEventListener("resize", updateStageBox);
      Object.keys(blobCache).forEach(function (k) { URL.revokeObjectURL(blobCache[k]); });
      overlay.remove();
    }

    function onKey(e) {
      if (e.key === "Escape") {
        e.preventDefault();
        e.stopImmediatePropagation();
        close();
      } else if (e.key === "ArrowLeft") {
        e.preventDefault();
        splitPct = Math.max(0, splitPct - (e.shiftKey ? 5 : 1));
        viewport.style.setProperty("--hb-split", splitPct.toFixed(3) + "%");
      } else if (e.key === "ArrowRight") {
        e.preventDefault();
        splitPct = Math.min(100, splitPct + (e.shiftKey ? 5 : 1));
        viewport.style.setProperty("--hb-split", splitPct.toFixed(3) + "%");
      }
    }

    var bar = el("div", { class: "hb-cmp-bar" }, [
      el("div", { class: "hb-cmp-side" }, [el("span", { class: "hb-cmp-meta", text: "L:" }), selL, metaL]),
      el("button", {
        class: "hb-cmp-btn",
        text: "⇄ Swap",
        onclick: function () { var t = leftIdx; leftIdx = rightIdx; rightIdx = t; selL.value = String(leftIdx); selR.value = String(rightIdx); loadPair(); }
      }),
      el("div", { class: "hb-cmp-side" }, [el("span", { class: "hb-cmp-meta", text: "R:" }), selR, metaR]),
      el("div", { class: "hb-cmp-tools" }, [
        el("button", { class: "hb-cmp-btn", text: "Fit", onclick: function () { zoom = 1; tx = 0; ty = 0; updateStageBox(); } }),
        el("button", { class: "hb-cmp-btn", text: "−", onclick: function () { zoom = Math.max(1, zoom / 1.35); if (zoom <= 1.01) { zoom = 1; tx = 0; ty = 0; } updateStageBox(); } }),
        zoomLabel,
        el("button", { class: "hb-cmp-btn", text: "+", onclick: function () { zoom = Math.min(10, zoom * 1.35); updateStageBox(); } }),
        el("button", { class: "hb-cmp-btn", text: "100%", onclick: function () {
          var vw = stage.clientWidth || viewport.clientWidth || 1000;
          var aR = naturalDims[assets[rightIdx].id] || naturalDims[assets[leftIdx].id];
          zoom = (aR && aR.w) ? Math.max(1, Math.min(10, aR.w / vw)) : 2;
          updateStageBox();
        } }),
        el("button", { class: "hb-cmp-btn", text: "Close", onclick: close })
      ])
    ]);

    var overlay = el("div", { id: "hb-cmp-overlay", class: "hb-cmp-overlay" }, [bar, viewport]);
    document.body.appendChild(overlay);
    document.addEventListener("keydown", onKey, true);
    window.addEventListener("resize", updateStageBox);
    loadPair();
  }

  // ---- Lifecycle hooks (SPA URL changes + Immich selection checkboxes) ----
  function hookHistory(fn) {
    ["pushState", "replaceState"].forEach(function (m) {
      var orig = history[m];
      if (!orig) return;
      history[m] = function () {
        var r = orig.apply(this, arguments);
        setTimeout(fn, 60);
        return r;
      };
    });
    window.addEventListener("popstate", function () { setTimeout(fn, 60); });
  }

  var obsTimer = null;
  function onDomChange() {
    if (obsTimer) return;
    obsTimer = setTimeout(function () {
      obsTimer = null;
      refreshViewerAsset();
    }, 120);
  }

  hookHistory(refreshViewerAsset);
  setInterval(function () { if (!document.hidden) refreshViewerAsset(); }, 600);
  new MutationObserver(onDomChange).observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ["aria-checked", "checked"] });
  document.addEventListener("change", onDomChange, true);
  refreshViewerAsset();
  pollUpscaleQueue(false);
})();
