// Fit ALL pictures in table cells in the whole document (ONLYOFFICE 10 / public API version).
// Plugins or View > Macros > + , paste this, Save, Run.  Ctrl+Z undoes it.
// Set REPORT_IN_DOCUMENT = true to add a short report at the END of the document (delete those lines afterwards).
(function () {
  var REPORT_IN_DOCUMENT = false;
  Asc.scope = Asc.scope || {};
  Asc.scope.mode = "all"; Asc.scope.report = REPORT_IN_DOCUMENT;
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

  var res = fitCommand();
  console.log("[FIT] " + JSON.stringify(res));
})();
