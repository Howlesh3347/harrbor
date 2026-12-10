# Umbrel Studio

One place to customise your Umbrel dashboard: **Settings > Umbrel Studio**.

Studio *replaces* Umbrel's pictures and styles instead of drawing over them: when the dashboard is about to
load one of Umbrel's wallpapers, Studio hands it your picture, so the original is never downloaded.
Restore puts Umbrel's own back. While Studio manages something, Umbrel's own setting for it is greyed out
and says **Managed by Umbrel Studio**.

Your settings and uploaded images are stored on the server (`/opt/umbrel-studio/data`), so every device
shows the same look.

## Status (Phase 1)
| Part | State |
|---|---|
| Studio panel in Settings, server-side saving | done (v1.0.0; v1.1.0 fixes saving) |
| Wallpapers: upload, choose, delete, restore, "Managed by" lock | done (v1.0.0) |
| Wallpaper rotation (on/off switch + any number of minutes), login screen | done (v1.1.1) |
| Transparency and blur (dock, app windows, menus) with restore | done (v1.2.0) |
| Icons: replace dock and app icons, restore each or all | done (v1.3.0) |
| Themes: save/apply/update/rename/delete, 5 ready-made looks, day and night schedule | done (v1.4.0) |
| Layout: icon size, spacing, names, greeting, logo, dock size (computer and phone separately), hide apps and dock items, snappier animations | done (v1.5.0) |
| Backup and restore: one-file download, load with preview, undo, restore everything to Umbrel | done (v1.6.0) |
| Fixes: Studio row on wide screens (v1.6.1), smooth tab switching (v1.6.2), custom wallpaper vs AVIF srcset (v1.6.3) | done |
| Wallpaper fade on change | done (v1.6.4) |
| Per-wallpaper Adjust: separate Computer (landscape) / Phone (portrait) framing, drag, zoom, "Show whole picture" with blurred edges | done (v1.7.0) |
| Speed: small 480px copies for blurred spots, "Lighter effects" (Off / Phones only / Everywhere), Studio skips non-picture page updates; App Store glows and reveals in Lighter effects (v1.8.1) | done (v1.8.0) |
| Settings row retried on slow phones | done (v1.8.2) |
| Settings rows on phones no longer squeezed (Umbrel layout fix); Firefox: no edge-fade masks or window shadow in Lighter effects | done (v1.8.3) |
| Login screen keeps its blur in Lighter effects | done (v1.8.4) |
| Safe-mode tip shows the dashboard's own address; installer takes STUDIO_PORT | done (v1.8.5) |
| App addresses: every Umbrel app opens at https://<app id>.<dashboard>/ through the app router (router v1.1.3 reads Umbrel 2.0's umbrel_ingress containers and app-data compose files, port 8791, found automatically, dashboard login where Umbrel asks for one); app icons go there instead of blocked ports | done (v1.9.0, server v1.2.0) |
| Icons: six ready-made dock icon packs (Aurora, Midnight Neon, Pastel, Frosted Glass, Sunset, Floating) in a dropdown; click any icon for Umbrel default / a pack / this computer / Umbrel Files (browses Umbrel's Home folder via Umbrel's own login) | done (v1.10.0) |
| App icons on phones: no more blank about:blank tab; unknown apps go through /studio/open on the server | done (v1.10.1, server v1.2.1) |
| One tab, one-app feel: apps open as windows inside the dashboard with a bar to switch, reload, pop out or close them; Back returns to the dashboard; setting in Studio > App (router v1.2.0 lets the dashboard frame its own app addresses; needs the dashboard tunnel route on the router port) | done (v1.11.0, router v1.2.0) |
| Saved copy on each device: a service worker (/studio/sw.js, scope /) shows the dashboard instantly and refreshes it in the background, keeps Umbrel's code files and wallpapers, offers a reload when Umbrel was updated; per-device switch in Studio > App; ?studio=off removes it | done (v1.11.0, server v1.3.0) |
| App identity: /studio/manifest.webmanifest with your name, colour and shortcuts (Files, App Store, Settings), used when the dashboard is installed as an app | done (v1.11.0, server v1.3.0) |
| Updates tab: update buttons (Ubuntu, UmbrelOS, apps, kit files), saved versions with Go back, before/after diagnostics and a shareable report | done (v1.13.0, server v1.5.0) |
| Download installers: Studio > Backup packs the Server Kit (both installers) with this server's pinned UmbrelOS version, apps, settings (no secrets) and Studio data (GET /studio/api/installers) | done (v1.12.0, server v1.4.0) |

## Install (first time, or to update)
On your LAPTOP (PowerShell), from your Downloads folder:
```
cd $HOME\Downloads
scp umbrel-studio.zip root@156.67.103.2:/root/
ssh root@156.67.103.2
```
On the SERVER:
```
cd /root
python3 -m zipfile -e umbrel-studio.zip .
bash /root/umbrel-studio/install.sh
bash /opt/umbrel-studio/install.sh autorepair on
```
Wait for `SUCCESS`, then open the dashboard and press Ctrl+F5.

The Cloudflare tunnel needs one route (already set up): `harrbor.com`, path `^/studio/`,
service `http://156.67.103.2:8790`, placed ABOVE the main `harrbor.com` route.

## Everyday commands (on the server)
```
bash /opt/umbrel-studio/install.sh status            is everything in place?
bash /opt/umbrel-studio/install.sh                   repair / reinstall (settings kept)
bash /opt/umbrel-studio/install.sh uninstall         remove Studio (settings and images kept)
bash /opt/umbrel-studio/install.sh uninstall purge   remove Studio and delete its settings and images
bash /opt/umbrel-studio/install.sh autorepair off    stop the 5-minute self-repair check
```

## AI Access Console
Settings > Umbrel Studio > **AI Access** lets an AI (Claude or any other) work on this server: run commands as root
and read or write files, through `https://<dashboard>/studio/api/ai/...`. It only works while it is on:

- switching it on needs your **8-digit PIN** (Studio asks you to create one the first time) and a time limit
  (30 minutes to 12 hours); it switches itself off when the time is up and stops anything it was running;
- switching it off never needs the PIN (the AI can switch it off too);
- 5 wrong PINs in a row lock switching on for 15 minutes;
- while it is on, Studio shows an access key and "Copy instructions for an AI" (a ready-to-paste guide with the key).
  A signed-in dashboard works without the key (that is how Claude in your Claude app uses it);
- every action is in the activity log (Studio, or `ai-console log` on the server).

Forgot the PIN? The tab's **Server commands** button lists these with Copy buttons. From Windows PowerShell:
`ssh root@<server-ip>`, then:
```
ai-console set-pin     choose a new PIN (no old PIN needed on the server)
ai-console off         switch it off now
ai-console reset       remove the PIN (Studio asks for a new one)
ai-console unlock      clear the 15-minute lock after wrong PINs
ai-console             status
```
The PIN is stored only as a salted hash in `/var/lib/umbrel-studio/ai-console` (root only); it is never part of
the installers or backups.

## Updates without the terminal
Small Studio updates can be sent straight from the browser while you are logged in to Umbrel (the
service accepts new versions of `studio.js` / `studio.css` only with a valid Umbrel login).

## How it works (for reference)
- A small Python service (`umbrel-studio`, port 8790) stores settings and images and serves Studio's code.
- The dashboard page inside the `umbrel` container gets two extra lines that load `/studio/studio.css`
  and `/studio/studio.js`. A copy of the original page is kept as `index.html.studio-orig`.
- Umbrel updates can replace that page; auto-repair adds the two lines back within 5 minutes.
- Every change is checked against your Umbrel login by asking Umbrel itself.

## Safe mode
Open `https://harrbor.com/?studio=off` to load the dashboard without Studio in that browser.
Open `https://harrbor.com/?studio=on` to switch it back on. Nothing on the server changes.
