#!/bin/bash
# Verify bash syntax across all kit scripts and check module metadata JSON.
set -euo pipefail
KIT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"

checked=0
for f in "$KIT/setup.sh" "$KIT/1-install-base.sh" "$KIT/2-install-custom.sh" \
         "$KIT"/lib/*.sh "$KIT"/steps/*/*.sh "$KIT/umbrel-studio/install.sh" "$KIT/harrbor/build.sh"; do
  [ -f "$f" ] || continue
  bash -n "$f"
  checked=$((checked + 1))
done
echo "bash -n OK on $checked script(s)"

bash "$KIT/setup.sh" steps >/dev/null

json_out="$(bash "$KIT/setup.sh" modules --json)"
python3 - "$json_out" <<'PY'
import json, sys
data = json.loads(sys.argv[1])
mods = data["modules"] if isinstance(data, dict) else data
assert isinstance(mods, list) and len(mods) >= 10, f"expected >=10 modules, got {len(mods)}"
valid_states = {"installed", "update", "available", "needs_app", "needs_setting", "needs_key", "needs_module"}
for m in mods:
    for k in ("id", "group", "desc", "state"):
        assert m.get(k), f"module missing {k}: {m}"
    assert m["state"] in valid_states, f"bad state {m['state']} in {m['id']}"
ids = {m["id"] for m in mods}
for req in ("studio", "supercharge", "updateguard", "harrbor"):
    assert req in ids, f"missing required module {req}"
print(f"modules --json OK ({len(mods)} modules verified)")
PY
