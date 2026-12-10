# Euro-Office Helpers: complete guide

Built for: Contabo VPS (`ssh root@156.67.103.2`) running UmbrelOS, with Umbrel's Nextcloud app and
Umbrel's ONLYOFFICE Docs app (document server container `onlyoffice-nextcloud_documentserver_1`).
It also still works on Nextcloud All-in-One with Euro-Office (the earlier server). The installer finds
the container, settings file and plugin folder by itself.

Server IP used in this guide: `156.67.103.2`. On a different server, use that server's IP instead
(see section 10).

Contents: 1 Which window am I in? · 2 What the plugins do · 3 Install from scratch ·
4 Updating to a newer package · 5 After a Nextcloud / Euro-Office update removes the plugins ·
6 Uninstall · 7 Macros (no server access) · 8 Troubleshooting · 9 What was tested ·
10 Using this on a new server (new VPS / domain) · 11 Copy-unlock (copy allowed, downloads locked)

---

## 1. Which window am I in? (read this first)

Every command works in only one place.

| The prompt starts with | You are on | Use it for |
|---|---|---|
| `PS C:\Users\...>` | your LAPTOP (PowerShell) | `ssh ...`, `scp ...`, `cd ...` |
| `root@vmi3767056:~#` | the SERVER | `bash ...`, `docker ...` |

If you type `bash` or `docker` and get "not recognized", you are still on the laptop.
Run `ssh root@156.67.103.2` first and wait for the `root@...` prompt. Type `exit` to go back
to the laptop. Passwords do not show while you type them. "Permission denied, please try
again" means you mistyped it; type it again.

---

## 2. What the plugins do

### auto-sync-cc (content controls)
1. Select a content control, right-click, Content control settings, Tag.
2. Give every copy of the same value the SAME tag (for example `ClaimNo`). Different values get
   different tags. Tags are case-insensitive. A control with no tag is ignored.
3. All copies must match when the document is OPENED: make them identical, save, reopen.
4. After that, edit any copy and click outside it. Within 1 to 3 seconds the others update to
   the last edit. Only the text is copied; font, size and colour are never changed.
Skipped on purpose: a field you emptied, and two different copies edited at the same time.

### fit-images-menu (pictures in table cells)
Right-click inside a table. Two entries appear:

**Auto Resize Selected Cell Images**: drag across the cells that hold the pictures (clicking inside
one cell, or on its picture, also works), then click the entry. Only pictures in those cells change.

**Auto Resize Cell Images Toggle > Turn On / Turn Off**: while ON, a picture you paste into a cell is
fitted automatically a moment after you click out of that cell (up to about 2 seconds). Only the
new picture's cell changes. Pictures that were already there, or that you resize by hand later,
are left alone. While OFF nothing happens by itself. The menu marks the current state, and the
choice is remembered in your browser (it starts OFF).

How a picture is fitted:
- In a row with a fixed height, the picture is scaled (bigger or smaller, proportions kept) to fill
  the cell top to bottom. If the cell is too narrow for that, its width decides instead.
- In a row set to "Auto" height (such as a two-picture row), all selected pictures in that row get the
  SAME height: the largest at which each still fits its own cell's width. Blank space is at the sides.
- Pictures are centred. Row and table sizes are never changed. Pictures outside tables are never
  touched. A cell with more than one paragraph, or a sideways picture, is skipped.

---

## 3. Install from scratch

You need: the `euro-office-helpers.zip` file (in your Downloads folder), PowerShell on your laptop,
and the server password. You do NOT need to unzip it on the laptop: you send the zip, and the server
unpacks it.

**Step 1. Send the zip to the server.** On the LAPTOP (prompt `PS C:\...>`):
```
cd $HOME\Downloads
scp euro-office-helpers.zip root@156.67.103.2:/root/
```
Enter the password (nothing shows while typing). Wait for a line ending in `100%`. If it says the file
is not found, type `dir *.zip` and use the exact name shown.

**Step 2. Log in to the server.** Still on the laptop:
```
ssh root@156.67.103.2
```
Enter the password and wait for the `root@vmi3767056:~#` prompt. Now you are on the SERVER.

**Step 3. Unpack it.** On the SERVER:
```
cd /root
python3 -m zipfile -e euro-office-helpers.zip .
ls /root/euro-office-helpers
```
You should see `install.sh`, `plugins`, `macros`, `GUIDE.md` and a few other files.

**Step 4. Install.** On the SERVER:
```
bash /root/euro-office-helpers/install.sh
```
It copies the plugins into Euro-Office, registers them to start automatically and restarts Euro-Office
(about a minute). Wait for `SUCCESS`.

**Step 5. Use it.** In the browser press Ctrl+F5, then open a document. Test on a throwaway copy first.

### Installing only one plugin
Same steps, but at step 3 run one of:
```
bash /root/euro-office-helpers/install.sh install auto-sync-cc
bash /root/euro-office-helpers/install.sh install fit-images-menu
```
Plain `install.sh` installs every plugin whose folder is in `/root/euro-office-helpers/plugins`. To make a
plugin never install (also for auto-repair), delete its folder on the server, for example
`rm -rf /root/euro-office-helpers/plugins/fit-images-menu`.

### Notes
- The installer needs one extra file, `plugins.js`. It gets it by itself (from a copy it saved, from
  another plugin inside Euro-Office, or by download) and keeps a copy in the plugin folders. If all
  three fail it tells you what to download and where to put it.
- It keeps ONE untouched backup of the original server settings (`local.json.bak-original` inside the
  container), made the first time only.
- Running the installer again is always safe.
- If it says it found several containers, run:
  `CONTAINER=<name from docker ps> bash /root/euro-office-helpers/install.sh`

---

## 4. Updating to a newer package

1. LAPTOP: `cd $HOME\Downloads`, then send the new zip: `scp euro-office-helpers.zip root@156.67.103.2:/root/`
2. Log in: `ssh root@156.67.103.2`
3. SERVER: unpack over the old files: `cd /root` then `python3 -m zipfile -e euro-office-helpers.zip .`
4. SERVER: `bash /root/euro-office-helpers/install.sh` (add `install <plugin>` for just one).
5. Browser: close the document tab, reopen it, press Ctrl+F5. (If an old version keeps showing, press
   Ctrl+F5 once more.)

## 5. After a Nextcloud / Euro-Office update removes the plugins

Updating the ONLYOFFICE Docs app in Umbrel (or Nextcloud All-in-One rebuilding its containers) replaces the
document server container, and that deletes plugins. A normal restart does not. The files stay safe in
`/root/euro-office-helpers`, so reinstalling is one command.

**Am I affected?** On the SERVER: `bash /root/euro-office-helpers/install.sh status`
(`NOT INSTALLED` means yes; `OK` means no.) Typical signs: right-click entries gone, content controls no
longer sync.

**Reinstall:** `ssh root@156.67.103.2`, then `bash /root/euro-office-helpers/install.sh`, wait for SUCCESS,
Ctrl+F5 in the browser.

**Never think about it again (optional):** `bash /root/euro-office-helpers/install.sh autorepair on`
Every 10 minutes the server checks the plugins. If an update removed one, it reinstalls it by itself
(Euro-Office restarts once at that moment, so anyone editing may see a brief reconnect). Keep the
folder at `/root/euro-office-helpers` while this is on. Log: `/var/log/auto-sync-watch.log`.
Turn it off: `bash /root/euro-office-helpers/install.sh autorepair off`.

---

## 6. Uninstall

On the SERVER (after `ssh root@156.67.103.2`):

| What | Command |
|---|---|
| One plugin | `bash /root/euro-office-helpers/install.sh uninstall auto-sync-cc` (or `fit-images-menu`) |
| Everything | `bash /root/euro-office-helpers/install.sh uninstall` |

It removes the plugin files and their autostart entries, then restarts Euro-Office (about a minute).
Then, to leave nothing behind:
1. `bash /root/euro-office-helpers/install.sh autorepair off` (if you ever turned it on).
2. Optional: `rm -rf /root/euro-office-helpers` (the package; keep it if you may reinstall).
3. Browser: Ctrl+F5.

The server's original settings stay backed up in `local.json.bak-original` inside the container;
the uninstall only removes this package's entries from the live settings.

---

## 7. Macros (no server access needed)

The `macros` folder has the same features as one-click macros, for when you cannot reach the server:
- `sync-content-controls-macro.js`: syncs same-tag content controls when you click Run.
- `fit-images-in-cells.js`: fits ALL pictures in table cells in the whole document when you click Run.
  While `REPORT_IN_DOCUMENT = true` it adds a short report at the END of the document (delete those
  lines, then set it to false).

Use: Plugins > Macros > + (new), paste the file's contents, Save, Run. Ctrl+Z undoes a run. When replacing
a macro: select all its code, delete, paste the new one, Save.

---

## 8. Troubleshooting

| Symptom | What to check |
|---|---|
| `bash` or `docker` "not recognized" | You are on the laptop. Section 1. |
| Installer: "no plugin folders found" | The package must be unpacked at `/root/euro-office-helpers` on the server (section 3, steps 1 to 3). `ls /root/euro-office-helpers/plugins` should list two folders. |
| Installer: "several possible containers" | `CONTAINER=<name> bash /root/euro-office-helpers/install.sh` (names from `docker ps`). |
| Installer: "no running container" | `docker ps`: is the document server running? On Umbrel, open the ONLYOFFICE Docs app page and restart it. |
| Installer: "could not get plugins.js" | Follow what it prints (download the file in a browser, `scp` it into `/root/euro-office-helpers/plugins/auto-sync-cc/`, run again). |
| Plugin worked, then stopped | An update removed it. Section 5. |
| Content controls do not sync | Copies identical when the document was opened? Tags identical? Ctrl+F5? |
| Right-click entries missing | `install.sh status`; then close and reopen the document and press Ctrl+F5. |
| Entries show a submenu arrow, or clicking does nothing | You have an old version. Update (section 4). |
| Toggle is ON but a picture is not fitted | Wait about 2 seconds after clicking out of its cell. The picture must be new in that cell (existing ones are left alone). Use "Auto Resize Selected Cell Images" for those. |
| A picture is not fitted | Its cell may have more than one paragraph or the picture is turned sideways: those are skipped. |
| Still nothing | Browser F12 > Console, type `ARCI` in the filter box, repeat the action and read the lines; red errors mentioning `plugins.js` also matter. |

Never paste `local.json` anywhere; it contains the server's secret keys.

---

## 9. What was tested

- Tested on the real server and in real documents: both plugins' features (content-control sync, the
  Selected button, the Toggle), the install steps, the settings change and restart.
- Tested on simulated servers only: the installer's install-one, uninstall-one, status, repair and auto-repair
  paths in this package layout.
- Not tested: a real Nextcloud All-in-One update followed by auto-repair; other servers. After a major
  Nextcloud or Euro-Office update, try the plugins on a throwaway document first.
- Picture fitting (version 1.2.0) uses only the editor's public commands (selected cells, row height,
  column width), because ONLYOFFICE 10 hides the internal records the older versions read. Tested on the
  Umbrel server (ONLYOFFICE Docs 10.0.0): a 100 mm photo row was fitted correctly. Cell margins are
  assumed to be the Word default (1.9 mm each side).
- Rows with two or more cells (like a two-picture aerial row): all chosen pictures in the row get the same
  height, the largest at which each fits its own cell's width. Rows with one cell: the picture fills the row
  height, or the cell width if that is tighter.

---

## 10. Using this on a new server (new VPS / domain)

**Short answer: it should work on another server of the same kind, but I have only tested it on this
one.** The plugins live inside the Euro-Office container on the server, so your domain name does not
matter to them. Follow section 3 on the new server with the changes below.

### What changes
| Item | On the new server |
|---|---|
| IP address | Use the new server's IP in every `scp` and `ssh` command (this guide shows `156.67.103.2`). |
| Login | Whatever that server uses: its root password, or an SSH key. If it uses a key, add `-i <path-to-key>` to both `scp` and `ssh`. |
| Prompt text | Will show a different server name than `vmi3767056`. The `root@` start is what matters. |
| Domain / HTTPS | Nothing to change. The plugins are loaded by Euro-Office through your normal domain. |
| Container name | The installer finds it by itself. If it finds several, use `CONTAINER=<name from docker ps>`. |
| Settings and plugin folders | Found by the installer; nothing to type. |
| First connection | `ssh` asks "Are you sure you want to continue connecting?" the first time: type `yes`. |
| Your documents | Not touched. |

### Needed on the new server
1. **Docker**, with Euro-Office (or ONLYOFFICE Document Server) running as a Docker container. The installer
   checks `docker ps` for a name containing euro-office, onlyoffice or documentserver. This is the normal
   Nextcloud All-in-One layout.
2. **Root access over SSH**, and `python3` on the server (the installer stops with a clear message if either is
   missing; most Ubuntu/Debian servers have python3).
3. **Internet access from the server** only if it must download `plugins.js` (usually it copies it from inside
   the container instead).
4. A **Euro-Office / ONLYOFFICE version that supports plugins** (the content-control sync needs plugin
   support; the right-click entries need plugin context-menu support, which older versions lack).

### Will NOT work without changes
- Document Server installed directly on the host (no Docker): the installer needs Docker. The plugin files
  would have to be copied by hand into that server's `sdkjs-plugins` folder and the GUIDs added to
  `services.CoAuthoring.plugins.autostart` in `local.json`. (The GUIDs are at the top of `install.sh`.)
- Hosted/cloud Nextcloud or ONLYOFFICE where you have no server access. Use the macros (section 7).
- A very different Euro-Office/ONLYOFFICE version: the picture fitting reads internal table data and may
  stop measuring (it then leaves pictures alone and says so in the report when you use the macro).

### Checklist for a new server
1. Send the zip with `scp` to the new IP (section 3, step 1).
2. `ssh` in and unpack (steps 2 and 3).
3. `bash /root/euro-office-helpers/install.sh` (step 4). If it stops with an error message, the message says what
   is missing; section 8 lists the common ones.
4. `bash /root/euro-office-helpers/install.sh status` should show both plugins INSTALLED.
5. Ctrl+F5 in the browser and test on a throwaway document.
6. Optional: `bash /root/euro-office-helpers/install.sh autorepair on`.

---

## 11. Copy-unlock (copy allowed, downloads locked)

When downloads are blocked (a share without download, or the ONLYOFFICE "disable download" setting), the
connector also blocks COPYING text. `copy-unlock.sh` changes that one rule so people can copy, while
download and print stay blocked. It edits one line in the Nextcloud ONLYOFFICE app; a backup of the
original file is kept next to it (`.bak-original`).

On the SERVER (after `ssh root@156.67.103.2`):

| What | Command |
|---|---|
| Turn copying on | `bash /root/euro-office-helpers/copy-unlock.sh` |
| Check | `bash /root/euro-office-helpers/copy-unlock.sh status` |
| Undo | `bash /root/euro-office-helpers/copy-unlock.sh undo` |
| Re-apply by itself after app updates | `bash /root/euro-office-helpers/copy-unlock.sh autorepair on` (`off` to stop) |

After turning it on, reload the document with Ctrl+F5. An update of the ONLYOFFICE app in Nextcloud
puts the block back: run the first command again, or turn on autorepair. It works with the `onlyoffice`
app (Umbrel) and the `eurooffice` app (All-in-One) and finds the Nextcloud container by itself
(override with `NC=<name from docker ps>`).
