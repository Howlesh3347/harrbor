# Developing the Server Kit

The kit is an ongoing project: new features are added as new **steps**. This page is for whoever adds the next
one, whether that's Talha, an engineer or an AI. Read `HANDOVER-technical.md` first for how the server is built.

## How it fits together

```
1-install-base.sh      Installer 1: runs every installer-1 step in order   (bash setup.sh installer 1)
2-install-custom.sh    Installer 2: runs every installer-2 step in order   (bash setup.sh installer 2)
setup.sh               The engine: settings, menus, status, the step registry, the installer flows
lib/wizard.py          The Setup wizard (a page for the installers); its page is wizard/index.html
setup-windows/         Harrbor Setup.exe: start.ps1 + setup.nsi, built by setup-windows/build.sh
lib/umbrel.sh          Helpers about UmbrelOS: version pinning, Umbrel's command line (uc), apps, tunnel token
lib/cloudflare.py      Cloudflare through its API (tunnel, routes, DNS, rules, speed switches, purge)
steps/1-base/*.sh      Installer 1 steps, one file each
steps/2-custom/*.sh    Installer 2 steps, one file each
versions.lock          The tested versions: exact UmbrelOS image (pinned) and Umbrel apps
saved-settings.conf    (only in a kit downloaded from Studio) the old server's settings, offered as defaults
studio-data/           (only in a kit downloaded from Studio) Studio's settings and pictures
umbrel-studio/         Umbrel Studio and the app router (their own installer: umbrel-studio/install.sh)
euro-office-helpers/   Document plugins and copy-unlock (their own installer)
```

`setup.sh` sources `lib/*.sh` and then every `steps/*/*.sh` file. The order of the steps comes from
`register_step`, not from the file names (the numbers in the names only keep the folder tidy).

## Adding a feature (a new step)

**Every change, however small (Talha's rule, 2026-12):** it comes with regression tests (a failure says what broke
and where), and the module registry stays true: a new feature gets its own step file with `module_info`, a changed
one gets its step and checks updated, and `rtest/test_modules.sh` covers it.

1. Copy the template below to a new file, e.g. `steps/2-custom/60-my-feature.sh`.
2. Pick an id (lower case, letters/digits/_), the installer (1 = base system, 2 = our changes) and an order
   number. Leave gaps of 10, so a step can later be slotted in between.
3. Write `step_<id>`. Rules:
   - **Safe to run again.** Check first, change only what's missing, and say `ok "... already ..."` otherwise.
   - **Return codes:** `0` done, `2` skipped because something has to happen first (say what), anything
     else failed. Never `exit`: that would stop the whole installer.
   - **Talk plainly:** `ok`, `warn`, `bad`, `say` (all also go to `/var/log/server-kit.log`).
   - **Ask nothing in unattended runs.** Use `[ -t 0 ]` before `ask`, `yesno`, `ask_secret` or `wait_enter`,
     or take the answer from an environment variable.
   - **Secrets** go only in `$SECRET_DIR` (`/root/.server-kit`, mode 700). Never put them in the kit,
     in `/etc/server-kit.conf`, in the log or in Studio's download.
   - **Variables that differ between servers** (IPs, domains, ports) come from `/etc/server-kit.conf`.
     If you need a new one, add it to `load_conf`, `save_conf` and `settings_wizard` in `setup.sh`.
4. Check it: `bash -n steps/2-custom/60-my-feature.sh`, then `bash setup.sh steps` (it should be listed),
   then `bash setup.sh install my_feature` on the server.
5. Run `python3 tools/set-version.py <new version>` (kit and every Studio part get the same version; every kit then also prompts open dashboards to reload), add the `CHANGELOG.md` entry, and name the zip `server-kit-<version>.zip`.
6. If the step changes something Talha sees, add a row to `GUIDE-simple.md` (Everyday tasks) and a
   paragraph to `HANDOVER-technical.md`.

```bash
# shellcheck shell=bash
# Installer 2, step "my_feature": what it does, in one line
register_step my_feature 2 60 "What it does, as shown in the menu"
module_info my_feature group=look needs="studio" apps="immich" desc="One line for its card in the Setup wizard"

check_my_feature() { <already in place> && echo installed || echo absent; }   # quick and read-only

step_my_feature() {
  head1 "${TITLE[my_feature]}"
  running umbrel || { warn "Umbrel is not running yet (step: umbrel)"; return 2; }
  if <already done>; then ok "already set up"; return 0; fi
  <do it> >>"$LOG_FILE" 2>&1 || { bad "could not do it (see $LOG_FILE)"; return 1; }
  ok "done"
}
```

## Modules (kit 2.19)

Every step is also a **module**: a card in the Setup wizard with a state. `module_info` (one line under
`register_step`) gives its facts; all keys are optional except `group` and `desc`, which rtest/test_modules.sh requires:

| Key | Meaning | Card when missing |
|---|---|---|
| `group=` | `base`, `look`, `apps`, `team`, `cloudflare` or `advanced` | (where the card sits) |
| `needs="a b"` | Other steps that must be installed first | "Install a first" |
| `apps="x y"` | Umbrel apps that must be running | "Install x from the App Store to use" |
| `conf="VAR"` | Settings that must be set (from `/etc/server-kit.conf`) | "Add ..." with a field |
| `secret=cloudflare` | Keys that must be saved | "Needs your Cloudflare token" |
| `desc="..."` | One line for the card | |

`check_<id>` (optional) prints `installed` when the feature is in place; keep it fast and read-only. Without one,
the state comes from the record `run_steps` writes after a step finishes (`/var/lib/server-kit/modules/<id>`:
kit version + time), or from an older kit's log. `bash setup.sh modules` shows every state, `--json` is what
the wizard reads. States: installed, update (installed by an older kit), available, needs_app, needs_setting,
needs_key, needs_module. Order of the checks: installed, settings, keys, other modules, apps.

## Helpers you can use in a step

| Helper | What it does |
|---|---|
| `say ok warn bad head1` | Print (and log) a line, a success, a note, a failure, a heading |
| `ask "q" "default"`, `yesno "q"`, `ask_secret "q"`, `msg "text"`, `wait_enter` | Talk to the person (whiptail or plain text) |
| `running <name>`, `find_container <regex>`, `app_running <app id>` | Is a container / an Umbrel app running |
| `occ <args>`, `NC_CONTAINER`, `OO_CONTAINER` | Nextcloud's command line; the Nextcloud and ONLYOFFICE containers |
| `uc <procedure> --key "$(jstr "$value")"` | Umbrel's own command line (`umbreld client`). Pass text through `jstr`: Umbrel reads `a,b` as a list and `123` as a number otherwise |
| `HAS_TEAM`, `HAS_CF` | Is there a team domain; is a Cloudflare API token available |
| `cf <command>` | `lib/cloudflare.py` with the saved token (`check tunnel routes dns lockdown speed purge all`) |
| `umbrel_compose_image`, `set_compose_image`, `restart_umbrel`, `wait_umbrel_web` | UmbrelOS's compose file and restarts |
| `render_cloudflare` | Rewrites the hand-made Cloudflare instructions in `cloudflare-ready/` |

## Adding a Cloudflare setting

Add it to `lib/cloudflare.py`: a rule goes in `cache_rules`, `header_rules`, `transform_rules` or `lockdown_rules` with a
description starting with `server-kit: ` (that's how the script knows which rules are its own and leaves
everyone else's alone). Mirror it in `render_cloudflare` in `setup.sh`, so people without an API token can do it by
hand. Test with `rtest/test_cloudflare.sh` (a fake Cloudflare API) before touching the real account.

## Tunnel or direct

`ORIGIN_MODE` decides how Cloudflare reaches the server: `tunnel` (cloudflared, nothing open) or `direct`
(proxied A records + origin rules for the ports + `lib/cf-firewall.sh`). Both use the same port map,
`wanted_routes()` in `cloudflare.py`, so a new public port goes there once (and into `WEB_PORTS` of the
firewall step). Test with `rtest/test_cloudflare.sh` (it switches to direct and back).

## The edge Worker

`lib/edge-worker.js` runs at Cloudflare, not on the server; `cloudflare.py edge` uploads it with its settings
(bindings) and routes. Rules of thumb:

- **Only route what it needs** (`edge_routes` in `cloudflare.py`, mirrored in `render_cloudflare`). Never
  `domain/*`: the dashboard polls `system.status` every second, which would eat the free plan's 100,000
  requests a day. Anything routed to it that it doesn't handle is passed to the server unchanged.
- **Never hand out anything personal from the edge.** The page is the same for everyone; the App Store list
  is public catalogue data but still only goes to a token the server accepted. Saved copies use the
  made-up host `edge-cache.server-kit.invalid`, so they can't be fetched from outside.
- **Errors fall through to the server** (the `try` in `fetch`); keep it that way.
- **Clearing** bumps `generation` in Workers KV (every data centre reads it, about a minute's delay). Studio
  calls `POST /__edge/clear` with the user's Umbrel login; the Worker checks it with `user.isLoggedIn`.
- **Umbrel 2.0 logins are the token AND the login cookie together** (either alone is refused), so every
  check the Worker makes forwards both, and trust is keyed on the pair.
- Bump `VERSION` at its top; `https://<domain>/__edge/version` shows what is live.
- Test with `rtest/test_edge.mjs` (Node, fake server and fake Cloudflare cache/KV).

## Changing Umbrel Studio or the app router

Edit `umbrel-studio/` (see its README), bump the version numbers at the top of `server.py`, `app_router.py`
or `static/studio.js`, and install with `bash setup.sh install studio`. With a Cloudflare token saved,
`bash setup.sh install speed` also clears Cloudflare's cache of the Studio files. Studio's "Download
installers" button packs whatever is in `/opt/server-kit`, which the studio step refreshes from the kit.

## Updates, saved versions and diagnostics

`lib/maintenance.py` is the engine behind Studio > Updates (Studio's server calls it; it runs jobs in their own
systemd unit, so they survive Studio restarting). State lives in `/var/lib/server-kit` (snapshots/, jobs/, 700).

- **A new file or folder the kit installs** (a service, a cron job, a config) must be added to `SNAP_PATHS`,
  so saved versions hold it and "Go back" restores it.
- **A new thing worth comparing** before and after an update goes in `report()`; `diff()` and `diff_text()`
  pick up new keys in the existing sections, a new section needs a line in both.
- **A new update button:** add an action to `TITLES`, a `do_<action>` function, a branch in `run_job`, the
  action to `MAINT_ACTIONS` in `umbrel-studio/server.py` (with input checks), and a button in `renderUpdates`
  in `studio.js`.
- Never put secrets in a job log: the shared report hides tokens that look like `eyJ…`, but don't rely on it.

## Updating UmbrelOS

UmbrelOS is pinned to an exact image (`versions.lock` → `UMBREL_IMAGE`, and `/opt/umbrel/docker-compose.yml`).
`bash setup.sh update-umbrel` checks for a newer one, asks, switches, puts Studio back and records the new
fingerprint in `versions.lock`. Afterwards, download fresh installers from Studio, so the bundle you keep matches.

## Tests

The tests live outside the kit (in the working folder they were built in) and use fakes, so they never
touch a real server: a fake `docker` that behaves like this Umbrel, a fake Cloudflare API (including Workers,
KV and routes), a fake Umbrel page for Studio's browser code, and `test_edge.mjs` for the edge Worker. When the kit moves to a git repository, add them under `tests/`.
