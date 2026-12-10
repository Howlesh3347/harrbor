#!/bin/bash
# Run every regression test inside /opt/server-kit/tests (safe, self-contained, never touches live server data).
set -u
DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
KIT="$(dirname "$DIR")"
PASS=0
FAIL=0
FAILED=""

run_one() {
  local name="$1" cmd="$2"
  echo "=== $name ==="
  if bash -c "$cmd"; then
    echo "PASS: $name"
    PASS=$((PASS + 1))
  else
    echo "FAIL: $name"
    FAIL=$((FAIL + 1))
    FAILED="$FAILED $name"
  fi
}

for f in "$DIR"/test_*.sh; do
  [ -f "$f" ] || continue
  run_one "$(basename "$f")" "bash '$f'"
done

for f in "$DIR"/test_*.py; do
  [ -f "$f" ] || continue
  run_one "$(basename "$f")" "python3 '$f'"
done

for f in "$DIR"/test_*.js; do
  [ -f "$f" ] || continue
  name="$(basename "$f")"
  if command -v node >/dev/null 2>&1; then
    run_one "$name" "KIT_ROOT='$KIT' node '$f'"
  elif docker ps --format '{{.Names}}' 2>/dev/null | grep -qx umbrel; then
    run_one "$name" "tar -cf - -C '$KIT' umbrel-studio harrbor tests | docker exec -i umbrel sh -c 'rm -rf /tmp/sk-test && mkdir -p /tmp/sk-test && tar -xf - -C /tmp/sk-test && KIT_ROOT=/tmp/sk-test node /tmp/sk-test/tests/$name; rc=\$?; rm -rf /tmp/sk-test; exit \$rc'"
  else
    echo "FAIL: $name (node not found on host or in umbrel container)"
    FAIL=$((FAIL + 1))
    FAILED="$FAILED $name"
  fi
done

echo ""
echo "Summary: $PASS suite(s) passed, $FAIL failed."
[ "$FAIL" -eq 0 ] || { echo "Failed:$FAILED"; exit 1; }
