# Server Kit: Technical Handover

Nov 25, 2026 · Talha  (the same text is in the doc "Server Kit: Technical Handover")

One Contabo Ubuntu 24.04 VPS runs umbrelOS 2.0.1 in Docker (dockurr/umbrel). Umbrel apps provide Nextcloud, ONLYOFFICE Docs and a Cloudflare Tunnel connector, and a custom add-on, Umbrel Studio (v1.11.0, with an app router that gives each app its own address), restyles the dashboard. All public traffic enters through Cloudflare; the host's firewall admits only SSH. Everything here was rebuilt and written up in November 2026.

## How to use this document

The owner, Talha, is not a server administrator. He wants step-by-step guidance, as few moving parts as possible, work done in small chunks with a status update after each, and to be told about a problem before it is fixed. He signs in himself: never type his passwords, and treat the Cloudflare tunnel token as a secret.

- **The code is the source of truth.** Everything lives in `server-kit.zip`: `setup.sh` (installer), `umbrel-studio/`, `euro-office-helpers/`, `cloudflare/`. The plain-language guide is `GUIDE-simple.md` (also the doc "Server Kit: Simple Guide").
- **Check before you trust.** Versions, Cloudflare menu names and Umbrel's internal markup all drift. Section "Fragile points" lists what to re-verify and how.
- **Start any session with** `bash /root/server-kit/setup.sh status` on the server; it reports every component.
- **The live Studio code may be newer than any zip.** Studio's server accepts code updates over its API (section "Operations"). The copy in `/opt/umbrel-studio/static/` on the server is what runs; compare it with the kit before reinstalling over it.

## Inventory

**Host.** Contabo VPS `vmi3767056`, IP 156.67.103.2, Ubuntu 24.04 (plain image), root login over SSH with a password. Docker from `get.docker.com`. Contabo's network firewall allows inbound TCP 22 only. Domains: `harrbor.com` (owner's dashboard), `urbanscape.space` (team Nextcloud), `office.urbanscape.space` (document server); DNS for both zones is on Cloudflare.

| Component | Runs as | Host port | Notes |
| --- | --- | --- | --- |
| umbrelOS 2.0.1 | container `umbrel`, image `dockurr/umbrel:latest` | 80 | Compose file `/opt/umbrel/docker-compose.yml`; data `/opt/umbrel/data`; mounts the Docker socket and uses `pid: host`, so Umbrel apps run as sibling containers. |
| Cloudflare Tunnel | Umbrel app; containers `cloudflared_connector_1`, `cloudflared_web_1` (plus Umbrel's `umbrel_ingress_cloudflared`) | none | Dashboard-managed tunnel `vps`; token pasted in the app's settings. |
| Nextcloud | Umbrel app; container `nextcloud_web_1` (+ its db/redis siblings) | 8081 | `occ` runs as the owner of `config/config.php` (www-data, uid 33 on this install). |
| ONLYOFFICE Docs | Umbrel app `onlyoffice-nextcloud`; image `onlyoffice/documentserver` | 5672 | Reachable from Nextcloud as `http://onlyoffice-nextcloud-documentserver/`. Ships with JWT off. |
| Umbrel Studio service | systemd unit `umbrel-studio`, `python3 /opt/umbrel-studio/server.py` | 8790 | Data in `/opt/umbrel-studio/data` (`config.json`, `media/`). Server v1.5.0, client v1.13.0. |
| App router | systemd unit `umbrel-app-router`, `python3 /opt/umbrel-studio/app_router.py` | 8791 | v1.2.0. Also fronts the dashboard itself (tunnel route 2). Every Umbrel app at `https://<app id>.harrbor.com`. Secret `/opt/umbrel-studio/data/router-secret` (0600). |

**Files the kit and its parts write on the host.**

| Path | Written by | Purpose |
| --- | --- | --- |
| `/etc/server-kit.conf` | setup.sh | Server IP and domains used by the installer |
| `/var/log/server-kit.log` | setup.sh | Installer log |
| `/root/.bashrc` (one line) | setup.sh | `alias occ='docker exec -u www-data nextcloud_web_1 php occ'` |
| `/opt/umbrel/docker-compose.yml` | setup.sh | Umbrel container definition (kept if present) |
| `/opt/umbrel-studio/` | umbrel-studio/install.sh | Service code, static files, data, its own copy of install.sh |
| `/etc/systemd/system/umbrel-studio.service` | umbrel-studio/install.sh | Runs the Studio service (`STUDIO_PORT`, `STUDIO_CLOUD_DOMAIN`) |
| `/etc/systemd/system/umbrel-app-router.service` | umbrel-studio/install.sh | Runs the app router (`ROUTER_PORT`) |
| `/etc/cron.d/server-kit-jobs` + `/etc/server-kit/` | `lib/jobs.py` (kit 2.15) | The one timer: every 5 min (and once after boot) runs the due jobs in `/etc/server-kit/jobs.d/`, one after another, `nice`/`ionice`; state `/var/lib/server-kit/jobs/`, log `/var/log/server-kit-jobs.log`; `python3 /etc/server-kit/jobs.py list` |
| job `studio-repair` (was `/etc/cron.d/umbrel-studio-watch`) | Studio autorepair | Every 5 min: restart service and router, re-inject into the dashboard |
| job `auto-sync-repair` (was `/etc/cron.d/auto-sync-watch`) | plugins autorepair | Every 10 min: reinstall document plugins if an update removed them |
| job `copy-unlock-repair` (was `/etc/cron.d/copy-unlock-watch`) | copy-unlock autorepair | Every 10 min: re-apply copy-unlock |
| jobs `update-check` (15 min, boot), `cloudflare-autocache` (30 min), `harrbor` (6 h) | maintenance.py, step speed, harrbor.py | Their old cron files are moved over by `jobs.py migrate` (kit install); without `jobs.py` each falls back to its own cron file |

A job still busy after 2 minutes (a Harrbor build) is left running and not started again until it ends. Restoring a version saved before 2.15 takes the jobs whose old cron file it brings back off the timer. The two 10-minute jobs call the scripts **where the kit was unpacked** (`/root/server-kit/euro-office-helpers/`); moving or deleting that folder breaks them. The Studio job uses its own copy in `/opt/umbrel-studio/`.

**Inside containers.** Umbrel's dashboard page is `/opt/umbreld/ui/index.html` (fallback `/opt/umbreld/source/ui/dist/index.html`); Studio keeps the original as `index.html.studio-orig`. Umbrel's wallpapers are in `/opt/umbreld/ui/assets/wallpapers/` (N.jpg, plus `generated-avif/{thumbnails,small,medium,large}/N.avif`). The plugins go to `/var/www/onlyoffice/documentserver/sdkjs-plugins/` and are registered in the document server's `local.json` (`services.CoAuthoring.plugins.autostart`), original kept as `local.json.bak-original`. Copy-unlock edits `/var/www/html/custom_apps/onlyoffice/lib/Controller/EditorApiController.php` in the Nextcloud container.

## Network and Cloudflare

No inbound web ports: the cloudflared connector (Umbrel app) dials out to Cloudflare, and Cloudflare forwards each hostname to a host port on 156.67.103.2. Cloudflare terminates TLS; origins speak plain HTTP. Account `298333fab3774a26bd18d2cf4ab847d4`; zone id of harrbor.com `75d55858ee3ce4359cf514b2a3a29132`.

**Tunnel `vps` routes** (first match wins; the path route must stay above the plain one):

| # | Hostname | Path | Service |
| --- | --- | --- | --- |
| 1 | harrbor.com | `^/studio/` | `http://156.67.103.2:8790` |
| 2 | harrbor.com | | `http://156.67.103.2:8791` (app router, which passes it to Umbrel on :80; was :80 before 2026-11-26) |
| 3 | urbanscape.space | | `http://156.67.103.2:8081` |
| 4 | office.urbanscape.space | | `http://156.67.103.2:5672` |
| 5 | `*`.harrbor.com | | `http://156.67.103.2:8791` (app router) |

Explicit hostnames beat the wildcard; Cloudflare creates the `*` DNS record, and Universal SSL covers one level of subdomain.

Studio is served under the dashboard's own origin on purpose: Umbrel's Content-Security-Policy is `default-src 'self'` (with `img-src *`), so script, style and API calls must be same-origin.

**WAF (urbanscape.space).** Custom rule `office-lockdown`, action Block, on `office.urbanscape.space` paths starting `/converter`, `/ConvertService.ashx`, `/coauthoring/CommandService.ashx`, `/command`, `/docbuilder` (exact expression in `cloudflare/office-lockdown.txt`). It compensates for the document server running without JWT; Nextcloud reaches those endpoints over the Docker network instead.

**Caching (harrbor.com)**, full click-path in `cloudflare/cache-rules.md`. Every rule below also requires `http.host eq "harrbor.com"`, so nothing is cached for the app addresses (an app's `/fonts/` can sit behind the login gate):

| Rule | Match | Behaviour |
| --- | --- | --- |
| Cache rule | `/studio/api/*` | Bypass |
| Cache rule | `/studio/media/*` | Cache; edge TTL from origin header (`public, max-age=31536000, immutable`; names are content hashes) |
| Cache rule | `/studio/studio.js`, `/studio/studio.css` | Cache; edge TTL 30 days, ignoring origin (`no-cache` + ETag). Loaded as `?v=<fingerprint>` (kit 2.5.1+), so a new version is a new address: no purge needed. |
| Cache rule | `/locales/*`, `/fonts/*` | Cache; edge TTL 1 day |
| Cache rule | `/assets/*.js`, `/assets/*.css` | Cache; edge and browser TTL 1 year (Umbrel's file names change with each version). Made by hand 2026-11-26 as "Umbrel code files: kept for a year"; the kit's name is `umbrel-code-files` |
| Response header transform | studio.js/css, `/locales/*`, `/fonts/*` | `Cache-Control: max-age=60, stale-while-revalidate=604800` to browsers |

**Direct connection (from 2026-11-27, `ORIGIN_MODE=direct`).** Cloudflare's Karachi site sometimes took ~20 s to hand a new connection to the tunnel (measured: 0.005 s on the server, 0.2 s via Cloudflare Frankfurt, 19.7 s via Karachi, from a Worker probe). So the four names are proxied A records to 156.67.103.2, and origin rules (free plan: destination port) send them to the same ports the tunnel routes used: dashboard host `/studio/*` → 8790, rest of the dashboard host and `*.harrbor.com` → 8791 (router), urbanscape.space → 8081, office → 5672. SSL mode Flexible (Cloudflare to server in plain HTTP; visitors get HTTPS). `lib/cf-firewall.sh` lets only Cloudflare's ranges (plus local and Docker networks) reach those ports, in INPUT and DOCKER-USER (`--ctorigdstport`), IPv4 and IPv6, re-applied at boot; the Contabo firewall opens them. The tunnel and its routes stay in place as the fallback: switching back is only the DNS (`cloudflare.py dns --studio`, which also removes the origin rules). The router keeps Cloudflare's connections open (1.3.0) because without the tunnel each new connection crosses to wherever the visitor's Cloudflare site is.

**Rewrite rule (harrbor.com):** `/site.webmanifest` → `/studio/manifest.webmanifest` (Umbrel's own manifest is nearly empty; installed apps read this one for their name and icons). Made by hand 2026-11-26; the kit's name is `app-details-manifest`.

**Edge Worker `server-kit-edge`** (`lib/edge-worker.js`, KV namespace `server-kit-edge`, from 2026-11-27). Routes: `/`, `/app-store*`, `/community-app-store*`, `/settings*`, `/files*`, `/login*`, `/onboarding*`, `/edit-widgets*`, `/trpc/appStore.registry*`, `/trpc/user.logout*`, `/__edge/*`. It keeps the dashboard HTML (identical on every SPA path, no personal data) and `appStore.registry` (about 1 MB) in the nearest data centre's Cache API, refreshing in the background on every hit. Umbrel 2.0's login tokens are opaque (`umbrel_<32>_<64>`, not JWTs) and are only accepted together with Umbrel's httpOnly login cookie (token alone or cookie alone: `isLoggedIn` false, registry 401). So the Worker can't verify a login itself: it asks `user.isLoggedIn` with that token+cookie pair, trusts the pair for 15 minutes after a yes (or after the server itself answered the registry with 200), and forgets it at `user.logout`; only SHA-256 fingerprints are stored. `POST /__edge/clear` (Umbrel login, checked with the server) bumps the KV `generation`, which retires the saved copies everywhere. Measured from Pakistan: page 200 → 40 ms, App Store list 500 → 60 ms. Note: Studio's service worker already serves both from the device on repeat visits, so the gain is for first visits, new devices and the installed apps.

**Zone switches (both zones):** Smart Tiered Cache on (purges take 5–10 s to propagate), Browser Cache TTL = Respect Existing Headers, 0-RTT on. Argo Smart Routing deliberately off (paid). Cloudflare Web Analytics injects a beacon on harrbor.com; the dashboard CSP blocks it, which is harmless.

**Client-side network facts.** In Pakistan, Cloudflare is intermittently blocked or degraded; the owner sometimes needs the 1.1.1.1/WARP app. Umbrel's live data uses a tRPC WebSocket (`wss://harrbor.com/trpc?ticket=…`); intermittent close code 1006 that never reaches umbreld was traced to the client's network, not the server. Studio has an opt-in WebSocket logger (section "Operations").

**Purging from the dashboard tab** works when the request carries the dashboard's own `x-atok` header (`window.bootstrap.atok`), as on 2026-11-27; without it the POST is refused (403 HTML, as on 2026-11-25). Otherwise purge through Caching → Configuration → Custom Purge, or use an API token with Cache Purge permission.

## Nextcloud and ONLYOFFICE

**Nextcloud settings** (setup.sh step `nextcloud`, via `occ` in `nextcloud_web_1`):

| Setting | Value | Why |
| --- | --- | --- |
| `trusted_domains` index 10 | `urbanscape.space` | Accept the public hostname |
| `overwriteprotocol` | `https` | Behind Cloudflare TLS; prevents login loops and http links |
| `overwrite.cli.url` | `https://urbanscape.space` | Correct links in mails and CLI |
| `files max_chunk_size` | `52428800` (50 MB) | Cloudflare Free rejects request bodies over 100 MB |

The Windows desktop client needs `maxChunkSize=50000000` under `[General]` in `%APPDATA%\Nextcloud\nextcloud.cfg` for the same reason. Apps added: `onlyoffice` (connector), `twofactor_totp`. The built-in Community Document Server (`documentserver_community`, Euro-Office engine) was tried and removed in favour of the separate ONLYOFFICE Docs app.

**Connector settings** (step `onlyoffice`; app config of `onlyoffice`):

| Key | Value |
| --- | --- |
| `DocumentServerUrl` | `https://office.urbanscape.space/` (browsers load the editor from here) |
| `DocumentServerInternalUrl` | `http://onlyoffice-nextcloud-documentserver/` (Nextcloud to the document server, Docker network) |
| `StorageUrl` | empty (document server to Nextcloud uses the public address) |
| `jwt_secret` | empty (Umbrel's document server has JWT off) |

Verify with `occ onlyoffice:documentserver --check`, or Administration settings → ONLYOFFICE → Save, and `https://office.urbanscape.space/healthcheck` → `true`.

**Document plugins** (`euro-office-helpers/`, step `plugins`). Two ONLYOFFICE sdkjs plugins, copied into the document server container and added to `local.json` autostart, then the document server container is restarted (about a minute):

- `auto-sync-cc` (GUID `asc.{8A3F2C10-5B7E-4D21-9C64-1E0F7A2B9D35}`): content controls sharing a tag are kept identical when one loses focus; text only, formatting untouched.
- `fit-images-menu` (GUID `asc.{2C5C893A-6AF0-4455-A59F-7F8F8995ACFC}`): table context menu "Auto Resize Selected Cell Images" and a toggle that fits a picture to its cell on blur.
- Each needs ONLYOFFICE's `plugins.js` beside it; the installer copies it from the container or downloads it from `onlyoffice.github.io/sdkjs-plugins/v1/plugins.js`, and keeps a copy in the kit for reinstalls.
- Macro versions of both (no server access) are in `euro-office-helpers/macros/`. Full manual: `euro-office-helpers/GUIDE.md`. An old fixed-size plugin `auto-fit-images` can only be uninstalled.

**Copy-unlock** (step `copyunlock`). In the connector's `EditorApiController.php`, the editor permission line `["copy"] = false;` (used when a share has downloads disabled) becomes `["copy"] = true;`. Download and print stay blocked. Connector updates revert it; the 10-minute cron re-applies it. `copy-unlock.sh undo` restores the line.

## Umbrel Studio internals

Studio *replaces* Umbrel's assets and CSS variables rather than painting over them, keeps every original so each feature can be restored, stores settings on the server so all devices match, and greys out the native settings it manages ("Managed by Umbrel Studio").

**How it gets into the dashboard.** `umbrel-studio/install.sh` inserts `<!--umbrel-studio--><link rel="stylesheet" href="/studio/studio.css"><script src="/studio/studio.js"></script>` right after `<head>` in Umbrel's `index.html` inside the `umbrel` container. Recreating the container (an Umbrel update) drops it; the 5-minute cron puts it back. The tunnel's `^/studio/` route sends those requests to the host service.

**Service** (`server.py`, Python standard library only, `ThreadingHTTPServer` on 8790):

| Method and path | Auth | Purpose |
| --- | --- | --- |
| `GET /studio/studio.js`, `/studio/studio.css` | none | Client code (`no-cache` + ETag) |
| `GET /studio/api/health` | none | `{"ok":true,"version":"1.2.0"}` |
| `GET /studio/api/apps` | login | `{ports:{"<proxy port>":"https://<id>.<host>/"}, apps:[…]}`; Nextcloud maps to `STUDIO_CLOUD_DOMAIN` (or `CLOUD_DOMAIN` in `/etc/server-kit.conf`) |
| `GET /studio/open?port=&path=` | none | 302 to that app's address, or a small "no app on this port" page |
| `GET /studio/api/app-ticket?h=<id>.<host>` | login | 120 s HMAC ticket for the router; `h` must be one label + the request's own Host |
| `GET /studio/app-login?h=&r=` | none | Page the router redirects to: reads the token from localStorage, gets a ticket, sends the browser to `https://<h>/__studio_auth` (no-referrer, no framing) |
| `GET /studio/api/config` | none | Settings JSON (public on purpose: the login screen needs the wallpaper before sign-in) |
| `PUT /studio/api/config` | login | Save settings (≤ 512 KB JSON object) |
| `POST /studio/api/images?kind=…` | login | Upload ≤ 30 MB; stored as `<sha256[:20]>.<ext>` |
| `DELETE /studio/api/images/<name>` | login | Delete an upload |
| `PUT /studio/api/files/<studio.js|studio.css>` | login | Replace the live client code (≤ 2 MB) |
| `GET /studio/media/<name>` | none | Uploaded image, immutable, sandboxed CSP |

"Login" = the request's `Authorization` header (the dashboard's `umbrel-auth-token` from localStorage, sent as `Bearer …`) and `Cookie` are forwarded to `http://127.0.0.1:80/trpc/user.isLoggedIn`; the token is required so other sites can't ride the cookie.

**App router** (`app_router.py`, asyncio, standard library only, port 8791; `python3 app_router.py apps` prints what it sees). Umbrel opens apps at `<dashboard host>:<port>`, which Cloudflare cannot carry and the firewall blocks. The tunnel's `*` route sends `<id>.harrbor.com` to the router, which:

- **Finds apps**. Umbrel 2.0 (this server): one `umbrel_ingress_<id>` container per app (alpine/socat, label `com.umbrel.lan-ingress`, publishes the app's port and forwards it to umbreld, which now does the login check itself); the settings below come from the `app_proxy` section of `/opt/umbrel/data/app-data/<id>/docker-compose.yml` (PyYAML if present, else a plain reader). Umbrel 1.x: `docker ps` names `<id>_app_proxy_1` and `docker inspect` of them: env `APP_HOST`, `APP_PORT`, `PROXY_AUTH_ADD` (default true = app relies on Umbrel's login), `PROXY_AUTH_WHITELIST/BLACKLIST` (fnmatch paths), the published host port, and the IP of the `APP_HOST` container. Cached 30 s; an unknown name forces a fresh look (at most every 5 s), so new apps need nothing.
- **Gates** apps with `PROXY_AUTH_ADD` ≠ false: without a valid cookie a GET is redirected to `https://harrbor.com/studio/app-login?h=<host>&r=<path>`, anything else gets 401. `/__studio_auth?t=<ticket>&r=<path>` checks the ticket (HMAC-SHA256 with the router secret, bound to the host, 120 s) and sets `umbrel_studio_app` (host-only, 7 days, HttpOnly, Secure, SameSite=Lax), signed the same way. `r` must be a local path.
- **Forwards** straight to the app's own container, `APP_IP:APP_PORT`, whenever that is known, and only otherwise to the published port (`127.0.0.1:<port>`, i.e. umbreld's proxy). Reasons: umbreld's proxy demands a login cookie that exists only on the dashboard host, and on Umbrel 2.0 it stalled Immich's `/api/*` calls that carried the app's host name (static files still loaded). Its own cookie is removed from the request, `X-Forwarded-Proto: https` and `X-Forwarded-Host` added, and `Connection: close` forced on every plain request, because cloudflared reuses one origin connection for many users and the router only looks at the first request on it. WebSocket upgrades are passed through untouched.
- **Never blocks on Docker** (v1.1.2): it starts answering first; a background thread refreshes the app list every 30 s, and an unknown name is looked up in a worker thread (reusing a look-up that started after the request). Before this, the first install on this server failed its 2-second health check, and every request waited while Docker answered.
- **Two docker calls per look-up** (v1.1.3): `docker ps` with names and ports, then one `docker inspect` for all app addresses (partial output kept when a name is missing). Docker took 1–2 s per call on this server, so the old one-call-per-app look-up took over 10 s. `/__studio_router_apps` (answers only to 127.0.0.1) returns the in-memory list; Studio's server uses it for `/studio/api/apps` and `/studio/open`, and only asks Docker itself if the router is down.
- `/__studio_router_health` answers on any host (setup.sh status checks `app-check.harrbor.com`).

**Client** (`studio.js`, one ES5-style IIFE, about 110 KB; `studio.css` about 17 KB):

- **Boot.** `?studio=off` / `?studio=on` sets localStorage `umbrel-studio-off` (sticky safe mode). Settings come from localStorage `umbrel-studio-config`; on a browser's first visit a synchronous XHR fetches them so Umbrel's wallpaper never flashes; a background fetch then refreshes them.
- **Swapping assets before they load.** Hooks on `HTMLImageElement.prototype.src`, the `srcset` setters of `<source>`/`<img>`, `Element.prototype.setAttribute` (src/srcset) and the `backgroundImage` style setter; originals are kept in `data-studio-orig` / `data-studio-orig-srcset`. A `MutationObserver` (childList + `style`/`src` attributes) fixes inline background images synchronously on new nodes and schedules a full pass (`applyAll`, one per animation frame) only when added nodes contain `img, picture, source, .settings-list-row`, a `src` changed, or the Settings row is still missing.
- **URL mapping.** `/assets/wallpapers/…` → the wallpaper on screen; a srcset naming `generated-avif/thumbnails` or `/small` (the spots Umbrel blurs) → that wallpaper's 480 px copy (`small`); `/assets/dock/dock-<name>.webp` → icon key `dock:<name>`; `getumbrel.github.io/umbrel-apps-gallery/<id>/icon.svg` → `app:<id>`. Thumbnails inside Umbrel's own wallpaper picker keep Umbrel's images.
- **Injected styles.** `#umbrel-studio-look` (glass variables `--material-tint-opacity`, `--material-blur`, `--window-background-tint-opacity`, `--window-background-blur`, and the dock's glass layer), `#umbrel-studio-layout` (grid variables `--app-w`, `--app-h`, `--app-x-gap`, `--app-y-gap`; hidden apps and dock items; snappy animations; Lighter effects; the phone Settings-row fix), `#umbrel-studio-wallpaper` (per-wallpaper framing by orientation).
- **Wallpaper.** Rotation picks `images[floor(now / (rotate minutes)) % n]`, so every device shows the same picture; the next picture is preloaded and swapped with a 0.9 s fade (old image cloned on top, 4 s fallback). Framing tags wallpaper images with `data-studio-wall` and the sharp main one with `data-studio-main`; "Show whole picture" uses `object-fit: contain` over a blurred backdrop clone (`data-studio-backdrop`). Desktop framing = `(orientation: landscape)`, phone = `(orientation: portrait)`.
- **Icon packs (v1.10.0).** `ICON_PACKS` draws six SVG dock packs in the browser (same drawing as `tools/make_icon_packs.py`, byte-identical). Choosing one uploads each SVG through `POST /studio/api/images?kind=icon` (content-hashed, so repeats reuse files) and stores `{name,url,label,pack}`; `dockPack()` reports the pack, `default` or `mixed`. Each icon tile opens a menu: Umbrel default, each pack, this computer, Umbrel Files. The Files picker uses Umbrel's tRPC `files.list` (Home folder) and `/api/files/view?path=…&token=` with a token from `user.getHttpApiToken`, all in the browser. A `localEdits` counter stops the start-up settings refresh from overwriting changes made in the first second.
- **App addresses (v1.9.0).** `window.open` and clicks on `a[href]` that point at `<dashboard host>:<port>` are rewritten to the app's address from `/studio/api/apps` (kept in localStorage `umbrel-studio-applinks`, refreshed at start and every 10 minutes). An unknown port (fresh phone, new app) opens `/studio/open?port=<n>&path=<p>`, where the server looks the port up and redirects (v1.10.1; an empty tab filled in later stayed `about:blank` on Firefox for Android, because phones pause the dashboard tab once the new tab shows). The list loads at start, every 10 minutes and whenever the dashboard comes back to the front.
- **Apps inside the dashboard (v1.11.0, router v1.2.0).** With "Open apps inside the dashboard" on (`config.windows.inside`, default on), a `window.open`/link to an app address under the dashboard (or `/studio/open?port=`) becomes an iframe window instead of a tab: a top bar with Home, one chip per open app, reload, open in own tab, close. Hidden windows stay loaded. Opening a window pushes one history entry (`state.studioWin`), so Back returns to the dashboard; a pill top-right brings the windows back. `?studio-app=<id>` opens an app on load. Nextcloud (its own domain) and popups with window features still open normally. For this to work the router fronts `harrbor.com` too (tunnel route 2 -> :8791; it forwards to :80, and `/studio/` to :8790): it adds `frame-src 'self' https://*.harrbor.com` to Umbrel's CSP; on app addresses it drops `X-Frame-Options` and sets any CSP `frame-ancestors` to `'self' https://harrbor.com`. `/studio/app-login` is now `X-Frame-Options: SAMEORIGIN`. Cookies on app addresses are same-site with the dashboard, so logins work inside the windows. Rollback: Studio > App switch off, or route 2 back to :80.
- **Saved copy (v1.11.0, server v1.3.0).** `/studio/sw.js` (served with `Service-Worker-Allowed: /`, registered with scope `/`, cache `umbrel-studio-v1`). Dashboard pages: served from the copy keyed on `/`, refreshed in the background; if the new page differs, Studio shows "Your dashboard was updated. Reload". `/assets/*` and `/studio/media/*`: kept (cache-first, assets capped at 400). `studio.js/css`, `/locales`, `/fonts`, `/favicon`, `/trpc/appStore.registry`: copy first, refreshed behind. Everything else (tRPC, `/api`, `/studio/api`, logins) goes to the server. Per-device switch and "Clear the saved copy" in Studio > App (localStorage `umbrel-studio-sw`); `?studio=off` unregisters it.
- **App identity (server v1.3.0).** `/studio/manifest.webmanifest` from `config.identity` (`name`, `color`; default name = dashboard host label capitalised), Umbrel's own icons, shortcuts Files/App Store/Settings. Studio points the page's `<link rel=manifest>` at it (Umbrel's own `site.webmanifest` has an empty name).
- **Settings integration.** Finds the row titled "Wallpaper" (title in `span.flex-col`), clones a plain button row into an "Umbrel Studio" row (`data-studio-row`) and marks the native row managed; retried every 1.5 s while on `/settings`. `<html data-studio-login>` is set on `/login`, where Lighter effects keeps the blur.
- **Lighter effects** (`layout.lite`): in `@media (max-width: 767px), (hover: none) and (pointer: coarse)` (or everywhere) sets blur variables to 0 and tints to .85/.9, removes all `backdrop-filter`, hides window-background images, App Store glows and reflections, drops store reveal filters, the `umbrel-fade-scroller` masks (Firefox re-rasterises masked scrollers every frame) and the 64 px window shadow, and shortens animations.
- **Notices (1.25).** `GET /studio/api/notices` (server 1.10) builds the cards from `last-check.json`, `/var/run/reboot-required`, `diag_server()` (disk, memory, swap, load, containers not up), fail2ban, the AI console and `data/notices.json` (snoozes, `backup_at`, `installers_at`/`installers_kit`, `ignore_containers`). Ids encode the situation (e.g. `updates:16:0:`), so a hidden notice returns when it changes. The page adds `conn-slow` (3+ same-origin /trpc or /studio/api answers over 4 s within 3 min, PerformanceObserver) and `offline`. Polled 10 s after load, every 15 min, and on tab focus (5-min floor).
- **Reload after updates (1.25).** `LOADED_V` = the `?v=` of the loaded studio.js; `/studio/api/health` returns `studio_files` (sha1 of studio.js+studio.css, first 10 hex, same as install.sh). Mismatch → toast. Reload posts `studio-sw-refresh`; sw.js 1.1 fetches `/?studio-sw=<t>` (a query, so never the edge Worker's copy), stores it as `/`, answers `studio-sw-refreshed`, then the page reloads.
- **Panel** tabs (Studio 1.22): Themes; Customizations (wallpaper with Adjust, transparency and blur, icons, layout, installed-app name); Optimizations (app windows, saved copy, lighter effects); AI Access; Updates; Backup. Each tab is one page of parts (`stack()`); `openStudio(<part>)` opens the tab holding that part and scrolls to it (`PART_TAB`). Console API: `window.UmbrelStudio = {version, open(tab), close(), config}`.

**Settings schema** (`/opt/umbrel-studio/data/config.json`; the client's `normalize()` is authoritative):

```json
{
  "version": 1,
  "wallpaper": { "managed": true, "current": "<name>", "rotate": 30, "rotateEvery": 30,
    "images": [ { "name": "d735….jpg", "url": "/studio/media/d735….jpg", "label": "original file name",
                  "small": "/studio/media/e09b….jpg",
                  "adjust": { "desktop": {"x":50,"y":50,"z":1,"fit":false}, "phone": {"x":71.5,"y":50,"z":1,"fit":true} } } ] },
  "appearance": { "dock": {"on":false,"tint":0,"blur":4.5}, "windows": {"on":false,"tint":70,"blur":40}, "menus": {"on":false,"tint":40,"blur":20} },
  "icons": { "dock:files": {"name":"…","url":"/studio/media/…","label":"Files"}, "app:nextcloud": {"…":"…"} },
  "themes": [ { "id": "<a-z0-9->", "name": "…", "saved": 0, "data": { "wallpaper": {}, "appearance": {}, "icons": {} } } ],
  "schedule": { "on": false, "dayTheme": "", "nightTheme": "", "dayAt": "07:00", "nightAt": "19:00" },
  "layout": { "computer": {"on":false,"icon":100,"spacing":100,"labels":true,"greeting":"umbrel","greetingText":"","logo":true,"dock":100},
              "phone": {"…":"same keys"}, "hiddenApps": [], "hiddenDock": [], "snappy": false, "lite": "phone" }
}
```

`rotate` = minutes between pictures (0 = off); `rotateEvery` remembers the last value. The defaults shown for appearance are Umbrel's own values. Ready-made looks ("Umbrel original", "Clear glass", "Frosted", "Midnight", "Fast (no blur)") live in code, not in the file. Layout breakpoint: computer `(min-width: 640px)`, phone below. Studio's backup file is `{kind:"umbrel-studio-backup", format:1, config, media:{name: base64}}`.

## The Server Kit installers (kit 2.0)

Two entry points, one engine. `1-install-base.sh` and `2-install-custom.sh` are one-line wrappers for `setup.sh installer 1|2`. `setup.sh` (bash, `set -u` without pipefail, see below) holds settings, menus, status, the Cloudflare text renderer and a **step registry**: it sources `lib/*.sh` and every `steps/*/*.sh`; each step file calls `register_step <id> <installer> <order> "<title>"` and defines `step_<id>`. Order comes from the registry (installer, then order number), so adding a feature is adding one file (`DEVELOPING.md`). `setup.sh steps` lists them with their files. Menus use `whiptail` with a terminal, numbered prompts without; every prompt is guarded by `[ -t 0 ]` or an environment variable, so unattended runs never hang.

| Step | Inst. | Precondition (else "skipped") | Actions |
| --- | --- | --- | --- |
| `base` | 1 | none | Waits for apt locks (≤ 15 min); `apt-get update/upgrade` (confdef/confold, `NEEDRESTART_MODE=a`); curl, ca-certificates, python3, unzip, whiptail; Docker via get.docker.com if `docker compose` is missing |
| `umbrel` | 1 | docker | Writes `/opt/umbrel/docker-compose.yml` (image = `UMBREL_IMAGE` from `versions.lock`) only if absent; `docker compose up -d` |
| `pin` | 1 | umbrel running | Sets the compose image to the pinned digest. Same image already running → file only, no restart (`.Image` of the container equals `.Id` of the pinned image). Different → pull, recreate, wait for port 80, `install.sh repair` to re-inject Studio. Keeps `docker-compose.yml.before-<time>` |
| `account` | 1 | dashboard answers | `uc user.exists.query`; if false, asks name/password (or `UMBREL_NAME`/`UMBREL_PASSWORD`) and `uc user.register.mutate`. Falls back to browser instructions if the CLI doesn't answer |
| `apps` | 1 | account exists | `uc apps.install.mutate --appId <id>` for each of `UMBREL_APPS` (team apps dropped without a team domain); waits ≤ 20 min for containers `^<id>[_-]`; compares `umbrel-app.yml` versions with `APP_VERSIONS` and warns on differences |
| `tunnel` | 1 | cloudflared app running | Done if the connector's log has "Registered tunnel connection". With an API token: find/create tunnel `TUNNEL_NAME`, fetch its token to `/root/.server-kit/tunnel-token`, write it to the app's token file, restart the connector and web containers. Without: dashboard instructions, waits for Enter |
| `cloudflare` | 1 | none | API: tunnel ingress, proxied CNAMEs, WAF `office-lockdown` (keeps Studio routes if they already exist). No token: prints `cloudflare-ready/1` and `2` |
| `nextcloud` | 1 | `nextcloud_web` container, `occ status` OK | trusted domain (once), overwriteprotocol, overwrite.cli.url, max_chunk_size 50 MB; `occ` alias |
| `onlyoffice` | 1 | Nextcloud + `documentserver` | Removes `documentserver_community`; installs/enables `onlyoffice`; sets the four keys; `onlyoffice:documentserver --check` |
| `twofactor` | 1 | Nextcloud | Installs/enables `twofactor_totp` |
| `studio` | 2 | umbrel running | `umbrel-studio/install.sh install`, `autorepair on`; copies the kit to `/opt/server-kit` (source of `Harrbor-Setup-<version>.exe`) |
| `restore` | 2 | Studio installed | From `<kit>/studio-data/` (config.json + media, as packed by Studio) or `STUDIO_RESTORE=<backup.json>`: compares JSON, asks before replacing, keeps `data-before-restore-<time>`, accepts only hash-named media, restarts the service |
| `plugins` | 2 | document server | `euro-office-helpers/install.sh install`, `autorepair on` |
| `copyunlock` | 2 | Nextcloud | `copy-unlock.sh`, `autorepair on` |
| `speed` | 2 | none | API: routes with `--studio` (studio path, dashboard → router, `*` → router), DNS incl. wildcard, cache rules, header rule, zone switches, purge of studio.js/css/sw.js. No token: prints `cloudflare-ready/1` and `3` |

- **Results.** 0 done, 2 skipped (prerequisite, said on screen), else failed; a summary ends every run; everything is logged to `/var/log/server-kit.log`. Steps never `exit`.
- **versions.lock** (sourced): `UMBREL_IMAGE` (digest pin; 2.0.1 = `dockurr/umbrel@sha256:e06387aabc65f72e947017924b351039064601701f361a887d0d11d73d1209d6`, built 2026-11-02), `UMBREL_VERSION`, `UMBREL_APPS` (install order, tunnel first), `APP_VERSIONS` (cloudflared 2026.10.4, nextcloud 35.0.3, onlyoffice-nextcloud 10.0.0-patch.1, immich v3.4.2 on 2026-11-26). Docker Hub's tag list for dockurr/umbrel is stale (shows 1.4.0), so pinning is by digest, not tag. Umbrel apps can't be pinned the same way (the App Store installs its current version); the `apps` step reports differences.
- **update-umbrel.** Pulls `dockurr/umbrel:latest`, compares digests, asks, sets the new digest, recreates, re-injects Studio, rewrites `UMBREL_IMAGE` in the kit's `versions.lock`.
- **Umbrel's CLI (`uc` in `lib/umbrel.sh`).** In dockurr/umbrel 2.0.1 there is no `umbreld` on PATH; umbreld runs as `node /opt/umbreld/node_modules/.bin/tsx /opt/umbreld/source/cli.ts --data-directory /opt/umbrel/data`. The client is the same entry with `client <procedure> --key value`, `UMBREL_DATA_DIR=/opt/umbrel/data` (it reads `<dir>/secrets/auth/system-token` and calls `http://localhost/trpc`). It parses values as JSON first, then numbers, then **comma lists**, so text values are passed JSON-quoted via `jstr` (a password containing a comma would otherwise become an array). Output is JSON (`true`/`false`). `find_umbreld` tries the known invocations and caches the first that answers `user.exists.query`.
- **Tunnel token.** The Radiokot Cloudflare Tunnel app (web 1.1.0, connector 1.1.0-cf.2026.10.4) reads `/opt/umbrel/data/app-data/cloudflared/data/token` (`CLOUDFLARED_TOKEN_FILE`) at start; `extra_args` sits beside it.
- **Cloudflare API (`lib/cloudflare.py`, stdlib only).** Token in `CF_API_TOKEN` (installers: asked, optionally kept in `/root/.server-kit/cloudflare-api-token`, 0600). Commands: `check tunnel routes dns lockdown speed purge all`. Idempotent and polite: only the kit's own rules are replaced (description `server-kit: …`, or the earlier hand-made names `studio-api-no-cache`, `studio-media`, `studio-code`, `umbrel-locales-fonts`, `Umbrel code files: kept for a year`, `browser-revalidate`, `office-lockdown`); other rules, other tunnel routes (with their `originRequest`), MX/TXT records stay. An A+AAAA pair for a host becomes one tunnel CNAME. Zone switch failures (plan or permission) are warnings, not failures. Tested against a fake API (`test_cloudflare.sh`, 22 checks, incl. a copy of this account's hand-made state); not yet run against the real API.
- **Secrets.** Only in `/root/.server-kit` (700). Never in the kit, `/etc/server-kit.conf`, the log or Studio's download.
- **Settings.** `/etc/server-kit.conf`: `SERVER_IP`, `DASH_DOMAIN`, `CLOUD_DOMAIN`, `OFFICE_HOST`, `TUNNEL_NAME`, `NC_PORT`, `OO_PORT`, `STUDIO_PORT`, `ROUTER_PORT`. The wizard validates and confirms; installers always show it (Enter keeps values). With no conf but a `saved-settings.conf` in the kit (from Studio's download), those values are the defaults, except `SERVER_IP`, which is detected. `CLOUD_DOMAIN=""` hides every Nextcloud step and item.
- **Not pipefail.** `occ app:list | grep -q …` closes pipes early; pipefail turned that into false negatives.
- **Tested** 2026-11-26 with a fake `docker` modelled on this server (umbrel container and digests, umbreld client, app installs, connector logs, occ) and the fake Cloudflare API: installer 1 end to end (all ten steps done, tricky password intact, token file 0600), installer 2 (studio, restore with safety copy and re-run detection, speed), pin on a same-version server (no restart), on another version (switch), update-umbrel (nothing new / declined). The plugin and copy-unlock scripts were not re-exercised (unchanged; tested on the real server earlier). Not yet run on a fresh VPS.

**Harrbor Setup for Windows (`GET /studio/api/setup-exe`):** (replaces legacy `GET /studio/api/installers` removed in kit 2.36.0; previously zips the kit from `/opt/server-kit` (fallback `/root/server-kit`), skipping `cloudflare-ready/`, `studio-data/`, `__pycache__`, the old `versions.lock` and `saved-settings.conf`; adds a fresh `versions.lock` (digest of the running image via `docker inspect`/`image inspect`, version from `/opt/umbreld/package.json`, apps and versions from `app-data/*/umbrel-app.yml`), `saved-settings.conf` (copy of `/etc/server-kit.conf`), and `studio-data/` (config.json + hash-named media). Mode bits are kept. Named `server-kit-<host>-<date>.zip`. Since server 1.5.0 the running Studio files (`server.py`, `app_router.py`, `install.sh`, `static/*` from `/opt/umbrel-studio`) replace the kit copies in the zip, so changes made on the server are always included.

**Updates, saved versions, diagnostics** (`lib/maintenance.py`, kit 2.1; Studio > Updates; server 1.5.0 endpoints `/studio/api/updates[/job|/run|/kit|/keep|/delete]`, all behind the dashboard login, actions whitelisted, ids pattern-checked). Jobs run in a transient systemd unit (`server-kit-job-<id>`) so they outlive Studio's own restart; one at a time; state in `/var/lib/server-kit` (700): `jobs/<id>/{status.json,log.txt,before.json,after.json,changes.json}`, `snapshots/<id>/{meta.json,report.json,files.tar.gz}`, `last-check.json`, `staging/`.

| Action | What it does |
| --- | --- |
| check | `apt-get update`, `apt list --upgradable` (security count, Docker packages flagged), Docker Hub manifest HEAD for `dockurr/umbrel:latest` (no download) vs the running digest, `uc apps.updates.query`, installed Studio/kit versions. No snapshot |
| ubuntu | apt-lock wait, `apt-get update`, `apt-get -y --force-confdef/confold --with-new-pkgs upgrade`, autoremove; waits for the dashboard (Docker restarts take the sites down 2–3 min); Studio repair; notes reboot-required |
| reboot | `systemd-run --on-active=5 systemctl reboot`; the job completes on the next status read after boot (btime > job time) |
| umbrel | latest digest (HEAD, else pull), pull it, set compose image, `compose up -d`, wait, Studio repair, rewrite `versions.lock` |
| app | `uc apps.update.mutate --appId "<id>"`, waits for `apps.state` ready |
| kit | upload checked by the server (only `server-kit/…`, no `..`, no links, needs setup.sh + umbrel-studio files, ≤150 MB), unpacked to staging; job runs `setup.sh install studio` (+ `speed` with a saved Cloudflare token, else prints the purge URLs); `/root/server-kit` replaced too (old copy in `/root/server-kit.previous`) |
| snapshot / restore | see below |

Every action except check, snapshot and reboot first saves a version. A version = tar of `SNAP_PATHS`: `/opt/umbrel/docker-compose.yml`, `/etc/server-kit.conf`, `/opt/umbrel-studio` (incl. data and router secret), `/opt/server-kit`, the two systemd units, the three cron files. 6 automatic versions are kept plus any marked keep (~5 MB each here). Restore saves the current setup first, replaces `/opt/server-kit` and `/opt/umbrel-studio/static` whole, extracts the rest over (Studio data merges), daemon-reload, restarts both services, and recreates Umbrel if the pinned image differs. It does not touch app data or Ubuntu packages (not reversible; Contabo snapshot for those). Before/after reports cover OS, kernel, reboot flag, boot time, disk, memory, every dpkg package version, Docker, UmbrelOS (pinned/running/version), app versions, containers (image, state), Studio/server/router/kit versions, services, health (dashboard :80, Studio, router, Nextcloud `status.php`, ONLYOFFICE `/healthcheck`, tunnel log). The shareable report = job, diff, summary, last 80 log lines, with `eyJ…` tokens masked. Tested with fakes: engine 40 checks, endpoints 14 (incl. hostile zips), tab 12.

## Operations

**Changing Studio's code.** Two routes; either way, bump `VERSION` and the header comment in `studio.js` (no Cloudflare purge: the files load under a versioned address):

1. *Through the kit (needs SSH):* put the new files in `server-kit/umbrel-studio/static/`, run `setup.sh install studio`.
2. *Without SSH:* Studio → Updates → Install a kit file (the usual way), or, for a quick live fix, `PUT /studio/api/files/studio.js` with the full text and the dashboard's `Authorization: Bearer <umbrel-auth-token>` (or the AI Access Console's file endpoint). Afterwards copy the files back into the kit, or the next kit install overwrites them with an older version.

Check what is live: `curl -s https://harrbor.com/studio/studio.js | head -1` (edge copy) versus `curl -s http://127.0.0.1:8790/studio/studio.js | head -1` on the host (origin).

**Testing changes safely.** Save the settings first (`GET /studio/api/config`), test, then `PUT` them back. In the Claude desktop app's browser pane, requestAnimationFrame stalls while the pane is hidden, so Studio's per-frame pass may not run until a screenshot forces a frame; use mobile emulation (375×812) for phone behaviour.

**Umbrel updates.** UmbrelOS is pinned by digest; `setup.sh update-umbrel` is the only way it changes (do **not** use `docker compose pull`: with a digest pin it does nothing, and editing the file by hand bypasses the checks). Download Harrbor Setup for Windows (or check your Hetzner off-site backup) first. After a major Umbrel release, re-verify the fragile points below.

**App updates** (Nextcloud, ONLYOFFICE): Umbrel App Store. Plugins and copy-unlock are re-applied within 10 minutes.

**Backups.**

- *Whole setup:* Harrbor backups → Harrbor Setup for Windows (both installers, pinned versions, settings, Studio data; no secrets).
- *Off-site (kit 2.24):* `lib/offsite.py` (restic) backs up the whole server's data to a Hetzner Object Storage bucket every night (cron `/etc/cron.d/server-offsite`, 03:17). Connection in `/root/.server-kit/offsite/` (`repo.json`, `secret`, `password`, 0600, never shown by Studio), state and logs in `/var/lib/server-kit/offsite/` (database dumps in `dumps/`, Umbrel's settings copy in `umbrel/`). Studio: Settings > Backups > Set up / Restore > Hetzner, or Harrbor backups > Off-site. Restore copies chosen parts into Files > Home > Restored from backup. By hand: `restic -r s3:https://<endpoint>/<bucket>/harrbor snapshots` with `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` and the backup password. *Storage Box (kit 2.30):* `repo.json` has `kind: storagebox`, `repo: sftp:<user>@<host>:harrbor`; the server's own key is `/root/.server-kit/offsite/storagebox_ed25519` (put on the box once with the box password via `install-ssh-key`; the password is not kept), host keys in `known_hosts` there. By hand: `restic -r sftp:<user>@<host>:harrbor -o sftp.command="ssh -p 23 -i /root/.server-kit/offsite/storagebox_ed25519 -o UserKnownHostsFile=/root/.server-kit/offsite/known_hosts <user>@<host> -s sftp" snapshots` with the backup password. Module `offsite` (steps/2-custom/19-offsite.sh) installs restic and openssh-client. *Kit 2.31/2.32:* the Android signing key downloads from Apps (POST `/studio/api/ai/android-key` with the owner's PIN, `ai_console.check_pin`). Tests: `rtest/test_offsite.sh`.
- *Supercharge (kit 2.26):* AI agents have one way in, Umbrel's own MCP endpoint (`https://harrbor.com/mcp`, token from Settings > AI agents). The app router (`umbrel-studio/supercharge.py`) adds root tools (`server_run`, `server_job`, `server_job_stop`, `server_read_file`, `server_write_file`, `server_status`) to Umbrel's tool list and answers them itself, after a `ping` with the same token proves Umbrel accepts it; they work only while Supercharge is on (PIN, timer and log in `ai_console.py`, state `/var/lib/umbrel-studio/ai-console`). With the Terminal part on, Umbrel's own Terminal websocket (`/terminal` without `appId`) is let through to Umbrel for its ticket check, then the router serves a root host shell on it instead (`pty`), closed when Supercharge or the part goes off. The old access key is gone; `/studio/api/ai/*` answers only the signed-in owner. Tests: `rtest/test_supercharge.py`, `rtest/test_ai.py`.
- *Setup wizard (kit 2.27):* `Harrbor-Setup-<v>.exe` (`setup-windows/`: `setup.nsi` wraps `start.ps1` and the kit as `kit.b64`; built in the `harrbor-builder` image by `setup-windows/build.sh`, output `/opt/server-kit-builds/`). `start.ps1` runs Windows' `ssh.exe` with the kit on stdin, `-L <port>:127.0.0.1:<port>`, its own `%LOCALAPPDATA%\HarrborSetup\known_hosts` (accept-new); on the server the kit goes to `/root/server-kit` (an old one is moved to `.before-<date>`) and `setup.sh wizard --port --key` runs `lib/wizard.py` (127.0.0.1 only, one-time key as an HttpOnly SameSite=Strict cookie, Host check, JSON-only POSTs). The wizard only calls `setup.sh settings-json / settings-set / cloudflare-token-set / modules --json / install`. Tests: `rtest/test_wizard.py`, `rtest/test_setup_windows.sh`.
- *Supercharge upgrades (kit 2.28):* the rule is that an MCP limit an AI runs into gets fixed in Supercharge. `server_apply_patch` (patch -pN after a dry run, `-r -`, `--no-backup-if-mismatch`), `server_write_file` append/gzip+base64/sha256, and HTTP transfer `GET /mcp/server/download?path=` / `POST /mcp/server/upload?path=&mode=` (router: `supercharge.handle_transfer`; token checked by a ping to Umbrel's /mcp, Supercharge must be on, uploads via a temp file + rename). Studio serves the exe at `GET /studio/api/setup-exe` (`server.py setup_exe`, cached in `/opt/server-kit-builds`).
- *Version lock and update guard (kit 2.29):* `versions.lock` is the tested set (UmbrelOS image, `APP_VERSIONS`, `DOCKER_VERSION`); `maintenance.py lock` compares it with what runs and `do_app` records a version after a healthy update (`lock_set_app`). Guard: `studio.js hookUpdates` wraps `WebSocket.prototype.send`, holds tRPC `apps.update` mutations, asks (`/studio/api/updates/guard?app=`), runs `updates/run {action:app}` and dispatches a tRPC reply to Umbrel's socket; `app_router.py` returns 403 for HTTP `/trpc/...apps.update...`; `supercharge.py guarded_update` handles MCP `update_app` (Supercharge on) via `maintenance.py start app`. Not covered: a non-browser client speaking Umbrel's WebSocket API directly. Tests: `rtest/test_updateguard.py`.
- *Studio:* Backup tab → Download backup (settings plus every picture in one JSON file; the server also keeps the last 10, plus any marked Keep, in `/opt/umbrel-studio/data/backups/` with an `index.json` summary). Off the server, everything is in the off-site backup (above); the Server Backups folder of kits 2.13-2.31 is gone (module `offsite` removes what older kits left).
- *Team files:* the Nextcloud desktop client syncs them to the owner's laptop, plus a periodic zip download.
- *Umbrel app data:* `/opt/umbrel/data` (not backed up by the kit).

**Diagnostics.**

- `setup.sh status`; `bash /opt/umbrel-studio/install.sh status`; `journalctl -u umbrel-studio -n 50`.
- `docker logs umbrel --since 30m`; `docker logs cloudflared_connector_1 --tail 50`.
- Logs of the self-repair jobs: `/var/log/umbrel-studio-watch.log`, `/var/log/auto-sync-watch.log`, `/var/log/copy-unlock-watch.log`.
- WebSocket trouble on a client: run `localStorage.setItem('umbrel-studio-wsdebug','1')` in the browser console, reload, then read `window.__studioWsLog` (tickets are hidden). `removeItem` turns it off.
- Safe mode for one browser: `?studio=off`, undone only by `?studio=on`.

## Decisions and lessons learned

Newest first.

| Date | Decision or finding | Why it matters |
| --- | --- | --- |
| 2026-11-27 | Found: from Talha's connection Cloudflare serves him from Singapore (SIN), not Karachi: Cloudflare alone ~190 ms, a live request to the server in Germany 300-500 ms; Contabo's own test shows 145 ms straight to its EU data centre and 181 ms to Singapore. Immich machine learning switched off (system-config `machineLearning.enabled=false`, container stopped) | The detour through Singapore, not the server, is most of the delay; the edge cache helps less than expected because "nearby" is 190 ms away. Going straight to the server (no Cloudflare proxy) would be the bigger win than moving the server. |
| 2026-11-27 | Dropped the apps: the native Flutter/GeckoView app (kit 2.6) and the PWABuilder Android (TWA) and Windows apps. The dashboard is used in the browser, installed as a Firefox web app on Windows (Firefox 143+) and Android | A native copy of Umbrel's home screen needs work after every Umbrel update, can't use Firefox's engine on Windows, and adds nothing the website can't do; the PWABuilder apps were Chrome/Edge underneath, which Talha found unreliable. Kit 2.7 removes the app builder, the assetlinks file and the Android settings. |
| 2026-11-25 | Login screen keeps Umbrel's blur in Lighter effects (v1.8.4) | It is built from the small enlarged copy; unblurred it looked pixelated and zoomed. |
| 2026-11-25 | Lighter effects also removes `umbrel-fade-scroller` masks and the window shadow (v1.8.3) | Firefox Android re-rasterises masked scroll containers on every frame; Edge (Chromium) did not lag. After this, Firefox was "perfectly smooth". |
| 2026-11-25 | Phone Settings rows wrap (v1.8.3) | Umbrel keeps text and controls on one nowrap flex line; at 400 px the text column was about 125 px. A Umbrel layout issue, also in Chrome. |
| 2026-11-25 | `?studio=off` is sticky per browser | A test left Studio off on the owner's phone, which looked like "Studio row missing" and "speed changes did nothing". Always tell users to undo it with `?studio=on`. |
| 2026-11-27 | Edge Worker on 12 routes instead of a cache rule on the HTML; KV "generation" for clearing; login checked against the server, never by the Worker alone | A Worker can check the login before handing out the App Store list, which a cache rule cannot. Cache API copies live per data centre, so a clear sent from the server (Frankfurt) would never reach Karachi; a KV number read everywhere does. Routing only what it needs keeps the free plan's request count safe from the dashboard's per-second status calls. |
| 2026-11-27 | Found: the dashboard's live connection (`wss://…/trpc`) takes about 20 s to open from Pakistan, even with a wrong ticket, while normal requests take 0.2 s | The dashboard shows "Loading" until it opens. Not caused by the edge Worker (no route covers `/trpc`). See "Fragile points" for the test that tells the server side from the network. |
| 2026-11-26 | Studio > Updates with saved versions of the setup layer, before/after reports and a shareable report | Talha wants one-button updates he can undo and diagnose. A saved version can safely restore what the kit owns (the Umbrel pin, Studio, the kit, settings); app data and Ubuntu packages migrate one way, so the tab says plainly that only a Contabo snapshot undoes those. |
| 2026-11-26 | Two installers on a step registry; UmbrelOS pinned by digest; Umbrel account/apps via `umbreld client`; Cloudflare via API when a token is given; "Download installers" in Studio | Talha wants two installers that always rebuild exactly this setup, and a project that keeps growing. A digest can't drift the way `latest` (and the stale Docker Hub tags) can. The CLI and the API remove nearly all clicking, and both fall back to the old instructions. |
| 2026-11-26 | Apps open as windows inside the dashboard; the router fronts the dashboard; a service worker keeps a copy on each device | Talha wants a one-tab, one-app feel that carries over to a desktop/Android wrapper later (a wrapper keeps everything in one window only if the dashboard itself does). Umbrel's CSP has no `frame-src`, so only a proxy in front can allow framing; the router already sat in that path for apps. The copy makes repeat visits start without waiting ~0.3–0.8 s for the page from Germany. |
| 2026-11-25 | An address per app via a wildcard tunnel route and Studio's app router (v1.9.0) | Umbrel opens apps on extra ports, which Cloudflare's tunnel cannot carry and the firewall blocks (Immich would not open). One `*` route plus automatic discovery means new apps need no Cloudflare work; the router re-creates Umbrel's login gate per subdomain because Umbrel's cookie only exists on the dashboard host. Cloudflare Free caps uploads at 100 MB per request. |
| 2026-11-25 | Settings row retried every 1.5 s (v1.8.2) | Once Studio only reacted to picture mutations, a slow phone could build the rows before their titles and the row was never added. |
| 2026-11-25 | Small 480 px copies plus Lighter effects (v1.8.0–1.8.1) | Studio had been handing the full 2560 px photo to every spot where Umbrel uses a 200 px thumbnail and blurs it. Even with Studio off, Umbrel's own blur and glass made Firefox Android lag. |
| 2026-11-25 | No official Android app; iPhone app is a TestFlight beta that reaches Umbrel over Tailscale | Direct (Tailscale) access bypasses the tunnel's `^/studio/` route, so Studio would not load. Recommended instead: Edge → "Add to phone" on harrbor.com. |
| 2026-11-25 | Per-wallpaper framing by orientation (v1.7.0) | One picture serves wide and tall screens; "Show whole picture" with blurred edges handles a landscape wallpaper on a portrait phone. |
| 2026-11-24 | Studio served same-origin via a tunnel path route; settings on the server; replace, never overlay | Umbrel's CSP forbids other origins; server-side settings keep devices identical; replacement avoids downloading Umbrel's originals. |
| 2026-12-06 | Kit 2.21: native skin (`.studio-panel.is-native` + `is-dialog`/`is-sheet`, `.studio-side`), accent as `--sa` (gold outside, teal inside), AI console embedded in Umbrel's MCP window (`embedAI`, placed before the Authorized tokens section), Harrbor classic row | Phase 2 continued, per Talha's screenshots of Umbrel's windows. |
| 2026-12-06 | Kit 2.20 (One Settings): Studio's parts are native rows in Umbrel's Settings (`NATIVE_ROWS` in studio.js), each next to the Umbrel row it belongs with, opening a one-part dialog; fallback "Harrbor" group when a neighbour is missing; rows follow Umbrel's search and re-place themselves after Umbrel redraws; full window = safe mode (`#harrbor-safe`, dialog footer) | Phase 2 of the merge plan. Hooks are Umbrel's `.settings-list-row` / `section#settings-category-*` and row titles; rtest/settings_test.js fails loudly if they change. |
| 2026-12-06 | Kit 2.19: every step is a module (`module_info`, `check_<id>`, `setup.sh modules --json`); the team office (Nextcloud, ONLYOFFICE, two-factor, plugins, copy-unlock) moved to installer 2 as optional | First phase of the Umbrel merge and Setup wizard plan; installer 1 becomes only the base. |
| 2026-12-06 | Encrypted Client Hello off on both zones (`cloudflare.py ech`, run by `all`) | The owner's ISP resets new connections that use ECH; the dashboard's WebSocket kept failing in Chrome/Edge. Cost: only the site name is visible during the handshake. |
| 2026-11-24 | Studio service auth forwards Cookie + token to `user.isLoggedIn` (server v1.1.0) | Umbrel authenticates by cookie; token-only checks returned 401. |
| 2026-11-24 | Studio code cached 30 days at the edge, purged per release, plus `max-age=60, stale-while-revalidate` to browsers | Cloudflare's earlier 4-hour browser TTL kept old Studio versions on devices; origin fetches from Frankfurt were slow. |
| 2026-11-24 | Tiered Cache, Browser TTL "respect headers", 0-RTT on; Argo declined | Free speed-ups only. |
| 2026-11-23 | Rebuild: dockurr/umbrel on plain Ubuntu, Cloudflare Tunnel app, Contabo firewall SSH-only | The previous Gemini-built setup (Nginx Proxy Manager, certificates, open ports) was overcomplicated and partly broken. A VPS cannot easily boot the official umbrelOS image. |
| 2026-11-23 | ONLYOFFICE Docs app instead of Nextcloud's Community Document Server | The route that worked before; supports the owner's plugins. Its missing JWT is offset by the `office-lockdown` WAF rule. |
| 2026-11-23 | Nextcloud uploads chunked at 50 MB | Cloudflare Free caps request bodies at 100 MB. |

Former client issue (fixed 2026-12-06): Umbrel's live WebSocket failed again and again (Chrome/Edge stuck on "Loading") because the owner's ISP in Pakistan resets new TLS handshakes that carry Encrypted Client Hello. Pages reused an open connection; the WebSocket needs a new one each try. `cloudflare.py ech` (part of `all`) keeps ECH off on both zones. If it comes back, first check the zone's `settings/ech` is still off.

## Fragile points

- **The edge Worker** depends on Umbrel's tRPC names (`appStore.registry`, `user.logout`, `user.isLoggedIn`) and on logins being token + cookie and on the dashboard HTML being the same for every path. After an UmbrelOS update, open the App Store and sign out/in once; if anything misbehaves, remove the Worker's routes (Cloudflare → Workers → server-kit-edge → Domains & Routes) and everything goes straight to the server again.
- **Slow live connection (open question, 2026-11-27).** `wss://harrbor.com/trpc` took ~20 s to open from the owner's browser. To tell server from network, on the server: `for p in 80 8791; do curl -s -o /dev/null -w "port $p: %{http_code} after %{time_starttransfer}s\n" --max-time 30 -H "Host: harrbor.com" -H "Connection: Upgrade" -H "Upgrade: websocket" -H "Sec-WebSocket-Version: 13" -H "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==" http://127.0.0.1:$p/trpc; done` (a quick 101/400/401 means the server answers at once and the delay is in the network/Cloudflare path).

Studio reads Umbrel's markup, which no one promises to keep stable; these were true for umbrelOS 2.0.1. After an Umbrel update, check each in the browser console on the dashboard. A missing match usually means one feature quietly stops, not that the dashboard breaks.

- **Umbrel's CLI path and the tunnel token file** are internals of dockurr/umbrel 2.0.1 and the Radiokot app (see the installer section). After an UmbrelOS or Cloudflare Tunnel app update, check `setup.sh install account` still says the account exists (proves `uc` works) and that the token file path is unchanged; the installers fall back to manual steps if not.

| Studio relies on | Used for | Quick check |
| --- | --- | --- |
| `index.html` at `/opt/umbreld/ui/` with a `<head>` tag | Loading Studio at all | `bash /opt/umbrel-studio/install.sh status` |
| Wallpaper URLs `/assets/wallpapers/N.jpg` and `generated-avif/{thumbnails,small,medium,large}` | Swapping wallpapers; picking small copies | `[...document.images].map(i=>i.dataset.studioOrig).filter(Boolean)` |
| Main wallpaper `img[data-wallpaper-full]`, blurred copy `img.scale-125` | Framing, backdrop, Lighter effects | `document.querySelectorAll('img[data-wallpaper-full],img.scale-125').length` |
| Dock icons as inline `background-image` `/assets/dock/dock-<name>.webp`; dock glass = first child of `.shadow-dock-drop` | Custom dock icons, dock transparency | `document.querySelectorAll('[data-studio-dock]').length` |
| App icons from `getumbrel.github.io/umbrel-apps-gallery/<id>/icon.svg`; grid `button.group[class*="--app-w"]`, `.grid.content-center` | Custom app icons, layout, hiding apps | Change an icon in Studio and look |
| CSS variables `--material-*`, `--window-background-*`, `--wallpaper-blur`, `--app-w/-h/-x-gap/-y-gap` on `<html>` | Transparency, blur, layout | `getComputedStyle(document.documentElement).getPropertyValue('--material-blur')` |
| `.settings-list-row` rows, title in `span.flex-col`, a row titled "Wallpaper" | The Studio row and "Managed" label | Open Settings; `document.querySelector('[data-studio-row]')` |
| `.umbrel-window-wallpaper`, `.umbrel-window-shadow`, `[class*="umbrel-fade-scroller"]`, `.umbrel-store-reveal`, `div.blur-xl` glows, `.animate-in`, `.umbrel-sheet-zoom` | Lighter effects, snappy animations | On a phone, count `backdrop-filter`s: should be 0 |
| `h1.text-19` greeting, its sibling `svg` logo | Greeting and logo options | Layout tab |
| `/trpc/user.isLoggedIn` accepting the dashboard token and cookie | Every save; app tickets | Save anything in Studio |
| Containers `umbrel_ingress_<id>` and `app-data/<id>/docker-compose.yml` with an `app_proxy` section (`APP_HOST`, `APP_PORT`, `PROXY_AUTH_ADD`); Umbrel opening apps with `window.open(<host>:<port>)` | App addresses | `python3 /opt/umbrel-studio/app_router.py apps`; click an icon |
| The dashboard's token in localStorage `umbrel-auth-token` | Saves and uploads | `!!localStorage.getItem('umbrel-auth-token')` |
| The login page at `/login` | Keeping the login blur | Private window |
| Containers `umbrel`, `nextcloud_web*`, image `*documentserver*`; internal host `onlyoffice-nextcloud-documentserver` | The installer's checks; connector setting | `setup.sh status` |

In the plugins and copy-unlock: the document server's `local.json` path and `sdkjs-plugins` folder, and the exact line `["copy"] = false;` in the connector. Their status commands say when a match fails.

## Sources

- [dockur/umbrel: umbrelOS in a Docker container](https://github.com/dockur/umbrel)
- [Cloudflare Tunnel app for Umbrel: setup guide](https://github.com/Radiokot/umbrel-cloudflared/wiki/How-to-set-up-Cloudflare-Tunnel-on-your-Umbrel)
- [Umbrel Nextcloud app files](https://github.com/getumbrel/umbrel-apps/tree/master/nextcloud) · [Umbrel ONLYOFFICE Docs app files](https://github.com/getumbrel/umbrel-apps/tree/master/onlyoffice-nextcloud)
- [Contabo Firewall announcement](https://contabo.com/blog/contabo-firewall-is-here-free-with-every-vps-and-vds)
- [Umbrel support: remote access (Tailscale)](https://umbrel.com/support/basics/remote-access) · [Introducing umbrelOS 2.0 (iPhone app beta)](https://community.umbrel.com/t/introducing-umbrelos-2-0/25444)
- [ONLYOFFICE plugins.js](https://onlyoffice.github.io/sdkjs-plugins/v1/plugins.js)
- Earlier rebuild walkthrough: the doc "Fresh VPS Setup: UmbrelOS + Nextcloud + Office" (2026-11-23). Its troubleshooting row about `documentserver_community` is out of date: that app was replaced by ONLYOFFICE Docs.


## Harrbor apps (kit 2.13.0)

*Kit 2.37.2: Worker startup modes & queue gate.* `gigapixel-worker/` transparent RGBA tray icon, `worker_run_mode` (`system_startup`, `harrbor_startup`, `foto_scale_only`), `harrbor-worker://` URI protocol, `--if-queued` exit when empty/idle, and `GET /api/ext/worker/pending-count`.

*Kit 2.37.1: Fix rebuild loop.* `lib/harrbor.py` `cmd_build()` saves `src_hash` & `kit` on success so 6-hourly `cmd_check()` stays idempotent.

*Kit 2.37: Foto Scale rework, Gigapixel PC worker & Immich extras.* `foto-scale/` builds `harrbor-foto-scale:local` (`steps/2-custom/46-foto-scale.sh`, extension & Android Share simplified to Send-to-Immich; persistent `upscale_jobs` + `/api/ext/worker/*`; `Immich.stack_on_top` WebP q90; `POST /api/upscale/compress` server-side WebP compression). `app_router.py` injects `immich-extras.{js,css}` on `immich.*` (Upscale modal + original-resolution Stack Comparison Slider) and proxies `/__studio_router/upscale/*` after Umbrel cookie or Immich session validation. `gigapixel-worker/` runs in Windows tray (`Topaz Gigapixel.exe`, UIA + output watcher + WebP q90 conversion). Tests: `test_foto_scale_upscale.py`, `test_immich_extras.py`, `test_no_secrets.py`.

*Kit 2.36: Harrbor Setup for Windows only.* Removed legacy `Server rebuild kit` (`GET /studio/api/installers` / `build_installers()`); rebuilds use **Harrbor Setup for Windows** (`GET /studio/api/setup-exe` -> `setup-windows/build.sh` -> `/opt/server-kit-builds/Harrbor-Setup-<version>.exe`, pruning older builds).

*Kit 2.35: built-in app bundle ("ships").* `lib/harrbor.py collect_bundle` puts `bundle.json` + SHA-16 blobs `f/<h>` (Umbrel UI excl. `onboarding/`/`whats-new/`, Studio files/media/app-icons, Immich, Foto Scale; no Nextcloud/ONLYOFFICE) into Electron `resources/bundle` and Android `assets/bundle` (Chromium only; tagged `HarrborBundle/<built>`). `bundle.js` (`protocol.handle` + `net.fetch` `bypassCustomProtocolHandlers`) and `Bundle.java` (`shouldInterceptRequest` + `ServiceWorkerController`) serve immutable assets offline/online, `sv` when `?v=` matches `studio_v`, `fb` only on offline navigation, and mutable files against `GET /studio/harrbor/bundle.json` (`bundle-live.json`, 15m TTL). Windows kill switch: `%LOCALAPPDATA%\Harrbor\no-bundle.txt`. Tests: `test_harrbor_bundle.py`, `test_harrbor_shell.js`.

*Kit 2.34: local-first ("ships") & test suite.* VirtualTrpcSocket WebSocket query cache (`umbrel-studio-trpc-cache`) + synthetic focus resync; 0 ms opening/dial (`umbrel-studio-dial-apps`) & cached Studio menus; same-origin app icon cache `GET /studio/api/app-icon/<id>` (`data/app-icons/`); `sw.js` Tabler icons & offline fallback; offline pill (`#studio-offline-pill`); Supercharge `_ping_headers` fix for MCP `2026-07-28`; Speed Test `dial_ms` / `menu_visible_ms`; in-codebase tests in `tests/run.sh`.

*Kit 2.33: engine choice.* `settings.json` `engine`: `gecko` (Firefox; GeckoView on Android, a private Firefox on Windows) or `chromium` (Electron on Windows: `harrbor/windows-chromium/` main.js + preload.js + launcher.nsi, engine `core\\harrbor-engine.exe`, profile `%LOCALAPPDATA%\\Harrbor\\chromium`; Android System WebView on Android: `harrbor/android-chromium/MainActivity.java` replaces the Gecko screen at build time). `build.sh` branches on `HB_ENGINE`; state records `engine_key`. Speed test results: `/opt/umbrel-studio/data/speedtests.json` (Apps > Speed test). Guide for any AI: `umbrel-studio/ai_guide.py` (Supercharge > Guide for any AI).

Studio > Apps builds **Harrbor**, the dashboard as a Windows installer and an Android app with the Gecko engine
bundled (regular Firefox releases). See `harrbor/README.md`. Orchestrator `lib/harrbor.py` (state, build,
check, settings); builder Docker image `harrbor-builder` + volume `harrbor-gradle`; output and feed in
`/var/lib/server-kit/harrbor`; Android key in `/root/.server-kit/harrbor`; cron `/etc/cron.d/harrbor` (6-hourly
`check`: new Firefox or changed `harrbor/` files rebuild). Public: `/studio/harrbor/feed.json`,
`/studio/harrbor/files/Harrbor[-Setup]-<build>.(apk|exe)`. Login: `/studio/api/harrbor`, `/build`, `/settings`,
`/manifest` (Umbrel's `/assets` list, which the saved copy prefetches inside Harrbor, user agent `Harrbor/`).
Windows = private Firefox copy (`core/`), autoconfig `harrbor.cfg` (no Firefox updater, user agent, cache size),
`userChrome.css` hides tabs and toolbars, `TaskBarIDs` registry value gives it its own taskbar entry,
`update.ps1` installs updates after Harrbor closes. Android = Java shell around GeckoView, PackageInstaller
updates with `USER_ACTION_NOT_REQUIRED` (Android 12+ after the first self-installed update).

- *Automatic update checks (2.13.6):* `/etc/cron.d/server-kit-check` runs `maintenance.py auto-check` every 15 minutes and at boot; it checks only when due (6 hours old, stale after an update, or older than the last boot) and writes `last-check.json` with an `auto` reason. Jobs (history) are capped at 40.
