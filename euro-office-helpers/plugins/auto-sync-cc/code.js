/**
 * Auto Sync Content Controls (background plugin, "last edit wins")
 *
 * Every content control that shares the same Tag is kept in sync. When you edit
 * one instance, the plugin notices it differs from the last known value and
 * copies it to the others (after ~1 second of inactivity). Only text is
 * replaced; the first run's font/size/colour in each target is kept.
 *
 * Baseline: the plugin remembers the last agreed value per tag in memory. If
 * instances already disagree when the document opens, that tag is left alone
 * until they agree once (make them match, then edit).
 */
(function (window, undefined) {
  "use strict";

  var DEBOUNCE_MS = 1000;
  var PREFIX = "var:"; // optional prefix on tags
  var baseline = {};
  var timer = null, running = false, rerun = false, watchdog = null;

  function unique(a) {
    var out = [];
    a.forEach(function (x) { if (out.indexOf(x) < 0) out.push(x); });
    return out;
  }

  // Pure decision logic. items: [{i, tag, text}]
  function decide(items, base) {
    var groups = {};
    items.forEach(function (it) {
      var t = (it.tag || "").replace(/^\s+|\s+$/g, "");
      if (!t) return;
      if (t.toLowerCase().indexOf(PREFIX) === 0) t = t.slice(PREFIX.length);
      var key = t.toLowerCase();
      (groups[key] = groups[key] || []).push(it);
    });

    var updates = [], conflicts = [], next = {};
    Object.keys(base).forEach(function (k) { next[k] = base[k]; });

    Object.keys(groups).forEach(function (key) {
      var inst = groups[key];
      if (inst.length < 2) return;
      var texts = inst.map(function (x) { return x.text; });
      var distinct = unique(texts);

      if (distinct.length === 1) {
        if (distinct[0] !== "") next[key] = distinct[0];
        return;
      }
      if (!Object.prototype.hasOwnProperty.call(base, key)) return; // no baseline yet
      var changed = unique(texts.filter(function (t) { return t !== base[key]; }));
      if (changed.length !== 1) { conflicts.push(key); return; }
      var target = changed[0];
      if (target === "") return; // never copy an empty value
      inst.forEach(function (x) {
        if (x.text !== target) updates.push({ i: x.i, old: x.text, text: target });
      });
      next[key] = target;
    });
    return { updates: updates, baseline: next, conflicts: conflicts };
  }

  function readAll(cb) {
    window.Asc.plugin.callCommand(function () {
      var doc = Api.GetDocument();
      var cs = doc.GetAllContentControls();
      var out = [];
      for (var i = 0; i < cs.length; i++) {
        var c = cs[i], tag = "", text = "";
        try { tag = c.GetTag() || ""; } catch (e) {}
        if (tag) {
          try {
            if (c.GetClassType() === "inlineLvlSdt") {
              text = c.GetRange().GetText();
            } else {
              var content = c.GetContent(), parts = [];
              for (var j = 0; j < content.GetElementsCount(); j++) {
                var el = content.GetElement(j);
                if (el.GetText) parts.push(el.GetText());
              }
              text = parts.join("\n");
            }
          } catch (e) {}
        }
        out.push({ i: i, tag: tag, text: text });
      }
      return out;
    }, false, false, cb);
  }

  function applyUpdates(updates, cb) {
    window.Asc.scope.updates = updates;
    window.Asc.plugin.callCommand(function () {
      var ups = Asc.scope.updates;
      var cs = Api.GetDocument().GetAllContentControls();

      function readText(c) {
        try {
          if (c.GetClassType() === "inlineLvlSdt") return c.GetRange().GetText();
          var content = c.GetContent(), parts = [];
          for (var j = 0; j < content.GetElementsCount(); j++) {
            var el = content.GetElement(j);
            if (el.GetText) parts.push(el.GetText());
          }
          return parts.join("\n");
        } catch (e) { return ""; }
      }
      function writeIntoContainer(container, text) {
        var n = container.GetElementsCount();
        var first = n > 0 ? container.GetElement(0) : null;
        if (first && first.GetClassType() === "run") {
          first.ClearContent();
          first.AddText(text);
          for (var k = n - 1; k >= 1; k--) container.RemoveElement(k);
          return true;
        }
        return false;
      }
      function writeText(c, text) {
        try {
          if (c.GetClassType() === "inlineLvlSdt") {
            if (!writeIntoContainer(c, text)) c.AddText(text);
          } else {
            var para = c.GetContent().GetElement(0);
            if (!writeIntoContainer(para, text)) para.AddText(text);
          }
          return true;
        } catch (e) { return false; }
      }

      var done = 0;
      for (var u = 0; u < ups.length; u++) {
        var c = cs[ups[u].i];
        if (!c) continue;
        if (readText(c) !== ups[u].old) continue; // changed meanwhile: skip, next pass retries
        if (writeText(c, ups[u].text)) done++;
      }
      return done;
    }, false, true, cb);
  }

  function finish() {
    running = false;
    if (watchdog) { clearTimeout(watchdog); watchdog = null; }
    if (rerun) { rerun = false; schedule(); }
  }

  function run() {
    if (running) { rerun = true; return; }
    running = true;
    watchdog = setTimeout(finish, 8000); // safety: never get stuck
    readAll(function (items) {
      var res = decide(items || [], baseline);
      if (!res.updates.length) { baseline = res.baseline; finish(); return; }
      applyUpdates(res.updates, function () { baseline = res.baseline; finish(); });
    });
  }

  function schedule() {
    if (timer) clearTimeout(timer);
    timer = setTimeout(run, DEBOUNCE_MS);
  }

  if (typeof module !== "undefined" && module.exports) {
    module.exports = { decide: decide };
    return;
  }

  window.Asc.plugin.init = function () {};
  window.Asc.plugin.event_onDocumentContentReady = function () { run(); };
  window.Asc.plugin.event_onChangeContentControl = function () { schedule(); };
  window.Asc.plugin.event_onBlurContentControl = function () { schedule(); }; // clicked out of a field
  window.Asc.plugin.event_onTargetPositionChanged = function () { schedule(); };
})(typeof window !== "undefined" ? window : this);
