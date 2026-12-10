/**
 * Auto Resize Cell Images (right-click menu plugin)
 *
 * Right-click > "AUTO RESIZE CELL IMAGES" fits the pictures in the SELECTED table
 * cells (or the cell your cursor / selected picture is in). Nothing runs by itself.
 *   - fixed-height row: picture fills the cell top to bottom (or full width if narrower);
 *   - "Auto" height row: all chosen pictures in the row get the same height, the largest
 *     at which each still fits the width of its own cell.
 * The second menu item does the same and also writes a short report at the END of the document.
 */
(function (window, undefined) {
  "use strict";

  // Runs inside the editor. Must be self-contained (it is sent to the editor as text).
  // Uses ONLY the public document-builder API (ONLYOFFICE 10 hides the editor internals).
  function fitCommand() {
   try { return (function () {
    var MM = 36000, GAP_MM = 1.0, SIDE_MARGINS_MM = 3.8, MAX_GROUP_HEIGHT_MM = 240;
    var wantReport = !!Asc.scope.report;
    var doc = Api.GetDocument();
    var lines = [];
    function say(s) { lines.push(s); }
    function r1(v) { return Math.round(v * 10) / 10; }
    function idOf(o) { try { return o ? String(o.GetInternalId()) : null; } catch (e) { return null; } }
    function cellOf(o) { try { return o ? o.GetParentTableCell() : null; } catch (e) { return null; } }

    // ---- which cells did the user choose? (ids of ApiTableCell) ----
    var chosenIds = {}, how = "";
    function add(cell) { var i = idOf(cell); if (i) chosenIds[i] = true; }
    if (Asc.scope.mode === "all") {
      try { (doc.GetAllImages() || []).forEach(function (im) { add(cellOf(im)); }); } catch (e) {}
      how = "whole document";
    } else if (Asc.scope.mode === "cell") {
      chosenIds[String(Asc.scope.targetId)] = true; how = "cell";
    } else {
      try {
        var at = doc.GetActiveTable();
        var sc = at ? (at.GetSelectedCells() || []) : [];
        sc.forEach(add);
        if (sc.length) how = "selected cells";
      } catch (e) {}
      if (!how) {
        try {
          var sd = doc.GetSelectedDrawings() || [];
          sd.forEach(function (dr) { add(cellOf(dr)); });
          if (Object.keys(chosenIds).length) how = "selected picture";
        } catch (e) {}
      }
      if (!how) {
        try { add(cellOf(doc.GetCurrentParagraph())); if (Object.keys(chosenIds).length) how = "cursor cell"; } catch (e) {}
      }
    }
    if (!Object.keys(chosenIds).length) {
      return { summary: "No table cell chosen. Select the table cells (drag over them), or click inside one, then try again." };
    }

    var imgs = [];
    try { imgs = doc.GetAllImages() || []; } catch (e) { return { error: "Could not list pictures: " + e }; }

    var fitted = 0, same = 0, skipped = 0, picked = 0, groups = {}, order = [];
    function apply(it, newW, newH, boxTxt) {
      if (Math.abs(newW - it.w0) <= 0.3 * MM && Math.abs(newH - it.h0) <= 0.3 * MM) { same++; return; }
      try { it.img.SetWrappingStyle("inline"); } catch (e) {}
      var para = it.para;
      if (para) {
        try { para.SetJc("center"); } catch (e) {}
        try { para.SetSpacingBefore(0); } catch (e) {}
        try { para.SetSpacingAfter(0); } catch (e) {}
        try { para.SetSpacingLine(240, "auto"); } catch (e) {}
        try { para.SetIndLeft(0); } catch (e) {}
        try { para.SetIndRight(0); } catch (e) {}
        try { para.SetIndFirstLine(0); } catch (e) {}
      }
      it.img.SetSize(Math.round(newW), Math.round(newH));
      fitted++;
      say(it.label + ": cell " + r1(it.availW / MM) + " x " + boxTxt + " mm, picture " + r1(it.w0 / MM) + " x " + r1(it.h0 / MM) + " -> " + r1(newW / MM) + " x " + r1(newH / MM) + " mm");
    }

    imgs.forEach(function (img, n) {
      var cell = cellOf(img);
      if (!cell) return;
      var cid = idOf(cell);
      if (!cid || !chosenIds[cid]) return;
      picked++;
      var label = "Image " + (n + 1);
      try {
        if (cell.GetContent().GetElementsCount() !== 1) { skipped++; say(label + ": skipped, its cell has more than one paragraph"); return; }
        var rot = 0;
        try { rot = Math.abs(Number(img.GetRotation()) || 0) % 180; } catch (e) {}
        if (Math.abs(rot - 90) < 1) { skipped++; say(label + ": skipped, picture is turned sideways"); return; }
        var w0 = img.GetWidth(), h0 = img.GetHeight();
        if (!(w0 > 0 && h0 > 0)) { skipped++; say(label + ": skipped, could not read its size"); return; }
        var row = cell.GetParentRow(), table = cell.GetParentTable();
        var colW = null;
        try { colW = Number(table.GetColumnWidth(cell.GetIndex())); } catch (e) {}
        if (!(colW > 0)) { skipped++; say(label + ": NOT resized, could not read the cell width"); return; }
        var availW = colW - (SIDE_MARGINS_MM + 0.3) * MM;
        var rowH = null;
        try { rowH = Number(row.GetHeight()); } catch (e) {}
        var para = null; try { para = img.GetParentParagraph(); } catch (e) {}
        var it = { img: img, para: para, label: label, w0: w0, h0: h0, availW: availW, rowH: rowH };
        var key = (idOf(table) || "t") + ":" + cell.GetRowIndex();
        if (!groups[key]) { groups[key] = { items: [], cells: 0 }; order.push(key); try { groups[key].cells = row.GetCellsCount(); } catch (e) {} }
        groups[key].items.push(it);
      } catch (e) { skipped++; say(label + ": skipped (" + e + ")"); }
    });

    order.forEach(function (key) {
      var g = groups[key];
      if (g.cells > 1) {
        // several pictures side by side: all get the same height, the largest at which each fits its cell's width
        var H = MAX_GROUP_HEIGHT_MM * MM;
        g.items.forEach(function (it) { H = Math.min(H, it.availW * it.h0 / it.w0); });
        g.items.forEach(function (it) {
          try { apply(it, it.w0 * H / it.h0, H, "auto, row height " + r1(H / MM)); } catch (e) { skipped++; say(it.label + ": skipped (" + e + ")"); }
        });
      } else {
        // one picture in the row: fill the row's height, or the cell's width if that is the tighter limit
        g.items.forEach(function (it) {
          try {
            var availH = it.rowH > 0 ? it.rowH - GAP_MM * MM : 0;
            var scale = availH > 0 ? Math.min(availH / it.h0, it.availW / it.w0) : it.availW / it.w0;
            apply(it, it.w0 * scale, it.h0 * scale, availH > 0 ? r1(it.rowH / MM) : "auto");
          } catch (e) { skipped++; say(it.label + ": skipped (" + e + ")"); }
        });
      }
    });

    var summary = picked === 0
      ? "No picture in the chosen cell(s) (" + how + ")."
      : "Done (" + how + "). Resized: " + fitted + ", already fitted: " + same + ", skipped: " + skipped;
    if (wantReport) {
      try {
        ["=== AUTO RESIZE CELL IMAGES REPORT (delete these lines) ===", summary].concat(lines).forEach(function (line) {
          var p = Api.CreateParagraph(); p.AddText(line); doc.Push(p);
        });
      } catch (e) {}
    }
    return { summary: summary, lines: lines };
   })(); } catch (err) {
    return { error: String(err) };
   }
  }

  // which table cell is the text cursor in right now? (id string, or null)
  function cursorCellCommand() {
    try { var c = Api.GetDocument().GetCurrentParagraph().GetParentTableCell(); if (c) return String(c.GetInternalId()); } catch (e) {}
    return null;
  }

  // for every picture that sits in a table cell: how many pictures each cell holds, plus the cell the cursor is in
  function scanCommand() {
    var out = { cur: null, cells: {} };
    try { var c = Api.GetDocument().GetCurrentParagraph().GetParentTableCell(); if (c) out.cur = String(c.GetInternalId()); } catch (e) {}
    try {
      var imgs = Api.GetDocument().GetAllImages() || [];
      for (var i = 0; i < imgs.length; i++) {
        try {
          var cell = imgs[i].GetParentTableCell();
          if (!cell) continue;
          var id = String(cell.GetInternalId());
          out.cells[id] = (out.cells[id] || 0) + 1;
        } catch (e) {}
      }
    } catch (e) { out.error = String(e); }
    return out;
  }

  function log() { try { console.log.apply(console, ["[ARCI]"].concat([].slice.call(arguments))); } catch (e) {} }

  var autoOn = false;
  try { autoOn = window.localStorage.getItem("arci_auto") === "1"; } catch (e) {}
  function setAuto(v) {
    autoOn = !!v; known = null;
    try { window.localStorage.setItem("arci_auto", autoOn ? "1" : "0"); } catch (e) {}
    log("automatic mode " + (autoOn ? "ON" : "OFF"));
    if (autoOn) { activity(); startPoll(); }
  }

  function fitSelected() {
    window.Asc.scope.mode = "selected"; window.Asc.scope.report = false;
    window.Asc.plugin.callCommand(fitCommand, false, true, function (res) {
      log("selected:", res && (res.error || res.summary), res && res.lines ? res.lines.join(" / ") : "");
    });
  }

  // ---- automatic mode ----
  // Every scan compares how many pictures each cell holds with the last scan. A cell that gained a picture is
  // fitted once the cursor is NOT in it. Pictures that were already there, or that you resize by hand later, are
  // never touched.
  // Timing (v1.2.1): the plugin only talks to the editor when you have been idle for IDLE_MS (no cursor movement,
  // no paste finishing). Pasting a picture makes the editor busy ("Loading image"); a plugin command that runs
  // right then, or right after, can swallow your next Ctrl+V. So during a burst of pasting nothing runs, and the
  // new pictures are fitted together a moment after you pause.
  var IDLE_MS = 2000, POLL_MS = 700, FALLBACK_MS = 15000;
  var known = null, busy = false, poll = null, lastScan = 0, lastActivity = Date.now(), dirty = true;
  function activity() { lastActivity = Date.now(); dirty = true; }
  function idle() { return Date.now() - lastActivity >= IDLE_MS; }
  function startPoll() {
    if (poll) return;
    poll = setInterval(function () {
      if (!autoOn || busy || !idle()) return;
      if (dirty || Date.now() - lastScan >= FALLBACK_MS) scan();
    }, POLL_MS);
  }
  function scan() {
    if (!autoOn || busy) return;
    busy = true; dirty = false; lastScan = Date.now();
    var startedAt = lastActivity;
    var watchdog = setTimeout(function () { busy = false; }, 10000);
    function done() { clearTimeout(watchdog); busy = false; }
    window.Asc.plugin.callCommand(scanCommand, false, false, function (res) {
      if (!res || res.error || !res.cells) { done(); return; }
      if (known === null) { known = res.cells; done(); return; }       // first scan: what is there now is the baseline
      var todo = [];
      Object.keys(res.cells).forEach(function (id) {
        var was = known[id] || 0, now = res.cells[id];
        if (now > was) { if (id !== res.cur) todo.push(id); }           // cursor still inside: wait until you leave
        else known[id] = now;
      });
      Object.keys(known).forEach(function (id) { if (!res.cells[id]) delete known[id]; });
      (function next() {
        if (!todo.length) { done(); return; }
        if (lastActivity !== startedAt) { dirty = true; done(); return; } // you started doing something: try again when idle
        var id = todo.shift();
        window.Asc.scope.mode = "cell"; window.Asc.scope.targetId = id; window.Asc.scope.report = false;
        window.Asc.plugin.callCommand(fitCommand, false, true, function (r) {
          known[id] = res.cells[id];
          log("fitted a cell:", r && (r.error || r.summary));
          next();
        });
      })();
    });
  }

  var lastClick = 0;
  function onClick(id, via) {
    log("click", id, "via", via);
    var now = Date.now();
    if (now - lastClick < 700) return;   // the same click can arrive by more than one route
    lastClick = now;
    if (id === "arci_fit") fitSelected();
    else if (id === "arci_on") setAuto(true);
    else if (id === "arci_off") setAuto(false);
  }
  var clicksRegistered = false;
  function registerClicks() {
    if (clicksRegistered) return;
    if (!window.Asc || !window.Asc.plugin) return;
    clicksRegistered = true;
    var P = window.Asc.plugin;
    P.event_onContextMenuClick = function (id) { onClick(id, "event_onContextMenuClick"); };
    ["arci_fit", "arci_on", "arci_off"].forEach(function (id) {
      if (typeof P.attachContextMenuClickEvent === "function") {
        try { P.attachContextMenuClickEvent(id, function () { onClick(id, "attachContextMenuClickEvent"); }); } catch (e) {}
      }
    });
    if (typeof P.attachEditorEvent === "function") {
      try { P.attachEditorEvent("onContextMenuClick", function (id) { onClick(id, "attachEditorEvent"); }); } catch (e) {}
    }
  }

  if (typeof module !== "undefined" && module.exports) { module.exports = { fitCommand: fitCommand, cursorCellCommand: cursorCellCommand, scanCommand: scanCommand }; return; }

  window.Asc.plugin.init = function () { registerClicks(); if (autoOn) startPoll(); };
  try { registerClicks(); } catch (e) {}
  window.Asc.plugin.event_onTargetPositionChanged = function () { activity(); };
  window.Asc.plugin.event_onContextMenuShow = function () {
    registerClicks(); activity();
    window.Asc.plugin.executeMethod("AddContextMenuItem", [{
      guid: window.Asc.plugin.guid,
      items: [
        { id: "arci_fit", text: "Auto Resize Selected Cell Images" },
        { id: "arci_toggle", text: "Auto Resize Cell Images Toggle", items: [
          { id: "arci_on",  text: autoOn ? "Turn On  (current)" : "Turn On" },
          { id: "arci_off", text: autoOn ? "Turn Off" : "Turn Off  (current)" }
        ] }
      ]
    }]);
  };
})(typeof window !== "undefined" ? window : this);
