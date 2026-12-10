/**
 * DIAGNOSTIC 2 (ONLYOFFICE / Euro-Office): which table commands does THIS editor offer?
 *
 * Purpose: find out whether there is any way to read a table row's height and a
 * cell's width, so the fit macro can find each picture's box by itself.
 * It changes nothing in your document except adding report lines at the very END
 * (delete them afterwards, or press Ctrl+Z). Run it on a copy.
 */
(function () {
  var doc = Api.GetDocument();
  var out = ["=== DIAGNOSTIC 2 (delete these lines) ==="];
  function p(s) { out.push(String(s)); }
  function cut(s, n) { s = String(s); return s.length > n ? s.slice(0, n) + " ...(" + s.length + " chars)" : s; }
  function names(o, re) {
    var a = [];
    try { for (var k in o) { try { if (typeof o[k] === "function" && (!re || re.test(k))) a.push(k); } catch (e) {} } } catch (e) {}
    return a.sort().join(", ");
  }
  function json(v) { try { return typeof v === "string" ? v : JSON.stringify(v); } catch (e) { return "(cannot stringify: " + e + ")"; } }

  var imgs = [];
  try { imgs = doc.GetAllImages() || []; } catch (e) { p("GetAllImages ERROR " + e); }
  var img = null, cell = null;
  for (var i = 0; i < imgs.length; i++) {
    try { var c = imgs[i].GetParentTableCell(); if (c) { img = imgs[i]; cell = c; break; } } catch (e) {}
  }
  if (!cell) { p("No picture inside a table cell was found."); }
  else {
    var row = null, table = null;
    try { row = cell.GetParentRow(); } catch (e) { p("GetParentRow ERROR " + e); }
    try { table = cell.GetParentTable(); } catch (e) { p("GetParentTable ERROR " + e); }

    p("ROW commands: " + (row ? names(row) : "(no row)"));
    p("CELL commands: " + names(cell));
    p("TABLE commands (size related): " + (table ? names(table, /Width|Height|Pr$|JSON|Margin|Grid|Size|Layout|Indent|Padding/i) : "(no table)"));
    p("PICTURE commands (size/crop/wrap): " + names(img, /Size|Width|Height|Crop|Scale|Wrap|Aspect|Fill/i));

    // ToJSON may carry row/cell properties such as height and width
    [["row", row], ["cell", cell]].forEach(function (pair) {
      var o = pair[1]; if (!o) return;
      try { p(pair[0] + ".ToJSON(): " + cut(json(o.ToJSON()), 700)); } catch (e) { p(pair[0] + ".ToJSON ERROR: " + e); }
    });
    if (table) { try { p("table.ToJSON(): " + cut(json(table.ToJSON()), 400)); } catch (e) { p("table.ToJSON ERROR: " + e); } }

    // the editor's own internal objects, if the macro can reach them
    try { p("row internals: keys=" + cut(Object.keys(row).join(","), 200)); } catch (e) {}
    try {
      var R = row.Row;
      p("row.Row exists: " + (R ? "yes" : "no"));
      if (R) {
        p("row.Row height commands: " + names(R, /Height/i));
        try { p("row.Row.Get_Height(): " + cut(json(R.Get_Height()), 200)); } catch (e) { p("Get_Height ERROR " + e); }
        try { p("row.Row.Pr: " + cut(json(R.Pr), 400)); } catch (e) { p("row Pr ERROR " + e); }
      }
    } catch (e) { p("row.Row ERROR " + e); }
    try {
      var C = cell.Cell;
      p("cell.Cell exists: " + (C ? "yes" : "no"));
      if (C) {
        p("cell.Cell width/margin commands: " + names(C, /Width|Get_W|Margin|^Get_Pr/i));
        try { p("cell.Cell.Get_W(): " + cut(json(C.Get_W()), 200)); } catch (e) { p("Get_W ERROR " + e); }
        try { p("cell.Cell.Pr: " + cut(json(C.Pr), 400)); } catch (e) { p("cell Pr ERROR " + e); }
      }
    } catch (e) { p("cell.Cell ERROR " + e); }
    try {
      var T = table.Table;
      p("table.Table exists: " + (T ? "yes" : "no"));
      if (T) {
        try { p("table.Table.TableGridCalc: " + cut(json(T.TableGridCalc), 300)); } catch (e) {}
        try { p("table.Table.TableGrid: " + cut(json(T.TableGrid), 300)); } catch (e) {}
      }
    } catch (e) { p("table.Table ERROR " + e); }
  }
  p("=== END DIAGNOSTIC 2 ===");

  out.forEach(function (line) { console.log(line); });
  try {
    out.forEach(function (line) { var para = Api.CreateParagraph(); para.AddText(line); doc.Push(para); });
  } catch (e) { console.log("Could not write into the document: " + e); }
})();
