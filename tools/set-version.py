#!/usr/bin/env python3
"""One version for the kit and every part of Studio, so the kit file name and Studio's version always match.

    python3 tools/set-version.py 2.12.0

Sets KIT_VERSION in setup.sh (with today's date) and VERSION in Studio (studio.js), its service worker (sw.js),
server (server.py), app router (app_router.py), AI console (ai_console.py), the edge Worker (edge-worker.js), the kit's
tools (maintenance.py, harrbor.py, cloudflare.py, jobs.py) and the document plugins (config.json). The Harrbor apps
are built as <version>-<build>. So one number tells what belongs together.
Changing studio.js on every release also means every kit install shows "Studio was updated · Reload".
Then add the CHANGELOG entry and name the zip server-kit-<version>.zip.
"""
import datetime, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FILES = [("umbrel-studio/static/studio.js", r'(var VERSION = ")[^"]+(")'),
         ("umbrel-studio/static/sw.js", r'(var VERSION = ")[^"]+(")'),
         ("umbrel-studio/server.py", r'(^VERSION = ")[^"]+(")'),
         ("umbrel-studio/app_router.py", r'(^VERSION = ")[^"]+(")'),
         ("umbrel-studio/ai_console.py", r'(^VERSION = ")[^"]+(")'),
         ("umbrel-studio/ai_guide.py", r'(^VERSION = ")[^"]+(")'),
         ("umbrel-studio/supercharge.py", r'(^VERSION = ")[^"]+(")'),
         ("lib/wizard.py", r'(^VERSION = ")[^"]+(")'),
         ("setup-windows/start.ps1", r'(^\$Version = ")[^"]+(")'),
         ("lib/edge-worker.js", r'(const VERSION = ")[^"]+(")'),
         ("lib/maintenance.py", r'(^VERSION = ")[^"]+(")'),
         ("lib/harrbor.py", r'(^VERSION = ")[^"]+(")'),
         ("lib/offsite.py", r'(^VERSION = ")[^"]+(")'),
         ("lib/cloudflare.py", r'(^VERSION = ")[^"]+(")'),
         ("lib/jobs.py", r'(^VERSION = ")[^"]+(")'),
         ("euro-office-helpers/plugins/auto-sync-cc/config.json", r'("version":\s*")[^"]+(")'),
         ("euro-office-helpers/plugins/fit-images-menu/config.json", r'("version":\s*")[^"]+(")'),
         ("portfolio/app/__init__.py", r'(^VERSION = ")[^"]+(")')]

def main(v):
    if not re.match(r"^\d+\.\d+\.\d+$", v):
        sys.exit("version must look like 2.12.0")
    p = os.path.join(ROOT, "setup.sh"); s = open(p).read()
    s, n = re.subn(r'KIT_VERSION="[^"]*"', 'KIT_VERSION="%s (%s)"' % (v, datetime.date.today().isoformat()), s, count=1)
    assert n == 1, "KIT_VERSION not found"; open(p, "w").write(s)
    for rel, pat in FILES:
        p = os.path.join(ROOT, rel); s = open(p).read()
        s, n = re.subn(pat, r"\g<1>%s\g<2>" % v, s, count=1, flags=re.M)
        assert n == 1, "VERSION not found in " + rel
        open(p, "w").write(s)
    print("kit and Studio are now %s" % v)

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "")
