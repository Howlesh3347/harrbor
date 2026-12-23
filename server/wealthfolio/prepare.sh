#!/bin/bash
# Puts Harrbor's features into a copy of Wealthfolio's source.
#   prepare.sh <version> <folder>
# The base must fit. A feature whose change no longer fits is left out and
# listed in missing.txt, so the rest still builds.
set -euo pipefail
VERSION=$1 OUT=$2 HERE=$(cd "$(dirname "$0")" && pwd)
[ -e "$OUT" ] && { echo "$OUT already exists" >&2; exit 1; }
git -c advice.detachedHead=false clone -q --depth 1 -b "v$VERSION" https://github.com/wealthfolio/wealthfolio "$OUT"
cd "$OUT"
git apply --check "$HERE/patches/base.patch" || {
  echo "The base change does not fit Wealthfolio $VERSION. Nothing was built." >&2
  exit 2
}
git apply "$HERE/patches/base.patch"
cp -r "$HERE/files/." .
missing=crates/core/src/harrbor/missing.txt
: > "$missing"
for patch in "$HERE"/patches/*.patch; do
  feature=$(basename "$patch" .patch)
  [ "$feature" = base ] && continue
  if git apply --check "$patch" 2>/dev/null; then
    git apply "$patch"
  else
    echo "$feature" >> "$missing"
    echo "LEFT OUT: $feature does not fit Wealthfolio $VERSION" >&2
  fi
done
echo "Ready: Wealthfolio $VERSION in $OUT"
