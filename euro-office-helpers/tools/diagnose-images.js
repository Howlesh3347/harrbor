/**
 * DIAGNOSTIC for the "fit images in cells" macro (ONLYOFFICE / Euro-Office)
 *
 * It does NOT fit anything. It checks what this editor reports for your
 * pictures and table rows, and writes the result as lines of text at the very
 * END of the document so you can read it without opening any console.
 * Run it on a COPY. Afterwards delete the added lines (or press Ctrl+Z).
 *
 * It briefly shrinks the first picture it finds in a table and puts it back,
 * to test whether the editor refreshes row heights while a macro runs.
 */
(function () {
  var doc = Api.GetDocument();
  var MM = 36000;
  var out = ["=== DIAGNOSTIC v1 (delete these lines) ==="];
  function p(s) { out.push(String(s)); }
  function mm(v) { return (typeof v === "number") ? Math.round(v / MM * 10) / 10 + " mm" : String(v); }

  try { p("Document methods: GetAllImages=" + typeof doc.GetAllImages + ", GetAllTables=" + typeof doc.GetAllTables); } catch (e) {}

  var imgs = [];
  try { imgs = doc.GetAllImages() || []; p("GetAllImages found: " + imgs.length + " image(s)"); }
  catch (e) { p("GetAllImages ERROR: " + e); }

  var firstInCell = null;
  imgs.slice(0, 8).forEach(function (img, i) {
    var L = "Image " + (i + 1) + ": ";
    try { L += "size " + img.GetWidth() + " x " + img.GetHeight() + " (raw) = " + mm(img.GetWidth()) + " x " + mm(img.GetHeight()) + ". "; } catch (e) { L += "size ERROR " + e + ". "; }
    try { L += "rotation=" + img.GetRotation() + ". "; } catch (e) { L += "rotation ERROR " + e + ". "; }
    var cell = null;
    try { cell = img.GetParentTableCell(); L += "in table cell: " + (cell ? "YES" : "no") + ". "; }
    catch (e) { L += "GetParentTableCell ERROR " + e + ". "; }
    p(L);
    if (!cell) return;
    if (!firstInCell) firstInCell = { img: img, cell: cell };
    var M = "   cell: ";
    try { M += "paragraphs=" + cell.GetContent().GetElementsCount() + ". "; } catch (e) { M += "content ERROR " + e + ". "; }
    try { var r = cell.GetParentRow(); var h = r.GetHeight(); M += "row height raw=" + h + " (" + mm(h) + "). "; } catch (e) { M += "row height ERROR " + e + ". "; }
    try { var t = cell.GetParentTable(); var ci = cell.GetIndex(); var w = t.GetColumnWidth(ci); M += "column " + ci + " width raw=" + w + " (" + mm(w) + "). "; } catch (e) { M += "column width ERROR " + e + ". "; }
    try { var par = img.GetParentParagraph(); M += "paragraph text=[" + par.GetText() + "]. "; } catch (e) { M += "paragraph ERROR " + e + ". "; }
    p(M);
  });

  // does the row height refresh while the macro runs?
  if (firstInCell) {
    var img0 = firstInCell.img, row0 = null;
    try { row0 = firstInCell.cell.GetParentRow(); } catch (e) {}
    try {
      var w0 = img0.GetWidth(), h0 = img0.GetHeight();
      var before = row0.GetHeight();
      img0.SetSize(Math.round(3 * MM * (w0 / h0)), 3 * MM);
      var after = row0.GetHeight();
      img0.SetSize(w0, h0);
      var back = row0.GetHeight();
      p("Layout test on the first table image: row height before shrinking=" + before + ", after shrinking=" + after + ", after restoring=" + back +
        (before === after ? "  -> row height did NOT change (layout not refreshed during macros, or the row is a fixed height)" : "  -> row height CHANGED (layout refreshes)"));
    } catch (e) { p("Layout test ERROR: " + e); }
  } else {
    p("No picture was found inside a table cell through GetAllImages.");
  }

  // second route: walk the tables themselves
  try {
    var tables = doc.GetAllTables ? doc.GetAllTables() : [];
    p("Tables found: " + tables.length);
    var seen = 0, found = 0;
    tables.slice(0, 5).forEach(function (t, ti) {
      var rows = t.GetRowsCount();
      for (var r = 0; r < rows && seen < 30; r++) {
        var row = t.GetRow(r), cells = row.GetCellsCount();
        for (var c = 0; c < cells; c++) {
          seen++;
          var cell = t.GetCell(r, c) || row.GetCell(c);
          var cont = cell.GetContent(), n = cont.GetElementsCount(), draws = 0;
          for (var k = 0; k < n; k++) {
            var el = cont.GetElement(k);
            try { if (el.GetAllDrawingObjects) draws += el.GetAllDrawingObjects().length; } catch (e) {}
          }
          if (draws) { found++; p("Table " + (ti + 1) + " row " + (r + 1) + " cell " + (c + 1) + ": " + draws + " drawing(s), row height raw=" + row.GetHeight()); }
        }
      }
    });
    p("Cells (first 30 scanned) containing drawings: " + found);
  } catch (e) { p("Table scan ERROR: " + e); }

  p("=== END DIAGNOSTIC ===");

  out.forEach(function (line) { console.log(line); });
  try {
    out.forEach(function (line) {
      var para = Api.CreateParagraph();
      para.AddText(line);
      doc.Push(para);
    });
  } catch (e) { console.log("Could not write into the document: " + e); }
})();
