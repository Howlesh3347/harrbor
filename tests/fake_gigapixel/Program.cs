// Stands in for Topaz Gigapixel on a test machine: the same names on the same
// kind of window. A second start hands its picture to the first one.
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Threading;
using System.Windows.Forms;

static class Program {
  static readonly string Inbox = Path.Combine(Path.GetTempPath(), "fake-gigapixel-inbox");

  [STAThread]
  static void Main(string[] args) {
    bool first;
    using (new Mutex(true, "fake-gigapixel", out first)) {
      Directory.CreateDirectory(Inbox);
      if (args.Length > 0) File.WriteAllText(Path.Combine(Inbox, Guid.NewGuid() + ".txt"), args[0]);
      if (!first) return;
      Application.Run(new Window());
    }
  }

  class Window : Form {
    readonly Button cloud = new Button { Text = "Cloud render", Left = 700, Top = 300, Width = 200, Height = 30 };
    int count;
    Label scale; string file;

    public Window() {
      Text = "Topaz Gigapixel"; Width = 960; Height = 600;
      foreach (var f in new[] { 2, 4, 6 }) {
        var b = new Button { Text = f + "x", Left = 700 + f * 25, Top = 40, Width = 45 };
        b.Click += (s, e) => { if (scale != null) scale.Text = f + ".00x"; };
        Controls.Add(b);
      }
      var export = new Button { Text = "Export 1 image", Left = 700, Top = 330, Width = 200, Height = 30 };
      export.Click += (s, e) => File.WriteAllText(Path.Combine(Path.GetTempPath(), "fake-gigapixel-wrong"), "export");
      Controls.Add(export); Controls.Add(cloud);
      cloud.Click += (s, e) => { Activate(); Render(file); };
      var look = new System.Windows.Forms.Timer { Interval = 200 };
      look.Tick += (s, e) => { foreach (var f in Directory.GetFiles(Inbox)) { var p = File.ReadAllText(f); File.Delete(f); Add(p); } };
      look.Start();
    }

    void Add(string path) {
      file = path; Text = Path.GetFileName(path);
      var row = new Panel { Left = 5, Top = 300 + 32 * count++, Width = 680, Height = 30 };
      row.Controls.Add(new Label { Text = Path.GetFileName(path), Left = 40, Top = 6, Width = 250, Height = 16 });
      scale = new Label { Text = "4.00x", Left = 320, Top = 6, Width = 50, Height = 16 };
      row.Controls.Add(scale);
      row.Controls.Add(new Label { Text = "Wonder v4", Left = 400, Top = 6, Width = 90, Height = 16 });
      var bin = new Button { Text = "", Left = 630, Top = 2, Width = 30, Height = 24 };
      bin.Click += (s, e) => { Controls.Remove(row); File.WriteAllText(Path.Combine(Path.GetTempPath(), "fake-gigapixel-removed"), path); };
      row.Controls.Add(bin); Controls.Add(row);
      WindowState = FormWindowState.Normal; Activate();
    }

    void Render(string path) {
      var to = Path.Combine(Path.GetDirectoryName(path), Path.GetFileNameWithoutExtension(path) + "-cloud-wonder 4-6x.png");
      File.WriteAllBytes(to, new byte[0]);
      var by = int.Parse(scale.Text.Substring(0, 1));
      var t = new System.Windows.Forms.Timer { Interval = 2500 };
      t.Tick += (s, e) => { t.Stop(); using (var a = new Bitmap(path)) using (var b = new Bitmap(a, a.Width * by, a.Height * by)) b.Save(to, ImageFormat.Png); };
      t.Start();
    }
  }
}
