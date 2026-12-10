# Server Kit

Everything needed to rebuild Talha's server: UmbrelOS dashboard (harrbor.com), team Nextcloud with
ONLYOFFICE (urbanscape.space), Cloudflare Tunnel, and every change made on top (Umbrel Studio, app router,
apps inside the dashboard, speed rules, document plugins, copy-unlock).

**Start here:** `GUIDE-simple.md` (plain-language guide). For an engineer or an AI: `HANDOVER-technical.md`.
To add features: `DEVELOPING.md`. What changed when: `CHANGELOG.md`.

## The two installers

| Installer | What it sets up |
|---|---|
| `1-install-base.sh` | A fresh Ubuntu 24.04 server: updates, Docker, UmbrelOS (the exact tested version, pinned), your Umbrel account, the Umbrel apps (Cloudflare Tunnel, Nextcloud, ONLYOFFICE, Immich), the tunnel, Cloudflare routes/DNS/lock-down, Nextcloud + ONLYOFFICE in working order, two-factor |
| `2-install-custom.sh` | Everything we built on top: Umbrel Studio, the app router (an address per app, apps inside the dashboard), the saved copy for instant start, your Studio settings and pictures, document plugins, copy-unlock, Cloudflare speed rules |

Both ask for the server's details (IP, domains, ports, optional Cloudflare API token), remember them, and are
safe to run again. Get the newest copy any time from **Studio > Backup > Download installers**: it holds the
version of UmbrelOS running at that moment, your settings and your Studio pictures (no passwords or tokens).

On your LAPTOP (PowerShell), in the folder with the zip (use its real name):
```
scp server-kit.zip root@<server-ip>:/root/
ssh root@<server-ip>
```
On the SERVER:
```
cd /root && python3 -m zipfile -e server-kit.zip . && bash server-kit/1-install-base.sh
bash /root/server-kit/2-install-custom.sh
```
Later, any time:
```
bash /root/server-kit/setup.sh                the menu (both installers, single steps, status, settings)
bash /root/server-kit/setup.sh status         is everything working?
bash /root/server-kit/setup.sh steps          the steps and the file each one lives in
bash /root/server-kit/setup.sh update-umbrel  move to a newer UmbrelOS, on purpose
bash /root/server-kit/setup.sh settings       new server or new domains: answer the questions again
bash /root/server-kit/setup.sh report         versions and health, to share when asking for help
bash /root/server-kit/setup.sh versions       saved versions (save-version [name], go-back <id>)
```
Leave `/root/server-kit` where it is: the document plugins and copy-unlock repair themselves from it.

## What is in here

| Path | What it is |
|---|---|
| `1-install-base.sh`, `2-install-custom.sh` | The two installers |
| `setup.sh` | The engine behind them: menu, settings, status, single steps |
| `steps/` | One file per feature (installer 1 in `1-base/`, installer 2 in `2-custom/`) |
| `lib/` | `umbrel.sh` (UmbrelOS helpers), `cloudflare.py` (Cloudflare through its API), `edge-worker.js` (the Cloudflare Worker that answers the dashboard page and App Store list from nearby), `maintenance.py` (updates, saved versions, diagnostics), `cf-firewall.sh` (only Cloudflare may reach the web ports, for the direct connection) |
| `versions.lock` | The tested versions: UmbrelOS image fingerprint, Umbrel apps |
| `GUIDE-simple.md` | What each part does, the rebuild in order, everyday tasks, fixes |
| `HANDOVER-technical.md` | Full technical write-up for whoever maintains this next |
| `DEVELOPING.md`, `CHANGELOG.md` | How to add a feature; what changed |
| `cloudflare/` | The cache rules explained (`setup.sh` writes all Cloudflare settings, filled in for your server, to `cloudflare-ready/`) |
| `cloudflare-ready/` | Created by setup.sh: the same, filled in with the values you entered |
| `umbrel-studio/` | Umbrel Studio 1.18 (with the AI Access Console) and the app router 1.3 (service, client, their own installer and README) |
| `euro-office-helpers/` | Document plugins (auto-sync, fit images), copy-unlock, macros, their GUIDE.md |
| `tools/` | `make_icon_packs.py` (draws Studio's dock icon packs) |

Updates, saved versions and diagnostics also have buttons: **Studio > Updates**.

Kit version 2.4.0, 2026-11-27. In the dashboard, the **?** in Studio explains every file and where to get it.
