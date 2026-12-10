# Server Kit: Simple Guide

Nov 26, 2026 · Talha  (the same text is in the doc "Server Kit: Simple Guide")

This is how your server works and how to rebuild it. Two installers do the work: **installer 1** sets up UmbrelOS, Nextcloud and ONLYOFFICE on a fresh server, and **installer 2** adds everything we built on top. What's left by hand is a few clicks in Contabo (and in Cloudflare if you don't give the installer a Cloudflare API token).

## At a glance

```
  You ------------------\           +-------------------------------------------------+
  harrbor.com     \          | Contabo VPS 156.67.103.2                        |
                          v         | Firewall: only SSH comes in                     |
                  +----------------+|  +-------------------------------------------+  |
  You + team ---->|  Cloudflare    ||  | UmbrelOS (dashboard, port 80)             |  |
  urbanscape.space|  HTTPS padlock |<-------- Cloudflare Tunnel app (connects out) |  |
                  |  routes each   ||  |   Nextcloud            port 8081          |  |
                  |  address       ||  |   ONLYOFFICE Docs      port 5672          |  |
                  |  lock-down,    ||  |   (Studio's menu loads in this dashboard) |  |
                  |  speed rules   ||  +-------------------------------------------+  |
                  +----------------+|  Umbrel Studio service      port 8790           |
                                    |  App router (app addresses) port 8791           |
                                    |                                                 |
  Your laptop --- SSH, port 22, the only way in ----------------------------------->  |
                                    +-------------------------------------------------+
```

The tunnel app inside Umbrel connects out to Cloudflare, and Cloudflare sends each web address down it to the right app. Nothing waits for connections from outside except SSH.

## What each part does

Everything runs on one rented server at Contabo. Nothing on it is reachable from the internet directly: people only get in through Cloudflare.

| Part | What it does for you | Where you see it |
| --- | --- | --- |
| **Contabo VPS** | The rented computer everything runs on (Ubuntu 24.04, IP 156.67.103.2). | Contabo control panel |
| **Contabo firewall** | Blocks every way in except SSH (your command-line login). | Contabo panel → Network Services → Firewall |
| **Docker** | Runs each program in its own sealed box (a "container"), so they don't interfere. | `docker ps` on the server |
| **UmbrelOS** | Your personal dashboard and app store. Installs and updates the other apps for you. | https://harrbor.com |
| **Cloudflare Tunnel** (an Umbrel app) | A private line from your server out to Cloudflare. Cloudflare then shows your sites to the world with the padlock (HTTPS), so no web ports are open and no certificates need renewing. | Cloudflare → Networking → Tunnels → `vps` |
| **Nextcloud** (an Umbrel app) | Team files: upload, share, sync to laptops. | https://urbanscape.space |
| **ONLYOFFICE Docs** (an Umbrel app) | The document editor that opens Word, Excel and PowerPoint files inside Nextcloud. | Opens when you click a document in Nextcloud |
| **Document plugins** | *Auto-sync*: boxes (content controls) with the same tag stay identical. *Fit images*: right-click a table to fit pictures into their cells. | Inside the editor |
| **Copy-unlock** | Lets people copy text from shared documents even when downloading is switched off. | Nextcloud shares without download |
| **Umbrel Studio** | Your own add-on to the dashboard: custom wallpapers (rotation, per-phone framing), transparency and blur, icons, themes and a day/night schedule, layout, backup, and "Lighter effects" that keep phones smooth. | Dashboard → Settings: **Appearance** (under Wallpaper), plus Harrbor rows (gold outline) next to App settings, Backups, Software update and Advanced settings; full AI server access is inside AI agents (MCP); "Harrbor classic" at the end opens the old all-in-one window |
| **Foto Scale + Gigapixel + Immich Compare** | Right-click (browser) or Share (phone) sends photos straight to Immich; Immich **Upscale** queues `Wonder 4 · 6x` jobs processed by your Windows PC in Topaz Gigapixel, saved as WebP q90, and stacked on top of originals; **Compress WebP** shrinks large files directly on the server without upscaling; **Compare** opens a max-resolution split slider on any stack. | Browser menu / Phone share / `immich.harrbor.com` |
| **App router** (part of Studio) | Gives every Umbrel app its own web address, like `immich.harrbor.com`, so clicking an app icon just works, and lets apps open as windows inside the dashboard tab. Apps you install later get one automatically. Apps that normally ask for your Umbrel login still do (one tap, through the dashboard). | Click any app icon |
| **Cloudflare speed settings** | Caching rules and switches that make the dashboard load faster and pick up Studio changes quickly. | Cloudflare → harrbor.com → Caching / Rules |

The two websites work independently: harrbor.com is yours alone; urbanscape.space is for you and your team.

## What is in the kit

Everything comes in one zip. **The best copy is the one Studio makes:** dashboard → Settings → **Harrbor backups** (under Backups) → **Harrbor Setup for Windows**. It contains the version of UmbrelOS running at that moment, this server's settings, and your Studio wallpapers, icons and themes, so a rebuild comes back exactly as it is now. It holds no passwords or tokens. Keep it on your laptop and in Nextcloud, and download a fresh one after big changes.

| File or folder | What it is |
| --- | --- |
| `1-install-base.sh` | **Installer 1:** Ubuntu updates, Docker, UmbrelOS (the tested version, pinned), your Umbrel account, the Umbrel apps, the Cloudflare tunnel, Nextcloud + ONLYOFFICE in working order. |
| `2-install-custom.sh` | **Installer 2:** Umbrel Studio, app addresses, apps inside the dashboard, instant start, your Studio settings and pictures, document plugins, copy-unlock, Cloudflare speed rules. |
| `setup.sh` | The menu behind both installers: run single steps, check status, change settings. |
| `versions.lock` | The exact versions the installers use (UmbrelOS's fingerprint, the apps). |
| `steps/`, `lib/` | The installers' parts, one file per feature (for whoever adds features: `DEVELOPING.md`). |
| `README.md`, `CHANGELOG.md` | The quick start; what changed in each version. |
| `GUIDE-simple.md`, `HANDOVER-technical.md` | This guide; the technical write-up for an engineer or another AI. |
| `cloudflare/` | The cache rules explained. (All Cloudflare settings, filled in for your server, are written to `cloudflare-ready/`.) |
| `umbrel-studio/`, `euro-office-helpers/` | Umbrel Studio and the document plugins, each with its own installer (the installers use them for you). |

On the server, the kit lives in `/root/server-kit`. **Leave that folder where it is:** the document plugins and copy-unlock check every 10 minutes, using the scripts in it, and put themselves back after updates.

**Not in the kit, keep these yourself:** your root password, your Umbrel and Nextcloud passwords, your Cloudflare API token (if you made one), and your team files (the Nextcloud desktop app keeps a copy on your laptop; a server backup to object storage is planned).

## Rebuild from scratch

Allow about an hour, most of it waiting. Commands go in **PowerShell** on your laptop (paste with a right-click, press Enter, wait for it to finish).

**Part 1: a clean server** (by hand, about 15 minutes)

1. Save anything you need first: team files from Nextcloud (Files → select all → Download), and a fresh **Harrbor Setup for Windows** from Studio. Reinstalling erases everything.
2. Contabo panel → your VPS → **Reinstall** → **Ubuntu 24.04** (plain, no apps or panels). Set a new root password and save it in your password manager.
3. Contabo panel → **Network Services → Firewall**: one inbound rule, TCP port 22, from anywhere. Assign it to the VPS and turn it on.
4. Optional but saves most of the clicking: make a **Cloudflare API token** (see below).
5. On your laptop, forget the old server, send the kit up and log in (use the zip's real name):
   ```
   ssh-keygen -R 156.67.103.2
   scp server-kit-harrbor.com-20261126.zip root@156.67.103.2:/root/server-kit.zip
   ssh root@156.67.103.2
   ```
   Type `yes` when asked, then the root password (nothing shows while you type).

**Part 2: installer 1** (20–40 minutes, mostly waiting)

6. On the server:
   ```
   cd /root && python3 -m zipfile -e server-kit.zip . && bash server-kit/1-install-base.sh
   ```
7. It asks about this server: IP (found for you), dashboard domain, team domain (`-` for none), the document editor's address. The old server's answers are offered; press Enter to keep each. Then it asks for the Cloudflare API token (Enter to skip), and your name and a password for the new Umbrel account.
8. It then works through its steps by itself. If you gave it a token it also does all of Cloudflare: the tunnel, giving the tunnel's key to Umbrel, routes, DNS records and the office lock-down rule. Without a token it stops at the Cloudflare parts, shows exactly what to click (filled in with your values) and waits for Enter.
9. At the end you get a summary: every line **done**, **skipped** (it says what's needed) or **FAILED** (the reason is on screen and in `/var/log/server-kit.log`). Fix the cause and run the same command again: finished steps are skipped.

**Part 3: installer 2** (about 5 minutes)

10. On the server: `bash /root/server-kit/2-install-custom.sh`. It installs Studio and puts back your Studio settings and pictures from the kit (it asks before replacing any it finds). It then adds the document plugins and copy-unlock, and with a token, the Cloudflare speed rules and app addresses.

**Part 4: finish** (by hand)

11. Open **https://harrbor.com** and press Ctrl+F5. Your dashboard should look as before.
12. Nextcloud: its first login is shown in Umbrel (App Store → Nextcloud). Open **https://urbanscape.space**, log in, change the admin password, create your team's accounts, upload the saved files.
13. Two-factor login: Umbrel → Settings → Two-factor authentication; Nextcloud → Personal settings → Security → TOTP.
14. Check everything: `bash /root/server-kit/setup.sh status`. Every line should say OK.

### Cloudflare API token (optional)

With a token, the installers do all the Cloudflare work themselves; without one you click it in by hand. It's made once and lets the installers change your domains' settings, so treat it like a password.

1. Cloudflare → profile icon (top right) → **My Profile → API Tokens → Create Token → Create Custom Token**.
2. Name it `server-kit`. Add these **permissions**:
   - Account → **Cloudflare Tunnel** → Edit
   - Zone → **DNS** → Edit
   - Zone → **Cache Rules** → Edit
   - Zone → **Zone Settings** → Edit
   - Zone → **Transform Rules** → Edit
   - Zone → **Zone WAF** → Edit
   - Zone → **Cache Purge** → Purge
   - Account → **Workers Scripts** → Edit
   - Account → **Workers KV Storage** → Edit
   - Zone → **Workers Routes** → Edit
   - Zone → **Origin Rules** → Edit
3. **Account resources:** your account. **Zone resources:** Include → Specific zone → harrbor.com, and add urbanscape.space.
4. **Continue to summary → Create Token**, and copy it (Cloudflare shows it once). Paste it when the installer asks.

The installer can keep it on the server (`/root/.server-kit`, readable by root only) for later runs. To add or replace it any time: `bash /opt/server-kit/setup.sh cloudflare-token`, then `bash /opt/server-kit/setup.sh install speed` applies the Cloudflare settings. It's never put into the downloaded installers. To remove it: `rm /root/.server-kit/cloudflare-api-token`, and delete it in Cloudflare.

**Automatic caching for new apps.** With the token saved, `install speed` also schedules a check that runs within 30 minutes of a new app appearing, and weekly anyway. It looks at the files each site loads, and lets Cloudflare keep the ones Cloudflare was skipping but the app itself marks public and long-lived (one rule per domain, `server-kit: auto-static-files`). Pages, private data, cookies and apps behind the Umbrel login are never kept. Studio shows a notice when it adds something, or if the domain's 10 free cache rules are full. Run it by hand: `bash /opt/server-kit/setup.sh autocache` (`--dry-run` to only look).

## Using the installer

Both installers run through `setup.sh`, which also has a menu: `bash /root/server-kit/setup.sh`. Move with the arrow keys, tick with **Space**, confirm with **Enter**. Anything can be run again safely: it only changes what's missing.

| Menu choice | What happens |
| --- | --- |
| Installer 1 / Installer 2 | The same as running `1-install-base.sh` / `2-install-custom.sh`. |
| Install or update single steps | Tick boxes for each step (list below), marked [1] or [2] for the installer they belong to. |
| Check what is installed and working | One line per part, OK or NOTE, plus a test of your web addresses through Cloudflare. |
| Show the steps you do by hand | The by-hand list, with your IP and domains filled in. |
| Show the Cloudflare settings | Everything to click in Cloudflare, filled in (for when there's no API token). |
| Remove an add-on | Removes Studio, the document plugins or copy-unlock. Never touches Umbrel, Nextcloud or your files. |
| Change server IP, domains, ports | Asks the server questions again (next section). Saved in `/etc/server-kit.conf`. |

| Step | Installer | What it does |
| --- | --- | --- |
| base | 1 | Updates the system, adds the basic tools and Docker. Waits if Ubuntu is busy updating itself. |
| umbrel | 1 | Writes Umbrel's settings file with the tested version and starts it. |
| pin | 1 | Makes sure Umbrel stays on the tested version (on an existing server: just fixes the settings file, no restart). |
| account | 1 | Creates your Umbrel account (asks for your name and a password). |
| apps | 1 | Installs the Umbrel apps from `versions.lock`, and says if one is newer than the tested version. |
| tunnel | 1 | Connects the Cloudflare Tunnel app (with a token: creates the tunnel and gives the app its key). |
| cloudflare | 1 | Tunnel routes, DNS records, the office lock-down rule (with a token; otherwise shows what to click). |
| nextcloud | 1 | Tells Nextcloud its address is urbanscape.space behind HTTPS, splits big uploads into 50 MB pieces, adds the `occ` shortcut. |
| onlyoffice | 1 | Installs the ONLYOFFICE connector in Nextcloud and points it at office.urbanscape.space. |
| twofactor | 1 | Installs the app that adds phone codes to Nextcloud logins. |
| studio | 2 | Installs Studio and the app router; keeps them in the dashboard after Umbrel updates. |
| restore | 2 | Puts back the Studio settings and pictures saved in the kit. |
| plugins | 2 | Installs auto-sync and fit images into the editor, and keeps them installed after updates. |
| copyunlock | 2 | Turns on copy-unlock and keeps it on after updates. |
| immichlite | 2 | Turns off Immich's face recognition and smart search (lighter on a 3-core server). Set `IMMICH_ML=on` in the settings to keep them. |
| speed | 2 | Studio's routes, app addresses, cache rules and speed switches in Cloudflare, then clears its cache. |

Without the menu, for example to redo only Studio and the plugins: `bash /root/server-kit/setup.sh install studio plugins`.

### New server or new domains

The installer asks for everything that changes between servers the first time it runs on a server. You can redo it any time with `bash /root/server-kit/setup.sh settings` or menu → **Change server IP, domains, ports**. Each answer is checked; a typo is asked again.

| Question | Example | Notes |
| --- | --- | --- |
| Server IP | 156.67.103.2 | Shown in the Contabo panel; filled in for you |
| Dashboard domain | harrbor.com | Must be in your Cloudflare account |
| Team domain | urbanscape.space | Type `-` if this server has no Nextcloud: the Nextcloud parts then disappear from the menu, the checklist and the Cloudflare files |
| Document editor address | office.urbanscape.space | Suggested for you from the team domain |
| *Advanced (optional):* tunnel name, Nextcloud port, ONLYOFFICE port, Studio port, app router port | vps, 8081, 5672, 8790, 8791 | Only change these if they are different on the new server |
| Cloudflare API token (asked by the installers) | — | Optional; see "Cloudflare API token" above. Kept apart from these settings |

After you save, the installer writes your Cloudflare settings, filled in with these values, to `/root/server-kit/cloudflare-ready/`: the tunnel routes, the office lock-down rule and the speed rules, ready to copy and paste. Menu → **Show the Cloudflare settings** shows the same text. Everything else (the checklist, the status check, the Nextcloud and ONLYOFFICE settings) uses the new values automatically.

## Everyday tasks

"On the server" means after `ssh root@156.67.103.2`.

| I want to… | Do this |
| --- | --- |
| Set up a new server | Get **Harrbor Setup** from Settings → Backups (Harrbor backups) → Rebuild on a new server → Harrbor Setup for Windows → Download. Double-click it on your PC, type the server's IP, then its root password in the black window. The wizard opens in your browser: settings, Cloudflare token, what to install, your Umbrel login, Install. Keep the black window open until the wizard says it's closed. |
| Let an AI work on the server | Settings → **AI agents**: create a connection and give the AI the message Umbrel shows (Studio makes its address `https://`). For full root access, switch **Supercharge** on there with your PIN; it turns itself off when the timer ends. Optional: **Terminal opens the server's shell**. |
| Update an app safely | Press the app's **Update** button as usual: Harrbor asks first, says whether that version was tested, saves a restore point and then updates. **Settings → Software update → Tested versions** shows anything running untested. |
| See what needs updating | Studio → **Updates** → **Check for updates**. It asks Ubuntu, Docker Hub and Umbrel what is new and changes nothing. |
| Update Ubuntu, UmbrelOS or an app | Studio → **Updates**, then the button next to it. Each update first saves a version of your setup and records what changed. If Docker is among Ubuntu's updates, your sites are offline for 2–3 minutes. When Ubuntu asks for a restart, use **Restart the server**. |
| Undo an update | Studio → Updates → **Saved versions** → **Go back to this**. It brings back UmbrelOS's version, Studio, the app router, the installers and their settings (your current setup is saved first, so you can return). It **cannot** undo Ubuntu updates or app updates (apps convert their data); for those, take a Contabo snapshot (Contabo panel → your VPS → Snapshots) before updating. |
| Something broke after an update | Studio → Updates → **History** → **Details** on that update → **Copy report for Claude**, and paste it to me. It holds what was done, what changed, the server's health and the log (no passwords or tokens). Without the dashboard: `bash /root/server-kit/setup.sh report` over SSH. |
| Install a new Studio or kit version I sent you | Studio → Updates → **Install a kit file…** and choose the zip. No command line. |
| Update Umbrel itself (command line) | UmbrelOS is pinned, so it never changes by surprise. When you want a newer one: first Studio → Backup → **Harrbor Setup for Windows** (your way back), then on the server `bash /root/server-kit/setup.sh update-umbrel`. It shows old and new, asks, switches and puts Studio back. If something looks wrong afterwards, tell me (or go back: set the old fingerprint from `/opt/umbrel/docker-compose.yml.before-*` and run `setup.sh install pin`). |
| Keep a rebuild kit | Studio → Backup → **Harrbor Setup for Windows**. One Windows executable (`Harrbor-Setup-<version>.exe`) with the full Server Kit (`setup.sh` modules, Studio, Supercharge, Harrbor) and the browser Setup wizard. No passwords or tokens. |
| Update Nextcloud, ONLYOFFICE and other apps | Dashboard → App Store → Updates. The plugins and copy-unlock put themselves back within 10 minutes. |
| Check that everything is fine | On the server: `bash /root/server-kit/setup.sh status` |
| Restart everything | On the server: `reboot`. Everything starts again by itself. |
| Add or remove a team member | Nextcloud → avatar → Accounts |
| Change wallpapers, themes, icons, layout | Dashboard → Settings → Appearance. Saved on the server, so every device shows the same. |
| Frame a wallpaper for phone or computer | Studio → Wallpapers → **Adjust** under the picture. |
| Make phones smoother (or get the glass back) | Studio → Optimizations → Lighter effects: Off, Phones only, Everywhere. |
| Back up Studio | Studio → Backup → **Download backup** (or **Save on server only**). One file holds all settings and pictures; the server keeps the last 10 under **Saved backups**, each with Restore, Keep, Download and Delete. |
| Keep everything safe | The off-site backup (Harrbor backups > Off-site) saves the whole server, encrypted, to your Hetzner Storage Box every night. Download the Android signing key once (Apps > Android signing key > Download, needs your PIN) and keep it private. |
| Install a newer Studio from a new kit (command line) | Easiest: Studio → Updates → Install a kit file. By hand: send the new zip up and unpack it (Rebuild steps 5–6), then run `bash /root/server-kit/setup.sh install studio speed`. With a Cloudflare token saved, that also clears Cloudflare's copy of the Studio files; without one, purge them by hand (`cloudflare/cache-rules.md`). |
| Add a new feature to the installers | Ask me (or an engineer) to add it as a new step: `DEVELOPING.md` explains how. It then becomes part of the next Harrbor Setup for Windows. |
| Load the dashboard without Studio (if it ever misbehaves) | Open `harrbor.com/?studio=off`. **This stays off in that browser** until you open `harrbor.com/?studio=on`. |
| Open apps inside the dashboard, or in their own tabs | Studio → **Optimizations** → Open apps inside the dashboard. On: apps open as windows in the same tab, with a bar at the top to switch, reload (↻), pop out (↗) or close (×); **Home** or the Back button returns to the dashboard, and the pill at the top right brings the apps back. Off: each app opens in its own tab. Nextcloud always opens in its own tab. |
| Make the dashboard open instantly on a device (or stop it) | Studio → **Optimizations** → Keep a copy on this device. When Umbrel itself was updated, a small "Your dashboard was updated · Reload" note appears. "Clear the saved copy" starts fresh. `?studio=off` also removes it. |
| Name the dashboard when it is installed as an app | Studio → **Customizations** → Installed as an app → Name and Colour. |
| Use the dashboard like an app on Windows | Firefox 143 or newer (from mozilla.org, not the Microsoft Store version before 150) → harrbor.com → the **web apps** button at the right of the address bar → **Add to taskbar**. It gets its own window, taskbar icon and Start menu entry. To remove it: the same button in its window moves it back into Firefox. |
| Get the Harrbor app (Windows or Android) | Studio → **Apps** → **Build both** (the first build takes 10–15 minutes; later ones a few), then **Download** next to Windows or Android. Windows: run the setup (it installs for your user; if Windows says "protected your PC", choose **More info → Run anyway**). Android: open the .apk and allow installing from that app the first time. Harrbor has the browser engine built in and keeps the dashboard's code on the device. |
| Keep Harrbor up to date | The server rebuilds by itself when Firefox releases a new engine or a kit changes Harrbor (it checks every 6 hours), or press Studio → Apps → **Build and push update**. Within 30 minutes Harrbor shows a "Harrbor update ready" notice; press **Update** (Android) or **Update and restart** (Windows) when it suits you. Nothing installs before you press it, and your data stays. Switch automatic rebuilds off in Studio → Apps. |
| Limit how much space Harrbor uses | Studio → Apps → **Storage each app may use** (2–50 GB). Program files come first, photos and documents use what is left. |
| Back up Harrbor's Android key | Once, after the first build: copy `/root/.server-kit/harrbor` from the server to somewhere safe (WinSCP, or `scp -r root@156.67.103.2:/root/.server-kit/harrbor .`). Without it, phones would need Harrbor uninstalled and installed again after a server rebuild. |
| Use the dashboard like an app on your phone | Firefox on Android → harrbor.com → menu (⋮) → **Add app to Home screen** (or **Install**). Opens full screen with your Studio name, colour and icon. |
| Open or install an Umbrel app | Just click its icon. It opens at `https://<app name>.harrbor.com` (Immich at `immich.harrbor.com`); new apps work straight away, nothing to set up. Nextcloud still opens at urbanscape.space. Big uploads (over 100 MB in one go) can fail through Cloudflare; Immich's phone app splits them, so it is fine. |

## When something goes wrong

Start with `bash /root/server-kit/setup.sh status`: it usually names the broken part.

| What you see | Fix |
| --- | --- |
| Cloudflare page **Error 1033** | The tunnel is down. Umbrel → Cloudflare Tunnel app → **Save & Restart**. |
| Cloudflare page **502 Bad Gateway** | The app behind that address is not running, or its route in the tunnel has the wrong port. Check `cloudflare-ready/1-tunnel-routes.txt` in the kit on the server (or run `bash setup.sh cloudflare`). |
| Dashboard stuck on **Loading** | Usually your internet connection, not the server: Umbrel's live connection is being cut on the way. Refresh; try mobile data, another browser, or the Cloudflare 1.1.1.1 app with WARP on. |
| Nextcloud: **Access through untrusted domain** | Run the installer and tick **Nextcloud settings for the team domain**. |
| Nextcloud keeps sending you back to the login page | Same as above (it sets the HTTPS setting). |
| Documents won't open in the editor | Check https://office.urbanscape.space/healthcheck says `true`. Then tick **Connect Nextcloud to ONLYOFFICE Docs** in the installer, or Nextcloud → Administration settings → ONLYOFFICE → Save. |
| Auto-sync, fit images or copying stopped working after an update | Wait 10 minutes (they repair themselves), or tick them again in the installer. |
| Big files fail in the Nextcloud desktop app | On your laptop open `%APPDATA%\Nextcloud\nextcloud.cfg`, add `maxChunkSize=50000000` under `[General]`, restart the app. |
| Clicking an app icon gives an error or "No app called …" | Press Ctrl+F5 on the dashboard (Studio sends icons to the app's address). If the address itself fails: on the server run `bash /opt/umbrel-studio/install.sh status`; it lists the apps the router sees. A Cloudflare error page means the `*` route is missing (`cloudflare/tunnel-routes.md`). |
| An app keeps asking to "Log in first" | Open it from the dashboard while logged in; that passes your login to the app for 7 days. |
| No **Appearance** or other Harrbor rows in Settings | Everything is still in "Harrbor classic" (last row in Settings) or at `harrbor.com/settings#harrbor-safe`. Rows whose Umbrel neighbour moved after an Umbrel update sit in a group at the bottom. Otherwise open `harrbor.com/?studio=on` once (Studio may be switched off in that browser). Otherwise wait two seconds; on the server run `bash /opt/umbrel-studio/install.sh status`. |
| A Studio change doesn't show | Reload the dashboard (it offers "Reload" after an update), or press Ctrl+F5. |
| Wallpaper badly placed on the phone | Studio → Wallpapers → Adjust → Phone: drag it, or choose **Show whole picture**. |
| SSH says "Connection refused" or hangs after a few wrong passwords | fail2ban blocked your address for 10 minutes. Wait, or open the server's console in the Contabo panel and run `fail2ban-client set sshd unbanip <your IP>`. |
| Dashboard or an app slow or stuck | Studio → Optimizations → **Network diagnostics** → Test once (or switch on Keep testing while it happens), then **Download the log** and send the file to Claude. Switch on "Record the dashboard's live connection" and reload first to include the dashboard's own reconnects. |
| Turn off Harrbor's built-in dashboard/app files on Windows | Create an empty file at `%LOCALAPPDATA%\Harrbor\no-bundle.txt` and reopen Harrbor; remove the file to use them again. |
| Grey **Offline** pill in the corner | The dashboard, dial, wallpapers and saved menus still open instantly offline; live apps, photos and files show **"Needs a connection"** until you are back online. |
| Dashboard laggy on the phone | Studio → Optimizations → Lighter effects → Phones only (Firefox on Android redraws Umbrel's faded edges and blur on every frame; this turns them off). |
| SSH won't connect | Check the Contabo firewall still allows TCP 22, or switch the firewall off for a moment. |
| Sites show Cloudflare error 521/522 after switching to the direct connection | The Contabo firewall must allow TCP 8790, 8791, 8081, 5672 in, and `bash /opt/server-kit/lib/cf-firewall.sh status` should list the rules. To go back to the tunnel at once: Cloudflare DNS, point the four names at the tunnel again (or `setup.sh` with `ORIGIN_MODE=tunnel`, step speed). |

Still stuck: give the AI the technical handover doc (or `HANDOVER-technical.md`) plus a screenshot or the output of the status command.

## Off-site backup (Hetzner Storage Box)
Settings > Backups > Set up > Hetzner (off-site). Pick **Storage Box**, type the box's server address and username
(both on the box's page in the Hetzner Console), the box's password (used once, not saved) and a backup password of
your own. Keep the backup password in your password manager: without it nobody can open the backups. In the box's
settings, SSH support and External reachability must be on. A new version is saved every night.
