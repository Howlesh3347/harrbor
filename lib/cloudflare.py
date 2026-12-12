#!/usr/bin/env python3
"""Cloudflare set-up for the Server Kit, through Cloudflare's API (standard library only).

Optional: the installers use it when you give them a Cloudflare API token; without one they print the
same settings as steps to do by hand. Every command is safe to run again: it only changes what differs,
and it leaves anything that is not the kit's own (other DNS records, other rules, other routes) alone.

    CF_API_TOKEN=... python3 cloudflare.py <command> [--conf /etc/server-kit.conf] [options]

    check                     is the token valid, which account, are the domains in it
    tunnel [--token-out F]    find the tunnel named TUNNEL_NAME, or create it; write its connector token to F
    routes [--studio]         the tunnel's public routes (with --studio: Studio, app router, app addresses)
    dns    [--studio]         DNS records for those routes (proxied CNAMEs to the tunnel)
    autocache [--auto] [--dry-run]  find static files Cloudflare skips but the apps mark public, and add one
                              rule per zone for them (--auto: only if the app list changed or a week passed)
    lockdown                  WAF rule that blocks ONLYOFFICE's back-office addresses from the internet
    ech                       Encrypted Client Hello off on both zones (some ISPs reset connections that use it)
    direct                    Cloudflare connects to this server directly (no tunnel hop): DNS A records,
                              origin rules for the ports, SSL "Flexible" (needs the Contabo firewall open
                              for the web ports and lib/cf-firewall.sh applied); "dns" switches back
    speed                     cache rules, the browser-revalidate header rule, the app-details (manifest)
                              rewrite for installed apps, and speed switches
    edge                      the edge Worker (lib/edge-worker.js): dashboard page and App Store list answered
                              by the Cloudflare server nearest you, and the routes that send those addresses
                              to it (plus its Workers KV store)
    purge URL [URL ...]       drop these files from Cloudflare's cache
    all [--studio] [--token-out F]   tunnel + routes + dns (or direct, with ORIGIN_MODE=direct) + lockdown + ech
                              (+ speed and edge with --studio); the tunnel is always kept as the fallback

The token needs: Account > Cloudflare Tunnel > Edit; Account > Workers Scripts > Edit; Account > Workers KV
Storage > Edit; Zone > DNS > Edit; Zone > Cache Rules > Edit; Zone > Zone Settings > Edit; Zone > Transform
Rules > Edit; Zone > Zone WAF > Edit; Zone > Workers Routes > Edit; Zone > Origin Rules > Edit; Zone > Cache
Purge > Purge (for both domains). The token itself is never saved by this script.
"""
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

VERSION = "2.38.0"          # the kit's version: every part of the kit carries the same one (tools/set-version.py)

API = os.environ.get("CF_API_BASE", "https://api.cloudflare.com/client/v4").rstrip("/")
TOKEN = os.environ.get("CF_API_TOKEN", "").strip()
TAG = "server-kit: "
# names of the same rules when they were made by hand (the kit's earlier, manual instructions)
LEGACY = {"studio-api-no-cache", "studio-media", "studio-code", "umbrel-locales-fonts", "umbrel-code-files",
          "Umbrel code files: kept for a year", "browser-revalidate", "office-lockdown",
          # the names used when these were set up by hand in the dashboard (Nov 2026)
          "Umbrel Studio pictures: keep at the edge, browser follows the server (cached forever)",
          "Umbrel Studio code: copy kept at the nearby Cloudflare server (cleared on every Studio update)",
          "Umbrel Studio settings and uploads: never cached",
          "Umbrel language file and fonts: keep a copy at the nearby Cloudflare server for a day",
          "Umbrel code files: kept for a year (names change with each Umbrel version)",
          "Studio code, Umbrel language file and fonts: browsers use their saved copy instantly and refresh it in the background",
          "App details: serve Studio's manifest for Umbrel's (for installed apps)"}
EDGE_SCRIPT = "server-kit-edge"
EDGE_KV_TITLE = "server-kit-edge"
EDGE_OLD_SCRIPTS = {"rememberance-android-link"}     # earlier single-purpose Worker, replaced by the edge Worker
EDGE_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "edge-worker.js")


class CFError(Exception):
    pass


def say(msg):
    print(msg, flush=True)


def call(method, path, body=None, ok404=False, raw=None, ctype=None):
    data = raw if raw is not None else (json.dumps(body).encode() if body is not None else None)
    req = urllib.request.Request(API + path, data=data, method=method,
                                 headers={"Authorization": "Bearer " + TOKEN, "Content-Type": ctype or "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            j = json.loads(r.read().decode() or "{}")
    except urllib.error.HTTPError as e:
        try:
            j = json.loads(e.read().decode() or "{}")
        except Exception:
            j = {}
        if e.code == 404 and ok404:
            return None
        errs = "; ".join("%s %s" % (x.get("code", ""), x.get("message", "")) for x in j.get("errors", [])) or str(e)
        if e.code in (401, 403):
            errs += "  (the API token is missing a permission for this; see the list at the top of cloudflare.py)"
        raise CFError("%s %s: %s" % (method, path.split("?")[0], errs))
    except urllib.error.URLError as e:
        raise CFError("cannot reach Cloudflare's API: %s" % e.reason)
    if not j.get("success", True):
        raise CFError("%s %s: %s" % (method, path, j.get("errors")))
    return j.get("result")


def load_conf(path):
    conf = {"SERVER_IP": "", "DASH_DOMAIN": "", "CLOUD_DOMAIN": "", "OFFICE_HOST": "", "TUNNEL_NAME": "vps",
            "NC_PORT": "8081", "OO_PORT": "5672", "STUDIO_PORT": "8790", "ROUTER_PORT": "8791", "CF_ACCOUNT_ID": "",
            "EDGE_WORKER": "yes", "ORIGIN_MODE": "tunnel"}
    try:
        for line in open(path):
            m = re.match(r'^\s*([A-Z_]+)=("?)([^"#]*)\2', line)
            if m:
                conf[m.group(1)] = m.group(3).strip()
    except OSError:
        pass
    for k in list(conf):
        if os.environ.get(k):
            conf[k] = os.environ[k]
    if conf["CLOUD_DOMAIN"] and not conf["OFFICE_HOST"]:
        conf["OFFICE_HOST"] = "office." + conf["CLOUD_DOMAIN"]
    return conf


# ------------------------------------------------------------------------------------------ lookups
_zone_cache = {}


def account_id(conf):
    if conf.get("CF_ACCOUNT_ID"):
        return conf["CF_ACCOUNT_ID"]
    accts = call("GET", "/accounts?per_page=50") or []
    if not accts:
        raise CFError("the token cannot see any Cloudflare account (add Account > Cloudflare Tunnel > Edit)")
    if len(accts) > 1:
        # prefer the account that owns the dashboard domain
        z = zone(conf["DASH_DOMAIN"], quiet=True)
        if z:
            return z["account"]["id"]
    conf["CF_ACCOUNT_ID"] = accts[0]["id"]
    return accts[0]["id"]


def zone(host, quiet=False):
    """The Cloudflare zone a host name belongs to (harrbor.com for immich.harrbor.com)."""
    labels = host.lower().strip(".").split(".")
    for i in range(len(labels) - 1):
        name = ".".join(labels[i:])
        if name in _zone_cache:
            return _zone_cache[name]
        res = call("GET", "/zones?name=%s" % name) or []
        if res:
            _zone_cache[name] = res[0]
            return res[0]
    if quiet:
        return None
    raise CFError("%s is not in this Cloudflare account (add the domain to Cloudflare first, or give the token access to it)" % host)


def find_tunnel(conf):
    acc = account_id(conf)
    res = call("GET", "/accounts/%s/cfd_tunnel?name=%s&is_deleted=false" % (acc, conf["TUNNEL_NAME"])) or []
    res = [t for t in res if t.get("name") == conf["TUNNEL_NAME"] and not t.get("deleted_at")]
    return acc, (res[0] if res else None)


# ------------------------------------------------------------------------------------------ commands
def cmd_check(conf, args):
    v = call("GET", "/user/tokens/verify")
    say("  OK    API token is valid (status: %s)" % (v or {}).get("status", "?"))
    acc = account_id(conf)
    say("  OK    account %s" % acc)
    hosts = [conf["DASH_DOMAIN"]] + ([conf["CLOUD_DOMAIN"]] if conf["CLOUD_DOMAIN"] else [])
    for h in hosts:
        z = zone(h)
        say("  OK    %s is in Cloudflare (zone %s, %s)" % (h, z["name"], z.get("status", "?")))
    _, t = find_tunnel(conf)
    say("  OK    tunnel '%s' %s" % (conf["TUNNEL_NAME"], ("exists (" + t["id"] + ")") if t else "does not exist yet (the installer creates it)"))


def cmd_tunnel(conf, args):
    acc, t = find_tunnel(conf)
    if t:
        say("  OK    tunnel '%s' already exists (%s)" % (conf["TUNNEL_NAME"], t["id"]))
    else:
        t = call("POST", "/accounts/%s/cfd_tunnel" % acc, {"name": conf["TUNNEL_NAME"], "config_src": "cloudflare"})
        say("  OK    created tunnel '%s' (%s)" % (conf["TUNNEL_NAME"], t["id"]))
    if args.get("token_out"):
        tok = call("GET", "/accounts/%s/cfd_tunnel/%s/token" % (acc, t["id"]))
        fd = os.open(args["token_out"], os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as f:
            f.write(tok if isinstance(tok, str) else json.dumps(tok))
        say("  OK    connector token written to %s (keep it secret)" % args["token_out"])
    return t


def wanted_routes(conf, studio):
    ip = conf["SERVER_IP"]
    d = conf["DASH_DOMAIN"]
    out = []
    if studio:
        out.append({"hostname": d, "path": "^/studio/", "service": "http://%s:%s" % (ip, conf["STUDIO_PORT"])})
        out.append({"hostname": d, "service": "http://%s:%s" % (ip, conf["ROUTER_PORT"])})
    else:
        out.append({"hostname": d, "service": "http://%s:80" % ip})
    if conf["CLOUD_DOMAIN"]:
        out.append({"hostname": conf["CLOUD_DOMAIN"], "service": "http://%s:%s" % (ip, conf["NC_PORT"])})
        out.append({"hostname": conf["OFFICE_HOST"], "service": "http://%s:%s" % (ip, conf["OO_PORT"])})
    if studio:
        out.append({"hostname": "*." + d, "service": "http://%s:%s" % (ip, conf["ROUTER_PORT"])})
    return out


def cmd_routes(conf, args):
    acc, t = find_tunnel(conf)
    if not t:
        raise CFError("tunnel '%s' does not exist; run the 'tunnel' command first" % conf["TUNNEL_NAME"])
    cur = call("GET", "/accounts/%s/cfd_tunnel/%s/configurations" % (acc, t["id"]), ok404=True) or {}
    config = (cur.get("config") or {}) if isinstance(cur, dict) else {}
    old = config.get("ingress") or []
    want = wanted_routes(conf, args.get("studio"))
    ours = {r["hostname"] for r in want} | {"*." + conf["DASH_DOMAIN"]}
    if not args.get("studio"):
        # without --studio, keep Studio's routes if they are already there (never undo installer 2)
        keep_studio = [r for r in old if r.get("hostname") == conf["DASH_DOMAIN"] and r.get("path")] + \
                      [r for r in old if r.get("hostname") == "*." + conf["DASH_DOMAIN"]]
        if keep_studio:
            want = wanted_routes(conf, True)
    others = [r for r in old if r.get("hostname") and r.get("hostname") not in ours]
    # specific host names first, then other people's routes, then the * route, then the catch-all
    star = [r for r in want if r["hostname"].startswith("*.")]
    plain = [r for r in want if not r["hostname"].startswith("*.")]
    ingress = plain + others + star + [{"service": "http_status:404"}]
    def norm(rs):
        return [{k: r.get(k) for k in ("hostname", "path", "service") if r.get(k)} for r in rs]
    if norm(old) == norm(ingress):
        say("  OK    tunnel routes already right (%d)" % (len(ingress) - 1))
        return t
    config["ingress"] = [dict((k, v) for k, v in r.items() if v) for r in ingress]
    for r, o in zip(config["ingress"], ingress):
        prev = next((x for x in old if x.get("hostname") == r.get("hostname") and x.get("path") == r.get("path")), None)
        if prev and prev.get("originRequest"):
            r["originRequest"] = prev["originRequest"]
    call("PUT", "/accounts/%s/cfd_tunnel/%s/configurations" % (acc, t["id"]), {"config": config})
    for r in ingress[:-1]:
        say("  OK    route %-30s %-10s -> %s" % (r["hostname"], r.get("path", ""), r["service"]))
    return t


def cmd_dns(conf, args):
    """Point the hostnames at the tunnel (also switches back from direct mode)."""
    acc, t = find_tunnel(conf)
    if not t:
        raise CFError("tunnel '%s' does not exist; run the 'tunnel' command first" % conf["TUNNEL_NAME"])
    target = "%s.cfargotunnel.com" % t["id"]
    hosts = []
    for r in wanted_routes(conf, args.get("studio")):
        if r["hostname"] not in hosts:
            hosts.append(r["hostname"])
    for h in hosts:
        z = zone(h)
        recs = call("GET", "/zones/%s/dns_records?name=%s" % (z["id"], h)) or []
        recs = [r for r in recs if r.get("type") in ("A", "AAAA", "CNAME")]
        good = [r for r in recs if r["type"] == "CNAME" and r.get("content") == target and r.get("proxied")]
        if good and len(recs) == 1:
            say("  OK    DNS %s already points at the tunnel" % h)
            continue
        body = {"type": "CNAME", "name": h, "content": target, "proxied": True, "ttl": 1,
                "comment": "Server Kit: Cloudflare tunnel " + conf["TUNNEL_NAME"]}
        if recs:
            first, rest = recs[0], recs[1:]
            call("PUT", "/zones/%s/dns_records/%s" % (z["id"], first["id"]), body)
            for r in rest:   # an A and an AAAA record for the same name: one becomes the tunnel, the rest go
                call("DELETE", "/zones/%s/dns_records/%s" % (z["id"], r["id"]))
            say("  OK    DNS %s now points at the tunnel (was %s %s)" % (h, first["type"], first.get("content", "")))
        else:
            call("POST", "/zones/%s/dns_records" % z["id"], body)
            say("  OK    DNS %s created (points at the tunnel)" % h)
    for zid in sorted({zone(h)["id"] for h in hosts}):
        put_rules(zid, "http_request_origin", [], "origin rule")      # direct mode's port rules, if any


def origin_rules(conf, studio):
    """{zone host: [rules]} sending each address to its port on this server, mirroring the tunnel routes."""
    d = conf["DASH_DOMAIN"]
    by_zone = {}
    for r in wanted_routes(conf, studio):
        h, port = r["hostname"], int(r["service"].rsplit(":", 1)[1])
        if h.startswith("*."):
            expr = '(ends_with(http.host, ".%s"))' % h[2:]
            name = "apps-%s" % h[2:]
        elif r.get("path") == "^/studio/":
            expr = '(http.host eq "%s" and starts_with(http.request.uri.path, "/studio/"))' % h
            name = "studio"
        elif h == d and studio:
            expr = '(http.host eq "%s" and not starts_with(http.request.uri.path, "/studio/"))' % h
            name = "dashboard"
        else:
            expr = '(http.host eq "%s")' % h
            name = h
        rule = {"description": TAG + "direct-" + name, "action": "route", "enabled": True, "expression": expr,
                "action_parameters": {"origin": {"port": port}}}
        by_zone.setdefault(h[2:] if h.startswith("*.") else h, []).append(rule)
    return by_zone


def cmd_direct(conf, args):
    """Cloudflare connects to this server directly: no tunnel hop, so every Cloudflare site reaches the server
    the same way (from Pakistan, Cloudflare's Karachi site sometimes waited ~20 s to reach the tunnel)."""
    studio = args.get("studio", True)
    ip = conf["SERVER_IP"]
    zones = {}
    for h, rules in origin_rules(conf, studio).items():
        z = zone(h)
        zones.setdefault(z["id"], {"name": z["name"], "rules": []})["rules"] += rules
    hosts = []
    for r in wanted_routes(conf, studio):
        if r["hostname"] not in hosts:
            hosts.append(r["hostname"])
    # 1. SSL "Flexible": Cloudflare talks to the server in plain HTTP on the ports below (visitors still get HTTPS)
    for zid, z in zones.items():
        setting(zid, "settings/ssl", "flexible", "SSL mode on %s" % z["name"])
        setting(zid, "settings/always_use_https", "on", "Always use HTTPS on %s" % z["name"])
    # 2. the ports, before the DNS change, so nothing ever lands on the wrong port
    for zid, z in zones.items():
        put_rules(zid, "http_request_origin", z["rules"], "origin rule")
    # 3. DNS: proxied A records to this server instead of CNAMEs to the tunnel (the tunnel stays as the fallback)
    for h in hosts:
        z = zone(h)
        recs = call("GET", "/zones/%s/dns_records?name=%s" % (z["id"], h)) or []
        recs = [r for r in recs if r.get("type") in ("A", "AAAA", "CNAME")]
        good = [r for r in recs if r["type"] == "A" and r.get("content") == ip and r.get("proxied")]
        if good and len(recs) == 1:
            say("  OK    DNS %s already points at %s" % (h, ip))
            continue
        body = {"type": "A", "name": h, "content": ip, "proxied": True, "ttl": 1,
                "comment": "Server Kit: direct to the server (tunnel kept as fallback: setup.sh cloudflare dns)"}
        if recs:
            first, rest = recs[0], recs[1:]
            call("PUT", "/zones/%s/dns_records/%s" % (z["id"], first["id"]), body)
            for r in rest:
                call("DELETE", "/zones/%s/dns_records/%s" % (z["id"], r["id"]))
            say("  OK    DNS %s now points at %s (was %s %s)" % (h, ip, first["type"], first.get("content", "")))
        else:
            call("POST", "/zones/%s/dns_records" % z["id"], body)
            say("  OK    DNS %s created (points at %s)" % (h, ip))
    say("  NOTE  needs the web ports open in the Contabo firewall and only-Cloudflare rules on the server:")
    say("        bash /opt/server-kit/lib/cf-firewall.sh apply")


def _clean_rule(r):
    return {k: r[k] for k in ("action", "action_parameters", "expression", "description", "enabled", "logging", "ref") if k in r}


AUTO = TAG + "auto-"      # rules the automatic cache check (autocache) owns; the speed step leaves them alone


def put_rules(zone_id, phase, mine, label, auto=False):
    """Replace the kit's rules in one ruleset phase of a zone, keeping everyone else's rules in place.
    auto=False: the kit's fixed rules (all but the auto- ones); auto=True: only the automatic cache check's."""
    cur = call("GET", "/zones/%s/rulesets/phases/%s/entrypoint" % (zone_id, phase), ok404=True)
    old = (cur or {}).get("rules") or []
    def is_ours(r):
        d = r.get("description", "")
        if auto:
            return d.startswith(AUTO)
        return (d.startswith(TAG) or d in LEGACY) and not d.startswith(AUTO)
    others = [_clean_rule(r) for r in old if not is_ours(r)]
    new = [_clean_rule(r) for r in mine]
    oldmine = [_clean_rule(r) for r in old if is_ours(r)]
    strip = lambda rs: [{k: v for k, v in r.items() if k != "ref"} for r in rs]
    if strip(oldmine) == strip(new):
        say("  OK    %s already right (%d rule%s)" % (label, len(new), "" if len(new) == 1 else "s"))
        return
    call("PUT", "/zones/%s/rulesets/phases/%s/entrypoint" % (zone_id, phase), {"rules": others + new})
    for r in new:
        say("  OK    %s: %s" % (label, r["description"][len(TAG):]))


def cache_rules(d):
    h = 'http.host eq "%s"' % d
    def rule(name, expr, params):
        return {"description": TAG + name, "expression": "(%s and %s)" % (h, expr), "action": "set_cache_settings",
                "action_parameters": params, "enabled": True}
    return [
        rule("studio-api-no-cache", 'starts_with(http.request.uri.path, "/studio/api/")', {"cache": False}),
        rule("studio-media", 'starts_with(http.request.uri.path, "/studio/media/")',
             {"cache": True, "edge_ttl": {"mode": "respect_origin"}}),
        rule("studio-code", 'http.request.uri.path in {"/studio/studio.js" "/studio/studio.css"}',
             {"cache": True, "edge_ttl": {"mode": "override_origin", "default": 2592000}}),
        rule("umbrel-locales-fonts", '(starts_with(http.request.uri.path, "/locales/") or starts_with(http.request.uri.path, "/fonts/"))',
             {"cache": True, "edge_ttl": {"mode": "override_origin", "default": 86400}}),
        rule("umbrel-code-files", 'starts_with(http.request.uri.path, "/assets/") and (ends_with(http.request.uri.path, ".js") or ends_with(http.request.uri.path, ".css"))',
             {"cache": True, "edge_ttl": {"mode": "override_origin", "default": 31536000},
              "browser_ttl": {"mode": "override_origin", "default": 31536000}}),
    ]


def team_cache_rules(cloud, office):
    """The team Nextcloud and the document editor: their code files are already cached (Cloudflare keeps .js/.css
    by default and both send year-long headers); these add what Cloudflare skips by default."""
    out = []
    if cloud:
        # Nextcloud's theme files (colours, fonts): the same for everyone, but sent as "private" for a day. The ?v=
        # in their address changes whenever the theme does, so they are kept a month at the edge, a week in browsers.
        out.append({"description": TAG + "nextcloud-theme-files", "action": "set_cache_settings", "enabled": True,
                    "expression": '(http.host eq "%s" and starts_with(http.request.uri.path, "/apps/theming/") and '
                                  'http.request.uri.query contains "v=")' % cloud,
                    "action_parameters": {"cache": True, "edge_ttl": {"mode": "override_origin", "default": 2592000},
                                          "browser_ttl": {"mode": "override_origin", "default": 604800}}})
    if office:
        # the editor's program files, fonts and dictionaries (versioned, year-long headers; fonts have no file
        # extension, so Cloudflare skipped them). Anything the editor marks no-store (its loader, documents) is not kept.
        out.append({"description": TAG + "office-program-files", "action": "set_cache_settings", "enabled": True,
                    "expression": '(http.host eq "%s" and (starts_with(http.request.uri.path, "/fonts/") or '
                                  'http.request.uri.path contains "/web-apps/" or http.request.uri.path contains "/sdkjs/" or '
                                  'http.request.uri.path contains "/sdkjs-plugins/" or http.request.uri.path contains "/dictionaries/") '
                                  'and not starts_with(http.request.uri.path, "/cache/"))' % office,
                    "action_parameters": {"cache": True, "edge_ttl": {"mode": "respect_origin"}}})
    return out


def header_rules(d):
    return [{"description": TAG + "browser-revalidate", "action": "rewrite", "enabled": True,
             "expression": '(http.host eq "%s" and (http.request.uri.path in {"/studio/studio.js" "/studio/studio.css"} or '
                           'starts_with(http.request.uri.path, "/locales/") or starts_with(http.request.uri.path, "/fonts/")))' % d,
             "action_parameters": {"headers": {"Cache-Control": {"operation": "set", "value": "max-age=60, stale-while-revalidate=604800"}}}},
            # the dashboard loads Studio's files as /studio/studio.js?v=<fingerprint>: that exact address never changes
            # content (a new Studio gets a new ?v=), so browsers keep it a year without asking again (kit 2.15)
            {"description": TAG + "studio-versioned-immutable", "action": "rewrite", "enabled": True,
             "expression": '(http.host eq "%s" and http.request.uri.path in {"/studio/studio.js" "/studio/studio.css"} and '
                           'http.request.uri.query contains "v=")' % d,
             "action_parameters": {"headers": {"Cache-Control": {"operation": "set", "value": "public, max-age=31536000, immutable"}}}}]


def transform_rules(d):
    # installed apps (PWABuilder, Edge/Chrome "install") read /site.webmanifest, which Umbrel leaves almost
    # empty; Studio's manifest names the app and gives it icons
    return [{"description": TAG + "app-details-manifest", "action": "rewrite", "enabled": True,
             "expression": '(http.host eq "%s" and http.request.uri.path eq "/site.webmanifest")' % d,
             "action_parameters": {"uri": {"path": {"value": "/studio/manifest.webmanifest"}}}}]


def edge_routes(d):
    """Addresses the edge Worker answers (everything else never touches it, so it stays well inside the
    free plan's 100,000 requests a day: the dashboard's once-a-second status calls are not among them)."""
    paths = ["/", "/app-store*", "/community-app-store*", "/settings*", "/files*", "/login*", "/onboarding*",
             "/edit-widgets*", "/trpc/appStore.registry*", "/trpc/user.logout*", "/__edge/*"]
    return [d + p for p in paths]


def lockdown_rules(office):
    paths = ["/converter", "/ConvertService.ashx", "/coauthoring/CommandService.ashx", "/command", "/docbuilder"]
    expr = '(http.host eq "%s" and (%s))' % (office, " or ".join('starts_with(http.request.uri.path, "%s")' % p for p in paths))
    return [{"description": TAG + "office-lockdown", "action": "block", "expression": expr, "enabled": True}]


def setting(zone_id, path, value, label):
    try:
        cur = call("GET", "/zones/%s/%s" % (zone_id, path), ok404=True) or {}
        if cur.get("value") == value:
            say("  OK    %s already %s" % (label, value))
            return
        call("PATCH", "/zones/%s/%s" % (zone_id, path), {"value": value})
        say("  OK    %s: %s" % (label, value))
    except CFError as e:
        say("  NOTE  %s not changed: %s" % (label, e))


def cmd_ech(conf, args):
    # kit 2.18.26: Encrypted Client Hello off on every zone. Cloudflare turns it on by default, and some ISPs (Talha's
    # in Pakistan, Russia's filters) reset new connections that carry it: the dashboard's live connection (a fresh
    # WebSocket each try) then fails again and again and the page sits on "Loading" in Chrome and Edge. Without ECH
    # only the site's name is visible to the network during the handshake; everything inside stays encrypted.
    zones = [zone(conf["DASH_DOMAIN"])] + ([zone(conf["CLOUD_DOMAIN"])] if conf.get("CLOUD_DOMAIN") else [])
    seen = set()
    for zz in zones:
        if zz["id"] in seen:
            continue
        seen.add(zz["id"])
        setting(zz["id"], "settings/ech", "off", zz["name"] + " Encrypted Client Hello (ECH)")


def cmd_lockdown(conf, args):
    if not conf["CLOUD_DOMAIN"]:
        say("  OK    no team domain: no ONLYOFFICE lock-down needed")
        return
    z = zone(conf["OFFICE_HOST"])
    put_rules(z["id"], "http_request_firewall_custom", lockdown_rules(conf["OFFICE_HOST"]), "WAF rule")


def cmd_speed(conf, args):
    d = conf["DASH_DOMAIN"]
    z = zone(d)
    team = team_cache_rules(conf.get("CLOUD_DOMAIN"), conf.get("OFFICE_HOST")) if conf.get("CLOUD_DOMAIN") else []
    tz = zone(conf["CLOUD_DOMAIN"]) if team else None
    if tz and tz["id"] == z["id"]:     # the team site in the same zone: one list of rules
        put_rules(z["id"], "http_request_cache_settings", cache_rules(d) + team, "cache rule")
    else:
        put_rules(z["id"], "http_request_cache_settings", cache_rules(d), "cache rule")
        if tz:
            put_rules(tz["id"], "http_request_cache_settings", team, "team cache rule")
    put_rules(z["id"], "http_response_headers_transform", header_rules(d), "header rule")
    put_rules(z["id"], "http_request_transform", transform_rules(d), "rewrite rule")
    zones = [z] + ([zone(conf["CLOUD_DOMAIN"])] if conf["CLOUD_DOMAIN"] else [])
    seen = set()
    for zz in zones:
        if zz["id"] in seen:
            continue
        seen.add(zz["id"])
        setting(zz["id"], "argo/tiered_caching", "on", zz["name"] + " Tiered Cache")
        setting(zz["id"], "cache/tiered_cache_smart_topology_enable", "on", zz["name"] + " Smart Tiered Caching")
        setting(zz["id"], "settings/browser_cache_ttl", 0, zz["name"] + " Browser Cache TTL (0 = respect existing headers)")
        setting(zz["id"], "settings/0rtt", "on", zz["name"] + " 0-RTT")
        # kit 2.15: Early Hints lets browsers start fetching code while the page is still on its way; Email
        # Obfuscation rewrites every page to hide addresses (nothing here shows any, and it costs time); and only
        # TLS 1.2 and newer, which every browser of the last ten years speaks
        setting(zz["id"], "settings/early_hints", "on", zz["name"] + " Early Hints")
        setting(zz["id"], "settings/email_obfuscation", "off", zz["name"] + " Email Obfuscation")
        setting(zz["id"], "settings/min_tls_version", "1.2", zz["name"] + " Minimum TLS version")


def _multipart(fields):
    """multipart/form-data body: fields = [(name, filename or None, content type, bytes)]"""
    boundary = "----server-kit-" + os.urandom(12).hex()
    out = b""
    for name, filename, ctype, data in fields:
        disp = 'form-data; name="%s"' % name + ('; filename="%s"' % filename if filename else "")
        out += ("--%s\r\nContent-Disposition: %s\r\nContent-Type: %s\r\n\r\n" % (boundary, disp, ctype)).encode() + data + b"\r\n"
    return out + ("--%s--\r\n" % boundary).encode(), "multipart/form-data; boundary=" + boundary


def edge_bindings(conf, kv_id):
    return [{"type": "kv_namespace", "name": "EDGE_KV", "namespace_id": kv_id}]


def cmd_edge(conf, args):
    if conf.get("EDGE_WORKER", "yes").lower() in ("no", "off", "0", "false"):
        say("  OK    edge Worker turned off in the settings (EDGE_WORKER=no): nothing to do")
        return
    d = conf["DASH_DOMAIN"]
    acc = account_id(conf)
    z = zone(d)
    # 1. its store (Workers KV): holds one number, the "generation" that clearing bumps
    spaces = call("GET", "/accounts/%s/storage/kv/namespaces?per_page=100" % acc) or []
    kv = next((n for n in spaces if n.get("title") == EDGE_KV_TITLE), None)
    if kv:
        say("  OK    Workers KV store '%s' already exists" % EDGE_KV_TITLE)
    else:
        kv = call("POST", "/accounts/%s/storage/kv/namespaces" % acc, {"title": EDGE_KV_TITLE})
        say("  OK    created Workers KV store '%s'" % EDGE_KV_TITLE)
    # 2. the Worker itself (uploading the same code again is harmless)
    code = open(EDGE_FILE, "rb").read()
    ver = (re.search(rb'const VERSION = "([^"]+)"', code) or [None, b"?"])[1].decode()
    meta = {"main_module": "worker.js", "compatibility_date": "2026-11-26", "bindings": edge_bindings(conf, kv["id"])}
    body, ctype = _multipart([("metadata", None, "application/json", json.dumps(meta).encode()),
                              ("worker.js", "worker.js", "application/javascript+module", code)])
    call("PUT", "/accounts/%s/workers/scripts/%s" % (acc, EDGE_SCRIPT), raw=body, ctype=ctype)
    say("  OK    edge Worker '%s' %s uploaded" % (EDGE_SCRIPT, ver))
    # pictures that kit 2.4 kept for the old Android app (served at /__edge/file/...): no longer used
    for k in call("GET", "/accounts/%s/storage/kv/namespaces/%s/keys?prefix=file:" % (acc, kv["id"])) or []:
        call("DELETE", "/accounts/%s/storage/kv/namespaces/%s/values/%s" % (acc, kv["id"], urllib.parse.quote(k["name"], safe="")))
        say("  OK    removed %s from the Workers KV store (old Android app picture)" % k["name"])
    # 3. its routes; a route on one of these addresses that points at another Worker of ours is moved over
    cur = call("GET", "/zones/%s/workers/routes" % z["id"]) or []
    for pat in edge_routes(d):
        ex = next((r for r in cur if r.get("pattern") == pat), None)
        if ex and ex.get("script") == EDGE_SCRIPT:
            continue
        if ex and ex.get("script") and ex["script"] not in EDGE_OLD_SCRIPTS:
            say("  NOTE  %s is routed to another Worker (%s); left alone" % (pat, ex["script"]))
            continue
        if ex:
            call("PUT", "/zones/%s/workers/routes/%s" % (z["id"], ex["id"]), {"pattern": pat, "script": EDGE_SCRIPT})
        else:
            call("POST", "/zones/%s/workers/routes" % z["id"], {"pattern": pat, "script": EDGE_SCRIPT})
        say("  OK    route %s -> %s" % (pat, EDGE_SCRIPT))
    for r in cur:   # routes of ours that are no longer needed (the old Android app's ownership file)
        if (r.get("script") == EDGE_SCRIPT or r.get("script") in EDGE_OLD_SCRIPTS) and r.get("pattern") not in edge_routes(d):
            call("DELETE", "/zones/%s/workers/routes/%s" % (z["id"], r["id"]))
            say("  OK    removed route %s (no longer used)" % r["pattern"])
    say("  OK    edge routes in place (%d)" % len(edge_routes(d)))



def cmd_purge(conf, args):
    urls = args.get("urls") or []
    if not urls:
        d = conf["DASH_DOMAIN"]
        urls = ["https://%s/studio/%s" % (d, f) for f in ("studio.js", "studio.css", "sw.js")]
    by_zone = {}
    for u in urls:
        host = re.sub(r"^https?://([^/]+).*$", r"\1", u)
        by_zone.setdefault(zone(host)["id"], []).append(u)
    for zid, us in by_zone.items():
        call("POST", "/zones/%s/purge_cache" % zid, {"files": us})
        for u in us:
            say("  OK    purged %s" % u)


# ------------------------------------------------------------------ automatic cache check (autocache)
# Cloudflare keeps files by their extension (.js, .css, .png ...) and skips the rest, even when the app itself says
# "this is the same for everyone, keep it for a year". This check opens each site's start page through Cloudflare,
# looks at the files it loads, and for folders where every file is (a) not kept by Cloudflare yet and (b) marked
# public and long-lived by the app itself, adds one rule per zone that lets Cloudflare keep them - following the
# app's own headers (respect_origin), so anything the app marks private or no-store is still never kept.
# Never: pages (HTML), data (JSON), anything with a cookie, login-protected apps, or folders that look like an API.
AUTO_RULE = AUTO + "static-files"
RULES_LIMIT = int(os.environ.get("CF_CACHE_RULES_LIMIT", "10"))     # Free plan: 10 cache rules per zone
AUTO_DENY = re.compile(r"(^|/)(api|trpc|auth|login|logout|oauth|socket|socket\.io|ws|graphql|upload|uploads|download|"
                       r"share|s|webdav|remote\.php|ocs|index\.php|cache|studio|__edge|__studio_auth|thumbnail|"
                       r"thumbnails|preview|avatar|media)(/|$)", re.I)
CACHED = {"HIT", "MISS", "EXPIRED", "REVALIDATED", "UPDATING", "STALE"}
UA = "server-kit-autocache/1.0"


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k):
        return None


def _fetch(url, limit=262144):
    """(status, headers dict lower-case, first bytes) without following redirects; (0, {}, b"") on failure."""
    op = urllib.request.build_opener(_NoRedirect)
    hdrs = {"User-Agent": UA, "Accept-Encoding": "identity"}
    test = os.environ.get("AUTOCACHE_TEST_SITE")      # tests only: send every request to a local fake site
    if test:
        pu = urllib.parse.urlsplit(url)
        hdrs["Host"] = pu.hostname
        url = test.rstrip("/") + pu.path + ("?" + pu.query if pu.query else "")
    try:
        with op.open(urllib.request.Request(url, headers=hdrs), timeout=20) as r:
            return r.status, {k.lower(): v for k, v in r.headers.items()}, r.read(limit)
    except urllib.error.HTTPError as e:
        return e.code, {k.lower(): v for k, v in (e.headers or {}).items()}, b""
    except Exception:
        return 0, {}, b""


def _max_age(cc):
    m = re.search(r"(?:s-maxage|max-age)\s*=\s*(\d+)", cc or "")
    return int(m.group(1)) if m else 0


def judge(status, h):
    """'cached' (Cloudflare keeps it already), 'candidate' (skipped by Cloudflare but the app says keep it), or a
    reason it must not be kept."""
    if status != 200:
        return "status %s" % status
    ct = (h.get("content-type") or "").lower()
    if "html" in ct or "json" in ct or "event-stream" in ct:
        return "a page or data (%s)" % ct.split(";")[0]
    if "set-cookie" in h:
        return "sets a cookie"
    cf = (h.get("cf-cache-status") or "").upper()
    if cf in CACHED:
        return "cached"
    if cf != "DYNAMIC":
        return "Cloudflare: %s" % (cf or "no status")
    cc = (h.get("cache-control") or "").lower()
    if any(x in cc for x in ("private", "no-store", "no-cache")):
        return "the app says private (%s)" % cc
    if "immutable" in cc or ("public" in cc and _max_age(cc) >= 86400) or _max_age(cc) >= 604800:
        return "candidate"
    return "no long-lived public header (%s)" % (cc or "none")


def _refs(html, host, page="/"):
    """Same-site file addresses an HTML page loads (src=, href=), as paths (relative ones taken from the page's own)."""
    out = []
    base = "https://%s%s" % (host, page)
    for m in re.finditer(r"""(?:src|href)\s*=\s*["']([^"'#]+)["']""", html):
        u = m.group(1).strip().replace("&amp;", "&")
        pu = urllib.parse.urlsplit(urllib.parse.urljoin(base, u))
        if pu.scheme not in ("http", "https") or pu.hostname != host:
            continue
        u = (pu.path or "/") + ("?" + pu.query if pu.query else "")
        if u not in out and u != "/" and u != page:
            out.append(u)
    return out[:60]


def folder_of(path):
    """The folder a rule would cover: /_app/immutable/x.js -> /_app/ ; files at the top keep their own name."""
    p = path.split("?")[0]
    parts = p.split("/")
    return "/" + parts[1] + "/" if len(parts) > 2 else p


def scan_host(host):
    """{folder: {"ok": n, "candidates": [...], "bad": [(path, why)]}} for one site; None if it could not be opened."""
    path = "/"
    for _ in range(5):      # start pages often send you on (Nextcloud to /login): follow, but only on the same site
        st, h, body = _fetch("https://%s%s" % (host, path))
        loc = h.get("location") or ""
        if st not in (301, 302, 303, 307, 308) or not loc:
            break
        pu = urllib.parse.urlsplit(urllib.parse.urljoin("https://%s%s" % (host, path), loc))
        if pu.hostname != host:
            return {"__elsewhere__": pu.hostname}
        path = (pu.path or "/") + ("?" + pu.query if pu.query else "")
    if st != 200 or "html" not in (h.get("content-type") or ""):
        return None
    folders = {}
    for path in _refs(body.decode("utf-8", "replace"), host, path):
        f = folder_of(path)
        if AUTO_DENY.search(f):
            continue
        s2, h2, _ = _fetch("https://%s%s" % (host, path), limit=1)
        why = judge(s2, h2)
        e = folders.setdefault(f, {"ok": 0, "candidates": [], "bad": []})
        if why == "cached":
            e["ok"] += 1
        elif why == "candidate":
            e["candidates"].append(path)
        else:
            e["bad"].append((path, why))
    return folders


def autocache_hosts(conf):
    """[(host, zone host, why)]: the dashboard, the team sites and every app with its own login."""
    d = conf["DASH_DOMAIN"]
    out = [(d, d, "dashboard")]
    if conf.get("CLOUD_DOMAIN"):
        out += [(conf["CLOUD_DOMAIN"], conf["CLOUD_DOMAIN"], "team files"), (conf["OFFICE_HOST"], conf["OFFICE_HOST"], "document editor")]
    try:
        port = conf.get("ROUTER_PORT") or "8791"
        apps = json.load(urllib.request.urlopen("http://127.0.0.1:%s/__studio_router_apps" % port, timeout=10))
    except Exception:
        apps = {}
    for app_id, a in sorted(apps.items()):
        if isinstance(a, dict) and not a.get("umbrel_login", True):    # Umbrel-login apps: never cached at the edge
            out.append(("%s.%s" % (app_id, d), d, "app " + app_id))
    return out


def _state_path():
    return os.path.join(os.environ.get("SERVER_KIT_STATE", "/var/lib/server-kit"), "autocache.json")


def cmd_autocache(conf, args):
    import time
    sp = _state_path()
    try:
        prev = json.load(open(sp))
    except (OSError, ValueError):
        prev = {}
    hosts = autocache_hosts(conf)
    sig = ",".join(h for h, _, _ in hosts)
    now = int(time.time())
    if args.get("auto") and prev.get("sig") == sig and now - int(prev.get("checked", 0)) < 7 * 86400 and not prev.get("error"):
        say("  OK    no new apps and checked %d day(s) ago: nothing to do" % ((now - int(prev.get("checked", 0))) // 86400))
        return
    kept = prev.get("folders") or {}            # {host: {folder: last seen}} from earlier checks
    found, report = {}, []
    for host, zhost, why in hosts:
        res = scan_host(host)
        if res is None:
            report.append("  NOTE  %s (%s): could not open its start page; keeping what was found before" % (host, why))
            if host in kept:
                found[host] = {f: t for f, t in kept[host].items() if now - t < 30 * 86400}
            continue
        if "__elsewhere__" in res:
            report.append("  OK    %s (%s): sends visitors on to %s, so it is checked under that name" % (host, why, res["__elsewhere__"]))
            found[host] = {}
            continue
        mine = {}
        n_ok = sum(e["ok"] for e in res.values())
        n_c = sum(len(e["candidates"]) for e in res.values())
        n_b = sum(len(e["bad"]) for e in res.values())
        report.append("  OK    %s (%s): %d file%s checked: %d already kept by Cloudflare, %d it skips but could keep, %d not for keeping"
                      % (host, why, n_ok + n_c + n_b, "" if n_ok + n_c + n_b == 1 else "s", n_ok, n_c, n_b))
        before = kept.get(host) or {}
        for f, e in sorted(res.items()):
            if e["candidates"] and not e["bad"]:
                mine[f] = now
                if f not in before:
                    report.append("  ADD   %s%s  (%d file%s Cloudflare skipped; the app marks them public)" % (host, f, len(e["candidates"]), "" if len(e["candidates"]) == 1 else "s"))
            elif e["candidates"]:
                report.append("  SKIP  %s%s  (mixed: %s %s)" % (host, f, e["bad"][0][0], e["bad"][0][1]))
            elif f in before and not e["bad"]:
                # kept by Cloudflare now because of the automatic rule: keep the folder in the rule. (Before 2.13.9 it
                # was dropped here, so the next check found the files skipped again and re-added them: a flip-flop
                # that showed "Cloudflare keeps more files now" over and over.)
                mine[f] = now
        for f, t in before.items():          # a folder not seen on this visit stays for 30 days
            if f not in mine and f not in res and now - t < 30 * 86400:
                mine[f] = t
        found[host] = mine
    for line in report:
        say(line)
    zones_out, added = {}, []
    by_zone = {}
    for host, zhost, _ in hosts:
        if found.get(host):
            by_zone.setdefault(zhost, []).append(host)
    zone_hosts = {zh for _, zh, _ in hosts}
    seen = set()
    for zh in sorted(zone_hosts):
        z = zone(zh, quiet=True)
        if not z or z["id"] in seen:
            continue
        seen.add(z["id"])
        hs = sorted({h for zz, hl in by_zone.items() if (zone(zz, quiet=True) or {}).get("id") == z["id"] for h in hl})
        parts = []
        for h in hs:
            for f in sorted(found[h]):
                cond = 'starts_with(http.request.uri.path, "%s")' % f if f.endswith("/") else 'http.request.uri.path eq "%s"' % f
                parts.append('(http.host eq "%s" and %s)' % (h, cond))
        expr = ""
        while parts:
            expr = "(%s)" % " or ".join(parts)
            if len(expr) <= 3800:
                break
            parts.pop()
        cur = call("GET", "/zones/%s/rulesets/phases/http_request_cache_settings/entrypoint" % z["id"], ok404=True) or {}
        rules = cur.get("rules") or []
        others = [r for r in rules if not (r.get("description") or "").startswith(AUTO)]
        info = {"used": len(others), "limit": RULES_LIMIT, "auto": 0, "covers": len(parts)}
        if parts and len(others) >= RULES_LIMIT:
            say("  NOTE  %s: all %d cache rules are in use, so the automatic rule cannot be added" % (z["name"], RULES_LIMIT))
            info["full"] = True
        else:
            want = [{"description": AUTO_RULE, "action": "set_cache_settings", "enabled": True, "expression": expr,
                     "action_parameters": {"cache": True, "edge_ttl": {"mode": "respect_origin"}}}] if parts else []
            old = [r for r in rules if (r.get("description") or "") == AUTO_RULE]
            if args.get("dry_run"):
                say("  DRY   %s: would set %d folder(s)" % (z["name"], len(parts)))
            else:
                put_rules(z["id"], "http_request_cache_settings", want, "automatic cache rule", auto=True)
                if want and (not old or old[0].get("expression") != expr):
                    added += [p.split('"')[1] + p.split('"')[3] for p in parts if not old or p not in old[0].get("expression", "")]
            info["auto"] = 1 if parts else 0
        info["used"] += info["auto"]
        zones_out[z["name"]] = info
        say("  INFO  %s: %d of %d cache rules in use" % (z["name"], info["used"], RULES_LIMIT))
    if args.get("dry_run"):
        return
    os.makedirs(os.path.dirname(sp), exist_ok=True)
    tmp = sp + ".tmp"
    with open(tmp, "w") as fh:
        json.dump({"checked": now, "sig": sig, "folders": found, "zones": zones_out, "added": added[:40],
                   "added_at": now if added else prev.get("added_at", 0),
                   "added_last": added[:40] if added else prev.get("added_last", [])}, fh, indent=1)
    os.replace(tmp, sp)


def cmd_all(conf, args):
    cmd_tunnel(conf, args)
    cmd_routes(conf, args)
    if conf.get("ORIGIN_MODE", "tunnel").lower() == "direct":
        cmd_direct(conf, args)
    else:
        cmd_dns(conf, args)
    cmd_lockdown(conf, args)
    cmd_ech(conf, args)
    if args.get("studio"):
        cmd_speed(conf, args)
        cmd_edge(conf, args)


COMMANDS = {"check": cmd_check, "tunnel": cmd_tunnel, "routes": cmd_routes, "dns": cmd_dns, "direct": cmd_direct, "lockdown": cmd_lockdown, "ech": cmd_ech,
            "speed": cmd_speed, "autocache": cmd_autocache, "edge": cmd_edge, "purge": cmd_purge, "all": cmd_all}


def main(argv):
    if not argv or argv[0] not in COMMANDS:
        print(__doc__)
        return 1
    cmd, rest = argv[0], argv[1:]
    args = {"urls": []}
    conf_path = "/etc/server-kit.conf"
    i = 0
    while i < len(rest):
        a = rest[i]
        if a == "--conf":
            conf_path = rest[i + 1]; i += 1
        elif a == "--studio":
            args["studio"] = True
        elif a == "--auto":
            args["auto"] = True
        elif a == "--dry-run":
            args["dry_run"] = True
        elif a == "--token-out":
            args["token_out"] = rest[i + 1]; i += 1
        else:
            args["urls"].append(a)
        i += 1
    if not TOKEN:
        print("  FAIL  no Cloudflare API token (set CF_API_TOKEN)")
        return 1
    conf = load_conf(conf_path)
    if not conf["DASH_DOMAIN"] or not conf["SERVER_IP"]:
        print("  FAIL  server settings missing (run setup.sh settings first)")
        return 1
    try:
        COMMANDS[cmd](conf, args)
    except CFError as e:
        print("  FAIL  " + str(e))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
