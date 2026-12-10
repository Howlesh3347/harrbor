/**
 * Sync content controls, "last edit wins" (ONLYOFFICE / Euro-Office macro)
 *
 * HOW IT WORKS
 *  - Give EVERY instance of a value the same tag, e.g. ClaimNo (or var:ClaimNo)
 *    (right-click control > Content control settings > Tag)
 *  - FIRST RUN: run the macro once while all instances still match. This
 *    stores the baseline. Then edit any one instance and run it again; the
 *    edited instance is detected and copied to all others with that tag.
 *  - Controls with no tag are ignored.
 *  - Use as many different keys as you like (var:ClientName, var:SiteAddress...).
 *    Keys are case-insensitive.
 *
 * HOW "LAST EDIT" IS DETECTED
 *  A macro cannot watch your typing, so it compares against a snapshot of the
 *  values from the previous run (saved as a hidden custom document property).
 *  The instance that differs from the snapshot is the one you changed.
 *  If the snapshot cannot be stored/read (older builds), it falls back to
 *  "odd one out": if all instances agree except one, that one is the edit.
 *  With only 2 instances and no snapshot it cannot tell which one is newer
 *  and will skip that key (see console).
 *
 * Only the TEXT is replaced. The first run's formatting (font, size, colour)
 * inside each target control is kept.
 *
 * Console (F12) reports: updated counts, conflicts (two different instances
 * edited since the last run), ambiguous keys, and empty values (never copied).
 *
 * NOTE: untested against your server version. Run on a copy first.
 */
(function () {
  var PREFIX = "var:";
  var PROP = "ccSyncSnapshot";
  var doc = Api.GetDocument();
  var controls = doc.GetAllContentControls();

  function tagOf(c) {
    try { return c.GetTag() || ""; } catch (e) { return ""; }
  }

  function readText(c) {
    try {
      if (c.GetClassType() === "inlineLvlSdt") {
        return c.GetRange().GetText();
      }
      var content = c.GetContent();
      var parts = [];
      for (var i = 0; i < content.GetElementsCount(); i++) {
        var el = content.GetElement(i);
        if (el.GetText) parts.push(el.GetText());
      }
      return parts.join("\n");
    } catch (e) {
      return "";
    }
  }

  // Replace text on the first run, keep its formatting, drop the other runs.
  function writeIntoContainer(container, text) {
    var n = container.GetElementsCount();
    var first = n > 0 ? container.GetElement(0) : null;
    if (first && first.GetClassType() === "run") {
      first.ClearContent();
      first.AddText(text);
      for (var i = n - 1; i >= 1; i--) container.RemoveElement(i);
      return true;
    }
    return false;
  }

  function writeText(c, text) {
    try {
      if (c.GetClassType() === "inlineLvlSdt") {
        if (!writeIntoContainer(c, text)) c.AddText(text);
      } else {
        var para = c.GetContent().GetElement(0); // first paragraph
        if (!writeIntoContainer(para, text)) para.AddText(text);
      }
      return true;
    } catch (e) {
      console.log("Could not update control: " + e);
      return false;
    }
  }

  // ---- snapshot storage (custom document property) ----
  var snapshot = {};
  var storageOk = false;
  try {
    var props = doc.GetCustomProperties();
    var raw = props.Get(PROP);
    if (raw) snapshot = JSON.parse(raw);
    storageOk = true;
  } catch (e) {
    storageOk = false;
  }

  function saveSnapshot() {
    try {
      var props = doc.GetCustomProperties();
      try { props.Remove(PROP); } catch (e) {}
      props.Add(PROP, JSON.stringify(snapshot));
      return true;
    } catch (e) {
      console.log("Could not save snapshot (fallback mode only): " + e);
      return false;
    }
  }

  // ---- group instances by key ----
  var groups = {};
  controls.forEach(function (c) {
    var t = tagOf(c).replace(/^\s+|\s+$/g, "");
    if (t === "") return; // untagged controls are ignored
    if (t.toLowerCase().indexOf(PREFIX) === 0) t = t.slice(PREFIX.length); // "var:" is optional
    var key = t.toLowerCase();
    if (!groups[key]) groups[key] = [];
    groups[key].push({ ctrl: c, text: readText(c) });
  });

  function unique(arr) {
    var out = [];
    arr.forEach(function (x) { if (out.indexOf(x) < 0) out.push(x); });
    return out;
  }

  var updated = 0, conflicts = [], ambiguous = [], empties = [], single = [];

  Object.keys(groups).forEach(function (key) {
    var inst = groups[key];
    if (inst.length < 2) { single.push(key); return; }

    var texts = inst.map(function (i) { return i.text; });
    var distinct = unique(texts);

    if (distinct.length === 1) {          // everything already agrees
      if (distinct[0] !== "") snapshot[key] = distinct[0];
      return;
    }

    var target;
    if (snapshot.hasOwnProperty(key)) {
      // instances that differ from the previous run's value were edited
      var changed = unique(texts.filter(function (t) { return t !== snapshot[key]; }));
      if (changed.length === 1) {
        target = changed[0];
      } else {
        conflicts.push(key);
        return;
      }
    } else {
      // no snapshot: the odd one out is the edit
      var counts = {};
      texts.forEach(function (t) { counts[t] = (counts[t] || 0) + 1; });
      var lone = distinct.filter(function (t) { return counts[t] === 1; });
      if (distinct.length === 2 && lone.length === 1 && inst.length >= 3) {
        target = lone[0];
      } else {
        ambiguous.push(key);
        return;
      }
    }

    if (target === "") { empties.push(key); return; } // never copy an empty value

    inst.forEach(function (i) {
      if (i.text !== target && writeText(i.ctrl, target)) updated++;
    });
    snapshot[key] = target;
  });

  saveSnapshot();

  console.log("Sync done. Controls updated: " + updated +
    (storageOk ? "" : " (snapshot storage unavailable: using odd-one-out mode)"));
  if (conflicts.length) console.log("CONFLICT (several instances edited since last run, skipped): " + conflicts.join(", "));
  if (ambiguous.length) console.log("AMBIGUOUS (cannot tell which instance is newer, skipped): " + ambiguous.join(", "));
  if (empties.length) console.log("Edited value is empty, not copied: " + empties.join(", "));
  if (single.length) console.log("Only one instance, nothing to sync: " + single.join(", "));
})();
